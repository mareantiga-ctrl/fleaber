import 'package:fleaber/backend/supabase/database/tables/live_items.dart';
import 'package:fleaber/utils/live_catalog_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveAllowedMarketplaceProductIds', () {
    LiveItemsRow item({
      required String productId,
      String kind = 'marketplace_product',
    }) {
      return LiveItemsRow({
        'id': 'li-$productId',
        'live_id': 'live-1',
        'product_id': productId,
        'item_kind': kind,
        'ref_code': 'R-$productId',
      });
    }

    test('prefers prep selected prefs', () async {
      final ids = await LiveCatalogSync.resolveAllowedMarketplaceProductIds(
        sellerId: 's1',
        liveId: 'live-1',
        existing: [item(productId: 'on-live')],
        readPrepSelected: () async => {'from-prep'},
        findDraftLiveId: (_) async => 'draft-1',
        productIdsOnLive: (_) async => {'from-draft'},
      );
      expect(ids, {'from-prep'});
    });

    test('falls back to draft when prefs empty', () async {
      final ids = await LiveCatalogSync.resolveAllowedMarketplaceProductIds(
        sellerId: 's1',
        liveId: 'live-1',
        existing: [item(productId: 'on-live')],
        readPrepSelected: () async => {},
        findDraftLiveId: (_) async => 'draft-1',
        productIdsOnLive: (id) async =>
            id == 'draft-1' ? {'from-draft'} : {'on-live'},
      );
      expect(ids, {'from-draft'});
    });

    test('after migrate: preserves product ids already on target live', () async {
      final ids = await LiveCatalogSync.resolveAllowedMarketplaceProductIds(
        sellerId: 's1',
        liveId: 'live-1',
        existing: [item(productId: 'migrated-a'), item(productId: 'migrated-b')],
        readPrepSelected: () async => {},
        findDraftLiveId: (_) async => null,
        productIdsOnLive: (id) async =>
            id == 'live-1' ? {'migrated-a', 'migrated-b'} : {},
      );
      expect(ids, {'migrated-a', 'migrated-b'});
    });

    test('empty prep + empty live → empty allow-list (prune residual)', () async {
      final ids = await LiveCatalogSync.resolveAllowedMarketplaceProductIds(
        sellerId: 's1',
        liveId: 'live-1',
        existing: const [],
        readPrepSelected: () async => {},
        findDraftLiveId: (_) async => null,
        productIdsOnLive: (_) async => {},
      );
      expect(ids, isEmpty);
    });
  });

  group('shouldPruneMarketplaceProduct', () {
    test('empty allow-list prunes marketplace', () {
      expect(
        LiveCatalogSync.shouldPruneMarketplaceProduct(
          productId: 'p1',
          allowedProductIds: {},
          availableForLive: true,
        ),
        isTrue,
      );
    });

    test('non-empty allow-list keeps selected', () {
      expect(
        LiveCatalogSync.shouldPruneMarketplaceProduct(
          productId: 'p1',
          allowedProductIds: {'p1'},
          availableForLive: false,
        ),
        isFalse,
      );
    });
  });
}
