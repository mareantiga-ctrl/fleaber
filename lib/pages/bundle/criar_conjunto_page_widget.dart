import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/backend/supabase/supabase.dart';
import '/batata_bundle_discounts.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/hub/widgets/fleahub_site_chrome.dart';
import '/index.dart';
import '/utils/fee_calculator.dart';
import '/utils/fleaber_colors.dart';
import '/utils/fleaber_radius.dart';
import '/widgets/batata_cached_image.dart';
import '/widgets/fleaber_cookie_consent_banner.dart';
import '/widgets/fleaber_primary_button.dart';

class CriarConjuntoPageWidget extends StatefulWidget {
  const CriarConjuntoPageWidget({
    super.key,
    required this.sellerId,
    this.initialProductId,
  });

  final String sellerId;
  final String? initialProductId;

  static String routeName = 'CriarConjunto';
  static String routePath = '/criarConjunto';

  @override
  State<CriarConjuntoPageWidget> createState() => _CriarConjuntoPageWidgetState();
}

class _CriarConjuntoPageWidgetState extends State<CriarConjuntoPageWidget> {
  bool _loading = true;
  BundleDiscountTiers _tiers = const BundleDiscountTiers();
  List<ProductsRow> _products = [];
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sid = widget.sellerId;
    final tiers = await fetchSellerBundleDiscounts(sid);
    final rows = await ProductsTable().queryRows(
      queryFn: (q) => q
          .eqOrNull('seller_id', sid)
          .eq('list_on_marketplace', true)
          .eq('is_sold', false)
          .order('created_at', ascending: false),
      limit: 40,
    );
    if (!mounted) return;
    setState(() {
      _tiers = tiers;
      _products = rows;
      _loading = false;
      final init = widget.initialProductId?.trim();
      if (init != null && init.isNotEmpty) {
        _selected.add(init);
      }
    });
  }

  List<ProductsRow> get _selectedProducts => _products
      .where((p) => p.id != null && _selected.contains(p.id))
      .toList();

  /// LM-01602 — Hub desktop must use site chrome (parity with Ver conjunto).
  bool get _useHubChrome =>
      kIsWeb && MediaQuery.sizeOf(context).width >= 1024;

  int _gridCrossAxisCount(double width) {
    if (width >= 1280) return 4;
    if (width >= 900) return 3;
    return 2;
  }

  double _gridChildAspect(double width) {
    // Phone: taller; Hub wide: avoid gray stretched tiles (E94 B1).
    if (width >= 1024) return 0.72;
    if (width >= 700) return 0.62;
    return 0.58;
  }

  @override
  Widget build(BuildContext context) {
    final totals = calculateBundleTotals(
      products: _selectedProducts,
      tiers: _tiers,
    );
    final savings = totals.discountEur;
    final hub = _useHubChrome;

    final gridBody = _loading
        ? const Center(
            child: CircularProgressIndicator(color: FleaberColors.teal),
          )
        : _buildSelectableGrid(hub: hub);

    final footer = _buildFooter(totals: totals, hub: hub);

    if (hub) {
      // FleaHubSiteScaffold puts body in a SliverToBoxAdapter (unbounded
      // height) — use a Column shell so the product grid can Expand.
      return Scaffold(
        backgroundColor: FleaberColors.bgTint,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: FleaHubSiteLayout.maxContentWidth(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const FleaHubSiteTopBar(),
                  if (FleaHubSiteLayout.showsLeftRail(context))
                    const FleaHubTopBarBleed(),
                  Padding(
                    padding: FleaHubSiteLayout.pagePadding(context)
                        .copyWith(top: 8, bottom: 4),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Fechar',
                          onPressed: () => context.safePop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Cria um conjunto',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w800,
                            fontSize: FleaHubSiteLayout.typeDisplay,
                            color: FleaberColors.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (savings > 0)
                    Padding(
                      padding: FleaHubSiteLayout.pagePadding(context)
                          .copyWith(top: 4, bottom: 4),
                      child: _savingsBanner(savings, totals.discountPct),
                    ),
                  Expanded(child: gridBody),
                  footer,
                  const FleaHubSiteFooter(),
                  ListenableBuilder(
                    listenable: FleaberCookieConsentBanner.consentAccepted,
                    builder: (context, _) {
                      final size = MediaQuery.sizeOf(context);
                      final reserve =
                          FleaberCookieConsentBanner.consentAccepted.value
                              ? 28.0
                              : FleaberCookieConsentBanner
                                  .scrollReserveForViewport(
                                  width: size.width,
                                  height: size.height,
                                );
                      return SizedBox(height: reserve);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Color(0xFF101518)),
          onPressed: () => context.safePop(),
        ),
        title: Text(
          'Cria um conjunto',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 17),
        ),
      ),
      body: Column(
        children: [
          if (savings > 0) _savingsBanner(savings, totals.discountPct),
          Expanded(child: gridBody),
          footer,
        ],
      ),
    );
  }

  Widget _savingsBanner(double savings, double discountPct) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F5E9),
        borderRadius: _useHubChrome
            ? FleaberRadius.circularSm
            : BorderRadius.zero,
      ),
      child: Text(
        '${discountPct.toStringAsFixed(0)}% de desconto aplicado. Poupas ${formatEuros(savings)}',
        style: GoogleFonts.inter(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF2E7D32),
        ),
      ),
    );
  }

  Widget _buildSelectableGrid({required bool hub}) {
    final w = MediaQuery.sizeOf(context).width;
    final pad = hub
        ? FleaHubSiteLayout.pagePadding(context)
        : const EdgeInsets.all(12);
    final cols = _gridCrossAxisCount(w);
    final aspect = _gridChildAspect(w);

    if (_products.isEmpty) {
      return Center(
        child: Text(
          'Sem artigos disponíveis para conjunto.',
          style: GoogleFonts.inter(color: FleaberColors.muted),
        ),
      );
    }

    return GridView.builder(
      padding: pad.copyWith(top: 8, bottom: 12),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: aspect,
      ),
      itemCount: _products.length,
      itemBuilder: (context, i) {
        final p = _products[i];
        final id = p.id ?? '';
        final selected = _selected.contains(id);
        final thumb = p.imageUrls.isNotEmpty ? p.imageUrls.first : null;
        return Material(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: FleaberRadius.circularMd,
            side: BorderSide(
              color: selected ? FleaberColors.teal : const Color(0xFFD5DDE3),
              width: selected ? 1.6 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: id.isEmpty
                ? null
                : () => setState(() {
                      if (selected) {
                        _selected.remove(id);
                      } else {
                        _selected.add(id);
                      }
                    }),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      thumb != null
                          ? BatataCachedNetworkImage(
                              imageUrl: thumb,
                              fit: BoxFit.cover,
                            )
                          : const ColoredBox(
                              color: Color(0xFFF0F4F6),
                              child: Icon(
                                Icons.image_outlined,
                                color: Color(0xFF9AA5AE),
                              ),
                            ),
                      if (selected)
                        const Positioned(
                          top: 8,
                          right: 8,
                          child: Icon(
                            Icons.check_circle_rounded,
                            color: FleaberColors.teal,
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        p.title ?? 'Artigo',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: FleaberColors.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatEuros(p.price ?? 0),
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: FleaberColors.teal,
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: id.isEmpty
                            ? null
                            : () => setState(() {
                                  if (selected) {
                                    _selected.remove(id);
                                  } else {
                                    _selected.add(id);
                                  }
                                }),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: FleaberColors.teal,
                          side: const BorderSide(color: FleaberColors.teal),
                          backgroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          selected ? 'Retirar' : 'Adicionar',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFooter({
    required ({
      double subtotal,
      double discountPct,
      double discountEur,
      double total
    }) totals,
    required bool hub,
  }) {
    final pad = hub
        ? FleaHubSiteLayout.pagePadding(context)
        : const EdgeInsets.symmetric(horizontal: 16);
    return SafeArea(
      top: false,
      child: Container(
        padding: EdgeInsets.fromLTRB(pad.left, 12, pad.right, 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Color(0xFFE0E3E7))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (totals.subtotal > totals.total)
                    Text(
                      formatEuros(totals.subtotal),
                      style: GoogleFonts.inter(
                        decoration: TextDecoration.lineThrough,
                        color: const Color(0xFF8A8D93),
                        fontSize: 12,
                      ),
                    ),
                  Text(
                    formatEuros(totals.total),
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
            ),
            FleaberPrimaryButton(
              label: 'Ver o conjunto',
              onPressed: _selected.length < 2
                  ? null
                  : () {
                      context.pushNamed(
                        VerConjuntoPageWidget.routeName,
                        queryParameters: {
                          'sellerId': serializeParam(
                            widget.sellerId,
                            ParamType.String,
                          ),
                          'productIds': serializeParam(
                            _selected.join(','),
                            ParamType.String,
                          ),
                        },
                      );
                    },
            ),
          ],
        ),
      ),
    );
  }
}
