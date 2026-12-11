import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '/auth/supabase_auth/auth_util.dart';
import '/backend/supabase/supabase.dart';
import '/order_cancel_eligibility.dart';
import '/utils/fleaber_logger.dart';
import '/utils/live_bag_copy.dart';
import '/utils/live_catalog_stock_service.dart';
import '/utils/live_item_price_gate.dart';
import '/utils/live_in_stream_checkout.dart';
import '/utils/seller_staff_service.dart';

enum LiveReservationSource { fleaberLive, facebookManual, helperManual }

extension on LiveReservationSource {
  String get value => switch (this) {
        LiveReservationSource.fleaberLive => 'fleaber_live',
        LiveReservationSource.facebookManual => 'facebook_manual',
        LiveReservationSource.helperManual => 'helper_manual',
      };
}

class LiveReservationQueueService {
  Future<LiveReservationRequestsRow?> createRequest({
    required String liveId,
    required String liveItemId,
    required String sellerId,
    String? buyerId,
    int requestedQty = 1,
    LiveReservationSource source = LiveReservationSource.fleaberLive,
    String? notes,
  }) async {
    final uid = currentUserUid.trim();
    if (uid.isEmpty) return null;

    final bid = (buyerId ?? uid).trim();

    final qty = requestedQty.clamp(1, 9999);
    final snap = await LiveCatalogStockService.fetch(liveItemId);

    // Phase 3+: Fleaber Live buyer → batata_reserve_with_policy.
    // Phase 6: seller Facebook/helper manual → same engine (seller RPC).
    if (source == LiveReservationSource.fleaberLive && bid == uid) {
      try {
        final raw = await SupaFlow.client.rpc(
          'batata_reserve_with_policy',
          params: {
            'p_seller_id': sellerId,
            'p_buyer_id': bid,
            'p_live_id': liveId,
            'p_live_item_id': liveItemId,
            'p_qty': qty,
            'p_source': 'fleaber_live',
            'p_guest_session_id': null,
            'p_identity_linked': true,
            'p_notes': (notes != null && notes.trim().isNotEmpty)
                ? notes.trim()
                : null,
          },
        );
        final map = raw is Map
            ? Map<String, dynamic>.from(raw as Map)
            : <String, dynamic>{};
        unawaited(
          FleaberLogger.instance.event('live.bag.create_request', {
            'live_id': liveId,
            'live_item_id': liveItemId,
            'requested_qty': qty,
            'total_qty': snap?.totalQty,
            'available_qty': snap?.availableQty,
            'via': 'batata_reserve_with_policy',
            'ok': map['ok'] == true,
            'outcome': map['outcome'],
            'error': map['error'],
          }),
        );
        if (map['ok'] != true) {
          return null;
        }
        if (map['outcome'] == 'UNAVAILABLE') {
          return null;
        }
        final rid = map['request_id']?.toString().trim() ?? '';
        if (rid.isEmpty) return null;
        final refreshed = await LiveReservationRequestsTable().queryRows(
          queryFn: (q) => q.eqOrNull('id', rid),
          limit: 1,
        );
        return refreshed.isEmpty ? null : refreshed.first;
      } catch (e) {
        unawaited(
          FleaberLogger.instance.event('live.bag.create_request', {
            'live_id': liveId,
            'live_item_id': liveItemId,
            'requested_qty': qty,
            'via': 'batata_reserve_with_policy',
            'ok': false,
            'error': e.toString(),
          }),
        );
        rethrow;
      }
    }

    // Phase 6: Facebook / helper manual from Seller Studio → canonical engine.
    if (source == LiveReservationSource.facebookManual ||
        source == LiveReservationSource.helperManual) {
      try {
        final raw = await SupaFlow.client.rpc(
          'batata_commerce_seller_manual_reserve_with_policy',
          params: {
            'p_live_id': liveId,
            'p_live_item_id': liveItemId,
            'p_buyer_id': bid,
            'p_qty': qty,
            'p_source': source.value,
            'p_notes': (notes != null && notes.trim().isNotEmpty)
                ? notes.trim()
                : null,
            'p_external_display_name': null,
            'p_client_idempotency_key': null,
          },
        );
        final map = raw is Map
            ? Map<String, dynamic>.from(raw as Map)
            : <String, dynamic>{};
        unawaited(
          FleaberLogger.instance.event('live.bag.create_request', {
            'live_id': liveId,
            'live_item_id': liveItemId,
            'requested_qty': qty,
            'via': 'batata_commerce_seller_manual_reserve_with_policy',
            'source': source.value,
            'ok': map['ok'] == true,
            'outcome': map['outcome'],
            'error': map['error'],
          }),
        );
        if (map['ok'] != true || map['outcome'] == 'UNAVAILABLE') {
          return null;
        }
        final rid = map['request_id']?.toString().trim() ?? '';
        if (rid.isEmpty) return null;
        final refreshed = await LiveReservationRequestsTable().queryRows(
          queryFn: (q) => q.eqOrNull('id', rid),
          limit: 1,
        );
        return refreshed.isEmpty ? null : refreshed.first;
      } catch (e) {
        unawaited(
          FleaberLogger.instance.event('live.bag.create_request', {
            'live_id': liveId,
            'live_item_id': liveItemId,
            'requested_qty': qty,
            'via': 'batata_commerce_seller_manual_reserve_with_policy',
            'ok': false,
            'error': e.toString(),
          }),
        );
        rethrow;
      }
    }

    // Legacy non-engine path should not be reached for commercial sources.
    unawaited(
      FleaberLogger.instance.event('live.bag.create_request', {
        'live_id': liveId,
        'live_item_id': liveItemId,
        'requested_qty': qty,
        'ok': false,
        'error': 'unsupported_source',
        'source': source.value,
      }),
    );
    return null;
  }

  /// Marca reserva quando o comprador pede quantidade acima do stock (card urgente vendedora).
  static const qtyConfirmNeededNoteTag = 'qty_confirm_needed';

  static bool notesNeedQtyConfirm(String? notes) =>
      (notes ?? '').contains(qtyConfirmNeededNoteTag);

  /// Card vermelho vendedora: só quando qty pedida excede stock físico na live.
  static bool needsUrgentQtyConfirmCard({
    required int requestedQty,
    required LiveCatalogStockSnapshot? stock,
    required bool notesNeedQtyConfirm,
  }) {
    if (!notesNeedQtyConfirm || stock == null) return false;
    return stock.requestExceedsSellableCapacity(
      requestedQty,
      restorePendingQty: requestedQty,
    );
  }

  /// Persiste tag `qty_confirm_needed` via RPC (comprador não tem RLS de update directo).
  Future<bool> markQtyConfirmNeeded({required String requestId}) async {
    final id = requestId.trim();
    if (id.isEmpty) return false;
    try {
      final res = await SupaFlow.client.rpc(
        'batata_live_mark_qty_confirm_needed',
        params: {'p_request_id': id},
      );
      final map = res is Map ? Map<String, dynamic>.from(res) : null;
      return map != null && map['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> updateBagRequestQty({
    required String requestId,
    required int qty,
    String? liveItemId,
  }) async {
    final id = requestId.trim();
    if (id.isEmpty) return;
    final clamped = qty.clamp(1, 99);
    final res = await SupaFlow.client.rpc(
      'batata_live_bag_update_qty',
      params: {'p_request_id': id, 'p_qty': clamped},
    );
    final map = res is Map ? Map<String, dynamic>.from(res) : null;
    if (map != null && map['ok'] != true) {
      throw StateError(map['error']?.toString() ?? 'bag_update_qty_failed');
    }
  }

  /// Soma `requested_qty` das linhas a pagar do mesmo artigo.
  static int sumPayQty(Iterable<LiveReservationRequestsRow> rows) {
    var total = 0;
    for (final r in rows) {
      total += r.requestedQty < 1 ? 1 : r.requestedQty;
    }
    return total < 1 ? 1 : total;
  }

  /// Reservas já aceites pela vendedora (prontas a pagar).
  static List<LiveReservationRequestsRow> buyerBagAcceptedRows(
    Iterable<LiveReservationRequestsRow> rows,
  ) {
    return rows
        .where(
          (r) =>
              (r.status ?? '') == 'accepted' &&
              !isBuyerCancelledReservation(
                status: r.status,
                notes: r.notes,
              ),
        )
        .toList();
  }

  /// Pedidos pendentes ainda não aceites (só estes contam para R6 no Pagar).
  static List<LiveReservationRequestsRow> buyerBagPendingPayRows(
    Iterable<LiveReservationRequestsRow> rows,
  ) {
    return rows
        .where(
          (r) =>
              (r.status ?? '') == 'pending' &&
              !isBuyerCancelledReservation(
                status: r.status,
                notes: r.notes,
              ),
        )
        .toList();
  }

  /// Bloqueia pagamento e mostra card urgente à vendedora só ao carregar em Pagar.
  static Future<bool> gateBagPayQtyOrPrompt({
    required BuildContext context,
    required String liveId,
    required String liveItemId,
    required List<LiveReservationRequestsRow> payRows,
    required LiveCatalogStockSnapshot? stock,
    String? refLabel,
  }) async {
    if (stock == null) return true;
    final pending = buyerBagPendingPayRows(payRows);
    if (pending.isEmpty) return true;
    final payQty = sumPayQty(pending);
    if (stock.canDirectPayWithoutApproval(
      payQty,
      restorePendingQty: payQty,
    )) {
      return true;
    }
    if (!stock.requestExceedsSellableCapacity(
      payQty,
      restorePendingQty: payQty,
    )) {
      return true;
    }

    final target = pending.isNotEmpty ? pending.first : payRows.first;
    final rid = target.id?.trim() ?? '';
    final lid = liveId.trim();
    final iid = liveItemId.trim();
    if (rid.isNotEmpty && lid.isNotEmpty && iid.isNotEmpty) {
      unawaited(
        FleaberLogger.instance.logLiveVendorStudio(
          'checkout.pay_qty_gate',
          liveId: lid,
          sellerId: pending.first.sellerId,
          liveItemId: iid,
          requestId: rid,
          data: {
            'pay_qty': payQty,
            'available_qty': stock.availableQty,
            'pending_rows': pending.length,
          },
        ),
      );
      await LiveInStreamCheckout.notifySellerQtyConfirmationNeeded(
        liveId: lid,
        liveItemId: iid,
        reservationRequestId: rid,
        requestedQty: payQty,
        availableQty: stock.availableQty,
        refLabel: refLabel,
        snackbarContext: context,
      );
    }
    if (!context.mounted) return false;
    unawaited(
      FleaberLogger.instance.event('live.player.c8b_gate', {
        'phase': 'pre_pop',
        'pay_qty': payQty,
        'available_qty': stock.availableQty,
        ...LiveInStreamCheckout.c8bUiStackSnapshot(context),
      }),
    );
    // Fechar só overlay (saco/sheet/dialog), nunca a rota do player.
    final localNav = Navigator.of(context);
    final rootCtx = Navigator.of(context, rootNavigator: true).context;
    final overlayRoute = ModalRoute.of(context);
    final didPop = localNav.canPop() && overlayRoute is PopupRoute;
    if (didPop) {
      localNav.pop();
      await Future<void>.delayed(Duration.zero);
    }
    if (context.mounted) {
      unawaited(
        FleaberLogger.instance.event('live.player.c8b_gate', {
          'phase': 'post_pop',
          'did_pop_sheet': didPop,
          'pay_qty': payQty,
          ...LiveInStreamCheckout.c8bUiStackSnapshot(context),
        }),
      );
    }
    final dialogCtx = rootCtx.mounted ? rootCtx : context;
    if (!dialogCtx.mounted) return false;
    await LiveInStreamCheckout.showQtyNeedsSellerConfirmationDialog(
      context: dialogCtx,
      availableQty: stock.availableQty,
      requestedQty: payQty,
      trigger: 'bag_pay_gate',
    );
    if (dialogCtx.mounted) {
      unawaited(
        FleaberLogger.instance.event('live.player.c8b_gate', {
          'phase': 'post_dialog',
          'pay_qty': payQty,
          ...LiveInStreamCheckout.c8bUiStackSnapshot(dialogCtx),
        }),
      );
    }
    return false;
  }

  Future<Map<String, dynamic>> processRequest({
    required String requestId,
    required String action, // accept/reject/skip/expire/convert
    String? notes,
  }) async {
    final res = await SupaFlow.client.rpc(
      'batata_process_live_reservation_request',
      params: {
        'p_request_id': requestId,
        'p_action': action,
        'p_processed_by': currentUserUid,
        'p_notes': notes,
      },
    );
    return Map<String, dynamic>.from(res as Map? ?? {});
  }

  Future<List<LiveReservationRequestsRow>> queueForLive({
    required String liveId,
    String? liveItemId,
    bool includeHistory = true,
  }) async {
    final trimmedLiveId = liveId.trim();
    if (trimmedLiveId.isEmpty) return const [];

    try {
      final res = await SupaFlow.client.rpc(
        'batata_live_reservation_queue_for_live',
        params: {
          'p_live_id': trimmedLiveId,
          'p_include_history': includeHistory,
        },
      );
      if (res is List) {
        final table = LiveReservationRequestsTable();
        var rows = res
            .map(
              (e) => table.createRow(Map<String, dynamic>.from(e as Map)),
            )
            .toList();
        if (liveItemId != null && liveItemId.isNotEmpty) {
          final itemFilter = liveItemId.trim();
          rows = rows
              .where((r) => (r.liveItemId ?? '').trim() == itemFilter)
              .toList();
        }
        return rows;
      }
    } catch (e) {
      debugLog('queueForLive rpc fallback: $e');
    }

    return LiveReservationRequestsTable().queryRows(
      queryFn: (q) {
        var qq = q.eqOrNull('live_id', trimmedLiveId);
        if (liveItemId != null && liveItemId.isNotEmpty) {
          qq = qq.eqOrNull('live_item_id', liveItemId);
        }
        if (!includeHistory) {
          qq = qq.eqOrNull('status', 'pending');
        }
        return qq.order('created_at', ascending: true);
      },
      limit: 400,
    );
  }

  Future<List<LiveReservationRequestsRow>> buyerRequests({
    required String buyerId,
    int limit = 80,
  }) {
    return LiveReservationRequestsTable().queryRows(
      queryFn: (q) => q
          .eqOrNull('buyer_id', buyerId)
          .order('created_at', ascending: false),
      limit: limit,
    );
  }

  /// Fontes que entram no saco do comprador (Fleaber + Facebook/PS + helper).
  static const List<String> buyerBagSources = [
    'fleaber_live',
    'facebook_manual',
    'helper_manual',
  ];

  Future<List<LiveReservationRequestsRow>> liveBagRequests({
    required String liveId,
    required String buyerId,
    int limit = 120,
  }) {
    return LiveReservationRequestsTable().queryRows(
      queryFn: (q) => q
          .eqOrNull('live_id', liveId)
          .eqOrNull('buyer_id', buyerId)
          .inFilter('source', buyerBagSources)
          .eqOrNull('status', 'pending')
          .order('created_at', ascending: false),
      limit: limit,
    );
  }

  /// Histórico completo do saco nesta live (sem janela temporal).
  /// Inclui Facebook/PS (`facebook_manual`) — senão o banner Hub conta
  /// unidades e o sheet fica a 0.
  ///
  /// Phase 3: prefer [sellerBagDisplayRequests] for commercial bag identity.
  /// This live-scoped reader remains for navigation/context (B).
  Future<List<LiveReservationRequestsRow>> liveBagDisplayRequests({
    required String liveId,
    required String buyerId,
    int limit = 500,
  }) {
    return LiveReservationRequestsTable().queryRows(
      queryFn: (q) => q
          .eqOrNull('live_id', liveId)
          .eqOrNull('buyer_id', buyerId)
          .inFilter('source', buyerBagSources)
          .order('created_at', ascending: false),
      limit: limit,
    );
  }

  /// Canonical seller bag LRR lines (all lives / channels for one seller).
  Future<List<LiveReservationRequestsRow>> sellerBagDisplayRequests({
    required String sellerId,
    String? buyerId,
    int limit = 500,
  }) async {
    final sid = sellerId.trim();
    final bid = (buyerId ?? currentUserUid).trim();
    if (sid.isEmpty || bid.isEmpty) return const [];
    final rows = await LiveReservationRequestsTable().queryRows(
      queryFn: (q) => q
          .eqOrNull('seller_id', sid)
          .eqOrNull('buyer_id', bid)
          .inFilter('source', buyerBagSources)
          .inFilter('status', ['pending', 'accepted', 'rejected', 'expired', 'converted'])
          .order('created_at', ascending: false),
      limit: limit,
    );
    // Active bag + recent terminals for cancelled section; hide ancient noise later in UI.
    return rows;
  }

  /// Active unit count for seller bag badge (pending+accepted, not cancelled notes).
  ///
  /// Never throws — PROD may lack `batata_commerce_seller_bag` (PGRST202). Callers
  /// (Hub preview badge) must still paint from LRR rows when this returns 0.
  Future<int> countSellerBagActiveUnits({required String sellerId}) async {
    try {
      final bag = await loadSellerBag(sellerId: sellerId);
      if (bag == null || bag['ok'] != true) return 0;
      var units = 0;
      for (final key in ['lrr_lines', 'marketplace_adapter_lines']) {
        final list = bag[key];
        if (list is! List) continue;
        for (final raw in list) {
          if (raw is! Map) continue;
          final m = Map<String, dynamic>.from(raw);
          if (m['unavailable'] == true) continue;
          final qty = (m['requested_qty'] as num?)?.toInt() ?? 1;
          units += qty < 1 ? 1 : qty;
        }
      }
      return units;
    } catch (_) {
      return 0;
    }
  }

  /// Buyer voluntary cancel of a guaranteed reservation (no trust failure).
  Future<Map<String, dynamic>> cancelGuaranteedReservation({
    required String requestId,
  }) async {
    final id = requestId.trim();
    if (id.isEmpty) {
      return {'ok': false, 'error': 'missing_request_id'};
    }
    final res = await SupaFlow.client.rpc(
      'batata_commerce_cancel_guaranteed_reservation',
      params: {'p_request_id': id},
    );
    final map = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
    if (map['ok'] != true) {
      throw StateError(map['error']?.toString() ?? 'cancel_guarantee_failed');
    }
    unawaited(
      FleaberLogger.instance.event('live.bag.cancel_guarantee', {
        'request_id': id,
        'result': map,
      }),
    );
    return map;
  }

  /// Unpaid active line the buyer can cancel/remove from the bag (not paid).
  static bool buyerCanCancelBagReservation({
    required String? status,
    String? notes,
    String? requestKind,
  }) {
    if (isBuyerCancelledReservation(status: status, notes: notes)) {
      return false;
    }
    if (isBagDismissed(notes: notes)) return false;
    final st = status ?? '';
    if (st == 'converted') return false; // paid → orders/refund flow
    if (st == 'expired' || st == 'rejected') return false;
    return buyerBagIsActionable(st);
  }

  /// Terminal UI row that can be hidden without stock/finance side effects.
  static bool buyerCanDismissTerminalBagReservation({
    required String? status,
    String? notes,
  }) {
    if (isBagDismissed(notes: notes)) return false;
    if (isBuyerCancelledReservation(status: status, notes: notes)) {
      // Already cancelled — still allow hide if not yet dismissed.
      return !isBagDismissed(notes: notes);
    }
    final st = status ?? '';
    return st == 'expired' || st == 'rejected';
  }

  static bool isBagDismissed({String? notes}) {
    final n = (notes ?? '').toLowerCase();
    return n.contains('bag_dismissed');
  }

  /// Cancel or remove one unpaid bag line (routes to the correct RPC).
  Future<Map<String, dynamic>> cancelOrRemoveBagReservation({
    required LiveReservationRequestsRow row,
  }) async {
    final id = (row.id ?? '').trim();
    if (id.isEmpty) {
      return {'ok': false, 'error': 'missing_request_id'};
    }
    if (!buyerCanCancelBagReservation(
      status: row.status,
      notes: row.notes,
      requestKind: row.requestKind,
    )) {
      if ((row.status ?? '') == 'converted') {
        throw StateError('paid_use_orders');
      }
      throw StateError('not_cancellable');
    }
    final st = row.status ?? '';
    final kind = row.requestKindOrDefault;
    if (st == 'accepted' && kind == 'guaranteed') {
      return cancelGuaranteedReservation(requestId: id);
    }
    await removeFromLiveBag(requestId: id, liveItemId: row.liveItemId);
    return {'ok': true, 'removed': true};
  }

  /// Hide expired/rejected from bag UI — no second stock release.
  Future<Map<String, dynamic>> dismissTerminalBagReservation({
    required String requestId,
  }) async {
    final id = requestId.trim();
    if (id.isEmpty) {
      return {'ok': false, 'error': 'missing_request_id'};
    }
    final res = await SupaFlow.client.rpc(
      'batata_live_bag_dismiss_terminal',
      params: {'p_request_id': id},
    );
    final map = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
    if (map['ok'] != true) {
      throw StateError(map['error']?.toString() ?? 'bag_dismiss_failed');
    }
    unawaited(
      FleaberLogger.instance.event('live.bag.dismiss_terminal', {
        'request_id': id,
        'result': map,
      }),
    );
    return map;
  }

  /// Empty bag: only unpaid cancellable lines (confirmation must be in UI).
  Future<Map<String, dynamic>> emptyCancellableBag({
    String? sellerId,
    String? liveId,
  }) async {
    final res = await SupaFlow.client.rpc(
      'batata_live_bag_empty_cancellable',
      params: {
        'p_seller_id': sellerId?.trim().isEmpty == true ? null : sellerId?.trim(),
        'p_live_id': liveId?.trim().isEmpty == true ? null : liveId?.trim(),
      },
    );
    final map = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
    if (map['ok'] != true) {
      throw StateError(map['error']?.toString() ?? 'bag_empty_failed');
    }
    unawaited(
      FleaberLogger.instance.event('live.bag.empty_cancellable', {
        'seller_id': sellerId,
        'live_id': liveId,
        'result': map,
      }),
    );
    return map;
  }

  /// Pedidos activos do comprador no mesmo artigo (pendente ou aceite).
  Future<int> countBuyerOpenReservationsOnItem({
    required String liveId,
    required String liveItemId,
    required String buyerId,
  }) async {
    final lid = liveId.trim();
    final iid = liveItemId.trim();
    final bid = buyerId.trim();
    if (lid.isEmpty || iid.isEmpty || bid.isEmpty) return 0;

    final rows = await LiveReservationRequestsTable().queryRows(
      queryFn: (q) => q
          .eqOrNull('live_id', lid)
          .eqOrNull('live_item_id', iid)
          .eqOrNull('buyer_id', bid)
          .inFilter('status', ['pending', 'accepted']),
      limit: 50,
    );
    return rows.length;
  }

  /// Slots físicos na fila (total − vendido − bloqueado − aceite). Não soma pending.
  static int grossAvailForUnitRanking(LiveCatalogStockSnapshot? stock) {
    if (stock == null) return 0;
    final gross = stock.totalQty -
        stock.blockedQty -
        stock.reservedAcceptedQty -
        stock.soldConvertedQty;
    return gross < 0 ? 0 : gross;
  }

  /// Unidade N deste artigo está em lista de espera (verde se N ≤ stock bruto).
  static bool isWaitlistUnit({
    required int unitIndex,
    LiveCatalogStockSnapshot? stock,
  }) {
    if (unitIndex < 1) return false;
    final gross = grossAvailForUnitRanking(stock);
    if (gross < 1) return true;
    return unitIndex > gross;
  }

  /// Posição na fila quando não há stock suficiente para esta posição.
  static bool isWaitlistPosition({
    required int? queuePosition,
    int? availableQty,
    LiveCatalogStockSnapshot? stock,
  }) {
    final pos = queuePosition;
    if (pos == null || pos < 1) return false;
    if (stock != null) {
      return isWaitlistUnit(unitIndex: pos, stock: stock);
    }
    final avail = availableQty;
    if (avail == null) return pos > 1;
    if (avail < 1) return true;
    return pos > avail;
  }

  static String buyerReserveSnackMessage({
    required int priorOpenCount,
    required int? queuePosition,
    required bool waitlist,
    required bool othersWantItem,
  }) {
    final parts = <String>[];
    if (priorOpenCount > 0) {
      parts.add(
        'Já tinhas $priorOpenCount pedido(s) de reserva neste artigo.',
      );
    }
    // Product (Phase 3): buyer must never see queue rank / Espera / Posição.
    // queuePosition is ignored even when set for seller ops.
    parts.add('Pedido de reserva enviado.');
    if (othersWantItem) {
      parts.add('Mais pessoas também querem este artigo.');
    }
    return parts.join(' ');
  }

  /// Buyer-facing status label (Phase 3 copy).
  ///
  /// [queuePosition] / [waitlist] are ignored on purpose — fila exists for
  /// seller ops, never as buyer priority over unblocked stock.
  static String buyerBagStatusLabel(
    String status, {
    String? notes,
    int? queuePosition,
    bool waitlist = false,
    bool hasPayablePrice = true,
    String? requestKind,
    DateTime? expiresAt,
    bool unavailable = false,
  }) {
    if (unavailable) {
      return LiveBagBuyerStateCopy.unavailable;
    }
    final kind = (requestKind ?? '').trim().isEmpty
        ? 'approval_pending'
        : requestKind!.trim();

    if (status == 'pending') {
      if (kind == 'bag_hold_none') {
        return LiveBagBuyerStateCopy.immediatePayment;
      }
      // approval_pending + legacy pending — same buyer copy; no queue rank.
      return LiveBagBuyerStateCopy.approvalPending;
    }
    if (status == 'accepted' && kind == 'guaranteed') {
      if (expiresAt != null) {
        return LiveBagBuyerStateCopy.guaranteedUntil(expiresAt);
      }
      return LiveBagBuyerStateCopy.guaranteedFallback;
    }
    return switch (status) {
      'converted' => 'Comprado ✓',
      'accepted' => hasPayablePrice
          ? LiveItemPriceGate.acceptedReadyToPayChip
          : LiveItemPriceGate.acceptedAwaitingPriceChip,
      'rejected' => buyerBagRejectedLabel(notes),
      'expired' => 'Expirado',
      _ => status,
    };
  }

  /// Phase 3 commercial line state (does not invent stock holds).
  static String commercialLineState({
    required String status,
    String? requestKind,
    bool unavailable = false,
  }) {
    if (unavailable) return 'unavailable';
    final kind = (requestKind ?? '').trim().isEmpty
        ? 'approval_pending'
        : requestKind!.trim();
    if (status == 'accepted' && kind == 'guaranteed') return 'guaranteed';
    if (status == 'pending' && kind == 'bag_hold_none') {
      return 'bag_unguaranteed';
    }
    if (status == 'pending') return 'approval_pending';
    return status;
  }

  /// Omnichannel seller bag (LRR + marketplace adapter). One seller only.
  ///
  /// Returns null when RPC missing/fails (PROD historically had no
  /// `batata_commerce_seller_bag`) — sheet meta + badge fold LRR instead.
  Future<Map<String, dynamic>?> loadSellerBag({
    required String sellerId,
  }) async {
    final uid = currentUserUid.trim().isNotEmpty
        ? currentUserUid.trim()
        : (SupaFlow.client.auth.currentUser?.id ?? '').trim();
    if (uid.isEmpty || sellerId.trim().isEmpty) return null;
    try {
      final raw = await SupaFlow.client.rpc(
        'batata_commerce_seller_bag',
        params: {'p_seller_id': sellerId.trim()},
      );
      if (raw is! Map) return null;
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return null;
    }
  }

  /// All open LRR lines for buyer+seller across lives (canonical grouping).
  Future<List<LiveReservationRequestsRow>> sellerBagLrrRows({
    required String sellerId,
  }) async {
    final uid = currentUserUid.trim();
    if (uid.isEmpty || sellerId.trim().isEmpty) return const [];
    return LiveReservationRequestsTable().queryRows(
      queryFn: (q) => q
          .eqOrNull('buyer_id', uid)
          .eqOrNull('seller_id', sellerId.trim())
          .inFilter('status', ['pending', 'accepted'])
          .order('created_at'),
      limit: 200,
    );
  }

  static String buyerBagRejectedLabel(String? notes) {
    final n = (notes ?? '').toLowerCase();
    if (n.contains('bag_removed') ||
        n.contains('bag_cancelled') ||
        n.contains('skip:')) {
      return 'Cancelado';
    }
    return 'Cancelado';
  }

  static bool buyerBagIsPending(String status) => status == 'pending';

  /// Reserva activa no saco (pendente ou já aceite pelo vendedor).
  static bool buyerBagIsActionable(String status) =>
      status == 'pending' || status == 'accepted';

  static bool isBuyerCancelledReservation({
    required String? status,
    String? notes,
  }) {
    final n = (notes ?? '').toLowerCase();
    if (n.contains('bag_removed') ||
        n.contains('bag_cancelled') ||
        n.contains('bag_dismissed')) {
      return true;
    }
    if (status != 'rejected') return false;
    return buyerBagRejectedLabel(notes) == 'Cancelado';
  }

  /// Vendedora pode aceitar/recusar (fila activa).
  /// Só pedidos de autorização — nunca bag_hold_none / pagamento imediato.
  static bool sellerCanActOnReservation({
    required String? status,
    String? notes,
    String? requestKind,
  }) {
    if (isBuyerCancelledReservation(status: status, notes: notes)) {
      return false;
    }
    if (status == 'rejected' || status == 'expired' || status == 'converted') {
      return false;
    }
    if (status != 'pending') return false;
    final kind = (requestKind ?? '').trim().isEmpty
        ? 'approval_pending'
        : requestKind!.trim();
    return kind == 'approval_pending';
  }

  /// Reserva activa no painel do vendedor (exclui cancelamentos do comprador).
  static bool isActiveSellerReservation({
    required String? status,
    String? notes,
  }) {
    if (isBuyerCancelledReservation(status: status, notes: notes)) {
      return false;
    }
    return status == 'pending' ||
        status == 'accepted' ||
        status == 'converted';
  }

  static bool isAcceptedAwaitingPayment({
    required String? status,
    String? notes,
  }) =>
      status == 'accepted' &&
      !isBuyerCancelledReservation(status: status, notes: notes);

  /// Fila «a tratar» / pagamentos pendentes do vendedor (exclui cancelamentos).
  static bool isOpenSellerTreatReservation({
    required String? status,
    String? notes,
  }) {
    if (isBuyerCancelledReservation(status: status, notes: notes)) {
      return false;
    }
    if (status == 'rejected' || status == 'expired' || status == 'converted') {
      return false;
    }
    return status == 'pending' || isAcceptedAwaitingPayment(status: status, notes: notes);
  }

  /// Liga a encomenda Stripe a uma linha do saco (sem auto-aceitar — aceite é acção da vendedora).
  Future<void> ensureStripeCheckoutHold({
    required String liveId,
    required String liveItemId,
    required String sellerId,
    required String buyerId,
    required String orderId,
    String? reservationRequestId,
    bool tagAllActionableForItem = false,
  }) async {
    final lid = liveId.trim();
    final iid = liveItemId.trim();
    final sid = sellerId.trim();
    final bid = buyerId.trim();
    final oid = orderId.trim();
    final rid = reservationRequestId?.trim() ?? '';
    if (lid.isEmpty || iid.isEmpty || sid.isEmpty || bid.isEmpty) return;

    Future<void> tagCheckoutOrder(LiveReservationRequestsRow row) async {
      final id = row.id?.trim() ?? '';
      if (id.isEmpty) return;
      final noteTag = 'stripe_checkout:$oid';
      final notes = (row.notes ?? '').trim();
      if (!notes.contains(noteTag)) {
        await LiveReservationRequestsTable().update(
          data: {
            'notes': notes.isEmpty ? noteTag : '$notes | $noteTag',
          },
          matchingRows: (q) => q.eqOrNull('id', id),
        );
      }
    }

    Future<void> tagAllActionableRows() async {
      final rows = await LiveReservationRequestsTable().queryRows(
        queryFn: (q) => q
            .eqOrNull('live_id', lid)
            .eqOrNull('live_item_id', iid)
            .eqOrNull('buyer_id', bid)
            .inFilter('status', ['pending', 'accepted'])
            .order('queue_position', ascending: true),
        limit: 30,
      );
      for (final row in rows) {
        if (LiveReservationQueueService.buyerBagIsActionable(row.status ?? '')) {
          await tagCheckoutOrder(row);
        }
      }
    }

    if (rid.isNotEmpty) {
      final rows = await LiveReservationRequestsTable().queryRows(
        queryFn: (q) => q.eqOrNull('id', rid),
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final row = rows.first;
        if ((row.buyerId ?? '').trim() == bid &&
            (row.liveId ?? '').trim() == lid &&
            (row.liveItemId ?? '').trim() == iid &&
            LiveReservationQueueService.buyerBagIsActionable(row.status ?? '')) {
          await tagCheckoutOrder(row);
        }
      }
      if (tagAllActionableForItem) {
        await tagAllActionableRows();
      }
      return;
    }

    final byOrder = await LiveReservationRequestsTable().queryRows(
      queryFn: (q) => q
          .eqOrNull('live_id', lid)
          .eqOrNull('live_item_id', iid)
          .eqOrNull('buyer_id', bid)
          .inFilter('status', ['pending', 'accepted'])
          .order('queue_position', ascending: true),
      limit: 20,
    );
    final linked = byOrder
        .where((r) => (r.notes ?? '').contains('stripe_checkout:$oid'))
        .toList();
    if (linked.isNotEmpty) {
      if (tagAllActionableForItem) {
        await tagAllActionableRows();
      } else {
        await tagCheckoutOrder(linked.first);
      }
      return;
    }

    await createRequest(
      liveId: lid,
      liveItemId: iid,
      sellerId: sid,
      buyerId: bid,
      notes: 'stripe_checkout:$oid',
    );
  }

  /// Pagamento no saco: pendente ou aceite (bloqueio qty_confirm é no checkout, não aqui).
  static bool buyerCanPayBagReservation(
    String? status, {
    String? notes,
    String? requestKind,
  }) {
    if (isBuyerCancelledReservation(status: status, notes: notes)) {
      return false;
    }
    final st = status ?? '';
    final kind = (requestKind ?? '').trim().isEmpty
        ? 'approval_pending'
        : requestKind!.trim();
    // Approval pending is not payable until seller accepts → guaranteed.
    if (st == 'pending' && kind == 'approval_pending') return false;
    // Unavailable / rejected / expired never payable.
    if (st == 'rejected' || st == 'expired') return false;
    // Guaranteed accepted OR bag unguaranteed (payment guarantees).
    if (st == 'accepted') return true;
    if (st == 'pending' && kind == 'bag_hold_none') return true;
    return false;
  }

  static Future<String?> fetchRequestStatus(String requestId) async {
    final id = requestId.trim();
    if (id.isEmpty) return null;
    try {
      final rows = await LiveReservationRequestsTable().queryRows(
        queryFn: (q) => q.eqOrNull('id', id),
        limit: 1,
      );
      if (rows.isEmpty) return null;
      return rows.first.status?.trim();
    } catch (_) {
      return null;
    }
  }

  /// Converte a reserva ligada à encomenda Stripe (fallback se a edge não o fez).
  Future<Map<String, dynamic>> reconcileStripePaidOrder({
    required String orderId,
    String? reservationRequestId,
  }) async {
    final oid = orderId.trim();
    if (oid.isEmpty) return const {'ok': false, 'error': 'missing_order_id'};

    try {
      final params = <String, dynamic>{'p_order_id': oid};
      final rid = reservationRequestId?.trim() ?? '';
      if (rid.isNotEmpty) {
        params['p_reservation_request_id'] = rid;
      }
      final res = await SupaFlow.client.rpc(
        'batata_live_reconcile_stripe_order',
        params: params,
      );
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      return {'ok': res == true};
    } catch (e) {
      debugPrint('[LiveReservation] reconcileStripePaidOrder: $e');
      return {'ok': false, 'error': e.toString()};
    }
  }

  static String? stripeCheckoutOrderIdFromNotes(String? notes) {
    final n = notes ?? '';
    final match = RegExp(
      r'stripe_checkout:([0-9a-fA-F-]{36})',
    ).firstMatch(n);
    return match?.group(1)?.trim();
  }

  /// Corrige reservas com checkout Stripe já pago mas ainda pending/accepted.
  Future<int> reconcileStalePaidReservationsForLive(String liveId) async {
    final lid = liveId.trim();
    if (lid.isEmpty) return 0;

    final rows = await LiveReservationRequestsTable().queryRows(
      queryFn: (q) => q
          .eqOrNull('live_id', lid)
          .inFilter('status', ['pending', 'accepted'])
          .like('notes', '%stripe_checkout:%'),
      limit: 80,
    );
    var fixed = 0;
    for (final r in rows) {
      final orderId = stripeCheckoutOrderIdFromNotes(r.notes);
      if (orderId == null || orderId.isEmpty) continue;
      final orders = await OrdersTable().querySingleRow(
        queryFn: (q) => q.eqOrNull('id', orderId),
      );
      if (orders.isEmpty) continue;
      if (normalizeOrderStatusKey(orders.first.status) != 'pago') continue;
      final res = await reconcileStripePaidOrder(
        orderId: orderId,
        reservationRequestId: r.id,
      );
      if (res['ok'] == true) fixed++;
    }
    return fixed;
  }

  Future<void> announcePurchaseBroadcast({
    required String liveId,
    required String buyerId,
    required String liveItemId,
  }) async {
    if (liveId.trim().isEmpty ||
        buyerId.trim().isEmpty ||
        liveItemId.trim().isEmpty) {
      return;
    }
    try {
      await SupaFlow.client.rpc(
        'batata_live_purchase_broadcast',
        params: {
          'p_live_id': liveId.trim(),
          'p_buyer_id': buyerId.trim(),
          'p_live_item_id': liveItemId.trim(),
        },
      );
    } catch (e) {
      debugPrint('[LiveReservation] announcePurchaseBroadcast: $e');
    }
  }

  Future<void> removeFromLiveBag({
    required String requestId,
    String? liveItemId,
  }) async {
    final res = await SupaFlow.client.rpc(
      'batata_live_bag_remove_request',
      params: {'p_request_id': requestId},
    );
    final map = res is Map ? Map<String, dynamic>.from(res) : null;
    if (map != null && map['ok'] != true) {
      throw StateError(map['error']?.toString() ?? 'bag_remove_failed');
    }
    final itemId =
        liveItemId?.trim() ?? map?['live_item_id']?.toString().trim() ?? '';
    if (itemId.isNotEmpty) {
      try {
        await SupaFlow.client.rpc(
          'batata_recompact_reservation_queue',
          params: {'p_live_item_id': itemId},
        );
      } catch (_) {}
    }
    unawaited(
      FleaberLogger.instance.event('live.bag.remove_request', {
        'request_id': requestId,
        'result': res,
      }),
    );
  }

  Future<void> postSystemMessage({
    required String liveId,
    required String body,
    String? senderLabel,
  }) async {
    if (liveId.trim().isEmpty || body.trim().isEmpty) return;
    await SupaFlow.client.rpc(
      'batata_live_system_message',
      params: {
        'p_live_id': liveId,
        'p_body': body.trim(),
        'p_sender_label': senderLabel?.trim(),
      },
    );
  }

  Future<void> addManualRequest({
    required String liveId,
    required String liveItemId,
    required String sellerId,
    required String buyerLabel,
    required LiveReservationSource source,
    int qty = 1,
  }) async {
    final canManage = await SellerStaffContext.instance
        .serverCan('can_manage_reservations', sellerId: sellerId);
    if (!canManage && sellerId != currentUserUid) {
      throw Exception('Sem permissão para gerir reservas.');
    }
    await createRequest(
      liveId: liveId,
      liveItemId: liveItemId,
      sellerId: sellerId,
      buyerId: sellerId,
      requestedQty: qty,
      source: source,
      notes: 'manual:$buyerLabel',
    );
  }

  static String sourceLabel(String source) => switch (source) {
        'fleaber_live' => 'Fleaber',
        'facebook_manual' => 'Facebook',
        'helper_manual' => 'Helper',
        _ => source,
      };

  static String statusLabel(String status) => switch (status) {
        'pending' => 'Pendente',
        'accepted' => 'Aceite',
        'rejected' => 'Recusada',
        'expired' => 'Expirada',
        'converted' => 'Convertida',
        _ => status,
      };

  static bool statusIsFinal(String status) =>
      status == 'rejected' ||
      status == 'expired' ||
      status == 'converted';

  static void debugLog(String msg) {
    debugPrint('[LiveReservationQueue] $msg');
  }
}
