import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '/utils/mux_urls.dart';

final Set<String> _registeredMuxWebViews = <String>{};

/// Chrome/Edge no desktop — Mux `player.mux.com` iframe (H03 / `afecd7f` proven play).
///
/// Mission 317 E07 after E06 FAIL: first-party `<video>` + Mux static MP4 left a
/// **beige empty tiny** stage for Owner GRAVADO. PROD probe on the Owner VOD
/// (`Imbtc9tc…`): `/high.mp4` (and medium/low) **404**; `.m3u8` 200; player.mux.com
/// **200**. MP4-first never got frames; HLS/fallback did not recover → empty
/// `<video>` surface (beige) instead of the iframe that played at E01/E05.
///
/// Cover without mux-player (#72 broke play): keep proven iframe, crop Mux
/// contain/letterbox with CSS `transform: scale` inside `overflow: hidden`
/// (Owner tiny class ~contentH≪stageH). Native still uses [FittedBox]+cover.
///
/// Gravado: Mux controls + pointer-events (H03 unmute). Live: pointer-events none.
Widget buildMuxWebHlsPlayer({
  required String url,
  required bool isRecording,
  required BoxFit fit,
  bool muxLandscapePlayback = false,
  VoidCallback? onRetry,
}) {
  final playbackId = MuxUrls.playbackIdFromStreamUrl(url)?.trim() ?? '';
  if (playbackId.isEmpty) {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: TextButton(
          onPressed: onRetry,
          child: const Text('Sinal indisponível · Tentar outra vez'),
        ),
      ),
    );
  }

  final streamType = isRecording ? 'on-demand' : 'live';
  final interactive = isRecording;
  final muted = true;
  final controls = interactive;
  final pointerEvents = interactive ? 'auto' : 'none';
  final wantCover = switch (fit) {
    BoxFit.contain || BoxFit.scaleDown || BoxFit.fitWidth => false,
    _ => true,
  };
  // Landscape streams need a larger scale to cover 9:16; portrait-ish Mux
  // letterbox (Owner tiny) still needs a mild crop. Scale keeps play on iframe.
  final coverScale = !wantCover
      ? 1.0
      : (muxLandscapePlayback ? 1.7778 : 1.55);
  final viewType =
      'fleaber-mux-$playbackId-$streamType-i${interactive ? 1 : 0}'
      '-m1-c${controls ? 1 : 0}-cov${wantCover ? 1 : 0}'
      '-s${coverScale.toStringAsFixed(2)}-l${muxLandscapePlayback ? 1 : 0}';

  if (!_registeredMuxWebViews.contains(viewType)) {
    _registeredMuxWebViews.add(viewType);
    // ignore: undefined_prefixed_name
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int viewId) {
      final root = web.HTMLDivElement()
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.position = 'relative'
        ..style.overflow = 'hidden'
        ..style.backgroundColor = '#000000'
        ..style.margin = '0'
        ..style.padding = '0';

      final iframe = web.HTMLIFrameElement()
        ..src =
            'https://player.mux.com/$playbackId?stream_type=$streamType&autoplay=true&muted=$muted&playsinline=true&controls=$controls'
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.position = 'absolute'
        ..style.inset = '0'
        ..style.pointerEvents = pointerEvents
        ..allow = 'autoplay; fullscreen; encrypted-media; picture-in-picture'
        ..setAttribute('allowfullscreen', 'true');

      if (coverScale > 1.001) {
        iframe.style
          ..setProperty('transform', 'scale($coverScale)')
          ..setProperty('transform-origin', 'center center');
      }

      root.append(iframe);
      return root;
    });
  }

  return SizedBox.expand(
    child: ColoredBox(
      color: Colors.black,
      child: HtmlElementView(viewType: viewType),
    ),
  );
}
