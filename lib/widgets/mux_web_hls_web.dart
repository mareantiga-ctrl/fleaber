import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '/utils/mux_urls.dart';

final Set<String> _registeredMuxWebViews = <String>{};

/// Chrome/Edge no desktop não tocam HLS nativo — usa o player Mux (iframe).
///
/// Mission 317 / LM-01592 hotfix after PR #72: in-DOM `<mux-player>` + cover
/// CSS left GRAVADO black with spinner (no image/sound). Prefer controllable
/// play+cover when proven; until then restore the pre-#72 `player.mux.com`
/// iframe that played. Cross-origin iframe cannot take `object-fit: cover`
/// safely — cover deferred; layout stage (exact 9:16 + light Scaffold) stays.
///
/// Gravado (`isRecording`): controlos Mux + pointer-events activos — o browser
/// bloqueia autoplay com som (`muted=false`), e com `pointer-events: none` o
/// botão Play do Mux ficava inacessível (regressão H03).
///
/// Directo ao vivo: `pointer-events: none` para o chat/botões Flutter por cima
/// continuarem a receber toques; começa em mute para o autoplay ser permitido.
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
  // Gravado: UI Mux + cliques. Live: overlay Flutter por cima.
  final interactive = isRecording;
  final muted = true; // autoplay policy — unmute via controlos Mux no gravado
  final controls = interactive;
  final pointerEvents = interactive ? 'auto' : 'none';
  // fit / muxLandscapePlayback reserved for viewType stability + future
  // controllable cover path (native FittedBox already honors BoxFit.cover).
  final fitKey = switch (fit) {
    BoxFit.contain || BoxFit.scaleDown || BoxFit.fitWidth => 'contain',
    BoxFit.fill => 'fill',
    _ => 'cover',
  };
  final viewType =
      'fleaber-mux-$playbackId-$streamType-i${interactive ? 1 : 0}'
      '-m1-c${controls ? 1 : 0}-f$fitKey-l${muxLandscapePlayback ? 1 : 0}';

  if (!_registeredMuxWebViews.contains(viewType)) {
    _registeredMuxWebViews.add(viewType);
    // ignore: undefined_prefixed_name
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int viewId) {
      // Root sizes the platform view (html-slots); iframe fills it.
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

      // fit is intentionally not applied: player.mux.com is cross-origin and
      // defaults to contain/letterbox. Cover only when a first-party <video>
      // path is proven to play on Hub Chrome/Edge.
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
