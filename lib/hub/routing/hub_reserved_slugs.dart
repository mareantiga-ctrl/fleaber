/// Primeiro segmento de URL que **nunca** é handle Hub.
///
/// Defesa em profundidade além das rotas estáticas GoRouter (R29).
/// Espelha `reserved_handles` (reason=route) + rotas Flutter actuais.
class HubReservedSlugs {
  HubReservedSlugs._();

  /// Rotas App/registo — primeiro segmento após `/`.
  static const appStaticFirstSegments = {
    'login',
    'registo',
    'homePage',
    'stripe-success',
    'stripe-cancel',
    'g',
    'u',
    'direto',
    'opinioes',
    'perfilVendedor',
    'perfilVendedorCopy',
    'fleaberLivePlayer',
    'listaConversas',
    'chatPage',
    'h10MensagensCatalog',
    'h10MensagensDemo',
    'perfil',
    'contaDefinicoes',
    'descontosConjuntos',
    'criarConjunto',
    'verConjunto',
    'favoritos',
    'legalHub',
    'fleahub',
    'hub-dev',
    'legalDocument',
    'minhasEncomendas',
    'encomendas',
    'orders',
    'bag',
    'saco',
    'carteira',
    'diretos',
    'diretos-web',
    'diretosweb',
    'en',
    'wallet',
    'modoFerias',
    'gestaoReferencias',
    'equipaColaboradores',
    'acessoColaborador',
    'conviteColaborador',
    'maestroShowCreateSheet',
    'maestroAutologin',
    'maestroSellerStudio',
    'helperLiveOps',
    'operacoesLive',
    'resultadosLive',
    'admin',
    'live-director',
    'liveDirector',
    'livesWebDashboard',
    'sellerProductForm',
    'productDetails',
    'criarDirecto',
    'prepararDirecto',
    'liveStreamVendor',
    'esqueciSenha',
    'forgotPassword',
    'auth-callback',
  };

  /// Reservados BD (`reserved_handles`) — não usar como handle.
  static const dbReservedHandles = {
    'fleaber',
    'fleaberpt',
    'oficial',
    'suporte',
    'support',
    'admin',
    'api',
    'www',
    'app',
    'hub',
    'fleahub',
    'live',
    'shop',
    'reviews',
    'marketplace',
    'encomendas',
    'orders',
    'bag',
    'saco',
    'carteira',
    'diretos',
    'diretos-web',
    'diretosweb',
    'en',
    'wallet',
    'signup',
    'auth',
    'stripe',
    'mux',
    'arena',
    'minhas-reservas',
    'mensagens',
    'conta',
    'perfil',
    'home',
    'help',
    'ajuda',
    'mod',
    'staff',
    'test',
    'staging',
    'dev',
    'root',
    'system',
  };

  static bool blocksHubHandle(String rawHandle) {
    final h = rawHandle.trim().toLowerCase();
    if (h.isEmpty) return true;
    if (dbReservedHandles.contains(h)) return true;
    // App static routes are often camelCase (`homePage`, `listaConversas`).
    // Membership must be case-insensitive — lowercasing alone missed them and
    // isFleaHubReturnPath treated App requireAuth memory as Hub (314 bake block).
    if (_appStaticContainsInsensitive(h)) return true;
    final camel = _toCamelCase(h);
    if (camel != h && _appStaticContainsInsensitive(camel)) return true;
    return false;
  }

  static bool _appStaticContainsInsensitive(String candidate) {
    final c = candidate.toLowerCase();
    for (final s in appStaticFirstSegments) {
      if (s.toLowerCase() == c) return true;
    }
    return false;
  }

  static String _toCamelCase(String slug) {
    final parts = slug.split('-').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return slug;
    return parts.first +
        parts.skip(1).map((p) {
          if (p.isEmpty) return '';
          return p[0].toUpperCase() + p.substring(1);
        }).join();
  }
}
