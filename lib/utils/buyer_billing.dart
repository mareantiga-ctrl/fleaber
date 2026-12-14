import '/backend/supabase/supabase.dart';
import '/utils/pt_nif.dart';

/// Dados de faturação do comprador (Conta + checkout). Privados.
class BuyerBillingProfile {
  const BuyerBillingProfile({
    required this.userId,
    this.invoiceNif,
    this.invoiceName,
    this.wantInvoice = false,
    this.preferConsumidorFinal = true,
    this.invoiceNifCountry = 'PT',
  });

  final String userId;
  final String? invoiceNif;
  final String? invoiceName;
  final bool wantInvoice;
  final bool preferConsumidorFinal;
  final String invoiceNifCountry;

  bool get isConsumidorFinal =>
      preferConsumidorFinal ||
      !wantInvoice ||
      (invoiceNif == null || invoiceNif!.trim().isEmpty);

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
    );
  }

  Map<String, dynamic> toProfilePatch() {
    final nif = PtNif.normalize(invoiceNif);
    final want = wantInvoice && nif.isNotEmpty;
    return {
      'invoice_nif': nif.isEmpty ? null : nif,
      'invoice_name': (invoiceName ?? '').trim().isEmpty
          ? null
          : invoiceName!.trim(),
      'want_invoice': want,
      'prefer_consumidor_final': !want,
      'invoice_nif_country':
          (invoiceNifCountry.trim().isEmpty) ? 'PT' : invoiceNifCountry.trim(),
    };
  }
}

abstract final class BuyerBillingService {
  static Future<BuyerBillingProfile> loadOwn(String userId) async {
    final row = await SupaFlow.client
        .from('profiles')
        .select(
          'id, invoice_nif, invoice_name, want_invoice, '
          'prefer_consumidor_final, invoice_nif_country',
        )
        .eq('id', userId)
        .maybeSingle();
    if (row == null) return BuyerBillingProfile.empty(userId);
    return BuyerBillingProfile.fromProfileMap(Map<String, dynamic>.from(row));
  }

  static Future<BuyerBillingProfile> saveOwn(BuyerBillingProfile profile) async {
    final patch = profile.toProfilePatch();
    final country = (patch['invoice_nif_country'] as String?) ?? 'PT';
    if (country == 'PT') {
      final nif = patch['invoice_nif']?.toString();
      if (nif != null && nif.isNotEmpty && !PtNif.isValidPt(nif)) {
        throw StateError('NIF inválido.');
      }
    }
    final row = await SupaFlow.client
        .from('profiles')
        .update(patch)
        .eq('id', profile.userId)
        .select(
          'id, invoice_nif, invoice_name, want_invoice, '
          'prefer_consumidor_final, invoice_nif_country',
        )
        .single();
    return BuyerBillingProfile.fromProfileMap(Map<String, dynamic>.from(row));
  }
}
