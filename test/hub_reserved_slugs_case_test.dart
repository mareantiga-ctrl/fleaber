import 'package:flutter_test/flutter_test.dart';
import 'package:fleaber/hub/routing/hub_reserved_slugs.dart';

/// 314 bake blocker: camelCase App routes must block Hub-handle classification.
void main() {
  test('blocksHubHandle is case-insensitive for App static segments', () {
    expect(HubReservedSlugs.blocksHubHandle('homePage'), isTrue);
    expect(HubReservedSlugs.blocksHubHandle('homepage'), isTrue);
    expect(HubReservedSlugs.blocksHubHandle('HOMEPAGE'), isTrue);
    expect(HubReservedSlugs.blocksHubHandle('listaConversas'), isTrue);
    expect(HubReservedSlugs.blocksHubHandle('listaconversas'), isTrue);
    expect(HubReservedSlugs.blocksHubHandle('stripe-success'), isTrue);
    expect(HubReservedSlugs.blocksHubHandle('perfil'), isTrue);
  });

  test('real seller handles are not blocked', () {
    expect(HubReservedSlugs.blocksHubHandle('seller-handle'), isFalse);
    expect(HubReservedSlugs.blocksHubHandle('qa-loja-276'), isFalse);
  });
}
