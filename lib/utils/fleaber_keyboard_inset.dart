import 'package:flutter/material.dart';

/// Insets de teclado fiáveis no Android (MIUI / edge-to-edge).
///
/// Com `Scaffold(resizeToAvoidBottomInset: true)` o [MediaQuery.viewInsets]
/// do *body* pode vir a 0 (o Scaffold já “consumiu” o inset). Nesses casos
/// usamos [FlutterView.viewInsets] para saber a altura real do teclado e
/// criar espaço de scroll / padding para o campo focado ficar visível.
abstract final class FleaberKeyboardInset {
  /// Altura do teclado a aplicar como padding (0 se o Scaffold já fez resize).
  ///
  /// Preferência:
  /// 1. [MediaQuery.viewInsets] (sheets / quando o inset ainda chega ao body)
  /// 2. [FlutterView.viewInsets] só se o layout **não** encolheu (MIUI/edge-to-edge
  ///    com `adjustResize` falhado) — evita padding em dobro quando o Scaffold
  ///    já redimensionou o body.
  static double of(BuildContext context) {
    final mq = MediaQuery.viewInsetsOf(context).bottom;
    if (mq > 0) return mq;
    try {
      final view = View.of(context);
      final dpr = view.devicePixelRatio;
      if (dpr <= 0) return 0;
      final rawKb = view.viewInsets.bottom / dpr;
      if (rawKb < 80) return 0;
      final logicalH = view.physicalSize.height / dpr;
      final bodyH = MediaQuery.sizeOf(context).height;
      final topPad = MediaQuery.paddingOf(context).top;
      // Espaço “por usar” entre o body e o ecrã físico (já excluindo status bar).
      final unusedBelow = logicalH - bodyH - topPad;
      // Se o body quase não encolheu face ao teclado → precisamos de padding.
      if (unusedBelow < rawKb * 0.45) {
        return rawKb;
      }
      return 0;
    } catch (_) {
      return 0.0;
    }
  }

  /// Padding extra no fundo de [SingleChildScrollView] / forms.
  /// Garante margem acima do teclado mesmo em ecrãs pequenos.
  static double scrollBottomExtra(BuildContext context, {double minWhenOpen = 24}) {
    final kb = of(context);
    if (kb <= 0) return 0;
    return kb + minWhenOpen;
  }

  /// [scrollPadding] para [TextField] / [TextFormField]: força
  /// [Scrollable.ensureVisible] a subir o campo acima do teclado.
  static EdgeInsets scrollPadding(BuildContext context) {
    final kb = of(context);
    final h = MediaQuery.sizeOf(context).height;
    final bottom = kb > 0 ? (kb + 32) : (h * 0.22).clamp(96.0, 220.0);
    return EdgeInsets.fromLTRB(20, 20, 20, bottom);
  }
}

/// Observa métricas e faz rebuild quando o teclado abre/fecha.
class FleaberKeyboardRebuild extends StatefulWidget {
  const FleaberKeyboardRebuild({super.key, required this.builder});

  final Widget Function(BuildContext context, double keyboardBottom) builder;

  @override
  State<FleaberKeyboardRebuild> createState() => _FleaberKeyboardRebuildState();
}

class _FleaberKeyboardRebuildState extends State<FleaberKeyboardRebuild>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {});
      final focusCtx = FocusManager.instance.primaryFocus?.context;
      if (focusCtx == null) return;
      if (FleaberKeyboardInset.of(context) <= 0) return;
      Scrollable.ensureVisible(
        focusCtx,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        alignment: 0.1,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, FleaberKeyboardInset.of(context));
  }
}
