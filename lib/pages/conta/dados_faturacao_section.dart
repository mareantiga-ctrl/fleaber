import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/auth/supabase_auth/auth_util.dart';
import '/hub/widgets/fleahub_site_chrome.dart';
import '/utils/buyer_billing.dart';
import '/utils/fleaber_colors.dart';
import '/utils/fleaber_radius.dart';
import '/utils/pt_nif.dart';
import '/widgets/fleaber_primary_button.dart';

/// Secção Conta — NIF / faturação do comprador (App + Hub). L2/L8/L9.
class DadosFaturacaoSection extends StatefulWidget {
  const DadosFaturacaoSection({super.key, this.dense = false});

  final bool dense;

  @override
  State<DadosFaturacaoSection> createState() => _DadosFaturacaoSectionState();
}

class _DadosFaturacaoSectionState extends State<DadosFaturacaoSection> {
  BuyerBillingProfile? _profile;
  bool _loading = true;
  bool _saving = false;
  bool _wantInvoice = false;
  bool _ivaTaxable = false;
  String _country = 'PT';

  final _nif = TextEditingController();
  final _name = TextEditingController();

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
    setState(() => _loading = true);
    try {
      final p = await BuyerBillingService.loadOwn(currentUserUid);
      if (!mounted) return;
      _nif.text = p.invoiceNif ?? '';
      _name.text = p.invoiceName ?? '';
      setState(() {
        _profile = p;
        _wantInvoice = p.wantInvoice && (p.invoiceNif ?? '').isNotEmpty;
        _ivaTaxable = p.isIvaTaxablePerson;
        _country = p.invoiceNifCountry;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _profile = BuyerBillingProfile.empty(currentUserUid);
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    final nifErr = PtNif.validationMessage(
      _nif.text,
      required: _nifRequired,
      country: _country,
    );
    if (nifErr != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(nifErr)));
      return;
    }
    setState(() => _saving = true);
    try {
      final next = BuyerBillingProfile(
        userId: currentUserUid,
        invoiceNif: _nifRequired ? _nif.text : null,
        invoiceName: _nifRequired ? _name.text : _name.text,
        wantInvoice: _wantInvoice,
        preferConsumidorFinal: !_nifRequired,
        invoiceNifCountry: _country,
        isIvaTaxablePerson: _ivaTaxable,
      );
      final saved = await BuyerBillingService.saveOwn(next);
      if (!mounted) return;
      setState(() {
        _profile = saved;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Dados de faturação guardados. Encomendas antigas mantêm o NIF '
            'histórico (não são alteradas).',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível guardar: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dense = widget.dense;
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Faturação (compras)',
          style: GoogleFonts.inter(
            fontSize: dense ? 15 : 16,
            fontWeight: FontWeight.w800,
            color: FleaberColors.text,
          ),
        ),
        SizedBox(height: dense ? 6 : 8),
        Text(
          'Consumidor final: NIF opcional. Se pedires fatura ou fores sujeito '
          'passivo de IVA, o NIF é obrigatório. Podes alterar o NIF do perfil '
          'sem mudar documentos/encomendas antigas (~10 anos de retenção fiscal). '
          'O NIF nunca é público.',
          style: GoogleFonts.inter(
            fontSize: FleaHubSiteLayout.typeSecondary,
            color: FleaberColors.muted,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 10),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(
            'Quero fatura com NIF',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            _wantInvoice
                ? 'Usamos o NIF nas próximas compras (quando pedires fatura).'
                : 'Consumidor final — sem NIF por defeito.',
            style: GoogleFonts.inter(fontSize: 12, color: FleaberColors.muted),
          ),
          value: _wantInvoice,
          activeThumbColor: FleaberColors.teal,
          onChanged: _saving
              ? null
              : (v) => setState(() => _wantInvoice = v),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(
            'Sou sujeito passivo de IVA',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            'Obriga NIF nas compras (L2).',
            style: GoogleFonts.inter(fontSize: 12, color: FleaberColors.muted),
          ),
          value: _ivaTaxable,
          activeThumbColor: FleaberColors.teal,
          onChanged: _saving
              ? null
              : (v) => setState(() => _ivaTaxable = v),
        ),
        if (_nifRequired) ...[
          DropdownButtonFormField<String>(
            value: _country,
            decoration: InputDecoration(
              labelText: 'País do contribuinte',
              border: OutlineInputBorder(borderRadius: FleaberRadius.circularMd),
              isDense: true,
            ),
            items: const [
              DropdownMenuItem(value: 'PT', child: Text('Portugal (NIF)')),
              DropdownMenuItem(value: 'ES', child: Text('Espanha')),
              DropdownMenuItem(value: 'FR', child: Text('França')),
              DropdownMenuItem(value: 'DE', child: Text('Alemanha')),
              DropdownMenuItem(value: 'OTHER', child: Text('Outro país')),
            ],
            onChanged: _saving
                ? null
                : (v) {
                    if (v == null) return;
                    setState(() => _country = v);
                  },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _nif,
            keyboardType: _country == 'PT'
                ? TextInputType.number
                : TextInputType.text,
            decoration: InputDecoration(
              labelText: _country == 'PT' ? 'NIF / NIPC' : 'Nº contribuinte',
              border: OutlineInputBorder(borderRadius: FleaberRadius.circularMd),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _name,
            decoration: InputDecoration(
              labelText: 'Nome na fatura',
              helperText: 'Empresa ou nome completo',
              border: OutlineInputBorder(borderRadius: FleaberRadius.circularMd),
              isDense: true,
            ),
          ),
        ],
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: dense ? 160 : 180,
            child: FleaberPrimaryButton(
              label: 'Guardar faturação',
              height: 44,
              borderRadius: 14,
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
          ),
        ),
        if (_profile != null && (_profile!.invoiceNif ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Guardado: ${_profile!.invoiceNifCountry} ${_profile!.invoiceNif}'
            '${(_profile!.invoiceName ?? '').isNotEmpty ? ' · ${_profile!.invoiceName}' : ''}',
            style: GoogleFonts.inter(fontSize: 11, color: FleaberColors.muted),
          ),
        ],
      ],
    );
  }
}
