import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;
import 'package:url_launcher/url_launcher.dart';

import '/backend/supabase/supabase.dart';
import '/utils/fleaber_logger.dart';
import '/utils/fleaber_web_deploy.dart';
import '/utils/fleaber_web_nav.dart';
import '/widgets/fleaber_primary_button.dart';

const MethodChannel _kBrowserChannel = MethodChannel('pt.fleaber.app/browser');

/// Base para `web_return_origin` (edge redireciona para `{base}/stripe-success?…`).
///
/// Em deploy `/fleahub/` o origin sozinho (`https://fleaber.pt`) aponta para fora
/// da SPA — o regresso após Stripe 404. Hash vs path conforme [FleaberWebDeploy].
String? fleaberWebStripeReturnOrigin() {
  if (!kIsWeb) return null;
  final base = Uri.base;
  final origin = base.origin.trim();
  if (origin.isEmpty) return null;

  final underFleahub = base.path.contains('/fleahub');
  final useHash = FleaberWebDeploy.useHashUrlOnWeb ||
      (underFleahub && base.fragment.isNotEmpty);

  if (useHash) {
    if (underFleahub) {
      // E85.3: NÃO usar index.html# — o regresso Stripe ficava em
      // #/stripe-success sem resolver (URL que o comprador via a falhar).
      // Forma estável comprovada: /fleahub/#/stripe-success?…
      return '$origin/fleahub/#';
    }
    return '$origin/#';
  }
  if (underFleahub) {
    return '$origin/fleahub';
  }
  return origin;
}

/// Campos a juntar ao body de `create-payment-intent` / tip no Chrome Hub.
Map<String, dynamic> fleaberStripeWebReturnFields() {
  final origin = fleaberWebStripeReturnOrigin();
  if (origin == null || origin.isEmpty) return const {};
  return {'web_return_origin': origin};
}

Future<({bool ok, String detail})> _openViaAndroidIntent(Uri uri) async {
  if (kIsWeb) {
    return (ok: false, detail: 'not_android');
  }
  if (defaultTargetPlatform != TargetPlatform.android) {
    return (ok: false, detail: 'not_android');
  }
  try {
    final raw = await _kBrowserChannel.invokeMethod<dynamic>(
      'openUrl',
      <String, dynamic>{'url': uri.toString()},
    );
    if (raw is Map) {
      final ok = raw['ok'] == true;
      return (
        ok: ok,
        detail: raw['detail']?.toString() ?? (ok ? 'intent_ok' : 'intent_fail'),
      );
    }
    return (
      ok: raw == true,
      detail: raw == true ? 'intent_bool_true' : 'intent_bool_false',
    );
  } catch (e) {
    return (ok: false, detail: 'intent_exception:${e.runtimeType}');
  }
}

/// Abre o Checkout Stripe de forma fiável em web e mobile.
///
/// No Flutter web, `LaunchMode.inAppBrowserView` não existe. Abrir `_blank`
/// **depois** de `await` create-payment-intent é bloqueado pelo popup blocker
/// do Chrome (APP-SEC-005) — o `launchUrl` pode até devolver `true` sem abrir.
/// Por isso na web usamos o **mesmo separador** (`_self`).
///
/// Em mobile, default = browser do sistema ([preferExternalBrowser] true).
/// Após `await` da edge, alguns Android devolvem `false` sem abrir — fallback
/// para Intent nativo (C1-294). Se ainda falhar, usar
/// [fleaberEnsureStripeCheckoutOpened] com botão (gesto fresco).
Future<bool> fleaberLaunchStripeCheckout(
  String checkoutUrl, {
  Map<String, dynamic>? context,
  bool preferExternalBrowser = true,
  /// Após gesto fresco no sheet: aceitar launchUrl true no Android.
  bool trustUnverifiedLaunch = false,
}) async {
  final uri = Uri.parse(checkoutUrl.trim());
  final modeLabel = kIsWeb
      ? 'web_same_tab'
      : (preferExternalBrowser
          ? 'mobile_external_browser'
          : 'mobile_in_app_browser');
  await FleaberLogger.instance.logStripe(
    'launch_attempt',
    data: {
      'k_is_web': kIsWeb,
      'mode': modeLabel,
      'prefer_external': preferExternalBrowser,
      'url_host': uri.host,
      'web_return_origin': fleaberWebStripeReturnOrigin(),
      'url_path_prefix': uri.path.length > 24
          ? uri.path.substring(0, 24)
          : uri.path,
      if (context != null) ...context,
    },
  );

  try {
    var opened = false;
    var verified = false;
    var usedMode = modeLabel;
    var intentDetail = '';
    if (kIsWeb) {
      // Preferir location.assign — launchUrl(_self) no Flutter web do Hub
      // devolve true sem navegar (popup/sandbox), e o Pagar fica a girar.
      try {
        fleaberWebAssignUrl(uri.toString());
        opened = true;
        verified = true;
        usedMode = 'web_location_assign';
      } catch (_) {
        opened = await launchUrl(
          uri,
          mode: LaunchMode.platformDefault,
          webOnlyWindowName: '_self',
        );
        verified = opened;
      }
    } else if (preferExternalBrowser) {
      // Android: url_launcher mente (true sem UI). Só Intent conta como verified.
      if (defaultTargetPlatform == TargetPlatform.android) {
        usedMode = 'mobile_android_intent_first';
        final intent = await _openViaAndroidIntent(uri);
        intentDetail = intent.detail;
        opened = intent.ok;
        verified = intent.ok;
      }
      if (!opened) {
        usedMode = 'mobile_external_browser';
        try {
          opened = await launchUrl(
            uri,
            mode: LaunchMode.externalApplication,
          );
        } catch (_) {
          opened = false;
        }
        // Android: launchUrl true ≠ browser visível — não marcar verified.
        if (defaultTargetPlatform != TargetPlatform.android) {
          verified = opened;
        }
      }
      if (!opened) {
        usedMode = 'mobile_platform_default_fallback';
        try {
          opened = await launchUrl(uri, mode: LaunchMode.platformDefault);
        } catch (_) {
          opened = false;
        }
        if (defaultTargetPlatform != TargetPlatform.android) {
          verified = opened;
        }
      }
      if (!opened) {
        usedMode = 'mobile_in_app_browser_fallback';
        try {
          opened = await launchUrl(
            uri,
            mode: LaunchMode.inAppBrowserView,
            webViewConfiguration: const WebViewConfiguration(
              enableDomStorage: true,
            ),
          );
        } catch (_) {
          opened = false;
        }
        if (defaultTargetPlatform != TargetPlatform.android) {
          verified = opened;
        }
      }
      if (!opened && defaultTargetPlatform == TargetPlatform.android) {
        usedMode = 'mobile_android_intent_retry';
        final intent = await _openViaAndroidIntent(uri);
        intentDetail = intent.detail;
        opened = intent.ok;
        verified = intent.ok;
      }
    } else {
      try {
        opened = await launchUrl(
          uri,
          mode: LaunchMode.inAppBrowserView,
          webViewConfiguration: const WebViewConfiguration(
            enableDomStorage: true,
          ),
        );
        verified = opened;
      } catch (_) {
        opened = false;
      }
      if (!opened) {
        usedMode = 'mobile_external_browser_fallback';
        opened = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        verified = opened;
      }
      if (!opened) {
        usedMode = 'mobile_android_intent_fallback';
        final intent = await _openViaAndroidIntent(uri);
        intentDetail = intent.detail;
        opened = intent.ok;
        verified = intent.ok;
      }
    }
    if (!opened && !kIsWeb) {
      try {
        await Clipboard.setData(ClipboardData(text: uri.toString()));
        usedMode = '${usedMode}_clipboard_copied';
      } catch (_) {
        /* ignore */
      }
    }
    await FleaberLogger.instance.logStripe(
      'launch_result',
      data: {
        'opened': opened,
        'verified': verified,
        'mode': usedMode,
        if (intentDetail.isNotEmpty) 'intent_detail': intentDetail,
        if (context != null) ...context,
      },
    );
    // Android auto: só Intent verificado. Sheet/manual: trustUnverifiedLaunch.
    if (defaultTargetPlatform == TargetPlatform.android &&
        !kIsWeb &&
        !trustUnverifiedLaunch) {
      return verified;
    }
    return opened;
  } catch (e, st) {
    await FleaberLogger.instance.logStripe(
      'launch_error',
      data: {
        'mode': modeLabel,
        if (context != null) ...context,
      },
      error: e,
      stackTrace: st,
    );
    rethrow;
  }
}

/// Abre o Stripe já. Sheet «Abrir pagamento» só se o auto-open falhar de verdade.
Future<bool> fleaberEnsureStripeCheckoutOpened(
  BuildContext context, {
  required String checkoutUrl,
  Map<String, dynamic>? logContext,
}) async {
  final opened = await fleaberLaunchStripeCheckout(
    checkoutUrl,
    context: logContext,
  );
  if (opened) return true;
  if (!context.mounted) return false;

  await FleaberLogger.instance.logStripe(
    'launch_manual_sheet',
    data: {
      'url_host': Uri.tryParse(checkoutUrl)?.host,
      'forced': false,
      if (logContext != null) ...logContext,
    },
  );

  final manual = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: true,
    enableDrag: true,
    backgroundColor: const Color(0xFF101518),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetCtx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Abrir pagamento',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'O browser não abriu sozinho. Toca no botão em baixo '
                'para pagar com cartão de teste.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 20),
              FleaberPrimaryButton(
                label: 'Abrir pagamento',
                onPressed: () async {
                  final ok = await fleaberLaunchStripeCheckout(
                    checkoutUrl,
                    trustUnverifiedLaunch: true,
                    context: {
                      if (logContext != null) ...logContext,
                      'source_manual_button': true,
                    },
                  );
                  if (sheetCtx.mounted) {
                    Navigator.of(sheetCtx).pop(ok);
                  }
                },
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: checkoutUrl.trim()),
                  );
                  await FleaberLogger.instance.logStripe(
                    'launch_link_copied',
                    data: {
                      if (logContext != null) ...logContext,
                    },
                  );
                  if (sheetCtx.mounted) {
                    ScaffoldMessenger.of(sheetCtx).showSnackBar(
                      const SnackBar(
                        content: Text('Link copiado. Cola no Chrome.'),
                      ),
                    );
                  }
                },
                child: const Text(
                  'Copiar link',
                  style: TextStyle(color: Color(0xFF00A3AD)),
                ),
              ),
              TextButton(
                onPressed: () {
                  FleaberLogger.instance.logStripe(
                    'launch_manual_cancel',
                    data: {
                      if (logContext != null) ...logContext,
                    },
                  );
                  Navigator.of(sheetCtx).pop(false);
                },
                child: const Text(
                  'Cancelar',
                  style: TextStyle(color: Colors.white54),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  await FleaberLogger.instance.logStripe(
    'launch_manual_sheet_result',
    data: {
      'opened': manual == true,
      if (logContext != null) ...logContext,
    },
  );

  return manual == true;
}

/// Invoca `create-payment-intent` com logs em `stripe_checkout_events` /
/// `app_logs` em cada passo (para auditar FAIL Chrome sem print).
Future<({String checkoutUrl, String? checkoutSessionId})>
    fleaberInvokeCreatePaymentIntent({
  required Map<String, dynamic> body,
  Map<String, dynamic>? logContext,
}) async {
  final ctx = <String, dynamic>{
    if (logContext != null) ...logContext,
    'order_id': body['order_id']?.toString(),
    'product_id': body['product_id']?.toString(),
    'amount': body['amount'],
    'k_is_web': kIsWeb,
    'web_return_origin': fleaberWebStripeReturnOrigin(),
    'has_web_return_origin': body.containsKey('web_return_origin') ||
        fleaberWebStripeReturnOrigin() != null,
  };

  await FleaberLogger.instance.logStripe('invoke_start', data: ctx);

  Future<({String checkoutUrl, String? checkoutSessionId})> once({
    required int attempt,
  }) async {
    final response = await SupaFlow.client.functions.invoke(
      'create-payment-intent',
      body: {
        ...body,
        ...fleaberStripeWebReturnFields(),
      },
    );

    final data = response.data;
    final status = response.status;
    final checkoutUrl =
        data is Map ? data['checkoutUrl']?.toString() : null;
    final checkoutSessionId =
        data is Map ? data['checkoutSessionId']?.toString() : null;
    final error = data is Map ? data['error']?.toString() : null;

    await FleaberLogger.instance.logStripe(
      'invoke_done',
      data: {
        ...ctx,
        'attempt': attempt,
        'http_status': status,
        'has_checkout_url':
            checkoutUrl != null && checkoutUrl.trim().isNotEmpty,
        'session_id': checkoutSessionId,
        if (error != null && error.isNotEmpty) 'edge_error': error,
      },
    );

    if (status >= 400) {
      throw Exception(
        error == null || error.isEmpty
            ? 'Checkout Stripe falhou ($status).'
            : 'Stripe: $error',
      );
    }
    if (checkoutUrl == null || checkoutUrl.trim().isEmpty) {
      throw Exception(
        error == null || error.isEmpty
            ? 'A função Stripe não devolveu link de checkout.'
            : 'Stripe: $error',
      );
    }

    return (
      checkoutUrl: checkoutUrl.trim(),
      checkoutSessionId: checkoutSessionId,
    );
  }

  try {
    return await once(attempt: 1);
  } catch (e, st) {
    final msg = e.toString();
    final transient = msg.contains('Failed to fetch') ||
        msg.contains('ClientException') ||
        msg.contains('NetworkError') ||
        msg.contains('XMLHttpRequest');
    await FleaberLogger.instance.logStripe(
      'invoke_error',
      data: {
        ...ctx,
        'attempt': 1,
        'transient': transient,
      },
      error: e,
      stackTrace: st,
    );
    if (!transient) rethrow;
    await FleaberLogger.instance.logStripe(
      'invoke_retry',
      data: {...ctx, 'attempt': 2},
    );
    try {
      return await once(attempt: 2);
    } catch (e2, st2) {
      await FleaberLogger.instance.logStripe(
        'invoke_error',
        data: {...ctx, 'attempt': 2, 'after_retry': true},
        error: e2,
        stackTrace: st2,
      );
      throw Exception(
        'Não foi possível contactar o pagamento (rede/CORS). '
        'Atualiza a página (Ctrl+F5) e tenta de novo. Detalhe: $e2',
      );
    }
  }
}

/// Invoca `create-live-tip-checkout` com logs (APP-SEC-034-B).
Future<({String checkoutUrl, String? tipId, String? checkoutSessionId})>
    fleaberInvokeCreateLiveTipCheckout({
  required Map<String, dynamic> body,
  Map<String, dynamic>? logContext,
}) async {
  final ctx = <String, dynamic>{
    if (logContext != null) ...logContext,
    'source': logContext?['source'] ?? 'live_tip',
    'live_id': body['live_id']?.toString(),
    'seller_id': body['seller_id']?.toString(),
    'amount_eur': body['amount_eur'],
    'k_is_web': kIsWeb,
    'web_return_origin': fleaberWebStripeReturnOrigin(),
    'has_web_return_origin': body.containsKey('web_return_origin') ||
        fleaberWebStripeReturnOrigin() != null,
  };

  await FleaberLogger.instance.logStripe('tip_invoke_start', data: ctx);

  try {
    final response = await SupaFlow.client.functions.invoke(
      'create-live-tip-checkout',
      body: {
        ...body,
        ...fleaberStripeWebReturnFields(),
      },
    );

    final data = response.data;
    final status = response.status;
    final checkoutUrl =
        data is Map ? data['checkoutUrl']?.toString() : null;
    final tipId = data is Map ? data['tipId']?.toString() : null;
    final checkoutSessionId =
        data is Map ? data['checkoutSessionId']?.toString() : null;
    final error = data is Map ? data['error']?.toString() : null;

    await FleaberLogger.instance.logStripe(
      'tip_invoke_done',
      data: {
        ...ctx,
        'http_status': status,
        'has_checkout_url':
            checkoutUrl != null && checkoutUrl.trim().isNotEmpty,
        'tip_id': tipId,
        'session_id': checkoutSessionId,
        if (error != null && error.isNotEmpty) 'edge_error': error,
      },
    );

    if (status >= 400) {
      throw Exception(
        error == null || error.isEmpty
            ? 'Não foi possível iniciar o pagamento da gorjeta ($status).'
            : error,
      );
    }
    if (checkoutUrl == null || checkoutUrl.trim().isEmpty) {
      throw Exception(
        error == null || error.isEmpty
            ? 'Não foi possível iniciar o pagamento da gorjeta.'
            : error,
      );
    }

    return (
      checkoutUrl: checkoutUrl.trim(),
      tipId: tipId,
      checkoutSessionId: checkoutSessionId,
    );
  } catch (e, st) {
    await FleaberLogger.instance.logStripe(
      'tip_invoke_error',
      data: ctx,
      error: e,
      stackTrace: st,
    );
    // Never surface "[object Object]" to the tip sheet (C3 F-309-001).
    if (e is FunctionException) {
      final details = e.details;
      String? msg;
      if (details is Map) {
        msg = details['error']?.toString() ?? details['message']?.toString();
      } else if (details is String && details.trim().isNotEmpty) {
        msg = details.trim();
      }
      throw Exception(
        (msg == null || msg.isEmpty || msg == '[object Object]')
            ? 'Não foi possível iniciar o pagamento da gorjeta.'
            : msg,
      );
    }
    rethrow;
  }
}
