import 'dart:convert';

import '/auth/supabase_auth/auth_util.dart';
import '/backend/supabase/supabase.dart';
import '/batata_reservation_actions.dart';
import '/chat_session_util.dart';
import '/marketplace_feed_refresh.dart';
import '/order_cancel_eligibility.dart';
import '/utils/fee_calculator.dart';

const Duration kOfferDefaultTtl = Duration(hours: 48);

Map<String, dynamic> priceOfferChatPayload(ProductOffersRow offer) => {
      'kind': 'price_offer',
      'offer_id': offer.id,
      'product_id': offer.productId,
      'buyer_id': offer.buyerId,
      'seller_id': offer.sellerId,
      'amount': offer.amount,
      'list_price': offer.listPrice,
      'offered_by': offer.offeredBy,
      'expires_at': offer.expiresAt?.toUtc().toIso8601String(),
      'v': 1,
    };

Map<String, dynamic> priceOfferOutcomeChatPayload({
  required ProductOffersRow offer,
  required String outcome,
}) =>
    {
      'kind': 'price_offer_outcome',
      'offer_id': offer.id,
      'product_id': offer.productId,
      'buyer_id': offer.buyerId,
      'seller_id': offer.sellerId,
      'amount': offer.amount,
      'outcome': outcome,
      'offered_by': offer.offeredBy,
      'v': 1,
    };

Future<ProductOffersRow?> fetchProductOffer(String offerId) async {
  final rows = await ProductOffersTable().queryRows(
    queryFn: (q) => q.eqOrNull('id', offerId),
    limit: 1,
  );
  return rows.isEmpty ? null : rows.first;
}

Future<ProductOffersRow?> fetchPendingOfferForProductBuyer({
  required String productId,
  required String buyerId,
}) async {
  final rows = await ProductOffersTable().queryRows(
    queryFn: (q) => q
        .eqOrNull('product_id', productId)
        .eqOrNull('buyer_id', buyerId)
        .eqOrNull('status', 'pending')
        .order('created_at', ascending: false),
    limit: 1,
  );
  return rows.isEmpty ? null : rows.first;
}

/// Missão 321 / OWN-E86-CHAT-HEADER-PRICE-LIST-NOT-OFFER:
/// preço contratado no header do chat (não o list_price da ficha).
Future<ProductOffersRow?> fetchAcceptedOfferForProductChat({
  required String productId,
  String? buyerId,
}) async {
  final bid = buyerId?.trim() ?? '';
  final rows = await ProductOffersTable().queryRows(
    queryFn: (q) {
      var qq = q
          .eqOrNull('product_id', productId)
          .eqOrNull('status', 'accepted');
      if (bid.isNotEmpty) {
        qq = qq.eqOrNull('buyer_id', bid);
      }
      return qq.order('created_at', ascending: false);
    },
    limit: 1,
  );
  return rows.isEmpty ? null : rows.first;
}

Future<void> _supersedePendingOffers({
  required String productId,
  required String buyerId,
}) async {
  await SupaFlow.client
      .from('product_offers')
      .update({
        'status': 'superseded',
        'responded_at': DateTime.now().toUtc().toIso8601String(),
      })
      .eq('product_id', productId)
      .eq('buyer_id', buyerId)
      .eq('status', 'pending');
}

/// Compra ao preço anunciado: anula propostas pendentes deste comprador no artigo
/// (não fica à espera da resposta do vendedor).
Future<void> supersedePendingOffersForBuyerProduct({
  required String productId,
  required String buyerId,
}) =>
    _supersedePendingOffers(productId: productId, buyerId: buyerId);

Future<bool> _anotherBuyerBlocksOffers({
  required String productId,
  required String buyerId,
}) async {
  final productRows = await ProductsTable().querySingleRow(
    queryFn: (q) => q.eqOrNull('id', productId),
  );
  final product = productRows.isEmpty ? null : productRows.first;
  final stockLeft = product?.quantity ?? 0;
  final listingSold = product?.isSold == true || stockLeft <= 0;

  final orders = await OrdersTable().queryRows(
    queryFn: (q) => q.eqOrNull('product_id', productId),
    limit: 80,
  );
  for (final o in orders) {
    if (orderIsCancelled(o.status)) continue;
    if (o.buyerId == buyerId) continue;
    if (!orderStatusBlocksOtherBuyers(o.status)) continue;
    if (!listingSold &&
        stockLeft > 0 &&
        orderStatusAlreadyConsumedStock(o.status)) {
      continue;
    }
    return true;
  }
  return false;
}

Future<void> _insertOfferChatMessage({
  required ProductOffersRow offer,
  required String senderId,
  required String receiverId,
}) async {
  final chatId = offer.chatId;
  if (chatId == null || chatId.isEmpty) return;

  // DE-312-21: inbox preview must be allowlisted (exact token) — € amounts fail guard.
  final preview =
      offer.offeredBy == 'seller' ? 'nova proposta' : 'proposta';

  await ChatMessagesTable().insert({
    'sender_id': senderId,
    'receiver_id': receiverId,
    'chat_id': chatId,
    'text': fleaberChatJsonEncode(priceOfferChatPayload(offer)),
    'is_read': false,
    'is_reservation': false,
  });

  try {
    await ChatsTable().update(
      data: {
        'last_message': preview,
        'last_message_time': DateTime.now().toUtc().toIso8601String(),
      },
      matchingRows: (rows) => rows.eqOrNull('id', chatId),
    );
  } catch (e) {
    // Message already persisted; preview guard must not fail the offer.
    print('BATATA_OFFER_PREVIEW_SKIP $e');
  }
}

Future<void> _insertOutcomeChatMessage({
  required ProductOffersRow offer,
  required String outcome,
  required String senderId,
  required String receiverId,
}) async {
  final chatId = offer.chatId;
  if (chatId == null || chatId.isEmpty) return;

  // DE-312-21: allowlisted tokens (migration a2_312_e81 adds exact PT stems).
  final label =
      outcome == 'accepted' ? 'proposta aceite' : 'proposta recusada';

  await ChatMessagesTable().insert({
    'sender_id': senderId,
    'receiver_id': receiverId,
    'chat_id': chatId,
    'text': fleaberChatJsonEncode(
      priceOfferOutcomeChatPayload(offer: offer, outcome: outcome),
    ),
    'is_read': false,
    'is_reservation': false,
  });

  try {
    await ChatsTable().update(
      data: {
        'last_message': label,
        'last_message_time': DateTime.now().toUtc().toIso8601String(),
      },
      matchingRows: (rows) => rows.eqOrNull('id', chatId),
    );
  } catch (e) {
    print('BATATA_OFFER_OUTCOME_PREVIEW_SKIP $e');
  }
}

/// Comprador envia proposta inicial ou nova proposta após recusa.
Future<ProductOffersRow> createBuyerPriceOffer({
  required ProductsRow product,
  required double amountEur,
}) async {
  final productId = product.id;
  final sellerId = product.sellerId;
  if (productId == null ||
      productId.isEmpty ||
      sellerId == null ||
      sellerId.isEmpty) {
    throw Exception('Artigo inválido.');
  }
  if (currentUserUid.isEmpty) {
    throw Exception('Inicia sessão para fazer uma proposta.');
  }
  if (sellerId == currentUserUid) {
    throw Exception('Não podes fazer proposta no teu próprio anúncio.');
  }
  if (product.isSold) {
    throw Exception('Este artigo já foi vendido.');
  }
  if (await _anotherBuyerBlocksOffers(
    productId: productId,
    buyerId: currentUserUid,
  )) {
    throw Exception(
      'Este artigo está reservado ou em processo de compra por outro utilizador.',
    );
  }

  final listPrice = product.price ?? 0;
  if (amountEur <= 0) {
    throw Exception('Introduz um valor válido.');
  }
  if (listPrice > 0 && amountEur >= listPrice) {
    throw Exception(
      'A proposta deve ser inferior ao preço de ${formatEuros(listPrice)}.',
    );
  }

  await _supersedePendingOffers(
    productId: productId,
    buyerId: currentUserUid,
  );

  // C1-307 / F-A3-303-PROPOSTA-CHAT-ANTIGO: nova proposta → thread nova
  // (CHAT-MULTI / Stripe return já usam forceNew; não reabrir lixo antigo).
  final chat = await ensureSellerChat(
    otherUserId: sellerId,
    productId: productId,
    forceNew: true,
  );
  final chatId = chat.id;
  if (chatId == null || chatId.isEmpty) {
    throw Exception('Não foi possível abrir a conversa.');
  }

  final expiresAt = DateTime.now().toUtc().add(kOfferDefaultTtl);
  final offer = await ProductOffersTable().insert({
    'product_id': productId,
    'chat_id': chatId,
    'buyer_id': currentUserUid,
    'seller_id': sellerId,
    'amount': amountEur,
    'list_price': listPrice > 0 ? listPrice : null,
    'offered_by': 'buyer',
    'status': 'pending',
    'expires_at': expiresAt.toIso8601String(),
  });

  await _insertOfferChatMessage(
    offer: offer,
    senderId: currentUserUid,
    receiverId: sellerId,
  );

  return offer;
}

/// Contra-proposta (vendedor ou comprador, conforme [offeredBy]).
Future<ProductOffersRow> createCounterPriceOffer({
  required ProductOffersRow previous,
  required double amountEur,
  required String offeredBy,
}) async {
  final offerId = previous.id;
  if (offerId == null || offerId.isEmpty) {
    throw Exception('Proposta inválida.');
  }
  if (previous.status != 'pending') {
    throw Exception('Esta proposta já não está activa.');
  }

  final exp = previous.expiresAt;
  if (exp != null && exp.toUtc().isBefore(DateTime.now().toUtc())) {
    await ProductOffersTable().update(
      data: {'status': 'expired', 'responded_at': DateTime.now().toUtc().toIso8601String()},
      matchingRows: (rows) => rows.eqOrNull('id', offerId),
    );
    throw Exception('Esta proposta expirou.');
  }

  if (offeredBy == 'seller' && currentUserUid != previous.sellerId) {
    throw Exception('Apenas o vendedor pode enviar esta contra-proposta.');
  }
  if (offeredBy == 'buyer' && currentUserUid != previous.buyerId) {
    throw Exception('Apenas o comprador pode enviar esta contra-proposta.');
  }

  final productId = previous.productId ?? '';
  if (offeredBy == 'buyer' && productId.isNotEmpty) {
    await _supersedePendingOffers(
      productId: productId,
      buyerId: previous.buyerId ?? '',
    );
  }

  final listPrice = previous.listPrice ?? 0;
  if (amountEur <= 0) {
    throw Exception('Introduz um valor válido.');
  }
  if (listPrice > 0 && amountEur >= listPrice) {
    throw Exception(
      'O valor deve ser inferior ao preço de ${formatEuros(listPrice)}.',
    );
  }

  await ProductOffersTable().update(
    data: {
      'status': 'superseded',
      'responded_at': DateTime.now().toUtc().toIso8601String(),
    },
    matchingRows: (rows) => rows.eqOrNull('id', offerId),
  );

  final expiresAt = DateTime.now().toUtc().add(kOfferDefaultTtl);
  final offer = await ProductOffersTable().insert({
    'product_id': previous.productId,
    'chat_id': previous.chatId,
    'buyer_id': previous.buyerId,
    'seller_id': previous.sellerId,
    'amount': amountEur,
    'list_price': previous.listPrice,
    'offered_by': offeredBy,
    'status': 'pending',
    'parent_offer_id': offerId,
    'expires_at': expiresAt.toIso8601String(),
  });

  final senderId = currentUserUid;
  final receiverId = offeredBy == 'seller'
      ? (previous.buyerId ?? '')
      : (previous.sellerId ?? '');

  await _insertOfferChatMessage(
    offer: offer,
    senderId: senderId,
    receiverId: receiverId,
  );

  return offer;
}

/// Cria/atualiza encomenda `reservado` após aceitar proposta (pagamento pendente).
Future<OrdersRow> fulfillAcceptedPriceOffer(ProductOffersRow offer) async {
  final productId = offer.productId;
  final buyerId = offer.buyerId;
  final sellerId = offer.sellerId;
  final offerId = offer.id;
  final amount = offer.amount ?? 0;

  if (productId == null ||
      productId.isEmpty ||
      buyerId == null ||
      buyerId.isEmpty ||
      sellerId == null ||
      sellerId.isEmpty ||
      offerId == null ||
      offerId.isEmpty) {
    throw Exception('Proposta incompleta.');
  }
  if (amount <= 0) {
    throw Exception('Valor da proposta inválido.');
  }

  final productRows = await ProductsTable().querySingleRow(
    queryFn: (q) => q.eqOrNull('id', productId),
  );
  if (productRows.isEmpty) {
    throw Exception('Artigo já não está disponível.');
  }
  if (productRows.first.isSold) {
    throw Exception('Este artigo já foi vendido.');
  }

  final orderRows = await OrdersTable().queryRows(
    queryFn: (q) => q.eqOrNull('product_id', productId),
    limit: 80,
  );

  for (final o in orderRows) {
    if (orderIsCancelled(o.status)) continue;
    if (o.buyerId == buyerId) continue;
    if (orderStatusBlocksOtherBuyers(o.status)) {
      throw Exception(
        'Já existe outra encomenda activa neste artigo. '
        'Não é possível aceitar esta proposta.',
      );
    }
  }

  // F-A2-308-001: authenticated sem INSERT em orders → RPC servidor.
  final raw = await SupaFlow.client.rpc(
    'batata_fulfill_accepted_price_offer',
    params: {'p_offer_id': offerId},
  );
  final map = raw is Map<String, dynamic>
      ? raw
      : (raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{});
  if (map['ok'] != true) {
    final err = (map['error']?.toString() ?? 'fulfill_failed').trim();
    switch (err) {
      case 'product_sold':
      case 'product_unavailable':
        throw Exception('Este artigo já não está disponível.');
      case 'other_active_order':
        throw Exception(
          'Já existe outra encomenda activa neste artigo. '
          'Não é possível aceitar esta proposta.',
        );
      case 'offer_not_accepted':
        throw Exception('A proposta ainda não está aceite.');
      case 'offer_expired':
        throw Exception('Esta proposta expirou.');
      case 'stock_unavailable':
        throw Exception('Este artigo já não tem stock disponível.');
      default:
        throw Exception('Não foi possível reservar o artigo ($err).');
    }
  }
  final orderId = (map['order_id']?.toString() ?? '').trim();
  if (orderId.isEmpty) {
    throw Exception('Não foi possível criar a encomenda da proposta.');
  }
  final refreshed = await OrdersTable().queryRows(
    queryFn: (q) => q.eqOrNull('id', orderId),
    limit: 1,
  );
  if (refreshed.isEmpty) {
    throw Exception('Encomenda da proposta não encontrada.');
  }
  final order = refreshed.first;
  final expiresAt =
      order.reservationExpiresAt ?? DateTime.now().toUtc().add(const Duration(days: 5));

  final chatId = offer.chatId;
  if (chatId != null && chatId.isNotEmpty) {
    await insertSellerReservationOutcomeMessages(
      chatId: chatId,
      buyerId: buyerId,
      orderId: order.id ?? '',
      outcome: 'accepted',
      expiresAtUtc: expiresAt,
    );
    await touchChatLastMessage(
      chatId: chatId,
      preview: 'Proposta aceite — artigo reservado',
    );
  }

  requestMarketplaceFeedRefresh();
  requestOrdersListRefresh();
  pingBatataReservationForNotificationBell();

  return order;
}

Future<ProductOffersRow> acceptPriceOffer({
  required String offerId,
}) async {
  final offer = await fetchProductOffer(offerId);
  if (offer == null) throw Exception('Proposta não encontrada.');
  if (offer.status != 'pending') {
    throw Exception('Esta proposta já foi respondida.');
  }

  final exp = offer.expiresAt;
  if (exp != null && exp.toUtc().isBefore(DateTime.now().toUtc())) {
    await ProductOffersTable().update(
      data: {
        'status': 'expired',
        'responded_at': DateTime.now().toUtc().toIso8601String(),
      },
      matchingRows: (rows) => rows.eqOrNull('id', offerId),
    );
    throw Exception('Esta proposta expirou.');
  }

  final offeredBy = offer.offeredBy;
  if (offeredBy == 'buyer' && currentUserUid != offer.sellerId) {
    throw Exception('Apenas o vendedor pode aceitar esta proposta.');
  }
  if (offeredBy == 'seller' && currentUserUid != offer.buyerId) {
    throw Exception('Apenas o comprador pode aceitar esta proposta.');
  }

  // Condicional: só pending → accepted (corrida / retry / segundo device).
  // Atomicidade real: trigger BD batata_product_offers_accept_atomic.
  await SupaFlow.client
      .from('product_offers')
      .update({
        'status': 'accepted',
        'responded_at': DateTime.now().toUtc().toIso8601String(),
      })
      .eq('id', offerId)
      .eq('status', 'pending');

  final updated = await fetchProductOffer(offerId);
  if (updated == null) {
    throw Exception('Proposta não encontrada.');
  }
  if (updated.status != 'accepted') {
    throw Exception(
      'Não foi possível aceitar esta proposta '
      '(já respondida ou artigo indisponível).',
    );
  }

  final senderId = currentUserUid;
  final receiverId = senderId == offer.buyerId
      ? (offer.sellerId ?? '')
      : (offer.buyerId ?? '');

  await _insertOutcomeChatMessage(
    offer: updated,
    outcome: 'accepted',
    senderId: senderId,
    receiverId: receiverId,
  );

  await fulfillAcceptedPriceOffer(updated);

  return updated;
}

Future<ProductOffersRow> rejectPriceOffer({
  required String offerId,
}) async {
  final offer = await fetchProductOffer(offerId);
  if (offer == null) throw Exception('Proposta não encontrada.');
  if (offer.status != 'pending') {
    throw Exception('Esta proposta já foi respondida.');
  }

  final offeredBy = offer.offeredBy;
  if (offeredBy == 'buyer' && currentUserUid != offer.sellerId) {
    throw Exception('Apenas o vendedor pode recusar esta proposta.');
  }
  if (offeredBy == 'seller' && currentUserUid != offer.buyerId) {
    throw Exception('Apenas o comprador pode recusar esta proposta.');
  }

  await ProductOffersTable().update(
    data: {
      'status': 'rejected',
      'responded_at': DateTime.now().toUtc().toIso8601String(),
    },
    matchingRows: (rows) => rows.eqOrNull('id', offerId),
  );

  final updated = (await fetchProductOffer(offerId)) ?? offer;
  final chatId = updated.chatId;
  if (chatId != null && chatId.isNotEmpty) {
    await touchChatLastMessage(chatId: chatId, preview: 'Proposta recusada');
  }

  return updated;
}

bool offerOutcomeExistsAfterMessages({
  required List<ChatMessagesRow> messages,
  required String? afterMessageId,
  required String offerId,
}) {
  var seenRequest = afterMessageId == null;
  for (final m in messages) {
    if (!seenRequest) {
      if (m.id.toString() == afterMessageId) seenRequest = true;
      continue;
    }
    final p = tryParseFleaberChatJson(m.text);
    if (p == null || p['kind'] != 'price_offer_outcome') continue;
    if (p['offer_id']?.toString() == offerId) return true;
  }
  return false;
}

Map<String, dynamic>? tryParseFleaberChatJson(String text) {
  const prefix = kFleaberChatJsonPrefix;
  if (!text.startsWith(prefix)) return null;
  try {
    final raw = text.substring(prefix.length);
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
  } catch (_) {}
  return null;
}
