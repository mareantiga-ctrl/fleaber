import 'package:flutter_test/flutter_test.dart';
import 'package:fleaber/backend/supabase/database/tables/live_reservation_requests.dart';
import 'package:fleaber/utils/live_reservation_queue_service.dart';

void main() {
  group('ZIP247 bag cancel/dismiss invariants', () {
    LiveReservationRequestsRow row({
      required String status,
      String? notes,
      String? requestKind,
    }) {
      return LiveReservationRequestsRow({
        'id': '00000000-0000-0000-0000-000000000001',
        'status': status,
        'notes': notes,
        'request_kind': requestKind,
        'requested_qty': 1,
      });
    }

    test('unpaid guaranteed accepted is cancellable', () {
      expect(
        LiveReservationQueueService.buyerCanCancelBagReservation(
          status: 'accepted',
          requestKind: 'guaranteed',
        ),
        isTrue,
      );
    });

    test('approval pending is cancellable', () {
      expect(
        LiveReservationQueueService.buyerCanCancelBagReservation(
          status: 'pending',
          requestKind: 'approval_pending',
        ),
        isTrue,
      );
    });

    test('converted (paid) is NOT cancellable from bag', () {
      expect(
        LiveReservationQueueService.buyerCanCancelBagReservation(
          status: 'converted',
          requestKind: 'guaranteed',
        ),
        isFalse,
      );
    });

    test('expired is dismissable without cancel', () {
      expect(
        LiveReservationQueueService.buyerCanCancelBagReservation(
          status: 'expired',
        ),
        isFalse,
      );
      expect(
        LiveReservationQueueService.buyerCanDismissTerminalBagReservation(
          status: 'expired',
        ),
        isTrue,
      );
    });

    test('dismissed row is hidden (treated cancelled + dismissed)', () {
      expect(
        LiveReservationQueueService.isBagDismissed(notes: 'bag_dismissed'),
        isTrue,
      );
      expect(
        LiveReservationQueueService.buyerCanDismissTerminalBagReservation(
          status: 'expired',
          notes: 'x | bag_dismissed',
        ),
        isFalse,
      );
    });

    test('row helper shapes', () {
      final r = row(status: 'accepted', requestKind: 'guaranteed');
      expect(r.requestKindOrDefault, 'guaranteed');
      expect(r.status, 'accepted');
    });

    test('bag_hold_none pending is cancellable (empty-bag eligible)', () {
      expect(
        LiveReservationQueueService.buyerCanCancelBagReservation(
          status: 'pending',
          requestKind: 'bag_hold_none',
        ),
        isTrue,
      );
    });

    test('rejected without dismiss is dismissable', () {
      expect(
        LiveReservationQueueService.buyerCanDismissTerminalBagReservation(
          status: 'rejected',
          notes: 'seller_refused',
        ),
        isTrue,
      );
    });
  });
}
