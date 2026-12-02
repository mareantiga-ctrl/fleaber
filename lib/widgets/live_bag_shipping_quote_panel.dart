import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/utils/live_bag_shipping_quote.dart';
import '/widgets/fleaber_primary_button.dart';

/// Buyer panel for R3 «Pedir total com portes» — only mounts when feature is ON.
/// Editing the bag remains unrestricted; confirmed quotes can become stale.
class LiveBagShippingQuotePanel extends StatefulWidget {
  const LiveBagShippingQuotePanel({
    super.key,
    required this.liveId,
    required this.compositionLines,
    required this.onBagEdited,
    this.dark = true,
  });

  final String liveId;
  final List<Map<String, dynamic>> compositionLines;
  final VoidCallback onBagEdited;
  final bool dark;

  @override
  State<LiveBagShippingQuotePanel> createState() =>
      _LiveBagShippingQuotePanelState();
}

class _LiveBagShippingQuotePanelState extends State<LiveBagShippingQuotePanel> {
  bool _enabled = false;
  bool _busy = false;
  String? _status;
  String? _quoteId;
  String? _hash;
  int? _shippingCents;
  String? _error;

  Color get _fg => widget.dark ? Colors.white : const Color(0xFF101518);
  Color get _muted =>
      widget.dark ? const Color(0xFF8A9BA8) : const Color(0xFF57636C);

  @override
  void initState() {
    super.initState();
    unawaited(_boot());
  }

  @override
  void didUpdateWidget(covariant LiveBagShippingQuotePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameComposition(oldWidget.compositionLines, widget.compositionLines) &&
        (_status == 'confirmed' || _status == 'pending')) {
      unawaited(_markStaleOnEdit());
    }
  }

  bool _sameComposition(
    List<Map<String, dynamic>> a,
    List<Map<String, dynamic>> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    final ca = LiveBagShippingQuote.compositionFromReservations(lines: a);
    final cb = LiveBagShippingQuote.compositionFromReservations(lines: b);
    return ca.toString() == cb.toString();
  }

  Future<void> _boot() async {
    final on = await LiveBagShippingQuote.isFeatureEnabled();
    if (!mounted) return;
    setState(() => _enabled = on);
  }

  Future<void> _markStaleOnEdit() async {
    final res = await LiveBagShippingQuote.invalidateQuotes(
      liveId: widget.liveId,
      composition: LiveBagShippingQuote.compositionFromReservations(
        lines: widget.compositionLines,
      ),
    );
    if (!mounted) return;
    if (res['ok'] == true) {
      LiveBagShippingQuote.clearActiveQuote();
      setState(() {
        _status = 'stale';
        _shippingCents = null;
      });
      widget.onBagEdited();
    }
  }

  Future<void> _request() async {
    if (_busy || widget.compositionLines.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final composition = LiveBagShippingQuote.compositionFromReservations(
        lines: widget.compositionLines,
      );
      final res = await LiveBagShippingQuote.requestQuote(
        liveId: widget.liveId,
        composition: composition,
        idempotencyKey:
            'lbq_${widget.liveId}_${DateTime.now().millisecondsSinceEpoch}',
      );
      if (!mounted) return;
      if (res['ok'] != true) {
        setState(() => _error = (res['error'] ?? 'pedido_falhou').toString());
        return;
      }
      final qid = res['quote_id']?.toString();
      final hash = res['composition_hash']?.toString();
      setState(() {
        _quoteId = qid;
        _hash = hash;
        _status = (res['status'] ?? 'pending').toString();
        _shippingCents = null;
      });
      if (qid != null && hash != null) {
        LiveBagShippingQuote.setActiveQuote(
          quoteId: qid,
          compositionHash: hash,
          composition: composition,
          liveId: widget.liveId,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    final label = LiveBagShippingQuote.statusLabelPt(_status);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: widget.dark ? const Color(0xFF1A2328) : const Color(0xFFF3F6F8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: widget.dark
              ? const Color(0xFF2A363C)
              : const Color(0xFFD6DEE4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Total com portes',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: _fg,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: GoogleFonts.inter(fontSize: 13, color: _muted, height: 1.35),
          ),
          if (_shippingCents != null) ...[
            const SizedBox(height: 8),
            Text(
              'Portes: ${(_shippingCents! / 100).toStringAsFixed(2).replaceAll('.', ',')} €',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: const Color(0xFF00A3AD),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              'Não foi possível pedir os portes. Tenta de novo.',
              style: GoogleFonts.inter(
                fontSize: 12,
                color: Colors.orangeAccent,
              ),
            ),
          ],
          const SizedBox(height: 12),
          FleaberPrimaryButton(
            label: (_status == 'stale' || _status == 'confirmed')
                ? 'Pedir nova confirmação'
                : 'Pedir total com portes',
            loading: _busy,
            onPressed: widget.compositionLines.isEmpty ? null : _request,
          ),
          if (_quoteId != null && _hash != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Podes continuar a editar o saco a qualquer momento.',
                style: GoogleFonts.inter(fontSize: 12, color: _muted),
              ),
            ),
        ],
      ),
    );
  }
}
