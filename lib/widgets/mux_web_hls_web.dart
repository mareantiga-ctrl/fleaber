import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '/utils/mux_urls.dart';

final Set<String> _registeredMuxWebViews = <String>{};
Completer<bool>? _hlsScriptCompleter;

/// LM-01611 only — track roots so leave/login can disarm leaked platform views.
/// Does **not** change cover/fill/playback (Owner HARD / potato / E06 tip_74).
final Map<int, web.HTMLElement> _muxWebRootsByViewId = <int, web.HTMLElement>{};

/// Disarm pointer-events + pause media on tracked Mux web roots.
/// Call when leaving GRAVADO / opening login — never alters the fill path.
void disarmAllMuxWebHlsPlatformViews() {
  for (final root in _muxWebRootsByViewId.values.toList()) {
    _disarmMuxWebRoot(root, blankIframe: true);
  }
  // Belt: any marked roots still in DOM (registry can outlive Flutter host).
  final marked = web.document.querySelectorAll('[data-fleaber-muxvid]');
  for (var i = 0; i < marked.length; i++) {
    final el = marked.item(i);
    if (el is web.HTMLElement) {
      _disarmMuxWebRoot(el, blankIframe: true);
    }
  }
}

/// LM-01610: pause GRAVADO without destroying the cover mount when possible.
/// First-party `<video>` → pause; iframe fallback → blank (remount on Continuar).
void pauseAllMuxWebHlsPlatformViews() {
  for (final root in _muxWebRootsByViewId.values.toList()) {
    _disarmMuxWebRoot(root, blankIframe: true);
  }
}

void _disarmMuxWebRoot(web.HTMLElement root, {required bool blankIframe}) {
  root.style.pointerEvents = 'none';
  web.Element? child = root.firstElementChild;
  while (child != null) {
    final next = child.nextElementSibling;
    final tag = child.tagName.toLowerCase();
    if (tag == 'video') {
      final video = child as web.HTMLVideoElement;
      video.style.pointerEvents = 'none';
      try {
        video.pause();
      } catch (_) {}
    } else if (tag == 'iframe') {
      final iframe = child as web.HTMLIFrameElement;
      iframe.style.pointerEvents = 'none';
      if (blankIframe) {
        iframe.src = 'about:blank';
      }
    }
    child = next;
  }
}

/// Chrome/Edge no desktop não tocam HLS nativo sem MSE.
///
/// Mission 317 / LM-01592 (Owner correction 2026-12-10): GRAVADO plays with
/// image+sound but letterboxes inside the 9:16 stage (`player.mux.com` iframe
/// ignores [BoxFit]). Native uses [FittedBox]+[BoxFit.cover].
///
/// Cover path (historically required; #72 mux-player broke play — do not
/// resurrect): first-party `<video>` with `object-fit` honoring [fit].
/// - Gravado: Mux static MP4 first (no custom-element CDN).
/// - Else / live: hls.js MSE (or Safari native HLS).
/// - Media error → proven `player.mux.com` iframe (play kept; letterbox only
///   as last resort).
///
/// Gravado (`isRecording`): controlos nativos + pointer-events activos — o
/// browser bloqueia autoplay com som; sem controlos o unmute fica inacessível
/// (contrato H03).
///
/// Directo ao vivo: `pointer-events: none` para o chrome Flutter por cima.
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

  final interactive = isRecording;
  final controls = interactive;
  final pointerEvents = interactive ? 'auto' : 'none';
  final objectFit = switch (fit) {
    BoxFit.contain || BoxFit.scaleDown || BoxFit.fitWidth => 'contain',
    BoxFit.fill => 'fill',
    _ => 'cover',
  };
  // muxLandscapePlayback reserved for viewType stability (native RotatedBox).
  final viewType =
      'fleaber-muxvid-$playbackId-r${isRecording ? 1 : 0}'
      '-c${controls ? 1 : 0}-f$objectFit-l${muxLandscapePlayback ? 1 : 0}';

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
      // LM-01611 tracking only — playback/cover attributes unchanged from tip_74.
      root.setAttribute('data-fleaber-muxvid', playbackId);
      _muxWebRootsByViewId[viewId] = root;

      final hlsUrl = MuxUrls.playbackHls(playbackId, live: !isRecording);
      final mp4Url = 'https://stream.mux.com/$playbackId/high.mp4';

      void mountIframeFallback() {
        while (root.firstChild != null) {
          root.removeChild(root.firstChild!);
        }
        final streamType = isRecording ? 'on-demand' : 'live';
        final iframe = web.HTMLIFrameElement()
          // LM-01610: loop=false — GRAVADO must not restart (Mux cost). Cover/fill untouched.
          ..src =
              'https://player.mux.com/$playbackId?stream_type=$streamType&autoplay=true&muted=true&playsinline=true&controls=$controls&loop=false'
          ..style.border = 'none'
          ..style.width = '100%'
          ..style.height = '100%'
          ..style.position = 'absolute'
          ..style.inset = '0'
          ..style.pointerEvents = pointerEvents
          ..allow =
              'autoplay; fullscreen; encrypted-media; picture-in-picture'
          ..setAttribute('allowfullscreen', 'true');
        root.append(iframe);
      }

      web.HTMLVideoElement makeVideo() {
        final video = web.HTMLVideoElement()
          ..autoplay = true
          ..muted = true
          ..controls = controls
          ..loop = false // LM-01610 — never infinite VOD
          ..preload = 'auto'
          ..setAttribute('playsinline', 'true')
          ..setAttribute('webkit-playsinline', 'true')
          ..setAttribute('crossorigin', 'anonymous');
        video.style
          ..setProperty('border', 'none')
          ..setProperty('width', '100%')
          ..setProperty('height', '100%')
          ..setProperty('max-width', '100%')
          ..setProperty('max-height', '100%')
          ..setProperty('object-fit', objectFit)
          ..setProperty('object-position', 'center')
          ..setProperty('background', '#000')
          ..setProperty('display', 'block')
          ..setProperty('position', 'absolute')
          ..setProperty('inset', '0')
          ..setProperty('pointer-events', pointerEvents)
          ..setProperty('margin', '0')
          ..setProperty('padding', '0');
        // LM-01610: onEnded must not restart — stay paused at end.
        video.addEventListener(
          'ended',
          ((web.Event _) {
            try {
              video.pause();
            } catch (_) {}
          }).toJS,
        );
        return video;
      }

      Future<void> attachHls(web.HTMLVideoElement video) async {
        final native =
            video.canPlayType('application/vnd.apple.mpegurl').isNotEmpty;
        if (native) {
          video.src = hlsUrl;
          unawaited(video.play().toDart.catchError((_) => null));
          return;
        }
        final loaded = await _ensureHlsScript();
        if (!loaded || !globalContext.has('Hls')) {
          mountIframeFallback();
          return;
        }
        final ctor = globalContext.getProperty('Hls'.toJS);
        if (ctor == null) {
          mountIframeFallback();
          return;
        }
        final supported =
            (ctor as JSObject).callMethod('isSupported'.toJS).dartify() ==
                true;
        if (!supported) {
          mountIframeFallback();
          return;
        }
        final hls = (ctor as JSFunction).callAsConstructor();
        hls.callMethod('loadSource'.toJS, hlsUrl.toJS);
        hls.callMethod('attachMedia'.toJS, video);
        hls.callMethod(
          'on'.toJS,
          'hlsError'.toJS,
          ((JSAny _event, JSAny data) {
            final fatal = (data as JSObject)
                    .getProperty('fatal'.toJS)
                    ?.dartify() ==
                true;
            if (fatal) {
              try {
                hls.callMethod('destroy'.toJS);
              } catch (_) {}
              mountIframeFallback();
            }
          }).toJS,
        );
        unawaited(video.play().toDart.catchError((_) => null));
      }

      Future<void> startPlayback() async {
        final video = makeVideo();
        root.append(video);

        var settled = false;
        void succeed() {
          settled = true;
        }

        void failToNext(Future<void> Function() next) {
          if (settled) return;
          settled = true;
          video.remove();
          unawaited(next());
        }

        if (isRecording) {
          // Static MP4 — first-party cover without hls.js / mux-player.
          late final JSFunction onMp4Error;
          late final JSFunction onMp4Ready;
          onMp4Ready = ((web.Event _) {
            video.removeEventListener('error', onMp4Error);
            video.removeEventListener('loadeddata', onMp4Ready);
            succeed();
          }).toJS;
          onMp4Error = ((web.Event _) {
            video.removeEventListener('error', onMp4Error);
            video.removeEventListener('loadeddata', onMp4Ready);
            failToNext(() async {
              final v2 = makeVideo();
              root.append(v2);
              late final JSFunction onHlsError;
              onHlsError = ((web.Event _) {
                v2.removeEventListener('error', onHlsError);
                mountIframeFallback();
              }).toJS;
              v2.addEventListener('error', onHlsError);
              try {
                await attachHls(v2);
              } catch (_) {
                mountIframeFallback();
              }
            });
          }).toJS;
          video.addEventListener('loadeddata', onMp4Ready);
          video.addEventListener('error', onMp4Error);
          video.src = mp4Url;
          unawaited(video.play().toDart.catchError((_) => null));
          return;
        }

        late final JSFunction onLiveError;
        onLiveError = ((web.Event _) {
          video.removeEventListener('error', onLiveError);
          mountIframeFallback();
        }).toJS;
        video.addEventListener('error', onLiveError);
        try {
          await attachHls(video);
        } catch (_) {
          mountIframeFallback();
        }
      }

      unawaited(startPlayback());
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

Future<bool> _ensureHlsScript() {
  if (globalContext.has('Hls')) {
    return Future<bool>.value(true);
  }
  final existing = _hlsScriptCompleter;
  if (existing != null) return existing.future;

  final completer = Completer<bool>();
  _hlsScriptCompleter = completer;

  final prior = web.document.querySelector('script[data-fleaber-hls]');
  if (prior != null) {
    // Script tag present but global not ready yet — poll briefly.
    var ticks = 0;
    Timer.periodic(const Duration(milliseconds: 50), (timer) {
      ticks++;
      if (globalContext.has('Hls')) {
        timer.cancel();
        if (!completer.isCompleted) completer.complete(true);
      } else if (ticks > 100) {
        timer.cancel();
        if (!completer.isCompleted) completer.complete(false);
      }
    });
    return completer.future;
  }

  final script = web.HTMLScriptElement()
    ..src = 'https://cdn.jsdelivr.net/npm/hls.js@1.5.18/dist/hls.min.js'
    ..async = true;
  script.setAttribute('data-fleaber-hls', '1');
  script.addEventListener(
    'load',
    ((web.Event _) {
      if (!completer.isCompleted) {
        completer.complete(globalContext.has('Hls'));
      }
    }).toJS,
  );
  script.addEventListener(
    'error',
    ((web.Event _) {
      if (!completer.isCompleted) completer.complete(false);
    }).toJS,
  );
  web.document.head!.append(script);
  return completer.future;
}
