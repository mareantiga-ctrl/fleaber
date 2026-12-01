import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '/auth/supabase_auth/auth_util.dart';
import '/backend/supabase/supabase.dart';
import '/chat_session_util.dart';

import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';

import '/index.dart';
import '/utils/fleaber_logger.dart';
import '/utils/fleaber_stripe_checkout_context.dart';
import '/utils/fleaber_stripe_expire_session.dart';
import '/utils/fleaber_stripe_tip_context.dart';
import '/utils/live_reservation_queue_service.dart';

export 'package:go_router/go_router.dart';
export 'serialization_util.dart';

const kTransitionInfoKey = '__transition_info__';

GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

class AppStateNotifier extends ChangeNotifier {
  AppStateNotifier._();

  static AppStateNotifier? _instance;
  static AppStateNotifier get instance => _instance ??= AppStateNotifier._();

  BaseAuthUser? initialUser;
  BaseAuthUser? user;
  bool showSplashImage = false;
  String? _redirectLocation;

  /// Determines whether the app will refresh and build again when a sign
  /// in or sign out happens. This is useful when the app is launched or
  /// on an unexpected logout. However, this must be turned off when we
  /// intend to sign in/out and then navigate or perform any actions after.
  /// Otherwise, this will trigger a refresh and interrupt the action(s).
  bool notifyOnAuthChange = true;

  bool get loading => showSplashImage;
  bool get loggedIn => user?.loggedIn ?? false;
  bool get initiallyLoggedIn => initialUser?.loggedIn ?? false;
  bool get shouldRedirect => loggedIn && _redirectLocation != null;

  String getRedirectLocation() => _redirectLocation!;
  bool hasRedirect() => _redirectLocation != null;
  void setRedirectLocationIfUnset(String loc) => _redirectLocation ??= loc;
  void clearRedirectLocation() => _redirectLocation = null;

  /// Mark as not needing to notify on a sign in / out when we intend
  /// to perform subsequent actions (such as navigation) afterwards.
  void updateNotifyOnAuthChange(bool notify) => notifyOnAuthChange = notify;

  void update(BaseAuthUser newUser) {
    final shouldUpdate =
        user?.uid == null || newUser.uid == null || user?.uid != newUser.uid;
    initialUser ??= newUser;
    user = newUser;
    // Refresh the app on auth change unless explicitly marked otherwise.
    // No need to update unless the user has changed.
    if (notifyOnAuthChange && shouldUpdate) {
      notifyListeners();
    }
    // Once again mark the notifier as needing to update on auth change
    // (in order to catch sign in / out events).
    updateNotifyOnAuthChange(true);
  }

  void stopShowingSplashImage() {
    showSplashImage = false;
    notifyListeners();
  }
}

GoRouter createRouter(AppStateNotifier appStateNotifier) => GoRouter(
      initialLocation: '/',
      debugLogDiagnostics: false,
      refreshListenable: appStateNotifier,
      navigatorKey: appNavigatorKey,
      errorBuilder: (context, state) =>
          appStateNotifier.loggedIn ? HomePageWidget() : LoginWidget(),
      routes: [
        FFRoute(
          name: '_initialize',
          path: '/',
          builder: (context, _) =>
              appStateNotifier.loggedIn ? HomePageWidget() : LoginWidget(),
        ),
        FFRoute(
          name: LoginWidget.routeName,
          path: LoginWidget.routePath,
          builder: (context, params) => LoginWidget(),
        ),
        FFRoute(
          name: RegistoWidget.routeName,
          path: RegistoWidget.routePath,
          builder: (context, params) => RegistoWidget(),
        ),
        FFRoute(
          name: HomePageWidget.routeName,
          path: HomePageWidget.routePath,
          builder: (context, params) => HomePageWidget(),
        ),
        FFRoute(
          name: 'StripeReturn',
          path: '/stripe-success',
          // C1-307.1 / F-A3-303-STRIPE-RETURN-HOME: guest Hosted Pay must
          // reach this resolver (Mensagens), not bounce to /login → Home.
          requireAuth: false,
          builder: (context, params) {
            return _StripeReturnResolver(
              sessionId: params.getParam(
                'session_id',
                ParamType.String,
              ),
              orderId: params.getParam(
                'order_id',
                ParamType.String,
              ),
              productId: params.getParam(
                'product_id',
                ParamType.String,
              ),
              liveId: _firstQueryParam(
                params,
                const ['liveId', 'live_id'],
              ),
              playbackId: params.getParam(
                'playbackId',
                ParamType.String,
              ),
              isLive: params.getParam(
                'isLive',
                ParamType.bool,
              ),
              sellerId: params.getParam(
                'sellerId',
                ParamType.String,
              ),
            );
          },
        ),
        // C1-300/304 — abandono Stripe → libertar hold unpaid.
        FFRoute(
          name: 'StripeCancel',
          path: '/stripe-cancel',
          builder: (context, params) {
            return _StripeCancelResolver(
              sessionId: params.getParam(
                'session_id',
                ParamType.String,
              ),
            );
          },
        ),
        FFRoute(
          name: EsqueciSenhaWidget.routeName,
          path: EsqueciSenhaWidget.routePath,
          builder: (context, params) => EsqueciSenhaWidget(),
        ),
        FFRoute(
          name: 'Opinioes',
          path: '/opinioes',
          builder: (context, params) => PerfilVendedorWidget(
            sellerID: params.getParam(
              'sellerID',
              ParamType.String,
            ),
            initialTab: 'opinioes',
          ),
        ),
        FFRoute(
          name: PerfilVendedorWidget.routeName,
          path: PerfilVendedorWidget.routePath,
          builder: (context, params) => PerfilVendedorWidget(
            sellerID: params.getParam(
              'sellerID',
              ParamType.String,
            ),
            initialTab: params.getParam(
              'initialTab',
              ParamType.String,
            ),
          ),
        ),
        FFRoute(
          name: LiveStreamVendorWidget.routeName,
          path: LiveStreamVendorWidget.routePath,
          builder: (context, params) => LiveStreamVendorWidget(),
        ),
        FFRoute(
          name: PrepararDirectoPageWidget.routeName,
          path: PrepararDirectoPageWidget.routePath,
          builder: (context, params) => const PrepararDirectoPageWidget(),
        ),
        FFRoute(
          name: CriarDirectoPageWidget.routeName,
          path: CriarDirectoPageWidget.routePath,
          builder: (context, params) => const CriarDirectoPageWidget(),
        ),
        FFRoute(
          name: FleaberLivePlayerWidget.routeName,
          path: FleaberLivePlayerWidget.routePath,
          builder: (context, params) => FleaberLivePlayerWidget(
            liveId: params.getParam(
              'liveId',
              ParamType.String,
            ),
            playbackId: params.getParam(
              'playbackId',
              ParamType.String,
            ),
            isLive: params.getParam(
              'isLive',
              ParamType.bool,
            ),
            sellerId: params.getParam(
              'sellerId',
              ParamType.String,
            ),
            raffleRef: params.getParam(
              'ref',
              ParamType.String,
            ),
          ),
        ),
        FFRoute(
          name: ChatPageWidget.routeName,
          path: ChatPageWidget.routePath,
          builder: (context, params) => ChatPageWidget(
            otherUserId: params.getParam(
              'otherUserId',
              ParamType.String,
            ),
            chatId: params.getParam(
              'chatId',
              ParamType.String,
            ),
            orderId: params.getParam(
              'orderId',
              ParamType.String,
            ),
            requestCancelOnOpen:
                params.getParam('requestCancelOnOpen', ParamType.bool) ==
                    true,
          ),
        ),
        FFRoute(
          name: 'PerfilVendedorCopy',
          path: '/perfilVendedorCopy',
          builder: (context, params) => PerfilVendedorWidget(
            sellerID: params.getParam(
              'sellerID',
              ParamType.String,
            ),
            initialTab: params.getParam(
                  'initialTab',
                  ParamType.String,
                ) ??
                'marketplace',
          ),
        ),
        FFRoute(
          name: ListaConversasWidget.routeName,
          path: ListaConversasWidget.routePath,
          builder: (context, params) => ListaConversasWidget(
            initialTab: params.getParam(
              'initialTab',
              ParamType.String,
            ),
          ),
        ),
        FFRoute(
          name: PerfilWidget.routeName,
          path: PerfilWidget.routePath,
          builder: (context, params) => PerfilWidget(),
        ),
        FFRoute(
          name: ContaDefinicoesWidget.routeName,
          path: ContaDefinicoesWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const ContaDefinicoesWidget(),
        ),
        FFRoute(
          name: DescontosConjuntosWidget.routeName,
          path: DescontosConjuntosWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const DescontosConjuntosWidget(),
        ),
        FFRoute(
          name: CriarConjuntoPageWidget.routeName,
          path: CriarConjuntoPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => CriarConjuntoPageWidget(
            sellerId: params.getParam('sellerId', ParamType.String) ?? '',
            initialProductId: params.getParam(
              'initialProductId',
              ParamType.String,
            ),
          ),
        ),
        FFRoute(
          name: VerConjuntoPageWidget.routeName,
          path: VerConjuntoPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => VerConjuntoPageWidget(
            sellerId: params.getParam('sellerId', ParamType.String) ?? '',
            productIdsCsv: params.getParam('productIds', ParamType.String) ?? '',
          ),
        ),
        FFRoute(
          name: FavoritosPageWidget.routeName,
          path: FavoritosPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const FavoritosPageWidget(),
        ),
        FFRoute(
          name: LegalHubPageWidget.routeName,
          path: LegalHubPageWidget.routePath,
          builder: (context, params) => const LegalHubPageWidget(),
        ),
        FFRoute(
          name: LegalDocumentPageWidget.routeName,
          path: LegalDocumentPageWidget.routePath,
          builder: (context, params) => LegalDocumentPageWidget.fromKind(
            params.getParam('kind', ParamType.String),
          ),
        ),
        FFRoute(
          name: MinhasEncomendasWidget.routeName,
          path: MinhasEncomendasWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const MinhasEncomendasWidget(),
        ),
        FFRoute(
          name: WalletPageWidget.routeName,
          path: WalletPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const WalletPageWidget(),
        ),
        FFRoute(
          name: ModoFeriasPageWidget.routeName,
          path: ModoFeriasPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const ModoFeriasPageWidget(),
        ),
        FFRoute(
          name: GestaoReferenciasPageWidget.routeName,
          path: GestaoReferenciasPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const GestaoReferenciasPageWidget(),
        ),
        FFRoute(
          name: SellerHelpersPageWidget.routeName,
          path: SellerHelpersPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const SellerHelpersPageWidget(),
        ),
        FFRoute(
          name: HelperAccessPageWidget.routeName,
          path: HelperAccessPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const HelperAccessPageWidget(),
        ),
        FFRoute(
          name: HelperInvitationPageWidget.routeName,
          path: HelperInvitationPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => HelperInvitationPageWidget(
            helperLinkId: params.getParam(
              'helperLinkId',
              ParamType.String,
            ),
          ),
        ),
        FFRoute(
          name: MaestroShowCreateSheetPageWidget.routeName,
          path: MaestroShowCreateSheetPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) =>
              const MaestroShowCreateSheetPageWidget(),
        ),
        FFRoute(
          name: MaestroAutologinPageWidget.routeName,
          path: MaestroAutologinPageWidget.routePath,
          builder: (context, params) => MaestroAutologinPageWidget(
            email: params.getParam(
              'email',
              ParamType.String,
            ),
            password: params.getParam(
              'password',
              ParamType.String,
            ),
          ),
        ),
        FFRoute(
          name: MaestroSellerStudioPageWidget.routeName,
          path: MaestroSellerStudioPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => MaestroSellerStudioPageWidget(
            liveId: params.getParam(
              'liveId',
              ParamType.String,
            ),
            opsSection: params.getParam(
              'opsSection',
              ParamType.String,
            ),
            expandCategory: params.getParam(
              'expandCategory',
              ParamType.String,
            ),
          ),
        ),
        FFRoute(
          name: HelperLiveOpsPageWidget.routeName,
          path: HelperLiveOpsPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => HelperLiveOpsPageWidget(
            liveId: params.getParam(
              'liveId',
              ParamType.String,
            ),
          ),
        ),
        FFRoute(
          name: LiveSalesSessionsPageWidget.routeName,
          path: LiveSalesSessionsPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const LiveSalesSessionsPageWidget(),
        ),
        FFRoute(
          name: LiveSalesSessionDetailPageWidget.routeName,
          path: LiveSalesSessionDetailPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => LiveSalesSessionDetailPageWidget(
            liveId: params.getParam(
              'liveId',
              ParamType.String,
            ),
          ),
        ),
        FFRoute(
          name: AdminPageWidget.routeName,
          path: AdminPageWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const AdminPageWidget(),
        ),
        FFRoute(
          name: LivesWebDashboardWidget.routeName,
          path: LivesWebDashboardWidget.routePath,
          requireAuth: true,
          builder: (context, params) => const LivesWebDashboardWidget(),
        ),
        FFRoute(
          name: SellerProductFormWidget.routeName,
          path: SellerProductFormWidget.routePath,
          requireAuth: true,
          builder: (context, params) => SellerProductFormWidget(
            editProductId: params.getParam(
              'editProductId',
              ParamType.String,
            ),
          ),
        ),
        FFRoute(
          name: ProductDetailsPageWidget.routeName,
          path: ProductDetailsPageWidget.routePath,
          builder: (context, params) {
            // Não usar GoRouterState.of(context) aqui: ao fazer push o context do
            // builder pode não ter rota modal e dispara GoError.
            return ProductDetailsPageWidget(
              product: ProductDetailsPageWidget.productFromRouteExtra(
                params.state.extra,
              ),
              productId: params.getParam(
                'product_id',
                ParamType.String,
              ),
              openCheckoutSheetOnLoad:
                  ProductDetailsPageWidget.openCheckoutFromRouteExtra(
                params.state.extra,
              ),
              agreedOfferPriceEur:
                  ProductDetailsPageWidget.agreedOfferPriceFromRouteExtra(
                params.state.extra,
              ),
              originLiveId: ProductDetailsPageWidget.originLiveIdFromRouteExtra(
                params.state.extra,
              ),
              originPlaybackId:
                  ProductDetailsPageWidget.originPlaybackIdFromRouteExtra(
                params.state.extra,
              ),
              originIsLive:
                  ProductDetailsPageWidget.originIsLiveFromRouteExtra(
                params.state.extra,
              ),
              originSellerId:
                  ProductDetailsPageWidget.originSellerIdFromRouteExtra(
                params.state.extra,
              ),
              originLiveItemId:
                  ProductDetailsPageWidget.originLiveItemIdFromRouteExtra(
                params.state.extra,
              ),
              originReservationRequestId:
                  ProductDetailsPageWidget
                      .originReservationRequestIdFromRouteExtra(
                params.state.extra,
              ),
              originPayQty: ProductDetailsPageWidget.originPayQtyFromRouteExtra(
                params.state.extra,
              ),
            );
          },
        ),
      ].map((r) => r.toRoute(appStateNotifier)).toList(),
      observers: [routeObserver],
    );

class _StripeCancelResolver extends StatefulWidget {
  const _StripeCancelResolver({required this.sessionId});

  final String? sessionId;

  @override
  State<_StripeCancelResolver> createState() => _StripeCancelResolverState();
}

class _StripeCancelResolverState extends State<_StripeCancelResolver> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final nav = GoRouter.of(context);
      // C1-304: abandono Stripe → limpar hold unpaid (não ficar «Pagamento pendente»).
      try {
        final saved = await FleaberStripeCheckoutContext.peek();
        final sid = (widget.sessionId ??
                saved?['checkout_session_id']?.toString() ??
                '')
            .trim();
        final oid = (saved?['order_id']?.toString() ?? '').trim();
        if (sid.startsWith('cs_')) {
          await expireStripeCheckoutSessionBestEffort(
            sid,
            orderId: oid.isEmpty ? null : oid,
          );
        }
        final orderIds = <String>{};
        if (oid.isNotEmpty) orderIds.add(oid);
        final bagRaw = saved?['bag_orders_json']?.toString() ?? '';
        if (bagRaw.isNotEmpty) {
          try {
            final decoded = jsonDecode(bagRaw);
            if (decoded is List) {
              for (final e in decoded) {
                if (e is Map && e['order_id'] != null) {
                  final id = e['order_id'].toString().trim();
                  if (id.isNotEmpty) orderIds.add(id);
                }
              }
            }
          } catch (_) {}
        }
        for (final id in orderIds) {
          try {
            await SupaFlow.client.rpc(
              'batata_commerce_cancel_unpaid_order',
              params: {'p_order_id': id},
            );
          } catch (_) {}
        }
        await FleaberStripeCheckoutContext.clear();
      } catch (_) {}
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'Pagamento cancelado. A reserva temporária foi libertada.',
          ),
        ),
      );
      if (kIsWeb) {
        nav.go('/fleahub');
      } else {
        nav.goNamed(HomePageWidget.routeName);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    );
  }
}

class _StripeReturnResolver extends StatefulWidget {
  const _StripeReturnResolver({
    required this.sessionId,
    required this.orderId,
    required this.productId,
    required this.liveId,
    required this.playbackId,
    required this.isLive,
    required this.sellerId,
  });

  final String? sessionId;
  final String? orderId;
  final String? productId;
  final String? liveId;
  final String? playbackId;
  final bool? isLive;
  final String? sellerId;

  @override
  State<_StripeReturnResolver> createState() => _StripeReturnResolverState();
}

class _StripeReturnResolverState extends State<_StripeReturnResolver> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _resolve());
  }

  Future<void> _resolve() async {
    if (!mounted) return;
    final nav = GoRouter.of(context);

    final saved = await FleaberStripeCheckoutContext.peek();
    final sessionId = widget.sessionId?.trim() ?? '';
    if (sessionId.isNotEmpty) {
      await FleaberStripeCheckoutContext.settleCheckoutSession(sessionId);
      await FleaberStripeTipContext.settleTipStripeSession(sessionId);
    }

    var liveId = widget.liveId?.trim() ?? '';
    var playbackId = widget.playbackId?.trim() ?? '';
    var isLive = widget.isLive;
    var sellerId = widget.sellerId?.trim() ?? '';
    var orderId = widget.orderId?.trim() ?? '';
    var productId = widget.productId?.trim() ?? '';

    if (saved != null) {
      liveId = liveId.isNotEmpty
          ? liveId
          : (saved['live_id']?.toString().trim() ?? '');
      playbackId = playbackId.isNotEmpty
          ? playbackId
          : (saved['playback_id']?.toString().trim() ?? '');
      sellerId = sellerId.isNotEmpty
          ? sellerId
          : (saved['seller_id']?.toString().trim() ?? '');
      orderId = orderId.isNotEmpty
          ? orderId
          : (saved['order_id']?.toString().trim() ?? '');
      productId = productId.isNotEmpty
          ? productId
          : (saved['product_id']?.toString().trim() ?? '');
      final savedLive = saved['is_live'];
      if (isLive == null) {
        if (savedLive is bool) {
          isLive = savedLive;
        } else if (savedLive is String) {
          isLive = savedLive == 'true';
        }
      }
      if (sessionId.isEmpty) {
        final savedSession =
            saved['checkout_session_id']?.toString().trim() ?? '';
        if (savedSession.isNotEmpty) {
          await FleaberStripeCheckoutContext.settleCheckoutSession(savedSession);
        }
      }
    }

    if (orderId.isNotEmpty) {
      final status = await FleaberStripeCheckoutContext.orderStatus(orderId);
      if (status == 'pago') {
        final reconcile =
            await LiveReservationQueueService().reconcileStripePaidOrder(
          orderId: orderId,
          reservationRequestId:
              saved?['reservation_request_id']?.toString(),
        );
        await FleaberLogger.instance.logStripe(
          'reconcile',
          data: {
            'order_id': orderId,
            'live_id': liveId,
            'result': reconcile,
          },
        );
        if (liveId.isNotEmpty) {
          try {
            await SupaFlow.client.rpc(
              'batata_sync_live_item_for_order',
              params: {'p_order_id': orderId},
            );
          } catch (_) {}
        }
        await FleaberStripeCheckoutContext.loadAndClear();
      }
    }

    final tipCtx = await FleaberStripeTipContext.peek();
    if (tipCtx != null) {
      final tipId = tipCtx['tip_id']?.toString().trim() ?? '';
      if (tipId.isNotEmpty) {
        final tipStatus = await FleaberStripeTipContext.tipStatus(tipId);
        if (FleaberStripeTipContext.isTipSettled(tipStatus)) {
          await FleaberStripeTipContext.clear();
        }
      }
      if (liveId.isEmpty) {
        liveId = tipCtx['live_id']?.toString().trim() ?? '';
      }
      if (playbackId.isEmpty) {
        playbackId = tipCtx['playback_id']?.toString().trim() ?? '';
      }
      if (sellerId.isEmpty) {
        sellerId = tipCtx['seller_id']?.toString().trim() ?? '';
      }
      if (isLive == null) {
        isLive = tipCtx['is_live'] == true || tipCtx['is_live'] == 'true';
      }
    }

    FleaberLogger.instance.info(
      'stripe.return',
      'resolver liveId=${liveId.isEmpty ? "—" : liveId} orderId=${orderId.isEmpty ? "—" : orderId}',
    );

    // Compra no directo: voltar à página do directo (não chat/home).
    if (liveId.isNotEmpty && mounted) {
      FleaberStripeCheckoutContext.goToLivePlayer(nav, {
        'live_id': liveId,
        'playback_id': playbackId,
        'seller_id': sellerId,
        'is_live': isLive,
      });
      return;
    }

    // F-A3-303-STRIPE-RETURN-HOME — aterrar Mensagens (nunca Home / login).
    void goMensagens({String? chatId, String? otherUserId}) {
      nav.goNamed(
        ListaConversasWidget.routeName,
        queryParameters: <String, String?>{
          if (orderId.isNotEmpty)
            'orderId': serializeParam(orderId, ParamType.String),
          if ((chatId ?? '').isNotEmpty)
            'chatId': serializeParam(chatId, ParamType.String),
          if ((otherUserId ?? '').isNotEmpty)
            'otherUserId': serializeParam(otherUserId, ParamType.String),
        }.withoutNulls,
      );
    }

    // Guest (sem JWT): settle já liquidou; chat só no claim login.
    if (currentUserUid.isEmpty && mounted) {
      await FleaberLogger.instance.logStripe(
        'stripe_return_guest_mensagens',
        data: {
          'order_id': orderId,
          'product_id': productId,
          'seller_id': sellerId,
          'session_id': sessionId,
        },
      );
      if (orderId.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Pagamento confirmado. Entra na tua conta para ver '
              'a conversa da compra em Mensagens.',
            ),
            duration: Duration(seconds: 6),
          ),
        );
      }
      goMensagens(otherUserId: sellerId.isEmpty ? null : sellerId);
      return;
    }

    if (orderId.isNotEmpty) {
      try {
        final rows = await OrdersTable().querySingleRow(
          queryFn: (q) => q.eqOrNull('id', orderId),
        );
        if (rows.isNotEmpty) {
          final order = rows.first;
          productId = order.productId ?? productId;
          final me = currentUserUid;
          final other = order.buyerId == me ? order.sellerId : order.buyerId;
          if (other != null && other.isNotEmpty) {
            final chat = await ensureSellerChat(
              otherUserId: other,
              productId: productId,
            );
            final chatId = chat.id;
            if (chatId != null && chatId.isNotEmpty && mounted) {
              // H10 lista + conversa (web split / app ChatPage via ListaConversas).
              goMensagens(chatId: chatId, otherUserId: other);
              return;
            }
          }
        }
      } catch (_) {}
      if (mounted) {
        goMensagens(otherUserId: sellerId.isEmpty ? null : sellerId);
        return;
      }
    }

    // Sem orderId: Mensagens (não produto/Home) — owner #35/#40.
    if (mounted) {
      goMensagens();
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: CircularProgressIndicator(),
      ),
    );
  }
}

extension NavParamExtensions on Map<String, String?> {
  Map<String, String> get withoutNulls => Map.fromEntries(
        entries
            .where((e) => e.value != null)
            .map((e) => MapEntry(e.key, e.value!)),
      );
}

extension NavigationExtensions on BuildContext {
  void goNamedAuth(
    String name,
    bool mounted, {
    Map<String, String> pathParameters = const <String, String>{},
    Map<String, String> queryParameters = const <String, String>{},
    Object? extra,
    bool ignoreRedirect = false,
  }) =>
      !mounted || GoRouter.of(this).shouldRedirect(ignoreRedirect)
          ? null
          : goNamed(
              name,
              pathParameters: pathParameters,
              queryParameters: queryParameters,
              extra: extra,
            );

  void pushNamedAuth(
    String name,
    bool mounted, {
    Map<String, String> pathParameters = const <String, String>{},
    Map<String, String> queryParameters = const <String, String>{},
    Object? extra,
    bool ignoreRedirect = false,
  }) =>
      !mounted || GoRouter.of(this).shouldRedirect(ignoreRedirect)
          ? null
          : pushNamed(
              name,
              pathParameters: pathParameters,
              queryParameters: queryParameters,
              extra: extra,
            );

  void safePop() {
    final router = GoRouter.of(this);
    Navigator.maybePop(this).then((didPop) {
      if (!didPop) {
        router.go('/');
      }
    });
  }
}

extension GoRouterExtensions on GoRouter {
  AppStateNotifier get appState => AppStateNotifier.instance;
  void prepareAuthEvent([bool ignoreRedirect = false]) =>
      appState.hasRedirect() && !ignoreRedirect
          ? null
          : appState.updateNotifyOnAuthChange(false);
  bool shouldRedirect(bool ignoreRedirect) =>
      !ignoreRedirect && appState.hasRedirect();
  void clearRedirectLocation() => appState.clearRedirectLocation();
  void setRedirectLocationIfUnset(String location) =>
      appState.updateNotifyOnAuthChange(false);
}

extension _GoRouterStateExtensions on GoRouterState {
  /// Só trata [extra] como mapa de parâmetros quando for de facto um [Map].
  /// Objetos não‑mapa (ex.: instâncias de row) ignoram‑se aqui — preferir mapa em `extra` na navegação.
  Map<String, dynamic> get extraMap {
    final e = extra;
    if (e == null) return {};
    if (e is Map<String, dynamic>) return e;
    if (e is Map) return Map<String, dynamic>.from(e);
    return {};
  }
  Map<String, dynamic> get allParams => <String, dynamic>{}
    ..addAll(pathParameters)
    ..addAll(uri.queryParameters)
    ..addAll(extraMap);
  TransitionInfo get transitionInfo => extraMap.containsKey(kTransitionInfoKey)
      ? extraMap[kTransitionInfoKey] as TransitionInfo
      : TransitionInfo.appDefault();
}

class FFParameters {
  FFParameters(this.state, [this.asyncParams = const {}]);

  final GoRouterState state;
  final Map<String, Future<dynamic> Function(String)> asyncParams;

  Map<String, dynamic> futureParamValues = {};

  // Parameters are empty if the params map is empty or if the only parameter
  // present is the special extra parameter reserved for the transition info.
  bool get isEmpty =>
      state.allParams.isEmpty ||
      (state.allParams.length == 1 &&
          state.extraMap.containsKey(kTransitionInfoKey));
  bool isAsyncParam(MapEntry<String, dynamic> param) =>
      asyncParams.containsKey(param.key) && param.value is String;
  bool get hasFutures => state.allParams.entries.any(isAsyncParam);
  Future<bool> completeFutures() => Future.wait(
        state.allParams.entries.where(isAsyncParam).map(
          (param) async {
            final doc = await asyncParams[param.key]!(param.value)
                .onError((_, __) => null);
            if (doc != null) {
              futureParamValues[param.key] = doc;
              return true;
            }
            return false;
          },
        ),
      ).onError((_, __) => [false]).then((v) => v.every((e) => e));

  dynamic getParam<T>(
    String paramName,
    ParamType type, {
    bool isList = false,
  }) {
    if (futureParamValues.containsKey(paramName)) {
      return futureParamValues[paramName];
    }
    if (!state.allParams.containsKey(paramName)) {
      return null;
    }
    final param = state.allParams[paramName];
    // Got parameter from `extras`, so just directly return it.
    if (param is! String) {
      return param;
    }
    // Return serialized value.
    return deserializeParam<T>(
      param,
      type,
      isList,
    );
  }
}

class FFRoute {
  const FFRoute({
    required this.name,
    required this.path,
    required this.builder,
    this.requireAuth = false,
    this.asyncParams = const {},
    this.routes = const [],
  });

  final String name;
  final String path;
  final bool requireAuth;
  final Map<String, Future<dynamic> Function(String)> asyncParams;
  final Widget Function(BuildContext, FFParameters) builder;
  final List<GoRoute> routes;

  GoRoute toRoute(AppStateNotifier appStateNotifier) => GoRoute(
        name: name,
        path: path,
        redirect: (context, state) {
          if (appStateNotifier.shouldRedirect) {
            final redirectLocation = appStateNotifier.getRedirectLocation();
            appStateNotifier.clearRedirectLocation();
            return redirectLocation;
          }

          if (requireAuth && !appStateNotifier.loggedIn) {
            appStateNotifier.setRedirectLocationIfUnset(state.uri.toString());
            return '/login';
          }
          return null;
        },
        pageBuilder: (context, state) {
          fixStatusBarOniOS16AndBelow(context);
          final ffParams = FFParameters(state, asyncParams);
          final page = ffParams.hasFutures
              ? FutureBuilder(
                  future: ffParams.completeFutures(),
                  builder: (context, _) => builder(context, ffParams),
                )
              : builder(context, ffParams);
          final child = appStateNotifier.loading
              ? Center(
                  child: Text(
                    'Fleaber',
                    style: FlutterFlowTheme.of(context).headlineLarge.override(
                          color: const Color(0xFF007782),
                          fontSize: 32.0,
                          letterSpacing: 0.0,
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                )
              : page;

          final transitionInfo = state.transitionInfo;
          return transitionInfo.hasTransition
              ? CustomTransitionPage(
                  key: state.pageKey,
                  name: state.name,
                  child: child,
                  transitionDuration: transitionInfo.duration,
                  transitionsBuilder:
                      (context, animation, secondaryAnimation, child) =>
                          PageTransition(
                    type: transitionInfo.transitionType,
                    duration: transitionInfo.duration,
                    reverseDuration: transitionInfo.duration,
                    alignment: transitionInfo.alignment,
                    child: child,
                  ).buildTransitions(
                    context,
                    animation,
                    secondaryAnimation,
                    child,
                  ),
                )
              : MaterialPage(
                  key: state.pageKey, name: state.name, child: child);
        },
        routes: routes,
      );
}

class TransitionInfo {
  const TransitionInfo({
    required this.hasTransition,
    this.transitionType = PageTransitionType.fade,
    this.duration = const Duration(milliseconds: 300),
    this.alignment,
  });

  final bool hasTransition;
  final PageTransitionType transitionType;
  final Duration duration;
  final Alignment? alignment;

  static TransitionInfo appDefault() => TransitionInfo(hasTransition: false);
}

class RootPageContext {
  const RootPageContext(this.isRootPage, [this.errorRoute]);
  final bool isRootPage;
  final String? errorRoute;

  static bool isInactiveRootPage(BuildContext context) {
    final rootPageContext = context.read<RootPageContext?>();
    final isRootPage = rootPageContext?.isRootPage ?? false;
    final location = GoRouterState.of(context).uri.toString();
    return isRootPage &&
        location != '/' &&
        location != rootPageContext?.errorRoute;
  }

  static Widget wrap(Widget child, {String? errorRoute}) => Provider.value(
        value: RootPageContext(true, errorRoute),
        child: child,
      );
}

extension GoRouterLocationExtension on GoRouter {
  String getCurrentLocation() {
    final RouteMatch lastMatch = routerDelegate.currentConfiguration.last;
    final RouteMatchList matchList = lastMatch is ImperativeRouteMatch
        ? lastMatch.matches
        : routerDelegate.currentConfiguration;
    return matchList.uri.toString();
  }
}

String? _firstQueryParam(FFParameters params, List<String> keys) {
  final qp = params.state.uri.queryParameters;
  for (final k in keys) {
    final raw = qp[k];
    if (raw != null && raw.trim().isNotEmpty) return raw.trim();
  }
  for (final k in keys) {
    final v = params.getParam(k, ParamType.String);
    if (v != null && v.toString().trim().isNotEmpty) {
      return v.toString().trim();
    }
  }
  return null;
}
