import '/auth/supabase_auth/auth_util.dart';
import '/backend/supabase/supabase.dart';
import '/order_cancel_eligibility.dart';
import '/utils/fee_calculator.dart';
import '/utils/fleaber_stripe_refund.dart';

/// Encomenda com valor ainda retido na carteira (antes de libertação).
class WalletRetainedOrder {
  const WalletRetainedOrder({
    required this.order,
    this.product,
  });

  final OrdersRow order;
  final ProductsRow? product;

  /// C1-302 / F-A2-3011-004: pendente = líquido a receber (sem taxa Proteção),
  /// alinhado à libertação em `batata_order_commission_amount`.
  double get amountEur {
    final gross = order.priceTotal ?? 0;
    if (gross <= 0) return 0;
    if (!orderIsSeguroFleaberPayment(order.paymentMethod)) {
      return gross;
    }
    return sellerNetFromBuyerGrossTotal(gross);
  }

  String get statusLabel => _statusLabel(order);

  /// Hold B2C / Proteção — data a partir da qual o saldo pode libertar-se.
  DateTime? get fundsHoldUntil {
    final raw = order.data['funds_hold_until'];
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    return DateTime.tryParse(raw.toString());
  }

  String get productTitle =>
      product?.title?.trim().isNotEmpty == true ? product!.title! : 'Artigo';

  String? get thumbUrl =>
      product != null && product!.imageUrls.isNotEmpty
          ? product!.imageUrls.first
          : null;

  static String _statusLabel(OrdersRow order) {
    final holdRaw = order.data['funds_hold_until'];
    final hold = holdRaw == null
        ? null
        : (holdRaw is DateTime
            ? holdRaw
            : DateTime.tryParse(holdRaw.toString()));
    if (hold != null && hold.isAfter(DateTime.now())) {
      final d =
          '${hold.day.toString().padLeft(2, '0')}/${hold.month.toString().padLeft(2, '0')}/${hold.year}';
      return 'Retenção Proteção até $d';
    }
    switch (normalizeOrderStatusKey(order.status)) {
      case 'pago':
        return 'Aguarda envio';
      case 'enviado':
        return 'Aguarda confirmação do comprador';
      case 'em_devolucao':
        return 'Disputa em curso';
      default:
        // Nunca devolver chave BD crua (ex.: disputa_devolucao_vendedor).
        return orderStatusDisplayPhrase(order.status);
    }
  }
}

Future<List<WalletRetainedOrder>> loadWalletRetainedOrders() async {
  if (currentUserUid.isEmpty) return const [];

  final orders = await OrdersTable().queryRows(
    queryFn: (q) => q
        .eqOrNull('seller_id', currentUserUid)
        .inFilter('status', ['pago', 'enviado', 'em_devolucao'])
        .order('created_at', ascending: false),
    limit: 200,
  );

  // C1-307.1 / F-A2-3011-004: excluir legado «fantasma» sem autoridade de
  // pagamento (ex. 3×12,50 € = 37,50 com payment_method null, sem PI/cents).
  // C1-308.1 / F-A1-308-04: fixtures sintéticos pi_test_2801_* (404 Stripe TEST).
  // Não é force financeiro — só deixa de inflacionar «Saldo pendente».
  final retained = orders.where((o) {
    if (o.data['wallet_release_processed_at'] != null) return false;
    if ((o.priceTotal ?? 0) <= 0) return false;
    final paidCents = o.data['amount_paid_cents'];
    final cents = paidCents is int
        ? paidCents
        : int.tryParse(paidCents?.toString() ?? '') ?? 0;
    final pi = (o.stripePaymentIntentId ?? '').trim();
    final pm = (o.paymentMethod ?? '').trim().toLowerCase();
    // Fixture missão 280.1 — PI inventado, não autoridade Stripe real.
    if (pi.startsWith('pi_test_2801_')) return false;
    // Sem método + sem PI/cents = fixture/legado sem autoridade → excluir.
    if (pm.isEmpty && cents <= 0 && pi.isEmpty) return false;
    // Seguro Fleaber: exige cents>0 ou PI.
    if (orderIsSeguroFleaberPayment(o.paymentMethod)) {
      return cents > 0 || pi.isNotEmpty;
    }
    // Mão / MB WAY / etc. com método explícito: price_total.
    return pm.isNotEmpty;
  }).toList();
  if (retained.isEmpty) return const [];

  final productIds = retained
      .map((o) => o.productId)
      .whereType<String>()
      .where((id) => id.isNotEmpty)
      .toSet()
      .toList();

  final products = productIds.isEmpty
      ? const <ProductsRow>[]
      : await ProductsTable().queryRows(
          queryFn: (q) => q.inFilter('id', productIds),
          limit: productIds.length,
        );
  final productById = {for (final p in products) if (p.id != null) p.id!: p};

  return retained
      .map(
        (o) => WalletRetainedOrder(
          order: o,
          product: o.productId != null ? productById[o.productId] : null,
        ),
      )
      .toList();
}
