import 'package:flutter/material.dart';

/// Stub — plataformas não-web.
Widget buildMuxWebHlsPlayer({
  required String url,
  required bool isRecording,
  required BoxFit fit,
  bool muxLandscapePlayback = false,
  VoidCallback? onRetry,
}) {
  return const SizedBox.expand();
}

/// No-op on non-web (LM-01611 leave/login disarm).
void disarmAllMuxWebHlsPlatformViews() {}

/// No-op on non-web (LM-01610 continue-watching pause).
void pauseAllMuxWebHlsPlatformViews() {}
