import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/auth/supabase_auth/auth_util.dart';
import '/utils/fiscal_platform_policy.dart';
import '/utils/fleaber_colors.dart';
import '/utils/fleaber_radius.dart';
import '/utils/seller_professional.dart';
import '/widgets/fleaber_primary_button.dart';

/// L4/L5: obrigatório antes da 1.ª venda — sem pré-selecção; DAC7 ack (L3).
class SellerKindGateSheet extends StatefulWidget {
  const SellerKindGateSheet({super.key});

  /// true se já declarado (pode avançar); false se cancelou.
  static Future<bool> ensureDeclared(BuildContext context) async {
    final uid = currentUserUid.trim();
    if (uid.isEmpty) return false;
    final own = await SellerProfessionalService.loadOwn(uid);
    if (own.hasDeclaredSellerKind) return true;
    if (!context.mounted) return false;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const SellerKindGateSheet(),
    );
    return ok == true;
  }

  @override
  State<SellerKindGateSheet> createState() => _SellerKindGateSheetState();
}

class _SellerKindGateSheetState extends State<SellerKindGateSheet> {
  String? _kind; // particular | professional
  bool _dac7Ack = false;
  bool _saving = false;
  String? _error;

  Future<void> _confirm() async {
    if (_kind == null) {
      setState(() => _error = 'Escolhe Particular ou Profissional.');
      return;
    }
    if (!_dac7Ack) {
      setState(
        () => _error =
            'Confirma que leste o aviso sobre reporte de plataformas (DAC7).',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await SellerProfessionalService.declareSellerKind(
        kind: _kind!,
        dac7Ack: true,
        dac7Version: FiscalPlatformPolicy.dac7NoticeVersion,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Não foi possível guardar: $e';
      });
    }
  }

  Widget _choice({
    required String value,
    required String title,
    required String subtitle,
  }) {
    final selected = _kind == value;
    return InkWell(
      onTap: _saving ? null : () => setState(() => _kind = value),
      borderRadius: FleaberRadius.circularMd,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFE8F6F7) : const Color(0xFFF7F9FA),
          borderRadius: FleaberRadius.circularMd,
          border: Border.all(
            color: selected ? FleaberColors.teal : const Color(0xFFD5E4E6),
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 15,
                color: FleaberColors.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: GoogleFonts.inter(
                fontSize: 12,
                height: 1.35,
                color: FleaberColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 44,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFD0D5D8),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Text(
            'Antes de vender',
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: FleaberColors.text,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Escolhe o teu estatuto (nada vem pré-seleccionado). '
            'Vendedores já existentes: declara na próxima entrada em Conta '
            'antes de novas vendas; as encomendas antigas continuam acessíveis. '
            'Profissionais: KYC/ID + dados comerciais (reutilizamos Stripe KYC '
            'quando possível); distintivo só após validação. '
            'Comissão e Proteção são iguais para Particular e Pro.',
            style: GoogleFonts.inter(
              fontSize: 13,
              height: 1.4,
              color: FleaberColors.muted,
            ),
          ),
          const SizedBox(height: 14),
          _choice(
            value: 'particular',
            title: 'Particular',
            subtitle:
                'Vendas ocasionais de bens pessoais — em regra sem fatura '
                'comercial pela Fleaber. Sem distintivo «Profissional».',
          ),
          const SizedBox(height: 10),
          _choice(
            value: 'professional',
            title: 'Profissional',
            subtitle:
                'Actividade comercial. Precisas de verificação (KYC) antes '
                'de vender. Faturas dos teus bens: o teu sistema (opcional '
                'anexar à encomenda). A Fleaber não obriga Moloni ao vendedor.',
          ),
          const SizedBox(height: 14),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _dac7Ack,
            activeColor: FleaberColors.teal,
            onChanged: _saving
                ? null
                : (v) => setState(() => _dac7Ack = v == true),
            title: Text(
              FiscalPlatformPolicy.dac7NoticePt,
              style: GoogleFonts.inter(
                fontSize: 12,
                height: 1.35,
                color: FleaberColors.text,
              ),
            ),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: GoogleFonts.inter(
                color: Colors.red.shade700,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          FleaberPrimaryButton(
            label: 'Continuar',
            loading: _saving,
            onPressed: _saving ? null : _confirm,
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Text('Agora não'),
          ),
        ],
      ),
    );
  }
}
