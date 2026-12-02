import '/backend/supabase/supabase.dart';

/// Mission 264/265/266 / R3 — client helpers for editable live-bag shipping quotes.
/// Runtime gate: `fleaber_feature_flags.live_bag_editable_shipping_quote` (PROD ON as of 266).
/// Optional compile kill-switch: `--dart-define=FLEABER_LIVE_BAG_SHIPPING_QUOTE=false`.
class LiveBagShippingQuote {
  LiveBagShippingQuote._();

  static const flagKey = 'live_bag_editable_shipping_quote';

  /// Kill-switch only. Default **true** — real gate is the DB flag.
  static const bool compileEnabled = bool.fromEnvironment(
    'FLEABER_LIVE_BAG_SHIPPING_QUOTE',
    defaultValue: true,
  );

  /// Session snapshot for CPI when feature is ON and quote confirmed.
  static String? activeQuoteId;
  static String? activeCompositionHash;
  static int? activeShippingCents;
  static String? activeModality;
  static List<Map<String, dynamic>>? activeComposition;
  static String? activeLiveId;

  static void clearActiveQuote() {
    activeQuoteId = null;
    activeCompositionHash = null;
    activeShippingCents = null;
    activeModality = null;
    activeComposition = null;
    activeLiveId = null;
  }

  static void setActiveQuote({
    required String quoteId,
    required String compositionHash,
    required List<Map<String, dynamic>> composition,
    required String liveId,
    int? shippingCents,
    String? modality,
  }) {
    activeQuoteId = quoteId;
    activeCompositionHash = compositionHash;
    activeComposition = composition;
    activeLiveId = liveId;
    activeShippingCents = shippingCents;
    activeModality = modality;
  }

  /// Fields to merge into create-payment-intent when a confirmed quote is active.
  static Map<String, dynamic> checkoutBodyExtras({
    required String liveId,
    required List<Map<String, dynamic>> composition,
  }) {
    final qid = activeQuoteId?.trim() ?? '';
    if (qid.isEmpty) return const {};
    if ((activeLiveId ?? '') != liveId) return const {};
    final hashNow = composition.toString();
    final hashSnap = (activeComposition ?? const []).toString();
    if (hashNow != hashSnap) {
      // Composition drifted — do not send stale quote_id.
      clearActiveQuote();
      return const {};
    }
    return {
      'live_bag_shipping_quote_id': qid,
      'live_bag_composition': composition,
      if (activeModality != null && activeModality!.isNotEmpty)
        'shipping_modality': activeModality,
    };
  }

  static Future<Map<String, dynamic>> claimForCheckout({
    required String quoteId,
    required List<Map<String, dynamic>> composition,
    required int expectedShippingCents,
    required String shippingModality,
    String? checkoutAttemptId,
    String? liveId,
  }) async {
    final res = await SupaFlow.client.rpc(
      'batata_live_bag_claim_quote_for_checkout',
      params: {
        'p_quote_id': quoteId,
        'p_composition': composition,
        'p_expected_shipping_cents': expectedShippingCents,
        'p_shipping_modality': shippingModality,
        'p_checkout_attempt_id': checkoutAttemptId,
        'p_live_id': liveId,
      },
    );
    if (res is Map<String, dynamic>) return res;
    if (res is Map) return Map<String, dynamic>.from(res);
    return {'ok': false, 'error': 'unexpected_response'};
  }

  static Future<bool> isFeatureEnabled() async {
    if (!compileEnabled) return false;
    try {
      final rows = await SupaFlow.client
          .from('fleaber_feature_flags')
          .select('enabled')
          .eq('key', flagKey)
          .limit(1);
      if (rows.isEmpty) return false;
      final first = Map<String, dynamic>.from(rows.first as Map);
      return first['enabled'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Stable composition payload for hashing on the server.
  static List<Map<String, dynamic>> compositionFromReservations({
    required Iterable<Map<String, dynamic>> lines,
  }) {
    final sorted = lines.toList()
      ..sort((a, b) {
        final pa = (a['product_id'] ?? a['live_item_id'] ?? '').toString();
        final pb = (b['product_id'] ?? b['live_item_id'] ?? '').toString();
        return pa.compareTo(pb);
      });
    return sorted
        .map((e) => {
              'live_item_id': e['live_item_id']?.toString(),
              'product_id': e['product_id']?.toString(),
              'qty': (e['qty'] is num)
                  ? (e['qty'] as num).toInt()
                  : int.tryParse('${e['qty']}') ?? 1,
            })
        .toList();
  }

  static Future<Map<String, dynamic>> requestQuote({
    required String liveId,
    required List<Map<String, dynamic>> composition,
    String? idempotencyKey,
  }) async {
    final res = await SupaFlow.client.rpc(
      'batata_live_bag_request_shipping_quote',
      params: {
        'p_live_id': liveId,
        'p_composition': composition,
        'p_idempotency_key': idempotencyKey,
      },
    );
    if (res is Map<String, dynamic>) return res;
    if (res is Map) return Map<String, dynamic>.from(res);
    return {'ok': false, 'error': 'unexpected_response'};
  }

  static Future<Map<String, dynamic>> invalidateQuotes({
    required String liveId,
    List<Map<String, dynamic>>? composition,
  }) async {
    final res = await SupaFlow.client.rpc(
      'batata_live_bag_invalidate_shipping_quotes',
      params: {
        'p_live_id': liveId,
        'p_composition': composition,
      },
    );
    if (res is Map<String, dynamic>) return res;
    if (res is Map) return Map<String, dynamic>.from(res);
    return {'ok': false, 'error': 'unexpected_response'};
  }

  static Future<Map<String, dynamic>> confirmQuote({
    required String quoteId,
    required int shippingCents,
    required String shippingModality,
    required String compositionHash,
    double? shippingWeightKg,
    String? idempotencyKey,
    String? sellerNote,
  }) async {
    final res = await SupaFlow.client.rpc(
      'batata_live_bag_confirm_shipping_quote',
      params: {
        'p_quote_id': quoteId,
        'p_shipping_cents': shippingCents,
        'p_shipping_modality': shippingModality,
        'p_composition_hash': compositionHash,
        'p_shipping_weight_kg': shippingWeightKg,
        'p_idempotency_key': idempotencyKey,
        'p_seller_note': sellerNote,
      },
    );
    if (res is Map<String, dynamic>) return res;
    if (res is Map) return Map<String, dynamic>.from(res);
    return {'ok': false, 'error': 'unexpected_response'};
  }

  static Future<Map<String, dynamic>> checkoutGate({
    required String quoteId,
    required String compositionHash,
    required int expectedShippingCents,
  }) async {
    final res = await SupaFlow.client.rpc(
      'batata_live_bag_quote_checkout_gate',
      params: {
        'p_quote_id': quoteId,
        'p_composition_hash': compositionHash,
        'p_expected_shipping_cents': expectedShippingCents,
      },
    );
    if (res is Map<String, dynamic>) return res;
    if (res is Map) return Map<String, dynamic>.from(res);
    return {'ok': false, 'error': 'unexpected_response'};
  }

  static String statusLabelPt(String? status) {
    switch ((status ?? '').trim()) {
      case 'pending':
        return 'À espera da confirmação dos portes';
      case 'confirmed':
        return 'Portes confirmados — podes editar o saco ou pagar';
      case 'stale':
        return 'Confirmação desatualizada — pede total de novo';
      case 'expired':
        return 'Pedido expirado';
      case 'cancelled':
        return 'Pedido cancelado';
      default:
        return 'Sem pedido de portes';
    }
  }
}
