import 'dart:convert';

import '/auth/supabase_auth/auth_util.dart';
import '/backend/supabase/supabase.dart';
import '/services/commerce_guest_session_service.dart';
import '/services/commerce_guest_token_store.dart';

/// Phase 4 — canonical checkout revalidate / begin (server authority).
/// Convidado (sem sessão auth): anexa `p_guest_token` via [CommerceGuestTokenStore].
class FleaberCommerceCheckout {
  FleaberCommerceCheckout._();

  static Future<String?> _guestTokenIfNeeded() async {
    if (currentUserUid.trim().isNotEmpty) return null;
    return CommerceGuestTokenStore.ensureToken();
  }

  /// C1-294: morada casa a partir do perfil (F-A2-2932-001 — app não enviava line1).
  static Map<String, dynamic> homeDeliveryFromProfile(ProfilesRow profile) {
    return <String, dynamic>{
      'recipient_name': (profile.legalFullName ?? '').trim(),
      'line1': (profile.shippingLine1 ?? '').trim(),
      'line2': (profile.shippingLine2 ?? '').trim(),
      'postal_code': (profile.shippingPostalCode ?? '').trim(),
      'city': (profile.shippingCity ?? '').trim(),
      'country': (profile.shippingCountry ?? 'PT').trim().toUpperCase(),
      'phone': (profile.phone ?? '').trim(),
    };
  }

  static bool _isHandMethod(String shippingMethod) {
    final s = shippingMethod.toLowerCase();
    return s.contains('hand') || s.contains('mao') || s.contains('mão');
  }

  static bool _isPickupMethod(
    String shippingMethod,
    Map<String, dynamic> delivery,
  ) {
    final s = shippingMethod.toLowerCase();
    if (s.contains('pickup') ||
        s.contains('pudo') ||
        s.contains('shop_to_shop') ||
        s == 's2s') {
      return true;
    }
    final ref = (delivery['delivery_point_ref'] ?? delivery['point_ref'] ?? '')
        .toString()
        .trim();
    return ref.isNotEmpty;
  }

  /// Injeta morada do perfil quando casa/carrier e `line1` ainda vazio.
  static Future<Map<String, dynamic>> ensureHomeDeliveryPayload({
    required String shippingMethod,
    Map<String, dynamic>? delivery,
  }) async {
    final out = Map<String, dynamic>.from(delivery ?? const {});
    if (_isHandMethod(shippingMethod) || _isPickupMethod(shippingMethod, out)) {
      return out;
    }
    if ((out['line1']?.toString() ?? '').trim().isNotEmpty) {
      return out;
    }
    final uid = currentUserUid.trim();
    if (uid.isEmpty) return out;
    try {
      final rows = await ProfilesTable().queryRows(
        queryFn: (q) => q.eq('id', uid),
        limit: 1,
      );
      if (rows.isEmpty) return out;
      out.addAll(homeDeliveryFromProfile(rows.first));
    } catch (_) {
      /* begin falhará com invalid_line1 — UI humaniza */
    }
    return out;
  }

  static Future<Map<String, dynamic>> revalidate({
    required List<Map<String, dynamic>> lines,
    required String shippingMethod,
    String? sellerId,
    String? guestToken,
    Map<String, dynamic>? delivery,
  }) async {
    final token = guestToken?.trim().isNotEmpty == true
        ? guestToken!.trim()
        : await _guestTokenIfNeeded();
    final deliveryPayload = await ensureHomeDeliveryPayload(
      shippingMethod: shippingMethod,
      delivery: delivery,
    );
    final raw = await SupaFlow.client.rpc(
      'batata_commerce_checkout_revalidate',
      params: {
        'p_lines': lines,
        'p_shipping_method': shippingMethod,
        if (sellerId != null && sellerId.trim().isNotEmpty)
          'p_seller_id': sellerId.trim(),
        if (token != null &&
            CommerceGuestSessionService.isValidGuestToken(token))
          'p_guest_token': token,
        'p_delivery': deliveryPayload,
      },
    );
    return _asMap(raw);
  }

  static Future<Map<String, dynamic>> begin({
    required List<Map<String, dynamic>> lines,
    required String shippingMethod,
    required String paymentRail,
    Map<String, dynamic>? delivery,
    String? liveId,
    String? clientIdempotencyKey,
    bool confirmRemainder = false,
    String? guestToken,
  }) async {
    final token = guestToken?.trim().isNotEmpty == true
        ? guestToken!.trim()
        : await _guestTokenIfNeeded();
    final deliveryPayload = await ensureHomeDeliveryPayload(
      shippingMethod: shippingMethod,
      delivery: delivery,
    );
    final raw = await SupaFlow.client.rpc(
      'batata_commerce_checkout_begin',
      params: {
        'p_lines': lines,
        'p_shipping_method': shippingMethod,
        'p_payment_rail': paymentRail,
        'p_delivery': deliveryPayload,
        if (liveId != null && liveId.trim().isNotEmpty) 'p_live_id': liveId.trim(),
        if (clientIdempotencyKey != null && clientIdempotencyKey.trim().isNotEmpty)
          'p_client_idempotency_key': clientIdempotencyKey.trim(),
        'p_confirm_remainder': confirmRemainder,
        if (token != null &&
            CommerceGuestSessionService.isValidGuestToken(token))
          'p_guest_token': token,
      },
    );
    return _asMap(raw);
  }

  static Future<Map<String, dynamic>> release(String attemptId, {String reason = 'abandoned'}) async {
    final raw = await SupaFlow.client.rpc(
      'batata_commerce_checkout_release',
      params: {
        'p_attempt_id': attemptId,
        'p_reason': reason,
      },
    );
    return _asMap(raw);
  }

  /// C1-292: qty must be int ≥ 1 — never coerce 0/−/null to 1 (F-A1-290-002 / F-A1-291-002).
  static int requirePositiveQuantity(int quantity) {
    if (quantity < 1) {
      throw ArgumentError.value(quantity, 'quantity', 'invalid_quantity');
    }
    return quantity;
  }

  static Map<String, dynamic> linePayload({
    required String productId,
    String? liveItemId,
    String? reservationRequestId,
    String? productOfferId,
    required int quantity,
  }) {
    final q = requirePositiveQuantity(quantity);
    return {
      'product_id': productId,
      if (liveItemId != null && liveItemId.isNotEmpty) 'live_item_id': liveItemId,
      if (reservationRequestId != null && reservationRequestId.isNotEmpty)
        'reservation_request_id': reservationRequestId,
      if (productOfferId != null && productOfferId.trim().isNotEmpty)
        'product_offer_id': productOfferId.trim(),
      'quantity': q,
    };
  }

  static Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String) {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    return {'ok': false, 'error': 'unexpected_rpc_shape', 'raw': '$raw'};
  }

  static bool isOk(Map<String, dynamic> m) => m['ok'] == true;

  static String? currentBuyerId() {
    final uid = currentUserUid.trim();
    return uid.isEmpty ? null : uid;
  }
}
