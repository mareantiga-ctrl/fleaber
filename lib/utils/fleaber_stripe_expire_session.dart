import '/backend/supabase/supabase.dart';

/// C1-302 / F-A2-3011-002: invalida Checkout Session Stripe após cancelar
/// encomenda não paga. Best-effort — o settle também reembolsa se alguém
/// pagar um link órfão entretanto.
Future<void> expireStripeCheckoutSessionBestEffort(
  String sessionId, {
  String? orderId,
}) async {
  final sid = sessionId.trim();
  if (!sid.startsWith('cs_')) return;
  try {
    await SupaFlow.client.functions.invoke(
      'create-payment-intent',
      body: {
        'action': 'expire_checkout_session',
        'session_id': sid,
        if (orderId != null && orderId.trim().isNotEmpty)
          'order_id': orderId.trim(),
      },
    );
  } catch (e) {
    print('BATATA_STRIPE_EXPIRE_SESSION best-effort fail sid=$sid err=$e');
  }
}
