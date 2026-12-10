import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '/utils/mux_urls.dart';

final Set<String> _registeredMuxWebViews = <String>{};
bool _muxPlayerScriptRequested = false;

/// Chrome/Edge no desktop não tocam HLS nativo — Mux Player no DOM do Hub.
///
/// Mission 317 / LM-01592 reopen: `player.mux.com` iframe letterboxes the asset
/// inside an already-correct 9:16 Flutter stage (Owner tiny centered inset ~
/// 10–15% of the black column). Native uses [FittedBox]+[BoxFit.cover]; web
/// must mirror that via `--media-object-fit` on `<mux-player>` — the cross-
/// origin iframe cannot take that CSS.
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

  _ensureMuxPlayerScript();

  final streamType = isRecording ? 'on-demand' : 'live';
  // Gravado: UI Mux + cliques. Live: overlay Flutter por cima.
  final interactive = isRecording;
  final objectFit = switch (fit) {
    BoxFit.contain || BoxFit.scaleDown || BoxFit.fitWidth => 'contain',
    BoxFit.fill => 'fill',
    _ => 'cover',
  };
  // Include fit in viewType so factory CSS matches the call site.
  // muxLandscapePlayback reserved for viewType stability / future rotate.
  final viewType =
      'fleaber-muxplayer-$playbackId-$streamType-i${interactive ? 1 : 0}'
      '-f$objectFit-l${muxLandscapePlayback ? 1 : 0}';

  if (!_registeredMuxWebViews.contains(viewType)) {
    _registeredMuxWebViews.add(viewType);
    // ignore: undefined_prefixed_name
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int viewId) {
      // Root must declare width/height — Flutter web no longer sizes platform
      // view contents for us (html-slots migration).
      final root = web.HTMLDivElement()
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.position = 'relative'
        ..style.overflow = 'hidden'
        ..style.backgroundColor = '#000000'
        ..style.margin = '0'
        ..style.padding = '0';

      final player = web.document.createElement('mux-player') as web.HTMLElement
        ..setAttribute('playback-id', playbackId)
        ..setAttribute('stream-type', streamType)
        ..setAttribute('autoplay', '')
        ..setAttribute('muted', '')
        ..setAttribute('playsinline', '')
        ..setAttribute('prefer-playback', 'mse');

      if (!interactive) {
        // Live: Flutter chrome owns gestures; hide Mux skin.
        player.setAttribute('nohotkeys', '');
        player.style.setProperty('--controls', 'none');
        player.style.pointerEvents = 'none';
      }

      player.style
        ..setProperty('width', '100%')
        ..setProperty('height', '100%')
        ..setProperty('max-width', '100%')
        ..setProperty('max-height', '100%')
        ..setProperty('display', 'block')
        ..setProperty('position', 'absolute')
        ..setProperty('inset', '0')
        ..setProperty('background', '#000')
        ..setProperty('--media-object-fit', objectFit)
        ..setProperty('--media-object-position', 'center');

      root.append(player);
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

void _ensureMuxPlayerScript() {
  if (_muxPlayerScriptRequested) return;
  _muxPlayerScriptRequested = true;
  final existing = web.document.querySelector('script[data-fleaber-mux-player]');
  if (existing != null) return;
  try {
    if (web.window.customElements.get('mux-player') != null) return;
  } catch (_) {
    // customElements may be unavailable in some embeds — still inject script.
  }

  final script = web.HTMLScriptElement()
    ..src = 'https://cdn.jsdelivr.net/npm/@mux/mux-player@3'
    ..setAttribute('defer', '')
    ..setAttribute('data-fleaber-mux-player', '1');
  web.document.head?.append(script);
}
