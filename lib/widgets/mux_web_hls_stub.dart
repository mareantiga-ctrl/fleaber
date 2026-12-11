import 'package:flutter/material.dart';

/// Stub — plataformas não-web.
Widget buildMuxWebHlsPlayer({
  required String url,
  required bool isRecording,
  required BoxFit fit,
  bool muxLandscapePlayback = false,
  bool hostActive = true,
  VoidCallback? onRetry,
}) {
  return const SizedBox.expand();
}

/// No-op on non-web (LM-01611).
void disarmAllMuxWebHlsPlatformViews() {}
