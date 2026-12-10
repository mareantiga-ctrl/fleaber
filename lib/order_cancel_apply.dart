import '/backend/supabase/supabase.dart';
import '/batata_reservation_actions.dart';
import '/order_cancel_eligibility.dart';
import '/utils/fleaber_stripe_expire_session.dart';
import '/utils/fleaber_stripe_refund.dart';

/// Anula a encomenda e repõe stock (trigger SQL).
/// Só o `sellerId` da encomenda pode executar.
///
/// Seguro Fleaber pago: autoridade = Edge `refund-order`
/// (Stripe refund + `cancelado` + restock via trigger) — sem PATCH JWT prévio.
Future<OrderCancelApplyResult> applyOrderCancelAndRelist({
  required String orderId,
  required String sellerUserId,
}) async {
  final orderRows = await OrdersTable().querySingleRow(
    queryFn: (q) => q.eqOrNull('id', orderId),
  );
  if (orderRows.isEmpty) {
    throw Exception('Encomenda não encontrada.');
  }

  final order = orderRows.first;
  if (order.sellerId != sellerUserId) {
    throw Exception('Sem permissão.');
  }

  // LM-01605: first click often races — BD already cancelled while UI still
  // shows active. Treat already-cancelled as idempotent success (unless a
  // Seguro refund is still required).
  if (orderIsCancelled(order.status)) {
    if (orderNeedsSeguroFleaberStripeRefund(
      status: order.status,
      paymentMethod: order.paymentMethod,
    )) {
      return requestSeguroFleaberStripeRefund(orderId: orderId);
    }
    print('BATATA_CANCEL_RELIST already_cancelled idempotent order=$orderId');
    return const OrderCancelApplyResult();
  }

  final needsStripeRefund = orderNeedsSeguroFleaberStripeRefund(
    status: order.status,
    paymentMethod: order.paymentMethod,
  );

  if (normalizeOrderStatusKey(order.status) == 'reserva_pendente') {
    print('BATATA_CANCEL_RELIST reserva_pendente -> cancelado order=$orderId');
    // C1-304 / C1-308: JWT não null CS (money immutable). RPC + expire.
    final priorCs = await _cancelUnpaidViaRpcOrFallback(
      orderId: orderId,
      priorCsHint: order.stripeCheckoutSessionId?.trim() ?? '',
      requireStatusKey: 'reserva_pendente',
    );
    await assertOrderCancelled(orderId);
    if (priorCs.startsWith('cs_')) {
      // ignore: unawaited_futures
      expireStripeCheckoutSessionBestEffort(priorCs, orderId: orderId);
    }
    return const OrderCancelApplyResult();
  }

  // Pós-pago Seguro Fleaber: NÃO PATCH cancelado via JWT (trigger bloqueia).
  // refund-order (service_role) faz refund + status=cancelado.
  if (needsStripeRefund) {
    print('BATATA_STRIPE_REFUND_FIRST order=$orderId');
    final refund = await requestSeguroFleaberStripeRefund(orderId: orderId);
    if (!refund.stripeRefundSucceeded) {
      throw Exception(
        refund.stripeRefundError ??
            'Não foi possível reembolsar no Stripe. A encomenda mantém-se activa.',
      );
    }
    try {
      await assertOrderCancelled(orderId);
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await assertOrderCancelled(orderId);
    }
    return refund;
  }

  print(
    'BATATA_CANCEL_RELIST cancel+restore order=$orderId '
    'product=${order.productId} qty=${order.quantity ?? 1}',
  );
  final stKey = normalizeOrderStatusKey(order.status);
  final priorCsPaid = (stKey == 'reservado' ||
          stKey == 'pendente' ||
          stKey == 'aguarda_confirmacao')
      ? await _cancelUnpaidViaRpcOrFallback(
          orderId: orderId,
          priorCsHint: order.stripeCheckoutSessionId?.trim() ?? '',
        )
      : (order.stripeCheckoutSessionId?.trim() ?? '');
  if (stKey != 'reservado' &&
      stKey != 'pendente' &&
      stKey != 'aguarda_confirmacao') {
    await batataPatchOrderById(
      orderId: orderId,
      patch: {'status': 'cancelado'},
    );
  }
  await assertOrderCancelled(orderId);
  if (priorCsPaid.startsWith('cs_')) {
    expireStripeCheckoutSessionBestEffort(priorCsPaid, orderId: orderId);
  }
  return const OrderCancelApplyResult();
}

/// C1-304/308: cancela unpaid + limpa CS via RPC (evita money immutable).
Future<String> _cancelUnpaidViaRpcOrFallback({
  required String orderId,
  required String priorCsHint,
  String? requireStatusKey,
}) async {
  try {
    final raw = await SupaFlow.client.rpc(
      'batata_commerce_cancel_unpaid_order',
      params: {'p_order_id': orderId},
    );
    if (raw is Map) {
      final map = Map<String, dynamic>.from(raw);
      if (map['ok'] == true) {
        return (map['prior_cs']?.toString() ?? priorCsHint).trim();
      }
      final err = map['error']?.toString() ?? 'cancel_rpc_failed';
      throw Exception(err);
    }
  } catch (e) {
    print(
      'BATATA_CANCEL_UNPAID_RPC fail order=$orderId err=$e — fallback status-only',
    );
  }
  await batataPatchOrderById(
    orderId: orderId,
    patch: {'status': 'cancelado'},
    requireStatusKey: requireStatusKey,
  );
  return priorCsHint;
}
