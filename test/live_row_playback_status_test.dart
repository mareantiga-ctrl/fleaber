import 'package:flutter_test/flutter_test.dart';
import 'package:fleaber/utils/live_row_playback_status.dart';

void main() {
  group('liveRowIsLiveNow / liveRowIsEnded', () {
    test('status live + is_active true → ao vivo', () {
      expect(
        liveRowIsLiveNow(status: 'live', isActive: true),
        isTrue,
      );
      expect(
        liveRowIsEnded(status: 'live', isActive: true),
        isFalse,
      );
    });

    test('status live + is_active false → gravação (não AO VIVO)', () {
      expect(
        liveRowIsLiveNow(status: 'live', isActive: false),
        isFalse,
      );
      expect(
        liveRowIsEnded(status: 'live', isActive: false),
        isTrue,
      );
    });

    test('status ended → gravação', () {
      expect(
        liveRowIsLiveNow(status: 'ended', isActive: false),
        isFalse,
      );
      expect(
        liveRowIsEnded(status: 'ended', isActive: true),
        isTrue,
      );
    });

    test('status cancelled → gravação', () {
      expect(
        liveRowIsLiveNow(status: 'cancelled', isActive: true),
        isFalse,
      );
      expect(
        liveRowIsEnded(status: 'cancelled', isActive: null),
        isTrue,
      );
    });
  });
}
