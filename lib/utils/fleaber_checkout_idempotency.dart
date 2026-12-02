import 'package:uuid/uuid.dart';

/// Mission 274.2 — one idempotency key per buyer **tap** (checkout intent).
///
/// - **Same tap / network retry:** keep [CheckoutTapIdempotency.key] and pass it
///   to `batata_commerce_checkout_begin` + CPI retries.
/// - **Intentional repurchase** (second tap later): call [newTapIdempotencyKey]
///   again → new UUID → new attempt/order allowed.
class CheckoutTapIdempotency {
  CheckoutTapIdempotency._(this.key);

  final String key;

  /// Prefix + UUID v4 (server unique index on `client_idempotency_key`).
  static CheckoutTapIdempotency newTapIdempotencyKey(String scope) {
    final s = scope.trim().isEmpty ? 'checkout' : scope.trim();
    final id = const Uuid().v4();
    return CheckoutTapIdempotency._('${s}_$id');
  }
}