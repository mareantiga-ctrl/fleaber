import 'package:flutter/foundation.dart';

import '/backend/supabase/supabase.dart';

/// Política de indexação Hub — staging sempre noindex; produção só `fleaber.pt` + Supabase prod.
abstract final class HubSeoPolicy {
  /// Host canónico Hub produção (sem scheme).
  static const productionHosts = {'fleaber.pt', 'www.fleaber.pt'};

  /// Forbidden Supabase TEST ref — keep named so SEO never indexes if miswired.
  static const forbiddenTestSupabaseProjectRef = 'fxdknzrqjenzqcvnwqqq';

  /// Historical alias (Mission 310.2: TEST isolated; do not use as default).
  @Deprecated('Use forbiddenTestSupabaseProjectRef')
  static const stagingSupabaseProjectRef = forbiddenTestSupabaseProjectRef;

  static bool isProductionHubHost(String host) {
    final h = host.trim().toLowerCase();
    if (h.isEmpty) return false;
    return productionHosts.contains(h);
  }

  static bool isLocalDevHost(String host) {
    final h = host.trim().toLowerCase();
    return h == 'localhost' ||
        h == '127.0.0.1' ||
        h.endsWith('.localhost') ||
        h.contains('ngrok') ||
        h.startsWith('192.168.');
  }

  static bool isForbiddenTestSupabaseProject([String? supabaseUrl]) {
    final url = (supabaseUrl ?? SupaFlow.supabaseUrl).toLowerCase();
    return url.contains(forbiddenTestSupabaseProjectRef);
  }

  @Deprecated('Use isForbiddenTestSupabaseProject')
  static bool isStagingSupabaseProject([String? supabaseUrl]) =>
      isForbiddenTestSupabaseProject(supabaseUrl);

  /// `index,follow` só quando **ambos**: host produção **e** backend ≠ TEST.
  static bool allowHubIndexing({String? host, String? supabaseUrl}) {
    if (!kIsWeb) return false;
    final resolvedHost = (host ?? _currentHost()).toLowerCase();
    if (!isProductionHubHost(resolvedHost)) return false;
    if (isForbiddenTestSupabaseProject(supabaseUrl)) return false;
    return true;
  }

  static String robotsDirective({required bool indexable}) {
    return indexable ? 'index,follow,max-image-preview:large' : 'noindex,nofollow';
  }

  static String _currentHost() {
    if (!kIsWeb) return '';
    return Uri.base.host;
  }
}
