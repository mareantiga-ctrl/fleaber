import '/backend/supabase/supabase.dart';
import '/utils/pt_nif.dart';

/// Dados de faturação do comprador (Conta + checkout). Privados.
/// L2: NIF opcional para consumidor final; obrigatório se pedir fatura ou
/// sujeito passivo IVA. L9: alterar NIF no perfil NÃO muda snapshots em orders.
class BuyerBillingProfile {
  const BuyerBillingProfile({
    required this.userId,
    this.invoiceNif,
    this.invoiceName,
    this.wantInvoice = false,
    this.preferConsumidorFinal = true,
    this.invoiceNifCountry = 'PT',
    this.isIvaTaxablePerson = false,
  });

  final String userId;
  final String? invoiceNif;
  final String? invoiceName;
  final bool wantInvoice;
  final bool preferConsumidorFinal;
  final String invoiceNifCountry;
  final bool isIvaTaxablePerson;

  bool get nifRequired => wantInvoice || isIvaTaxablePerson;

  bool get isConsumidorFinal =>
      !isIvaTaxablePerson &&
      (preferConsumidorFinal ||
          !wantInvoice ||
          (invoiceNif == null || invoiceNif!.trim().isEmpty));

  factory BuyerBillingProfile.empty(String userId) => BuyerBillingProfile(
        userId: userId,
        preferConsumidorFinal: true,
        wantInvoice: false,
      );

  factory BuyerBillingProfile.fromProfileMap(Map<String, dynamic> m) {
    return BuyerBillingProfile(
      userId: (m['id'] ?? m['user_id'] ?? '').toString(),
      invoiceNif: m['invoice_nif']?.toString(),
      invoiceName: m['invoice_name']?.toString(),
      wantInvoice: m['want_invoice'] == true,
      preferConsumidorFinal: m['prefer_consumidor_final'] != false,
      invoiceNifCountry:
          (m['invoice_nif_country']?.toString().trim().isNotEmpty == true)
              ? m['invoice_nif_country'].toString().trim().toUpperCase()
              : 'PT',
      isIvaTaxablePerson: m['is_iva_taxable_person'] == true,
    );
  }

  Map<String, dynamic> toProfilePatch() {
    final country = (invoiceNifCountry.trim().isEmpty)
        ? 'PT'
        : invoiceNifCountry.trim().toUpperCase();
    final nif = country == 'PT'
        ? PtNif.normalizePt(invoiceNif)
        : PtNif.normalize(invoiceNif);
    final want = (wantInvoice || isIvaTaxablePerson) && nif.isNotEmpty;
    return {
      'invoice_nif': nif.isEmpty ? null : nif,
      'invoice_name': (invoiceName ?? '').trim().isEmpty
          ? null
          : invoiceName!.trim(),
      'want_invoice': want,
      'prefer_consumidor_final': !want && !isIvaTaxablePerson,
      'invoice_nif_country': country,
      'is_iva_taxable_person': isIvaTaxablePerson,
    };
  }
}

abstract final class BuyerBillingService {
  static Future<BuyerBillingProfile> loadOwn(String userId) async {
    final row = await SupaFlow.client
        .from('profiles')
        .select(
          'id, invoice_nif, invoice_name, want_invoice, '
          'prefer_consumidor_final, invoice_nif_country, '
          'is_iva_taxable_person',
        )
        .eq('id', userId)
        .maybeSingle();
    if (row == null) return BuyerBillingProfile.empty(userId);
    return BuyerBillingProfile.fromProfileMap(Map<String, dynamic>.from(row));
  }

  static Future<BuyerBillingProfile> saveOwn(BuyerBillingProfile profile) async {
    final patch = profile.toProfilePatch();
    final country = (patch['invoice_nif_country'] as String?) ?? 'PT';
    final nif = patch['invoice_nif']?.toString();
    final required = profile.nifRequired;
    final err = PtNif.validationMessage(
      nif,
      required: required,
      country: country,
    );
    if (err != null) throw StateError(err);
    final row = await SupaFlow.client
        .from('profiles')
        .update(patch)
        .eq('id', profile.userId)
        .select(
          'id, invoice_nif, invoice_name, want_invoice, '
          'prefer_consumidor_final, invoice_nif_country, '
          'is_iva_taxable_person',
        )
        .single();
    return BuyerBillingProfile.fromProfileMap(Map<String, dynamic>.from(row));
  }
}
