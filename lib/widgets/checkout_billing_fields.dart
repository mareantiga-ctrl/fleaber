import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/auth/supabase_auth/auth_util.dart';
import '/utils/buyer_billing.dart';
import '/utils/fleaber_colors.dart';
import '/utils/fleaber_radius.dart';
import '/utils/pt_nif.dart';

/// Bloco NIF / consumidor final no checkout (App + Hub). L2 + L8.
class CheckoutBillingFields extends StatefulWidget {
  const CheckoutBillingFields({
    super.key,
    required this.light,
    this.onChanged,
  });

  final bool light;
  final ValueChanged<BuyerBillingProfile>? onChanged;

  @override
  State<CheckoutBillingFields> createState() => CheckoutBillingFieldsState();
}

class CheckoutBillingFieldsState extends State<CheckoutBillingFields> {
  bool _wantInvoice = false;
  bool _ivaTaxable = false;
  bool _loaded = false;
  String _country = 'PT';
  final _nif = TextEditingController();
  final _name = TextEditingController();

  Color get _muted =>
      widget.light ? FleaberColors.muted : const Color(0xFFB0B8BC);
  Color get _fill =>
      widget.light ? const Color(0xFFF2F5F6) : const Color(0xFF1A2226);
  Color get _ink =>
      widget.light ? FleaberColors.text : Colors.white;

  bool get _nifRequired => _wantInvoice || _ivaTaxable;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nif.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final uid = currentUserUid.trim();
    if (uid.isEmpty) {
      setState(() => _loaded = true);
      return;
    }
    try {
      final p = await BuyerBillingService.loadOwn(uid);
      if (!mounted) return;
      _nif.text = p.invoiceNif ?? '';
      _name.text = p.invoiceName ?? '';
      setState(() {
        _wantInvoice = p.wantInvoice && (p.invoiceNif ?? '').isNotEmpty;
        _ivaTaxable = p.isIvaTaxablePerson;
        _country = p.invoiceNifCountry;
        _loaded = true;
      });
      _emit();
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  void _emit() {
    final uid = currentUserUid.trim();
    if (uid.isEmpty) return;
    widget.onChanged?.call(
      BuyerBillingProfile(
        userId: uid,
        invoiceNif: _nifRequired ? _nif.text : null,
        invoiceName: _nifRequired ? _name.text : null,
        wantInvoice: _wantInvoice,
        preferConsumidorFinal: !_nifRequired,
        invoiceNifCountry: _country,
        isIvaTaxablePerson: _ivaTaxable,
      ),
    );
  }

  /// Persiste no perfil antes do pagamento (snapshot na encomenda via trigger).
  Future<String?> persistBeforePay() async {
    final uid = currentUserUid.trim();
    if (uid.isEmpty) return null;
    if (_nifRequired) {
      final err = PtNif.validationMessage(
        _nif.text,
        required: true,
        country: _country,
      );
      if (err != null) return err;
    }
    try {
      await BuyerBillingService.saveOwn(
        BuyerBillingProfile(
          userId: uid,
          invoiceNif: _nifRequired ? _nif.text : null,
          invoiceName: _nifRequired ? _name.text : null,
          wantInvoice: _wantInvoice,
          preferConsumidorFinal: !_nifRequired,
          invoiceNifCountry: _country,
          isIvaTaxablePerson: _ivaTaxable,
        ),
      );
    } catch (e) {
      return 'Faturação: $e';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const SizedBox(height: 8);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Fatura (opcional)',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            color: _ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Consumidor final: NIF opcional. Se pedires fatura ou fores '
          'sujeito passivo de IVA, o NIF é obrigatório. Dados privados.',
          style: GoogleFonts.inter(fontSize: 11, color: _muted, height: 1.3),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(
            'Quero NIF na fatura',
            style: GoogleFonts.inter(fontSize: 13, color: _ink),
          ),
          value: _wantInvoice,
          activeThumbColor: FleaberColors.teal,
          onChanged: (v) {
            setState(() => _wantInvoice = v);
            _emit();
          },
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(
            'Sou sujeito passivo de IVA',
            style: GoogleFonts.inter(fontSize: 13, color: _ink),
          ),
          value: _ivaTaxable,
          activeThumbColor: FleaberColors.teal,
          onChanged: (v) {
            setState(() => _ivaTaxable = v);
            _emit();
          },
        ),
        if (_nifRequired) ...[
          DropdownButtonFormField<String>(
            value: _country,
            decoration: InputDecoration(
              labelText: 'País do contribuinte',
              labelStyle: GoogleFonts.inter(color: _muted, fontSize: 12),
              filled: true,
              fillColor: _fill,
              border: OutlineInputBorder(
                borderRadius: FleaberRadius.circularMd,
                borderSide: BorderSide.none,
              ),
              isDense: true,
            ),
            dropdownColor: widget.light ? Colors.white : const Color(0xFF1A2226),
            style: GoogleFonts.inter(color: _ink, fontSize: 14),
            items: const [
              DropdownMenuItem(value: 'PT', child: Text('Portugal (NIF)')),
              DropdownMenuItem(value: 'ES', child: Text('Espanha')),
              DropdownMenuItem(value: 'FR', child: Text('França')),
              DropdownMenuItem(value: 'DE', child: Text('Alemanha')),
              DropdownMenuItem(value: 'OTHER', child: Text('Outro país')),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() => _country = v);
              _emit();
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _nif,
            keyboardType: _country == 'PT'
                ? TextInputType.number
                : TextInputType.text,
            style: GoogleFonts.inter(color: _ink, fontSize: 14),
            onChanged: (_) => _emit(),
            decoration: InputDecoration(
              labelText: _country == 'PT' ? 'NIF' : 'Nº contribuinte',
              labelStyle: GoogleFonts.inter(color: _muted, fontSize: 12),
              filled: true,
              fillColor: _fill,
              border: OutlineInputBorder(
                borderRadius: FleaberRadius.circularMd,
                borderSide: BorderSide.none,
              ),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _name,
            style: GoogleFonts.inter(color: _ink, fontSize: 14),
            onChanged: (_) => _emit(),
            decoration: InputDecoration(
              labelText: 'Nome na fatura',
              labelStyle: GoogleFonts.inter(color: _muted, fontSize: 12),
              filled: true,
              fillColor: _fill,
              border: OutlineInputBorder(
                borderRadius: FleaberRadius.circularMd,
                borderSide: BorderSide.none,
              ),
              isDense: true,
            ),
          ),
        ],
      ],
    );
  }
}
