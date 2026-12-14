import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_fonts/google_fonts.dart';

import '/auth/supabase_auth/auth_util.dart';
import '/backend/supabase/supabase.dart';
import '/flutter_flow/flutter_flow_icon_button.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/favorites_util.dart';
import '/hub/hub_account_routes.dart';
import '/index.dart';
import '/marketplace_feed_refresh.dart';
import '/order_cancel_eligibility.dart';
import '/widgets/fleaber_refresh.dart';
import '/widgets/fleaber_create_sheet.dart';
import '/widgets/profile_avatar.dart';
import '/widgets/home_live_feed_grid.dart';
import '/utils/fleaber_colors.dart';
import '/utils/fleaber_radius.dart';
import '/utils/fleaber_elevation.dart';
import '/utils/fleaber_grid_spacing.dart';
import '/utils/seller_vacation_mode.dart';
import '/utils/seller_professional.dart';
import '/utils/live_catalog_stock_service.dart';
import '/widgets/marketplace_product_card.dart';
import '/widgets/fleaber_primary_button.dart';
import '/utils/fleaber_logger.dart';
import '/utils/seller_staff_service.dart';
import '/widgets/helper_pending_invites_banner.dart';
import 'home_page_model.dart';
export 'home_page_model.dart';

/// Create a high-fidelity mobile home page for a live shopping app.
///
/// Colors: Use the project's current theme colors. Top Bar: Fixed app bar
/// with 'Fleaber' logo, profile avatar, and a notification bell. Header Text:
/// Below the top bar, add a small text saying 'A decorrer agora'. Search: A
/// search bar with the hint 'Procurar vendedora...'. Feed: A vertical
/// Listview of large cards. Each card must contain: a large background image,
/// a red 'LIVE' badge, the seller's name, a star rating icon with a number
/// (e.g., 4.8), and a text showing the number of sales. Navbar: A fixed
/// bottom navigation bar with 4 items: 'Início', 'Mensagens', a large central
/// camera icon for 'LIVE', and 'Perfil'. Strict Instruction: Do NOT include a
/// 'Vender' button.
///
/// os 4 botoes de da barra de baixo devem estar bem centrados
class HomePageWidget extends StatefulWidget {
  const HomePageWidget({super.key});

  static String routeName = 'HomePage';
  static String routePath = '/homePage';

  @override
  State<HomePageWidget> createState() => _HomePageWidgetState();
}

class _HomePageWidgetState extends State<HomePageWidget>
    with RouteAware, SingleTickerProviderStateMixin {
  late HomePageModel _model;
  late TabController _homeTabController;

  static const int _kInitialProfilesLimit = 12;
  static const int _kInitialMarketplaceLimit = 40;
  static const int _kHomeFavoritesLimit = 250;
  static const Duration _kHomeQueryTimeout = Duration(seconds: 20);

  final scaffoldKey = GlobalKey<ScaffoldState>();
  final Set<String> _favoriteProductIds = <String>{};
  final Map<String, int> _favoriteCountsOverride = <String, int>{};
  final Set<String> _togglingFavorites = <String>{};
  Timer? _batataBellResyncTimer;
  Timer? _liveFeedSearchDebounce;
  Timer? _marketplaceSearchDebounce;
  static const _kBellClearedPrefsKey = 'batata_home_bell_cleared_at_v1';

  DateTime? _notificationBellClearedAt;
  /// Esconde a bolinha logo ao tocar no sino (sem esperar a query).
  bool _suppressNotificationBellDot = false;
  DateTime? _newestUnreadAtWhenBellCleared;
  int _marketplaceSearchRevision = 0;
  // LM-00806 / goal 321 — App Marketplace filters (parity with Hub).
  String? _filterCategory;
  String? _filterState;
  double? _filterPriceMax;
  bool _liveFeedReloadInFlight = false;
  final GlobalKey<HomeLiveFeedGridState> _liveFeedGridKey =
      GlobalKey<HomeLiveFeedGridState>();
  final Map<String, double> _ratingsBySellerId = <String, double>{};
  int _homeTabIndex = 0;
  Future<bool>? _unreadNotificationsFuture;
  int _unreadNotificationsFutureTick = -1;
  Future<List<ChatMessagesRow>>? _unreadMessagesFuture;
  int _unreadMessagesFutureTick = -1;
  late Future<ProfilesRow?> _headerProfileFuture;

  Future<ProfilesRow?> _loadHeaderProfile() async {
    if (currentUserUid.isEmpty) return null;
    try {
      final rows = await ProfilesTable()
          .queryRows(
            queryFn: (q) => q.eqOrNull('id', currentUserUid),
            limit: 1,
          )
          .timeout(
            const Duration(seconds: 5),
            onTimeout: () => const <ProfilesRow>[],
          );
      return rows.isEmpty ? null : rows.first;
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => HomePageModel());
    _homeTabController = TabController(length: 2, vsync: this);
    // C10 B-F3: sync IndexedStack as soon as the tab index changes (not only
    // after the indicator animation). Waiting left Diretos/GRAVADO hittable
    // while Marketplace was already selected in the TabBar.
    _homeTabController.addListener(() {
      final idx = _homeTabController.index;
      if (idx != _homeTabIndex) {
        setState(() => _homeTabIndex = idx);
      }
    });
    homeFavoritesUiRefreshTick.addListener(_onHomeFavoritesUiReload);
    favoritesUiRefreshTick.addListener(_onFavoritesCountUiReload);
    notificationBadgeRefreshTick.addListener(_onNotificationBadgeTick);
    // liveFeedRefreshTick: só a grelha escuta — evita recarga dupla na Home.

    _model.textController ??= TextEditingController();
    _model.textFieldFocusNode ??= FocusNode();
    _model.setupTextControllerListener(_onLiveFeedSearchChanged);

    _model.marketplaceSearchController ??= TextEditingController();
    _model.marketplaceSearchFocusNode ??= FocusNode();
    _model.setupMarketplaceSearchControllerListener(_onMarketplaceSearchChanged);

    _batataBellResyncTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (!mounted) return;
      if (lastBatataReservationPingUtc != null) {
        setState(() {});
      }
    });

    _headerProfileFuture = _loadHeaderProfile();
    unawaited(SellerStaffContext.instance.refresh());
    unawaited(_restoreNotificationBellClearedAt());
    WidgetsBinding.instance.addPostFrameCallback((_) => safeSetState(() {}));
    _loadCurrentUserFavorites();
  }

  void _logBell(String message, [Map<String, Object?>? data]) {
    debugPrint('[FleaberBell] $message${data == null ? '' : ' $data'}');
    // ui_badge corre no build da Home — não enviar a app_logs (matava a app).
    if (message == 'ui_badge' || message == 'tick_while_suppressed') return;
    unawaited(
      FleaberLogger.instance.event('home.bell.$message', {
        if (data != null) ...data,
      }),
    );
  }

  Future<void> _restoreNotificationBellClearedAt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kBellClearedPrefsKey);
      if (raw == null || raw.isEmpty) return;
      final t = DateTime.tryParse(raw)?.toUtc();
      if (t == null) return;
      _notificationBellClearedAt = t;
      _logBell('restore_cleared_at', {'cleared_at': t.toIso8601String()});
    } catch (e) {
      _logBell('restore_cleared_at_error', {'error': e.toString()});
    }
  }

  Future<void> _persistNotificationBellClearedAt(DateTime clearedAt) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kBellClearedPrefsKey, clearedAt.toUtc().toIso8601String());
    } catch (e) {
      _logBell('persist_cleared_at_error', {'error': e.toString()});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) {
      routeObserver.unsubscribe(this);
      routeObserver.subscribe(this, route);
    }
  }

  void _onLiveFeedSearchChanged() {
    _liveFeedSearchDebounce?.cancel();
    _liveFeedSearchDebounce = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      // Atualiza a prop `search` do grid para aplicar o filtro por vendedora.
      setState(() {});
    });
  }

  void _onMarketplaceSearchChanged() {
    _marketplaceSearchDebounce?.cancel();
    _marketplaceSearchDebounce = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      setState(() => _marketplaceSearchRevision++);
    });
  }

  @override
  void dispose() {
    _liveFeedSearchDebounce?.cancel();
    _marketplaceSearchDebounce?.cancel();
    _batataBellResyncTimer?.cancel();
    _homeTabController.dispose();
    homeFavoritesUiRefreshTick.removeListener(_onHomeFavoritesUiReload);
    favoritesUiRefreshTick.removeListener(_onFavoritesCountUiReload);
    notificationBadgeRefreshTick.removeListener(_onNotificationBadgeTick);
    routeObserver.unsubscribe(this);
    _model.dispose();

    super.dispose();
  }

  /// Recarrega grelha Diretos (pull-to-refresh). A grelha já escuta
  /// [liveFeedRefreshTick] — não duplicar o listener aqui.
  Future<void> _refreshLiveFeed() async {
    if (_liveFeedReloadInFlight) return;
    _liveFeedReloadInFlight = true;
    try {
      await _liveFeedGridKey.currentState?.reload();
    } finally {
      _liveFeedReloadInFlight = false;
    }
  }

  void _onNotificationBadgeTick() {
    if (!mounted) return;
    _unreadNotificationsFuture = null;
    _unreadMessagesFuture = null;
    unawaited(_syncNotificationBellDotAfterTick());
  }

  Future<void> _syncNotificationBellDotAfterTick() async {
    if (!_suppressNotificationBellDot) return;
    if (currentUserUid.isEmpty) return;
    final unread = await _homeFallback<List<UserNotificationsRow>>(
      UserNotificationsTable().queryRows(
        queryFn: (q) => q
            .eqOrNull('user_id', currentUserUid)
            .eqOrNull('is_read', false)
            .order('created_at', ascending: false)
            .limit(1),
      ),
      const <UserNotificationsRow>[],
    );
    if (!mounted) return;
    final newestUtc = unread.isEmpty ? null : unread.first.createdAt?.toUtc();
    final anchor = _newestUnreadAtWhenBellCleared;
    final hasNewerUnread = newestUtc != null &&
        anchor != null &&
        newestUtc.isAfter(anchor);
    _logBell('tick_while_suppressed', {
      'newest_unread_at': newestUtc?.toIso8601String(),
      'anchor_at_clear': anchor?.toIso8601String(),
      'has_newer_unread': hasNewerUnread,
      'batata_ping': batataReservationBellPingActive(),
    });
    if (!hasNewerUnread) return;
    setState(() => _suppressNotificationBellDot = false);
  }

  void _onNotificationBellTap() {
    final now = DateTime.now().toUtc();
    _logBell('tap', {
      'before_suppress': _suppressNotificationBellDot,
      'before_cleared_at': _notificationBellClearedAt?.toIso8601String(),
      'batata_ping': batataReservationBellPingActive(),
    });
    setState(() {
      _notificationBellClearedAt = now;
      _suppressNotificationBellDot = true;
      _unreadNotificationsFuture = Future<bool>.value(false);
      _unreadNotificationsFutureTick = notificationBadgeRefreshTick.value;
    });
    unawaited(_persistNotificationBellClearedAt(now));
    unawaited(() async {
      final unread = await _homeFallback<List<UserNotificationsRow>>(
        UserNotificationsTable().queryRows(
          queryFn: (q) => q
              .eqOrNull('user_id', currentUserUid)
              .eqOrNull('is_read', false)
              .order('created_at', ascending: false)
              .limit(1),
        ),
        const <UserNotificationsRow>[],
      );
      _newestUnreadAtWhenBellCleared =
          unread.isEmpty ? null : unread.first.createdAt?.toUtc();
      _logBell('tap_anchor_saved', {
        'anchor_at_clear': _newestUnreadAtWhenBellCleared?.toIso8601String(),
      });
    }());
    clearBatataReservationNotificationBellPing();
    HubAccountRoutes.openNotificacoes(context);
  }

  void _onHomeFavoritesUiReload() {
    if (!mounted) return;
    setState(() => _favoriteCountsOverride.clear());
    _loadCurrentUserFavorites();
    requestMarketplaceFeedRefresh();
  }

  void _onFavoritesCountUiReload() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void didPopNext() {
    requestMarketplaceFeedRefresh();
    requestHomeFavoritesUiReload();
    requestLiveFeedRefresh();
    if (!mounted) return;
    setState(() {
      _headerProfileFuture = _loadHeaderProfile();
    });
  }

  Future<void> _showCreateBottomSheet([BuildContext? anchor]) =>
      FleaberCreateSheet.show(context, anchorContext: anchor ?? context);

  String _formatMarketplacePrice(ProductsRow row) {
    final p = row.price;
    if (p == null) return '—';
    return '${p.toStringAsFixed(2).replaceAll('.', ',')} €';
  }

  String? _firstProductImageUrl(ProductsRow row) {
    final u = row.imageUrls;
    if (u.isEmpty) return null;
    return u.first;
  }

  Future<T> _homeFallback<T>(Future<T> future, T fallback) {
    return future.timeout(
      _kHomeQueryTimeout,
      onTimeout: () => fallback,
    ).catchError((_) => fallback);
  }

  Future<void> _loadCurrentUserFavorites() async {
    if (currentUserUid.isEmpty) {
      return;
    }
    final rows = await _homeFallback<List<FavoritesRow>>(
      FavoritesTable().queryRows(
        queryFn: (q) => q.eqOrNull('user_id', currentUserUid),
        limit: _kHomeFavoritesLimit,
      ),
      const <FavoritesRow>[],
    );
    if (!mounted) return;
    setState(() {
      _favoriteProductIds
        ..clear()
        ..addAll(rows.map((e) => e.productId));
    });
  }

  Future<bool> _hasUnreadNotifications() async {
    if (currentUserUid.isEmpty) {
      _logBell('check_skip_no_user');
      return false;
    }
    final unread = await _homeFallback<List<UserNotificationsRow>>(
      UserNotificationsTable().queryRows(
        queryFn: (q) => q
            .eqOrNull('user_id', currentUserUid)
            .eqOrNull('is_read', false)
            .order('created_at', ascending: false)
            .limit(1),
      ),
      const <UserNotificationsRow>[],
    );
    final batataPing = batataReservationBellPingActive();
    if (unread.isEmpty) {
      _logBell('check_no_db_unread', {'batata_ping': batataPing});
      return batataPing;
    }
    final newestUnreadAt = unread.first.createdAt?.toUtc();
    final clearedAt = _notificationBellClearedAt?.toUtc();
    final suppress = _suppressNotificationBellDot;
    final hiddenByClear = clearedAt != null &&
        newestUnreadAt != null &&
        !newestUnreadAt.isAfter(clearedAt);
    final show = !hiddenByClear;
    _logBell('check', {
      'suppress': suppress,
      'db_unread_count': unread.length,
      'newest_unread_at': newestUnreadAt?.toIso8601String(),
      'cleared_at': clearedAt?.toIso8601String(),
      'hidden_by_clear': hiddenByClear,
      'batata_ping': batataPing,
      'show_db_unread': show,
      'newest_id': unread.first.id,
    });
    if (hiddenByClear) return batataPing;
    return true;
  }

  Future<bool> _unreadNotificationsFutureForTick() {
    final tick = notificationBadgeRefreshTick.value;
    if (_unreadNotificationsFuture == null ||
        _unreadNotificationsFutureTick != tick) {
      _unreadNotificationsFutureTick = tick;
      _unreadNotificationsFuture = _hasUnreadNotifications();
    }
    return _unreadNotificationsFuture!;
  }

  Future<List<ChatMessagesRow>> _unreadMessagesFutureForTick() {
    if (currentUserUid.isEmpty) {
      return Future.value(const <ChatMessagesRow>[]);
    }
    final tick = notificationBadgeRefreshTick.value;
    if (_unreadMessagesFuture == null || _unreadMessagesFutureTick != tick) {
      _unreadMessagesFutureTick = tick;
      _unreadMessagesFuture = _homeFallback<List<ChatMessagesRow>>(
        ChatMessagesTable().queryRows(
          queryFn: (q) => q
              .eqOrNull('receiver_id', currentUserUid)
              .eqOrNull('is_read', false)
              .limit(1),
        ),
        const <ChatMessagesRow>[],
      );
    }
    return _unreadMessagesFuture!;
  }

  Future<Map<String, double>> _loadSellerRatings(List<String> sellerIds) async {
    if (sellerIds.isEmpty) return const {};
    final rows = await _homeFallback<List<ReviewsPublicRatingsRow>>(
      ReviewsPublicRatingsTable().queryRows(
        queryFn: (q) => q.inFilter('target_id', sellerIds),
        limit: 400,
      ),
      const <ReviewsPublicRatingsRow>[],
    );
    final grouped = <String, List<int>>{};
    for (final row in rows) {
      final targetId = row.targetId;
      final stars = row.stars;
      if (targetId == null || stars == null) continue;
      grouped.putIfAbsent(targetId, () => []).add(stars);
    }
    return grouped.map(
      (id, stars) => MapEntry(
        id,
        stars.reduce((a, b) => a + b) / stars.length,
      ),
    );
  }

  String _ratingLabelForSeller(String? sellerId) {
    final rating = sellerId == null ? null : _ratingsBySellerId[sellerId];
    if (rating == null) return '5.0';
    return rating.toStringAsFixed(1);
  }

  Future<void> _toggleFavoriteForProduct(ProductsRow product) async {
    if (product.sellerId != null && product.sellerId == currentUserUid) return;
    if (currentUserUid.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Inicia sessão para guardar favoritos.')),
      );
      return;
    }
    final productId = product.id;
    if (productId == null || productId.isEmpty) return;
    if (_togglingFavorites.contains(productId)) return;
    final wasFavorited = _favoriteProductIds.contains(productId);
    final previousCount =
        _favoriteCountsOverride[productId] ?? product.favoritesCount;

    setState(() => _togglingFavorites.add(productId));
    try {
      final result = await toggleProductFavorite(
        userId: currentUserUid,
        product: product,
      );
      if (!mounted) return;
      if (result.didFail) {
        setState(() {
          if (wasFavorited) {
            _favoriteProductIds.add(productId);
          } else {
            _favoriteProductIds.remove(productId);
          }
          _favoriteCountsOverride[productId] = previousCount;
        });
        setFavoriteCountUiOverrideForProduct(productId, previousCount);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível atualizar favorito.')),
        );
        return;
      }
      setState(() {
        if (result.isFavorited) {
          _favoriteProductIds.add(productId);
        } else {
          _favoriteProductIds.remove(productId);
        }
        _favoriteCountsOverride[productId] = result.favoritesCount;
      });
      setFavoriteCountUiOverrideForProduct(productId, result.favoritesCount);
    } finally {
      if (!mounted) return;
      setState(() => _togglingFavorites.remove(productId));
    }
  }

  Future<List<ProductsRow>> _fetchMarketplaceProducts() async {
    final search = _model.marketplaceSearchController?.text.trim() ?? '';
    final rows = await _homeFallback<List<ProductsRow>>(
      ProductsTable().queryRows(
        queryFn: (q) {
          // C10-214-F-002: mesmos filtros base que hub_products_public.
          // (sellable/held filtrado abaixo; drafts e QA unlisted fora.)
          var query = q
              .eq('list_on_marketplace', true)
              .eq('is_sold', false)
              .eq('is_draft', false)
              .gt('quantity', 0);
          if (search.isNotEmpty) {
            query = query.ilike('title', '%$search%');
          }
          return query.order('created_at', ascending: false);
        },
        limit: _kInitialMarketplaceLimit,
      ),
      const <ProductsRow>[],
    );
    final ids = rows
        .map((p) => p.id)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toList();
    if (ids.isEmpty) return rows;
    final blockingOrders = await _homeFallback<List<OrdersRow>>(
      OrdersTable().queryRows(
        queryFn: (q) => q
            .inFilter('product_id', ids)
            .inFilter('status', [
              'reservado',
              'pago',
              'premio_rifa',
              'enviado',
              'concluido',
              'pedido_devolucao',
              'em_devolucao',
            ]),
        limit: 120,
      ),
      const <OrdersRow>[],
    );
    final blocked = blockingOrders
        .where((o) => !orderIsCancelled(o.status))
        .map((o) => o.productId)
        .whereType<String>()
        .toSet();
    // Stock live/rifa: se Disp.=0 (hold ou prémio), some do marketplace
    // como uma compra normal — não esperar abrir o PDP.
    // Concorrência limitada + timeout: 40 RPCs em paralelo saturavam a rede
    // no telemóvel e a Home/Mensagens/Perfil ficavam sem resposta.
    final availById = <String, int>{};
    const chunkSize = 6;
    for (var start = 0; start < ids.length; start += chunkSize) {
      final end = math.min(start + chunkSize, ids.length);
      final chunk = ids.sublist(start, end);
      final snaps = await _homeFallback<List<LiveCatalogStockSnapshot?>>(
        Future.wait(
          chunk.map(
            (id) => LiveCatalogStockService.fetchForMarketplaceProduct(id)
                .timeout(
                  const Duration(seconds: 5),
                  onTimeout: () => null,
                )
                .catchError((_) => null),
          ),
        ),
        List<LiveCatalogStockSnapshot?>.filled(chunk.length, null),
      );
      for (var i = 0; i < chunk.length; i++) {
        final snap = snaps[i];
        if (snap != null && snap.raffleHoldQty > 0) {
          // Só filtrar por live quando há hold de rifa; senão products.quantity.
          availById[chunk[i]] = snap.availableQty;
        }
      }
    }
    final visible = rows.where((p) {
      if (p.id == null) return false;
      if (p.isSold || p.quantity <= 0) return false;
      final avail = availById[p.id!];
      if (avail != null && avail < 1) return false;
      if (!blocked.contains(p.id)) return true;
      // BATATA multi-qty: encomenda paga não esconde do feed com stock restante.
      return p.quantity > 0;
    }).toList();
    final sellerIds = visible.map((p) => p.sellerId).whereType<String>();
    final onVacation = await _homeFallback<Set<String>>(
      SellerVacationMode.sellerIdsOnVacation(sellerIds),
      {},
    );
    return SellerVacationMode.hideProductsFromVacationSellers(visible, onVacation);
  }

  Widget _buildHomeSearchField({
    Key? key,
    required TextEditingController controller,
    required FocusNode focusNode,
    required String hintText,
    String? Function(String?)? validator,
  }) {
    return Container(
      key: key,
      width: double.infinity,
      child: TextFormField(
        controller: controller,
        focusNode: focusNode,
        autofocus: false,
        obscureText: false,
        style: FlutterFlowTheme.of(context).bodyMedium.override(
              font: GoogleFonts.inter(
                fontWeight: FontWeight.normal,
                fontStyle:
                    FlutterFlowTheme.of(context).bodyMedium.fontStyle,
              ),
              color: const Color(0xFF101518),
              fontSize: 13.0,
              letterSpacing: 0.0,
              fontWeight: FontWeight.normal,
              fontStyle: FlutterFlowTheme.of(context).bodyMedium.fontStyle,
            ),
        decoration: InputDecoration(
          isDense: true,
          hintText: hintText,
          hintStyle: FlutterFlowTheme.of(context).bodyMedium.override(
                font: GoogleFonts.inter(
                  fontWeight: FontWeight.normal,
                  fontStyle:
                      FlutterFlowTheme.of(context).bodyMedium.fontStyle,
                ),
                color: const Color(0xFF57636C),
                fontSize: 14.0,
                letterSpacing: 0.0,
                fontWeight: FontWeight.normal,
                fontStyle:
                    FlutterFlowTheme.of(context).bodyMedium.fontStyle,
              ),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(
              color: FleaberColors.inputBorderIdle,
              width: 1.0,
            ),
            borderRadius: FleaberRadius.circularMd,
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(
              color: FleaberColors.teal.withValues(alpha: 0.45),
              width: 1.0,
            ),
            borderRadius: FleaberRadius.circularMd,
          ),
          errorBorder: OutlineInputBorder(
            borderSide: const BorderSide(
              color: FleaberColors.danger,
              width: 1.0,
            ),
            borderRadius: FleaberRadius.circularMd,
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderSide: const BorderSide(
              color: FleaberColors.danger,
              width: 1.0,
            ),
            borderRadius: FleaberRadius.circularMd,
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsetsDirectional.fromSTEB(
            14.0,
            8.0,
            14.0,
            8.0,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 38,
            minHeight: 34,
          ),
          prefixIcon: Icon(
            Icons.search_rounded,
            color: FleaberColors.muted.withValues(alpha: 0.72),
            size: 18.0,
          ),
        ),
        cursorColor: FleaberColors.teal,
        validator: validator,
      ),
    );
  }

  bool get _hasMarketplaceFilters =>
      (_filterCategory ?? '').isNotEmpty ||
      (_filterState ?? '').isNotEmpty ||
      _filterPriceMax != null;

  List<ProductsRow> _applyMarketplaceFilters(List<ProductsRow> source) {
    return source.where((p) {
      final cat = (p.category ?? '').trim();
      if (_filterCategory != null &&
          _filterCategory!.isNotEmpty &&
          cat.toLowerCase() != _filterCategory!.toLowerCase()) {
        return false;
      }
      final st = (p.state ?? '').trim();
      if (_filterState != null &&
          _filterState!.isNotEmpty &&
          st.toLowerCase() != _filterState!.toLowerCase()) {
        return false;
      }
      if (_filterPriceMax != null &&
          p.price != null &&
          p.price! > _filterPriceMax!) {
        return false;
      }
      return true;
    }).toList();
  }

  Widget _marketplaceFilterBar(List<ProductsRow> products) {
    final cats = <String>{};
    final states = <String>{};
    for (final p in products) {
      final c = (p.category ?? '').trim();
      if (c.isNotEmpty) cats.add(c);
      final s = (p.state ?? '').trim();
      if (s.isNotEmpty) states.add(s);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          OutlinedButton.icon(
            onPressed: () => _openMarketplaceFilterSheet(
              categories: cats.toList()..sort(),
              states: states.toList()..sort(),
            ),
            icon: const Icon(Icons.tune_rounded, size: 18),
            label: Text(
              _hasMarketplaceFilters ? 'Filtros activos' : 'Filtros',
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: FleaberColors.teal,
              side: const BorderSide(color: FleaberColors.teal),
              visualDensity: VisualDensity.compact,
            ),
          ),
          if (_hasMarketplaceFilters) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => setState(() {
                _filterCategory = null;
                _filterState = null;
                _filterPriceMax = null;
              }),
              child: const Text('Limpar'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openMarketplaceFilterSheet({
    required List<String> categories,
    required List<String> states,
  }) async {
    var cat = _filterCategory;
    var st = _filterState;
    var maxP = _filterPriceMax;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: FleaberColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            Widget chipRow({
              required String label,
              required List<String> values,
              required String? selected,
              required ValueChanged<String?> onPick,
            }) {
              if (values.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Todos'),
                        selected: selected == null || selected.isEmpty,
                        onSelected: (_) => setLocal(() => onPick(null)),
                      ),
                      for (final v in values)
                        ChoiceChip(
                          label: Text(v),
                          selected: selected?.toLowerCase() == v.toLowerCase(),
                          onSelected: (_) => setLocal(() => onPick(v)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
              );
            }

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  12,
                  20,
                  16 + MediaQuery.paddingOf(ctx).bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: FleaberColors.alternate,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Filtrar Marketplace',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 16),
                    chipRow(
                      label: 'Categoria',
                      values: categories,
                      selected: cat,
                      onPick: (v) => cat = v,
                    ),
                    chipRow(
                      label: 'Estado',
                      values: states,
                      selected: st,
                      onPick: (v) => st = v,
                    ),
                    Text(
                      'Preço máximo',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final euro in <double?>[null, 10, 25, 50, 100])
                          ChoiceChip(
                            label: Text(
                              euro == null
                                  ? 'Qualquer'
                                  : 'Até ${euro.toInt()} €',
                            ),
                            selected: maxP == euro,
                            onSelected: (_) => setLocal(() => maxP = euro),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    FleaberPrimaryButton(
                      label: 'Aplicar filtros',
                      onPressed: () {
                        setState(() {
                          _filterCategory = cat;
                          _filterState = st;
                          _filterPriceMax = maxP;
                        });
                        Navigator.of(ctx).pop();
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMarketplaceTab(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: marketplaceFeedRefreshTick,
      builder: (context, tick, _) {
        final searchKey = '${tick}_$_marketplaceSearchRevision';
        return NestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) => const [],
          body: _HomeMarketplaceFutureHost(
          key: ValueKey<String>(searchKey),
          loadRows: _fetchMarketplaceProducts,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return FleaberRefresh(
                onRefresh: () async {
                  requestMarketplaceFeedRefresh();
                  await Future<void>.delayed(
                    const Duration(milliseconds: 500),
                  );
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    SizedBox(height: MediaQuery.sizeOf(context).height * 0.25),
                    Center(
                      child: SizedBox(
                        width: 40.0,
                        height: 40.0,
                        child: CircularProgressIndicator(
                          valueColor: AlwaysStoppedAnimation<Color>(
                            FlutterFlowTheme.of(context).primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }
            final allRows = snapshot.data!;
            final rows = _applyMarketplaceFilters(allRows);
            if (allRows.isEmpty) {
              return FleaberRefresh(
                onRefresh: () async {
                  requestMarketplaceFeedRefresh();
                  await Future<void>.delayed(
                    const Duration(milliseconds: 500),
                  );
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    SizedBox(height: MediaQuery.sizeOf(context).height * 0.2),
                    Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Text(
                        'Ainda sem artigos no Marketplace.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          color: const Color(0xFF57636C),
                          fontSize: 15.0,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }
            if (rows.isEmpty) {
              return FleaberRefresh(
                onRefresh: () async {
                  requestMarketplaceFeedRefresh();
                  await Future<void>.delayed(
                    const Duration(milliseconds: 500),
                  );
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    _marketplaceFilterBar(allRows),
                    const SizedBox(height: 24),
                    Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Text(
                        'Nenhum artigo com estes filtros.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          color: const Color(0xFF57636C),
                          fontSize: 15.0,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _filterCategory = null;
                        _filterState = null;
                        _filterPriceMax = null;
                      }),
                      child: const Text('Limpar filtros'),
                    ),
                  ],
                ),
              );
            }
            return FutureBuilder<Map<String, SellerTradePublicInfo>>(
              future: SellerProfessionalCache.warm(
                rows
                    .map((p) => p.sellerId ?? '')
                    .where((id) => id.isNotEmpty),
              ),
              builder: (context, proSnap) {
                final proMap = proSnap.data ?? const {};
                return FleaberRefresh(
              onRefresh: () async {
                requestMarketplaceFeedRefresh();
                await Future<void>.delayed(const Duration(milliseconds: 500));
              },
              child: CustomScrollView(
                primary: false,
                physics: const AlwaysScrollableScrollPhysics(
                  parent: ClampingScrollPhysics(),
                ),
                slivers: [
                  SliverToBoxAdapter(
                    child: _marketplaceFilterBar(allRows),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 100.0),
                    sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: kFleaberTwoColumnGridGap,
                      crossAxisSpacing: kFleaberTwoColumnGridGap,
                      childAspectRatio: MarketplaceProductCard.gridChildAspectRatio,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final product = rows[index];
                        final productId = product.id;
                        final isFavorited = productId != null &&
                            _favoriteProductIds.contains(productId);
                        final favoriteCount = productId != null
                            ? (favoriteCountUiOverrideForProduct(productId) ??
                                _favoriteCountsOverride[productId] ??
                                product.favoritesCount)
                            : product.favoritesCount;
                        final isOwnListing = product.sellerId != null &&
                            product.sellerId == currentUserUid;
                        final pro = proMap[product.sellerId ?? ''] ??
                            SellerProfessionalCache.peek(product.sellerId ?? '');
                        return MarketplaceProductCard(
                          title: valueOrDefault<String>(product.title, 'Artigo'),
                          stateLabel: product.state,
                          priceLabel: _formatMarketplacePrice(product),
                          imageUrl: _firstProductImageUrl(product),
                          favoritesCount: favoriteCount,
                          isFavorited: isFavorited,
                          showProfessionalBadge:
                              pro?.showProfessionalBadge == true,
                          professionalVerified:
                              pro?.professionalVerified == true,
                          onFavoriteTap: isOwnListing
                              ? null
                              : () => _toggleFavoriteForProduct(product),
                          onTap: () {
                            context.push(
                              ProductDetailsPageWidget.routePath,
                              extra: ProductDetailsPageWidget.routeExtraForProduct(
                                product,
                              ),
                            );
                          },
                        );
                      },
                      childCount: rows.length,
                    ),
                  ),
                ),
                ],
              ),
            );
              },
            );
          },
        ),
      );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        FocusScope.of(context).unfocus();
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        key: scaffoldKey,
        backgroundColor: FleaberColors.bgTint,
        appBar: AppBar(
          backgroundColor: FleaberColors.bgTint,
          automaticallyImplyLeading: false,
          title: Row(
            mainAxisSize: MainAxisSize.max,
            children: [
              // LM-01301 / LM-01262: keep brand + bell as separate a11y nodes
              // (avoid TalkBack merging «Fleaber / Notificações» into one string).
              Semantics(
                header: true,
                label: 'Fleaber',
                child: ExcludeSemantics(
                  child: Text(
                    'Fleaber',
                    style: FlutterFlowTheme.of(context).headlineMedium.override(
                          font: GoogleFonts.readexPro(
                            fontWeight: FontWeight.bold,
                            fontStyle: FlutterFlowTheme.of(context)
                                .headlineMedium
                                .fontStyle,
                          ),
                          color: Color(0xFF007782),
                          fontSize: 24.0,
                          letterSpacing: 0.0,
                          fontWeight: FontWeight.bold,
                          fontStyle: FlutterFlowTheme.of(context)
                              .headlineMedium
                              .fontStyle,
                        ),
                  ),
                ),
              ),
              const Spacer(),
              Row(
                mainAxisSize: MainAxisSize.max,
                children: [
                  ValueListenableBuilder<int>(
                    valueListenable: notificationBadgeRefreshTick,
                    builder: (context, _, __) {
                      return FutureBuilder<bool>(
                        key: ValueKey<int>(notificationBadgeRefreshTick.value),
                        future: _unreadNotificationsFutureForTick(),
                        builder: (context, notifSnapshot) {
                          final hasDbUnread = notifSnapshot.data == true;
                          final hasBatataPing = batataReservationBellPingActive();
                          final hasUnread = !_suppressNotificationBellDot &&
                              (hasDbUnread || hasBatataPing);
                          if (notifSnapshot.connectionState ==
                              ConnectionState.done) {
                            _logBell('ui_badge', {
                              'suppress': _suppressNotificationBellDot,
                              'has_db_unread': hasDbUnread,
                              'batata_ping': hasBatataPing,
                              'show_dot': hasUnread,
                              'cleared_at':
                                  _notificationBellClearedAt?.toIso8601String(),
                            });
                          }
                      return Semantics(
                        button: true,
                        identifier: 'home_notifications_bell',
                        label: 'Notificações',
                        excludeSemantics: true,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            FlutterFlowIconButton(
                              borderColor: Colors.transparent,
                              borderRadius: 20.0,
                              borderWidth: 1.0,
                              buttonSize: 40.0,
                              icon: const Icon(
                                Icons.notifications_none,
                                color: Color(0xFF101518),
                                size: 24.0,
                              ),
                              onPressed: _onNotificationBellTap,
                            ),
                            if (hasUnread)
                              const Positioned(
                                right: 8,
                                top: 7,
                                child: SizedBox(
                                  width: 8,
                                  height: 8,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: FleaberColors.danger,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                        },
                      );
                    },
                  ),
                  FutureBuilder<ProfilesRow?>(
                    future: _headerProfileFuture,
                    builder: (context, snapshot) {
                      final profile = snapshot.data;
                      return FleaberProfileAvatar(
                        userId: profile?.id ?? currentUserUid,
                        fullName: profile?.fullName,
                        photoUrl: profile?.photoUrl,
                        radius: 19.0,
                      );
                    },
                  ),
                ].divide(SizedBox(width: 12.0)),
              ),
            ],
          ),
          actions: [],
          centerTitle: false,
          elevation: 0.0,
        ),
        body: SafeArea(
          top: true,
          child: Stack(
            children: [
              Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        16.0,
                        4.0,
                        16.0,
                        0.0,
                      ),
                      child: HelperPendingInvitesBanner(),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16.0,
                        2.0,
                        16.0,
                        2.0,
                      ),
                      child: IndexedStack(
                        index: _homeTabIndex,
                        sizing: StackFit.passthrough,
                        alignment: Alignment.topCenter,
                        children: [
                          _buildHomeSearchField(
                            key: const ValueKey<String>('home_search_lives'),
                            controller: _model.textController!,
                            focusNode: _model.textFieldFocusNode!,
                            hintText: 'Procurar vendedora...',
                            validator: _model.textControllerValidator
                                ?.asValidator(context),
                          ),
                          _buildHomeSearchField(
                            key: const ValueKey<String>('home_search_market'),
                            controller: _model.marketplaceSearchController!,
                            focusNode: _model.marketplaceSearchFocusNode!,
                            hintText: 'Procurar artigo...',
                            validator: _model
                                .marketplaceSearchControllerValidator
                                ?.asValidator(context),
                          ),
                        ],
                      ),
                    ),
                    Material(
                      color: FleaberColors.bgTint,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 36,
                            child: TabBar(
                              controller: _homeTabController,
                              labelColor: const Color(0xFF007782),
                              unselectedLabelColor: const Color(0xFF57636C),
                              indicatorColor: const Color(0xFF007782),
                              indicatorWeight: 2.5,
                              labelPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              labelStyle: GoogleFonts.inter(
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                              ),
                              unselectedLabelStyle: GoogleFonts.inter(
                                fontWeight: FontWeight.w500,
                                fontSize: 13.5,
                              ),
                              tabs: const [
                                Tab(text: 'Diretos'),
                                Tab(text: 'Marketplace'),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: Color(0xFFE8ECF0),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      // C10 B-F3 / P1-MKT-CARD-OPENS-GRAVADO: IndexedStack keeps
                      // both tabs alive (keepAlive live feed) but inactive tab
                      // must not receive pointers or a11y activation — otherwise
                      // Marketplace card taps can open a GRAVADO player.
                      child: IndexedStack(
                        index: _homeTabIndex,
                        children: [
                          ExcludeSemantics(
                            excluding: _homeTabIndex != 0,
                            child: IgnorePointer(
                              ignoring: _homeTabIndex != 0,
                              child: TickerMode(
                                enabled: _homeTabIndex == 0,
                                child: FleaberRefresh(
                                  onRefresh: _refreshLiveFeed,
                                  child: SingleChildScrollView(
                                    physics:
                                        const AlwaysScrollableScrollPhysics(
                                      parent: ClampingScrollPhysics(),
                                    ),
                                    child: Padding(
                                      padding:
                                          const EdgeInsetsDirectional.fromSTEB(
                                        16.0,
                                        4.0,
                                        16.0,
                                        16.0,
                                      ),
                                      // LM-01579: section titles («A decorrer
                                      // agora» / «Gravados») live inside
                                      // HomeLiveFeedGrid so GRAVADO is not
                                      // under the live-now header.
                                      // LM-01419: bottom pad + grid spacer clear nav.
                                      child: _buildLiveFeedSection(context),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          ExcludeSemantics(
                            excluding: _homeTabIndex != 1,
                            child: IgnorePointer(
                              ignoring: _homeTabIndex != 1,
                              child: TickerMode(
                                enabled: _homeTabIndex == 1,
                                child: _buildMarketplaceTab(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              Align(
                alignment: AlignmentDirectional(0.0, 1.0),
                child: Container(
                  width: double.infinity,
                  height: 80.0,
                  decoration: BoxDecoration(
                    color: FleaberColors.bgTint,
                    boxShadow: const [FleaberElevation.smNav],
                  ),
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(0.0, 0.0, 0.0, 8.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.max,
                      children: [
                        Expanded(
                          child: InkWell(
                            splashColor: Colors.transparent,
                            focusColor: Colors.transparent,
                            hoverColor: Colors.transparent,
                            highlightColor: Colors.transparent,
                            onTap: () async {
                              context.pushNamed(HomePageWidget.routeName);
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.home_rounded,
                                  color: Color(0xFF007782),
                                  size: 24.0,
                                ),
                                Text(
                                  'Início',
                                  style: FlutterFlowTheme.of(context)
                                      .labelSmall
                                      .override(
                                        font: GoogleFonts.inter(
                                          fontWeight: FontWeight.w500,
                                          fontStyle: FlutterFlowTheme.of(
                                                  context)
                                              .labelSmall
                                              .fontStyle,
                                        ),
                                        color: Color(0xFF007782),
                                        fontSize: 11.0,
                                        letterSpacing: 0.0,
                                        fontWeight: FontWeight.w500,
                                        fontStyle: FlutterFlowTheme.of(context)
                                            .labelSmall
                                            .fontStyle,
                                      ),
                                ),
                              ].divide(SizedBox(height: 4.0)),
                            ),
                          ),
                        ),
                        Expanded(
                          child: InkWell(
                            splashColor: Colors.transparent,
                            focusColor: Colors.transparent,
                            hoverColor: Colors.transparent,
                            highlightColor: Colors.transparent,
                            onTap: () async {
                              HubAccountRoutes.openMensagens(context);
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                ValueListenableBuilder<int>(
                                  valueListenable:
                                      notificationBadgeRefreshTick,
                                  builder: (context, _, __) {
                                    return FutureBuilder<
                                        List<ChatMessagesRow>>(
                                      future: _unreadMessagesFutureForTick(),
                                      builder: (context, msgSnapshot) {
                                        final hasUnread =
                                            (msgSnapshot.data ?? const [])
                                                .isNotEmpty;
                                        return Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            Icon(
                                              Icons.chat_bubble_outline,
                                              color: Color(0xFF57636C),
                                              size: 24.0,
                                            ),
                                            if (hasUnread)
                                              const Positioned(
                                                right: -2,
                                                top: -2,
                                                child: SizedBox(
                                                  width: 8,
                                                  height: 8,
                                                  child: DecoratedBox(
                                                    decoration: BoxDecoration(
                                                      color:
                                                          FleaberColors.danger,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        );
                                      },
                                    );
                                  },
                                ),
                                Text(
                                  'Mensagens',
                                  style: FlutterFlowTheme.of(context)
                                      .labelSmall
                                      .override(
                                        font: GoogleFonts.inter(
                                          fontWeight: FontWeight.w500,
                                          fontStyle: FlutterFlowTheme.of(
                                                  context)
                                              .labelSmall
                                              .fontStyle,
                                        ),
                                        color: Color(0xFF57636C),
                                        fontSize: 11.0,
                                        letterSpacing: 0.0,
                                        fontWeight: FontWeight.w500,
                                        fontStyle: FlutterFlowTheme.of(context)
                                            .labelSmall
                                            .fontStyle,
                                      ),
                                ),
                              ].divide(SizedBox(height: 4.0)),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Semantics(
                            identifier: 'home_fleaber_criar',
                            label: 'Fleaber criar',
                            button: true,
                            onTap: () async {
                              await _showCreateBottomSheet();
                            },
                            child: ExcludeSemantics(
                              child: InkWell(
                                splashColor: Colors.transparent,
                                focusColor: Colors.transparent,
                                hoverColor: Colors.transparent,
                                highlightColor: Colors.transparent,
                                onTap: () async {
                                  await _showCreateBottomSheet();
                                },
                                child: Column(
                                  mainAxisSize: MainAxisSize.max,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      width: 52.0,
                                      height: 52.0,
                                      decoration: BoxDecoration(
                                        color: Color(0xFF007782),
                                        shape: BoxShape.circle,
                                        boxShadow: const [
                                          FleaberElevation.mdFab,
                                        ],
                                      ),
                                      child: Icon(
                                        _homeTabIndex == 1
                                            ? Icons.photo_camera_rounded
                                            : Icons.videocam_rounded,
                                        color: Colors.white,
                                        size: 28.0,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: InkWell(
                            splashColor: Colors.transparent,
                            focusColor: Colors.transparent,
                            hoverColor: Colors.transparent,
                            highlightColor: Colors.transparent,
                            onTap: () async {
                              context.pushNamed(PerfilWidget.routeName);
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.person_outline,
                                  color: Color(0xFF57636C),
                                  size: 24.0,
                                ),
                                Text(
                                  'Perfil',
                                  style: FlutterFlowTheme.of(context)
                                      .labelSmall
                                      .override(
                                        font: GoogleFonts.inter(
                                          fontWeight: FontWeight.w500,
                                          fontStyle: FlutterFlowTheme.of(
                                                  context)
                                              .labelSmall
                                              .fontStyle,
                                        ),
                                        color: Color(0xFF57636C),
                                        fontSize: 11.0,
                                        letterSpacing: 0.0,
                                        fontWeight: FontWeight.w500,
                                        fontStyle: FlutterFlowTheme.of(context)
                                            .labelSmall
                                            .fontStyle,
                                      ),
                                ),
                              ].divide(SizedBox(height: 4.0)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }


  Widget _buildLiveFeedSection(BuildContext context) {
    return HomeLiveFeedGrid(
      key: _liveFeedGridKey,
      search: _model.textController.text.trim(),
      ratingLabelForSeller: _ratingLabelForSeller,
    );
  }
}

/// Garante um único [Future] por «versão» do feed (evita refetch a cada setState da Home).
class _HomeMarketplaceFutureHost extends StatefulWidget {
  const _HomeMarketplaceFutureHost({
    super.key,
    required this.loadRows,
    required this.builder,
  });

  final Future<List<ProductsRow>> Function() loadRows;
  final Widget Function(
    BuildContext context,
    AsyncSnapshot<List<ProductsRow>> snapshot,
  ) builder;

  @override
  State<_HomeMarketplaceFutureHost> createState() =>
      _HomeMarketplaceFutureHostState();
}

class _HomeMarketplaceFutureHostState extends State<_HomeMarketplaceFutureHost> {
  late final Future<List<ProductsRow>> _future = widget.loadRows();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ProductsRow>>(
      future: _future,
      builder: widget.builder,
    );
  }
}
