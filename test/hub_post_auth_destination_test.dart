import 'package:flutter_test/flutter_test.dart';
import 'package:fleaber/hub/hub_actions.dart';
import 'package:fleaber/hub/routing/hub_route_paths.dart';

/// AC-0003 / LM-00505 · LM-00507 — App login must not inherit stale Hub memory.
void main() {
  group('HubActions.pickPostAuthDestination', () {
    test('App bare login ignores stale /fleahub memory', () {
      final dest = HubActions.pickPostAuthDestination(
        memoryRedirect: HubRoutePaths.landing,
        isWeb: false,
      );
      expect(dest, isNull);
    });

    test('App bare login ignores stale Hub profile memory', () {
      final dest = HubActions.pickPostAuthDestination(
        memoryRedirect: '/seller-handle',
        isWeb: false,
      );
      expect(dest, isNull);
    });

    test('App honors explicit Hub returnTo query', () {
      final dest = HubActions.pickPostAuthDestination(
        queryReturnTo: HubRoutePaths.landing,
        memoryRedirect: '/homePage',
        isWeb: false,
      );
      expect(dest, HubRoutePaths.landing);
    });

    test('App preserves non-Hub memory (requireAuth / Stripe)', () {
      expect(
        HubActions.pickPostAuthDestination(
          memoryRedirect: '/homePage',
          isWeb: false,
        ),
        '/homePage',
      );
      expect(
        HubActions.pickPostAuthDestination(
          memoryRedirect: '/stripe-success?session_id=cs_test',
          isWeb: false,
        ),
        '/stripe-success?session_id=cs_test',
      );
      expect(
        HubActions.pickPostAuthDestination(
          memoryRedirect: '/perfil?secao=encomendas',
          isWeb: false,
        ),
        '/perfil?secao=encomendas',
      );
    });

    test('Web may honor Hub memory without query', () {
      final dest = HubActions.pickPostAuthDestination(
        memoryRedirect: HubRoutePaths.landing,
        isWeb: true,
      );
      expect(dest, HubRoutePaths.landing);
    });

    test('captured wins over query and memory', () {
      final dest = HubActions.pickPostAuthDestination(
        captured: '/listaConversas',
        queryReturnTo: HubRoutePaths.landing,
        memoryRedirect: '/homePage',
        isWeb: false,
      );
      expect(dest, '/listaConversas');
    });
  });

  group('HubActions.isFleaHubReturnPath', () {
    test('landing and explore tabs', () {
      expect(HubActions.isFleaHubReturnPath('/fleahub'), isTrue);
      expect(
        HubActions.isFleaHubReturnPath('/fleahub?tab=diretos'),
        isTrue,
      );
    });

    test('seller Hub handle is Hub', () {
      expect(HubActions.isFleaHubReturnPath('/seller-handle'), isTrue);
      expect(HubActions.isFleaHubReturnPath('/seller-handle/live'), isTrue);
    });

    test('App camelCase routes are not Hub handles', () {
      expect(HubActions.isFleaHubReturnPath('/homePage'), isFalse);
      expect(HubActions.isFleaHubReturnPath('/listaConversas'), isFalse);
      expect(HubActions.isFleaHubReturnPath('/contaDefinicoes'), isFalse);
      expect(HubActions.isFleaHubReturnPath('/fleaberLivePlayer'), isFalse);
    });

    test('App lowercase + Stripe routes are not Hub handles', () {
      expect(HubActions.isFleaHubReturnPath('/perfil'), isFalse);
      expect(HubActions.isFleaHubReturnPath('/perfil?secao=encomendas'), isFalse);
      expect(HubActions.isFleaHubReturnPath('/login'), isFalse);
      expect(HubActions.isFleaHubReturnPath('/stripe-success'), isFalse);
      expect(HubActions.isFleaHubReturnPath('/stripe-cancel'), isFalse);
    });
  });
}
