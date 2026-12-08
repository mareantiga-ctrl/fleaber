import 'package:flutter/material.dart';

/// Host neutro — liga camada embed (ex. FleaHub) ao saco real do live player.
abstract final class LiveEmbedHost {
  static Future<void> Function()? _openBag;
  static String? _focusReservationRequestId;
  static final List<VoidCallback> _bagListeners = <VoidCallback>[];

  static void registerOpenBag(Future<void> Function() openBag) {
    _openBag = openBag;
  }

  static void unregisterOpenBag(Future<void> Function() openBag) {
    if (identical(_openBag, openBag)) {
      _openBag = null;
    }
  }

  static bool get hasOpenBag => _openBag != null;

  /// OWN-E86-LIVE-BAG-SUMMARY-STALE (Hub): layout/rail refresh when player
  /// bag rows change (reserve / realtime / poll) without opening the sheet.
  static void addBagChangedListener(VoidCallback listener) {
    if (!_bagListeners.contains(listener)) {
      _bagListeners.add(listener);
    }
  }

  static void removeBagChangedListener(VoidCallback listener) {
    _bagListeners.remove(listener);
  }

  static void notifyBagChanged() {
    for (final cb in List<VoidCallback>.of(_bagListeners)) {
      cb();
    }
  }

  /// Consumido pelo player ao abrir o saco (scroll/highlight Hub).
  static String? takeFocusReservationRequestId() {
    final id = _focusReservationRequestId;
    _focusReservationRequestId = null;
    return id;
  }

  static Future<void> openBag(
    BuildContext context, {
    String? focusReservationRequestId,
  }) async {
    final open = _openBag;
    if (open == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Abre o saco pelo ícone na barra lateral da live.'),
          ),
        );
      }
      return;
    }
    _focusReservationRequestId = focusReservationRequestId;
    try {
      await open();
    } finally {
      _focusReservationRequestId = null;
    }
  }
}
