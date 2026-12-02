import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/backend/supabase/supabase.dart';
import '/utils/live_bag_shipping_quote.dart';
import '/widgets/fleaber_primary_button.dart';

/// Seller-side R3 queue — only visible when feature flag is ON.
class LiveBagSellerQuotePanel extends StatefulWidget {
  const LiveBagSellerQuotePanel({
    super.key,
    required this.liveId,
    required this.sellerId,
  });

  final String liveId;
  final String sellerId;

  @override
  State<LiveBagSellerQuotePanel> createState() =>
      _LiveBagSellerQuotePanelState();
}

class _LiveBagSellerQuotePanelState extends State<LiveBagSellerQuotePanel> {
  bool _enabled = false;
  bool _loading = true;
  List<Map<String, dynamic>> _quotes = const [];
  final Map<String, TextEditingController> _centsCtrls = {};

  @override
  void initState() {
    super.initState();
    unawaited(_boot());
  }

  @override
  void dispose() {
    for (final c in _centsCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _boot() async {
    final on = await LiveBagShippingQuote.isFeatureEnabled();
    if (!mounted) return;
    setState(() => _enabled = on);
    if (on) await _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final rows = await SupaFlow.client
          .from('live_bag_shipping_quotes')
          .select(
            'id,buyer_id,status,composition_json,composition_hash,version,'
            'shipping_cents,shipping_modality,requested_at',
          )
          .eq('live_id', widget.liveId)
          .eq('seller_id', widget.sellerId)
          .inFilter('status', ['pending', 'confirmed', 'stale'])
          .order('requested_at', ascending: false)
          .limit(20);
      final list = (rows as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (!mounted) return;
      setState(() {
        _quotes = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _quotes = const [];
        _loading = false;
      });
    }
  }

  Future<void> _confirm(Map<String, dynamic> q, String modality) async {
    final id = q['id']?.toString() ?? '';
    final hash = q['composition_hash']?.toString() ?? '';
    if (id.isEmpty || hash.isEmpty) return;
    final ctrl = _centsCtrls.putIfAbsent(
      id,
      () => TextEditingController(
        text: modality == 'hand' ? '0' : '',
      ),
    );
    final euros = double.tryParse(ctrl.text.replaceAll(',', '.')) ?? 0;
    final cents = modality == 'hand' ? 0 : (euros * 100).round();
    final res = await LiveBagShippingQuote.confirmQuote(
      quoteId: id,
      shippingCents: cents,
      shippingModality: modality,
      compositionHash: hash,
      idempotencyKey: 'confirm_$id',
    );
    if (!mounted) return;
    if (res['ok'] != true) {
      final err = res['error']?.toString() ?? 'erro';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            err == 'composition_mismatch' || err == 'composition_stale'
                ? 'O comprador alterou o saco. Não podes confirmar a versão antiga.'
                : 'Não foi possível confirmar os portes.',
          ),
        ),
      );
    }
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_quotes.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Sem pedidos de portes neste directo.',
          style: GoogleFonts.inter(color: const Color(0xFF57636C)),
        ),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _quotes.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final q = _quotes[i];
        final status = q['status']?.toString() ?? '';
        final id = q['id']?.toString() ?? '$i';
        final ctrl = _centsCtrls.putIfAbsent(
          id,
          () => TextEditingController(),
        );
        final stale = status == 'stale';
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: stale ? const Color(0xFFFFF3E0) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFD6DEE4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                LiveBagShippingQuote.statusLabelPt(status),
                style: GoogleFonts.inter(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                'Comprador: ${q['buyer_id']}',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF57636C),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Artigos: ${(q['composition_json'] is List) ? (q['composition_json'] as List).length : '?'} · v${q['version']}',
                style: GoogleFonts.inter(fontSize: 13),
              ),
              if (stale) ...[
                const SizedBox(height: 8),
                Text(
                  'O saco mudou. Espera um novo pedido do comprador.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFFBF360C),
                  ),
                ),
              ] else if (status == 'pending') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Portes (€) — 0 se entrega em mão',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FleaberPrimaryButton.compact(
                      label: 'Confirmar casa',
                      onPressed: () => _confirm(q, 'shop_to_home'),
                    ),
                    FleaberPrimaryButton.compact(
                      label: 'Confirmar pickup',
                      onPressed: () => _confirm(q, 'shop_to_shop'),
                    ),
                    FleaberPrimaryButton.compact(
                      label: 'Entrega em mão',
                      onPressed: () => _confirm(q, 'hand'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
