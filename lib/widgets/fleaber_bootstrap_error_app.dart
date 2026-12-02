import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Shown when [main] fails before [runApp] of the real tree.
/// Prevents a blank white Flutter view (Mission 255.1 / D14 white-screen).
class FleaberBootstrapErrorApp extends StatelessWidget {
  const FleaberBootstrapErrorApp({
    super.key,
    required this.error,
    this.onRetry,
  });

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final message = error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 32),
                Icon(Icons.error_outline, size: 48, color: Color(0xFFCC0000)),
                const SizedBox(height: 16),
                Text(
                  'A Fleaber não conseguiu iniciar',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF101518),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'A configuração deste build está incompleta ou inválida. '
                  'Fecha a app e reinstala a versão de produção correcta, '
                  'ou contacta o suporte Fleaber.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    height: 1.4,
                    color: const Color(0xFF57636C),
                  ),
                ),
                const SizedBox(height: 20),
                Expanded(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      message,
                      style: GoogleFonts.robotoMono(
                        fontSize: 12,
                        height: 1.35,
                        color: const Color(0xFF333333),
                      ),
                    ),
                  ),
                ),
                if (onRetry != null) ...[
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: onRetry,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF007782),
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      'Tentar novamente',
                      style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
