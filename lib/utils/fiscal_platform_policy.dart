/// L1/L6/L7 Owner answers — platform fiscal policy (Mare Antiga).
/// Real Moloni emit stays blocked until fiscal config validated (NO-GO).
abstract final class FiscalPlatformPolicy {
  static const issuerName = 'Mare Antiga';
  static const dpdContractHolder = 'Mare Antiga';

  /// L7 — IVA PT continental national rate (parametrizable; mirrored in BD).
  static const ivaRateNationalPt = 0.23;

  /// L7 — IVA already included in displayed Proteção / portes; never raise UI.
  static const ivaIncludedInDisplayedPrices = true;

  /// L9 — retain fiscal snapshots ~10 civil years (PT).
  static const fiscalRetentionYears = 10;

  static const dac7NoticeVersion = 'dac7-notice-v1-owner-2026-12-14';

  /// L3 — DAC7 ack copy (thresholds ≠ tax exemption).
  static const dac7NoticePt =
      'A Fleaber conta a actividade de vendedores desde o 1.º dia e pode '
      'ter de reportar anualmente (até 31 de janeiro) vendedores com '
      '≥30 operações ou >2 000 € no ano civil (DAC7 / regras de plataformas). '
      'Estes limiares NÃO são isenção fiscal pessoal. Confirma que leste isto '
      'antes da primeira venda.';

  /// Split gross cents (IVA included) → net + IVA euros.
  static ({double net, double iva}) splitGrossCents(int grossCents) {
    if (grossCents <= 0) return (net: 0, iva: 0);
    final gross = grossCents / 100.0;
    final net =
        double.parse((gross / (1 + ivaRateNationalPt)).toStringAsFixed(2));
    final iva = double.parse((gross - net).toStringAsFixed(2));
    return (net: net, iva: iva);
  }

  /// L6 line plan for platform Moloni (simulate): Proteção always if >0;
  /// Portes DPD only when platform postage applies (not hand / seller-ship).
  static List<Map<String, Object?>> platformInvoiceLines({
    required int protectionCents,
    required int postageCents,
    required bool platformDpdPostage,
  }) {
    final lines = <Map<String, Object?>>[];
    if (protectionCents > 0) {
      final s = splitGrossCents(protectionCents);
      lines.add({
        'code': 'protecao_fleaber',
        'label': 'Proteção Fleaber',
        'gross_cents': protectionCents,
        'net_eur': s.net,
        'iva_eur': s.iva,
      });
    }
    if (platformDpdPostage && postageCents > 0) {
      final s = splitGrossCents(postageCents);
      lines.add({
        'code': 'portes_dpd',
        'label': 'Portes DPD',
        'gross_cents': postageCents,
        'net_eur': s.net,
        'iva_eur': s.iva,
        'contract_holder': dpdContractHolder,
      });
    }
    return lines;
  }
}
