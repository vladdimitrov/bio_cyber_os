import '../../../core/services/food_illustration.dart';
import '../../../core/services/product_photo.dart';
import '../../../core/widgets/product_photo.dart';
import '../../../core/widgets/cyber_ui.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:bio_cyber_os/l10n/app_localizations.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/macro_display.dart';
import '../../../core/services/recipe_ingredients_store.dart';
import '../../../core/supabase_error_message.dart';
import '../../../core/models/ingredient.dart';
import '../../../core/models/supplement.dart';
import '../../../core/services/global_barcode_lookup_service.dart';
import '../../../core/services/stack_keyword_scanner.dart';
import '../../../core/widgets/bio_cyber_search_bar.dart';
import '../../../core/widgets/diet_indicator_badges.dart';
import '../../food/screens/barcode_scanner_screen.dart';

List<Map<String, dynamic>> _filterLibraryRowsByName(
  List<Map<String, dynamic>> rows,
  String query,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return List<Map<String, dynamic>>.from(rows);
  return rows
      .where((r) => (r['name'] ?? '').toString().toLowerCase().contains(q))
      .toList(growable: false);
}

/// Name substring or barcode / GTIN match (normalized lowercase).
List<Map<String, dynamic>> _filterRowsByNameAndBarcode(
  List<Map<String, dynamic>> rows,
  String query,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return List<Map<String, dynamic>>.from(rows);
  return rows
      .where((r) {
        final name = (r['name'] ?? '').toString().toLowerCase();
        final bc = (r['barcode'] ?? '').toString().toLowerCase().replaceAll(
          RegExp(r'\s'),
          '',
        );
        final qq = q.replaceAll(RegExp(r'\s'), '');
        if (qq.isEmpty) return true;
        return name.contains(q) || bc.contains(qq) || bc == qq;
      })
      .toList(growable: false);
}

List<Map<String, dynamic>> _filterIngredientRows(
  List<Map<String, dynamic>> rows,
  String query,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return List<Map<String, dynamic>>.from(rows);
  return rows
      .where((r) {
        final name = (r['name'] ?? '').toString().toLowerCase();
        final bc = (r['barcode'] ?? '').toString().toLowerCase();
        return name.contains(q) || bc.contains(q);
      })
      .toList(growable: false);
}

List<Map<String, dynamic>> _filterSupplementRows(
  List<Map<String, dynamic>> rows,
  String query,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return List<Map<String, dynamic>>.from(rows);
  return rows
      .where((r) {
        final name = (r['name'] ?? '').toString().toLowerCase();
        final dosage = (r['daily_dosage'] ?? '').toString().toLowerCase();
        final unit = (r['unit_type'] ?? '').toString().toLowerCase();
        final time = (r['scheduled_time'] ?? '').toString().toLowerCase();
        final bc = (r['barcode'] ?? '').toString().toLowerCase().replaceAll(
          RegExp(r'\s'),
          '',
        );
        final qq = q.replaceAll(RegExp(r'\s'), '');
        return name.contains(q) ||
            dosage.contains(q) ||
            unit.contains(q) ||
            time.contains(q) ||
            (qq.isNotEmpty && (bc.contains(qq) || bc == qq));
      })
      .toList(growable: false);
}

enum LibraryBarcodeScanTab { ingredients, supplements, medications }

GlobalBarcodeLibraryTab _mapLibraryTabToGlobal(LibraryBarcodeScanTab tab) {
  switch (tab) {
    case LibraryBarcodeScanTab.ingredients:
      return GlobalBarcodeLibraryTab.ingredients;
    case LibraryBarcodeScanTab.supplements:
      return GlobalBarcodeLibraryTab.supplements;
    case LibraryBarcodeScanTab.medications:
      return GlobalBarcodeLibraryTab.medications;
  }
}

/// Red keyword chips vs green “all clear” when none of the terms appear.
Widget _buildStackKeywordCompliance(
  BuildContext context,
  StackKeywordReport report,
) {
  final loc = AppLocalizations.of(context)!;
  const gold = AppColors.cyberGold;
  if (report.anyDetected) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          loc.libraryLabelScanTitle,
          style: const TextStyle(
            color: gold,

            fontWeight: FontWeight.w800,
            fontSize: 11,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: report.detectedLabels
              .map(
                (label) => Chip(
                  label: Text(
                    label.toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,

                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  backgroundColor: Colors.red.shade800,
                  padding: EdgeInsets.zero,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              )
              .toList(growable: false),
        ),
      ],
    );
  }
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      border: Border.all(color: const Color(0xFF22C55E), width: 1),
    ),
    child: Row(
      children: [
        const Icon(Icons.verified_outlined, color: Color(0xFF22C55E), size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            loc.libraryNoFlagsMatched,
            style: const TextStyle(
              color: Color(0xFF22C55E),

              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ],
    ),
  );
}

Future<bool> _showExternalCatalogImportDialog(
  BuildContext context, {
  required GlobalCatalogProduct product,
  required String barcode,
}) async {
  const bg = Color(0xFF070B12);
  const gold = AppColors.cyberGold;

  final scanText = [
    product.ingredientsSearchText,
    product.name,
    if ((product.brand ?? '').trim().isNotEmpty) product.brand!,
  ].join('\n');
  final report = scanStackKeywords(scanText);
  final preview = product.ingredientsSearchText.trim();
  final previewShort = preview.length > 720
      ? '${preview.substring(0, 720)}…'
      : preview;

  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        backgroundColor: bg,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        title: const Text(
          'EXTERNAL DATABASE HIT',
          style: TextStyle(
            color: gold,

            fontWeight: FontWeight.w800,
            fontSize: 14,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (product.imageUrl != null)
                Center(
                  child: ProductPhoto(
                    url: product.imageUrl,
                    size: 130,
                    showSource: true,
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                product.sourceLabel.toUpperCase(),
                style: const TextStyle(
                  color: Color(0xFF88CCFF),

                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                product.name,
                style: const TextStyle(
                  color: Color(0xFFE6EDF3),

                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  height: 1.3,
                ),
              ),
              if ((product.brand ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Brand: ${product.brand}',
                  style: const TextStyle(
                    color: Color(0xFFE6EDF3),

                    fontSize: 12,
                    height: 1.3,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                'Barcode: $barcode',
                style: const TextStyle(color: Color(0xFF88CCFF), fontSize: 11),
              ),
              if (previewShort.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'LABEL / INGREDIENTS (PREVIEW)',
                  style: TextStyle(
                    color: gold,

                    fontWeight: FontWeight.w800,
                    fontSize: 10,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 6),
                SelectableText(
                  previewShort,
                  style: const TextStyle(
                    color: Color(0xFFE6EDF3),

                    fontSize: 11,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _buildStackKeywordCompliance(ctx, report),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'CANCEL',
              style: TextStyle(
                color: Color(0xFF88CCFF),
                fontFamily: 'monospace',
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'IMPORT TO MY LIBRARY',
              style: TextStyle(color: gold, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      );
    },
  );
  return res == true;
}

Future<void> _supabaseInsertPreferringOptionalBrandFields(
  SupabaseClient client,
  String table,
  Map<String, dynamic> baseRow, {
  required String brand,
  required String ingredientsList,
}) async {
  final b = brand.trim();
  final ing = ingredientsList.trim();
  if (b.isEmpty && ing.isEmpty) {
    await client.from(table).insert(baseRow);
    return;
  }
  final extended = Map<String, dynamic>.from(baseRow);
  if (b.isNotEmpty) extended['brand'] = b;
  if (ing.isNotEmpty) extended['ingredients_list'] = ing;
  try {
    await client.from(table).insert(extended);
  } catch (_) {
    await client.from(table).insert(baseRow);
  }
}

Future<void> _supabaseUpdatePreferringOptionalBrandFields(
  SupabaseClient client,
  String table,
  Map<String, dynamic> payload,
  Object id, {
  required String brand,
  required String ingredientsList,
}) async {
  final b = brand.trim();
  final ing = ingredientsList.trim();
  if (b.isEmpty && ing.isEmpty) {
    await client.from(table).update(payload).eq('id', id);
    return;
  }
  final extended = Map<String, dynamic>.from(payload);
  if (b.isNotEmpty) extended['brand'] = b;
  if (ing.isNotEmpty) extended['ingredients_list'] = ing;
  try {
    await client.from(table).update(extended).eq('id', id);
  } catch (_) {
    await client.from(table).update(payload).eq('id', id);
  }
}

enum _BarcodeHitKind { ingredient, supplement, medication }

class _BarcodeTableHit {
  final _BarcodeHitKind kind;
  final Map<String, dynamic> row;

  const _BarcodeTableHit(this.kind, this.row);
}

Future<Map<String, dynamic>?> _selectFirstRowByBarcode(
  SupabaseClient client,
  String table,
  String code,
) async {
  if (code.isEmpty) return null;
  try {
    final res = await client.from(table).select().eq('barcode', code).limit(1);
    final list = res as List?;
    if (list == null || list.isEmpty) return null;
    return Map<String, dynamic>.from(list.first as Map);
  } catch (_) {
    return null;
  }
}

Future<_BarcodeTableHit?> _lookupBarcodeInLibraryTables(
  SupabaseClient client,
  String code,
) async {
  final c = code.trim();
  if (c.isEmpty) return null;
  final ing = await _selectFirstRowByBarcode(client, 'ingredients', c);
  if (ing != null) return _BarcodeTableHit(_BarcodeHitKind.ingredient, ing);
  final sup = await _selectFirstRowByBarcode(client, 'supplements', c);
  if (sup != null) return _BarcodeTableHit(_BarcodeHitKind.supplement, sup);
  final med = await _selectFirstRowByBarcode(client, 'medications', c);
  if (med != null) return _BarcodeTableHit(_BarcodeHitKind.medication, med);
  return null;
}

Future<void> _runLibraryBarcodeScanFlow(
  BuildContext context, {
  required SupabaseClient client,
  required LibraryBarcodeScanTab tab,
  required void Function(bool busy) setLookupBusy,
  required VoidCallback onReload,
  required TextEditingController searchController,
}) async {
  final messenger = ScaffoldMessenger.of(context);

  final res = await BarcodeScannerScreen.pushForResult(
    context,
    pickCodeOnly: true,
  );
  if (!context.mounted || res == null) return;
  final code = (res['barcode'] ?? '').toString().trim();
  if (code.isEmpty) return;

  searchController.text = code;
  searchController.selection = TextSelection.collapsed(offset: code.length);
  onReload();

  setLookupBusy(true);
  try {
    final hit = await _lookupBarcodeInLibraryTables(client, code);
    if (!context.mounted) return;

    if (hit != null) {
      switch (hit.kind) {
        case _BarcodeHitKind.ingredient:
          await showDialog<bool>(
            context: context,
            builder: (_) => _IngredientDialog(existing: hit.row),
          );
          break;
        case _BarcodeHitKind.supplement:
          await showDialog<bool>(
            context: context,
            builder: (_) => _SupplementDialog(existing: hit.row),
          );
          break;
        case _BarcodeHitKind.medication:
          await showDialog<bool>(
            context: context,
            builder: (_) => _MedicationDialog(existing: hit.row),
          );
          break;
      }
      if (!context.mounted) return;
      onReload();
      return;
    }

    final external = await GlobalBarcodeLookupService.lookupExternal(
      code,
      tab: _mapLibraryTabToGlobal(tab),
    );
    if (!context.mounted) return;

    if (external != null) {
      final import = await _showExternalCatalogImportDialog(
        context,
        product: external,
        barcode: code,
      );
      if (!context.mounted) return;
      if (import) {
        final catalogMap = external.toCatalogMap();
        switch (tab) {
          case LibraryBarcodeScanTab.ingredients:
            await showDialog<bool>(
              context: context,
              builder: (_) => _IngredientDialog(
                prefilledBarcode: code,
                catalogProduct: catalogMap,
              ),
            );
            break;
          case LibraryBarcodeScanTab.supplements:
            await showDialog<bool>(
              context: context,
              builder: (_) => _SupplementDialog(
                initialBarcode: code,
                catalogProduct: catalogMap,
              ),
            );
            break;
          case LibraryBarcodeScanTab.medications:
            await showDialog<bool>(
              context: context,
              builder: (_) => _MedicationDialog(
                initialBarcode: code,
                catalogProduct: catalogMap,
              ),
            );
            break;
        }
        if (context.mounted) onReload();
      }
      return;
    }

    messenger.showSnackBar(
      const SnackBar(
        content: Text('Barcode not recognized. Please add this item manually.'),
        duration: Duration(seconds: 4),
      ),
    );
    if (context.mounted) onReload();
  } finally {
    if (context.mounted) setLookupBusy(false);
  }
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  int _reloadTick = 0;
  final _initialSearch = List<String>.filled(4, '');
  Future<void> _searchAll() async {
    final hit = await showSearch<(int, String)?>(
      context: context,
      delegate: _CatalogSearchDelegate(context),
    );
    if (hit == null || !mounted) return;
    setState(() {
      _initialSearch[hit.$1] = hit.$2;
      _reloadTick++;
      _tabController.index = hit.$1;
    });
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _reload() => setState(() => _reloadTick++);

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF070B12);
    const cyan = Color(0xFF00E5E8);
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        title: Text(l10n.screenLibrary),
        actions: [
          IconButton(
            onPressed: _searchAll,
            icon: const Icon(Icons.search),
            tooltip: cyberTr(context, "Search all", "Търси навсякъде"),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: Theme.of(context).colorScheme.primary,
          unselectedLabelColor: const Color(0xFF8A9BAD),
          indicatorColor: Theme.of(context).colorScheme.primary,
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
          ),
          tabs: [
            Tab(text: l10n.libraryTabIngredients),
            Tab(text: l10n.libraryTabRecipes),
            Tab(text: l10n.navSupps),
            Tab(text: l10n.navMeds),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'library_fab',
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        backgroundColor: bg,
        foregroundColor: cyan,
        onPressed: () async {
          final idx = _tabController.index;
          bool? changed;
          if (idx == 0) {
            changed = await showDialog<bool>(
              context: context,
              builder: (_) => const _IngredientDialog(),
            );
          } else if (idx == 1) {
            changed = await showModalBottomSheet<bool>(
              context: context,
              isScrollControlled: true,
              backgroundColor: bg,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.zero,
              ),
              builder: (_) => const _RecipeBuilderSheet(),
            );
          } else if (idx == 2) {
            changed = await showDialog<bool>(
              context: context,
              builder: (_) => const _SupplementDialog(),
            );
          } else {
            changed = await showDialog<bool>(
              context: context,
              builder: (_) => const _MedicationDialog(),
            );
          }
          if (changed == true) _reload();
        },
        child: const Icon(Icons.add),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _IngredientsTab(
            initialSearch: _initialSearch[0],
            key: ValueKey('ing-$_reloadTick'),
            onChanged: _reload,
          ),
          _RecipesTab(
            initialSearch: _initialSearch[1],
            key: ValueKey('rec-$_reloadTick'),
            onChanged: _reload,
          ),
          _SupplementsTab(
            initialSearch: _initialSearch[2],
            key: ValueKey('sup-$_reloadTick'),
            onChanged: _reload,
          ),
          _MedsTab(
            initialSearch: _initialSearch[3],
            key: ValueKey('med-$_reloadTick'),
            onChanged: _reload,
          ),
        ],
      ),
    );
  }
}

class _MedsTab extends StatefulWidget {
  final VoidCallback onChanged;
  final String initialSearch;

  const _MedsTab({super.key, required this.onChanged, this.initialSearch = ""});

  @override
  State<_MedsTab> createState() => _MedsTabState();
}

class _MedsTabState extends State<_MedsTab> {
  final _client = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _future;
  List<Map<String, dynamic>> _rows = const [];
  final _searchCtrl = TextEditingController();
  bool _barcodeLookupBusy = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanBarcodeToFilter() async {
    await _runLibraryBarcodeScanFlow(
      context,
      client: _client,
      tab: LibraryBarcodeScanTab.medications,
      setLookupBusy: (b) {
        if (mounted) setState(() => _barcodeLookupBusy = b);
      },
      onReload: () {
        if (mounted) {
          setState(() {
            _future = _load();
          });
        }
        widget.onChanged();
      },
      searchController: _searchCtrl,
    );
  }

  Widget _ownershipBadge(Object? userId) {
    const cyan = Color(0xFF00E5E8);
    final uid = _client.auth.currentUser?.id;
    final isSystem = userId == null;
    final isPersonal = !isSystem && uid != null && userId.toString() == uid;
    final label = isSystem
        ? cyberTr(context, 'Catalog', 'Каталог')
        : (isPersonal
              ? cyberTr(context, 'Personal', 'Личен')
              : cyberTr(context, 'Shared', 'Споделен'));
    final color = isSystem
        ? const Color(0xFF757575)
        : (isPersonal ? cyan : const Color(0xFF88CCFF));
    return CyberStatusChip(label: label, color: color);
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final data = await _client.from('medications').select().order('name');
    return (data as List).cast<Map<String, dynamic>>();
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.text = widget.initialSearch;
    _future = _load();
  }

  Future<void> _refresh() async {
    final data = await _load();
    if (!mounted) return;
    setState(() {
      _rows = data;
      _future = Future.value(data);
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        Widget body;
        if (!snap.hasData) {
          if (snap.hasError) {
            body = Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                snap.error.toString(),
                style: const TextStyle(color: Color(0xFFE6EDF3)),
              ),
            );
          } else {
            body = const Center(child: CircularProgressIndicator());
          }
        } else {
          final rows = List<Map<String, dynamic>>.from(snap.data!);
          _rows = rows;
          final visible = _filterRowsByNameAndBarcode(rows, _searchCtrl.text);
          if (rows.isEmpty) {
            body = const Center(
              child: Text(
                'No meds',
                style: TextStyle(
                  color: Color(0xFFE6EDF3),
                  fontFamily: 'monospace',
                ),
              ),
            );
          } else if (visible.isEmpty) {
            body = const Center(
              child: Text(
                'NO MATCHES',
                style: TextStyle(
                  color: Color(0xFFE6EDF3),
                  fontFamily: 'monospace',
                ),
              ),
            );
          } else {
            body = ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final r = visible[index];
                final id = (r['id'] ?? '').toString();
                final name = (r['name'] ?? '').toString();
                final uid = _client.auth.currentUser?.id;
                final ownerId = r['user_id'];
                final isSystem = ownerId == null;
                final canEditDelete =
                    !isSystem && uid != null && ownerId.toString() == uid;

                return CyberProductCard(
                  child: ListTile(
                    leading: ProductPhoto(
                      url: catalogPhotoUrl(r['image_url']),
                      path: r['photo_path']?.toString(),
                      fallback: Icons.medication_liquid_outlined,
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(
                        color: Color(0xFFE6EDF3),

                        letterSpacing: 0.6,
                      ),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: _ownershipBadge(ownerId),
                    ),
                    trailing: canEditDelete
                        ? PopupMenuButton<int>(
                            tooltip: cyberTr(context, 'Actions', 'Действия'),
                            itemBuilder: (context) => [
                              PopupMenuItem(
                                value: 0,
                                child: ListTile(
                                  leading: const Icon(Icons.edit_outlined),
                                  title: Text(
                                    cyberTr(context, 'Edit', 'Редактирай'),
                                  ),
                                ),
                              ),
                              PopupMenuItem(
                                value: 1,
                                child: ListTile(
                                  leading: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.redAccent,
                                  ),
                                  title: Text(
                                    cyberTr(context, 'Delete', 'Изтрий'),
                                  ),
                                ),
                              ),
                            ],
                            onSelected: (value) async {
                              if (value == 0) {
                                await (() async {
                                  final changed = await showDialog<bool>(
                                    context: context,
                                    builder: (_) =>
                                        _MedicationDialog(existing: r),
                                  );
                                  if (changed == true) {
                                    await _refresh();
                                    widget.onChanged();
                                  }
                                })();
                              } else {
                                await (() async {
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  final ok = await _confirmDeleteDialog(
                                    context,
                                    title: 'DELETE MED',
                                    body: name,
                                  );
                                  if (!ok) return;
                                  setState(() {
                                    _rows = _rows
                                        .where(
                                          (x) =>
                                              (x['id'] ?? '').toString() != id,
                                        )
                                        .toList(growable: false);
                                    _future = Future.value(_rows);
                                  });
                                  try {
                                    final deleted = await _client
                                        .from('medications')
                                        .delete()
                                        .eq('id', r['id'])
                                        .select('id');
                                    if (deleted.isNotEmpty) {
                                      await removeOwnedProductPhoto(
                                        _client,
                                        r['photo_path'],
                                      );
                                    }
                                    if (mounted) _refresh();
                                  } on PostgrestException catch (e) {
                                    if (!mounted) return;
                                    if (e.code == '23503') {
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Error: Cannot delete a med that is already logged.',
                                          ),
                                          backgroundColor: Colors.redAccent,
                                          duration: Duration(seconds: 4),
                                        ),
                                      );
                                    } else {
                                      messenger.showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'DB Error: ${e.message}',
                                          ),
                                          backgroundColor: Colors.red,
                                        ),
                                      );
                                    }
                                  } catch (e) {
                                    if (!mounted) return;
                                    messenger.showSnackBar(
                                      SnackBar(
                                        content: Text('Error: $e'),
                                        backgroundColor: Colors.red,
                                      ),
                                    );
                                  }
                                })();
                              }
                            },
                          )
                        : null,
                  ),
                );
              },
            );
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: BioCyberSearchBar(
                controller: _searchCtrl,
                hintText: cyberTr(
                  context,
                  'Search medications',
                  'Търси лекарства',
                ),
                onChanged: (_) => setState(() {}),
                isLookupBusy: _barcodeLookupBusy,
                suffix: IconButton(
                  tooltip: 'Scan barcode / GTIN',
                  icon: const Icon(Icons.document_scanner_outlined),
                  color: AppColors.cyberGold,
                  onPressed: _barcodeLookupBusy ? null : _scanBarcodeToFilter,
                ),
              ),
            ),
            Expanded(child: body),
          ],
        );
      },
    );
  }
}

Future<bool> _confirmDeleteDialog(
  BuildContext context, {
  required String title,
  required String body,
}) async {
  const bg = Color(0xFF070B12);
  final res = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      title: Text(
        title,
        style: const TextStyle(
          color: Color(0xFFE6EDF3),
          fontFamily: 'monospace',
        ),
      ),
      content: Text(
        body,
        style: const TextStyle(
          color: Color(0xFFE6EDF3),
          fontFamily: 'monospace',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('CANCEL'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          child: const Text('DELETE'),
        ),
      ],
    ),
  );
  return res == true;
}

void _showSaveError(BuildContext context, Object e) {
  if (e is PostgrestException && e.code == '23505') {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('An item with this name already exists.')),
    );
    return;
  }
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(e.toString())));
}

class _IngredientsTab extends StatefulWidget {
  final VoidCallback onChanged;
  final String initialSearch;

  const _IngredientsTab({
    super.key,
    required this.onChanged,
    this.initialSearch = "",
  });

  @override
  State<_IngredientsTab> createState() => _IngredientsTabState();
}

class _IngredientsTabState extends State<_IngredientsTab> {
  final _client = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _future;
  final _searchCtrl = TextEditingController();
  bool _barcodeLookupBusy = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanBarcodeToFilter() async {
    await _runLibraryBarcodeScanFlow(
      context,
      client: _client,
      tab: LibraryBarcodeScanTab.ingredients,
      setLookupBusy: (b) {
        if (mounted) setState(() => _barcodeLookupBusy = b);
      },
      onReload: () {
        if (mounted) {
          setState(() {
            _future = _load();
          });
        }
        widget.onChanged();
      },
      searchController: _searchCtrl,
    );
  }

  Widget _ownershipBadge(Object? userId) {
    const cyan = Color(0xFF00E5E8);
    final uid = _client.auth.currentUser?.id;
    final isSystem = userId == null;
    final isPersonal = !isSystem && uid != null && userId.toString() == uid;
    final label = isSystem
        ? cyberTr(context, 'Catalog', 'Каталог')
        : (isPersonal
              ? cyberTr(context, 'Personal', 'Личен')
              : cyberTr(context, 'Shared', 'Споделен'));
    final color = isSystem
        ? const Color(0xFF757575)
        : (isPersonal ? cyan : const Color(0xFF88CCFF));
    return CyberStatusChip(label: label, color: color);
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final data = await _client.from('ingredients').select().order('name');
    return (data as List).cast<Map<String, dynamic>>();
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.text = widget.initialSearch;
    _future = _load();
  }

  void _refresh() => setState(() {
    _future = _load();
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        Widget body;
        if (!snap.hasData) {
          if (snap.hasError) {
            body = Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                snap.error.toString(),
                style: const TextStyle(color: Color(0xFFE6EDF3)),
              ),
            );
          } else {
            body = const Center(child: CircularProgressIndicator());
          }
        } else {
          final rows = List<Map<String, dynamic>>.from(snap.data!);
          final visible = _filterIngredientRows(rows, _searchCtrl.text);
          if (rows.isEmpty) {
            body = const Center(
              child: Text(
                'No ingredients',
                style: TextStyle(
                  color: Color(0xFFE6EDF3),
                  fontFamily: 'monospace',
                ),
              ),
            );
          } else if (visible.isEmpty) {
            body = const Center(
              child: Text(
                'NO MATCHES',
                style: TextStyle(
                  color: Color(0xFFE6EDF3),
                  fontFamily: 'monospace',
                ),
              ),
            );
          } else {
            body = ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final r = visible[index];
                final id = (r['id'] ?? '').toString();
                final name = (r['name'] ?? '').toString();
                final ingRow = Ingredient.fromJson(
                  Map<String, dynamic>.from(r),
                );
                final uid = _client.auth.currentUser?.id;
                final ownerId = r['user_id'];
                final isSystem = ownerId == null;
                final canEditDelete =
                    !isSystem && uid != null && ownerId.toString() == uid;
                return CyberProductCard(
                  child: ListTile(
                    leading: ProductPhoto(
                      url: catalogPhotoUrl(r['image_url']),
                      path: r['photo_path']?.toString(),
                      fallback: Icons.restaurant_outlined,
                      foodIllustrationIndex: foodIllustrationIndex(
                        name: name,
                        barcode: r['barcode'],
                        brand: r['brand'],
                      ),
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(
                        color: Color(0xFFE6EDF3),

                        letterSpacing: 0.6,
                      ),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _ownershipBadge(ownerId),
                            if (catalogPhotoUrl(r['image_url']) == null &&
                                (r['photo_path']?.toString().trim() ?? '')
                                    .isEmpty &&
                                foodIllustrationIndex(
                                      name: name,
                                      barcode: r['barcode'],
                                      brand: r['brand'],
                                    ) !=
                                    null)
                              CyberStatusChip(
                                label: cyberTr(
                                  context,
                                  'AI image',
                                  'AI изображение',
                                ),
                                color: Theme.of(context).colorScheme.secondary,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          MacroDisplay.macroLine(
                            MacroDisplay.asDouble(r['protein_per_100g']),
                            MacroDisplay.asDouble(r['carbs_per_100g']),
                            MacroDisplay.asDouble(r['fat_per_100g']),
                            MacroDisplay.asDouble(r['calories_per_100g']),
                            estimated: ingRow.isEstimated,
                          ),
                          style: const TextStyle(
                            color: Color(0xFF757575),

                            fontSize: 12,
                          ),
                        ),
                        if (ingRow.isEstimated)
                          Text(
                            AppLocalizations.of(context)!.aiEstimateLibrary,
                            style: const TextStyle(
                              color: Color(0xFF88CCFF),
                              fontSize: 11,
                            ),
                          ),
                        const SizedBox(height: 4),
                        DietIndicatorBadges(
                          isGlutenFree: ingRow.isGlutenFree,
                          glycemicIndex: ingRow.glycemicIndex,
                          allergenLevel: ingRow.allergenLevel,
                        ),
                      ],
                    ),
                    isThreeLine: true,
                    trailing: canEditDelete
                        ? PopupMenuButton<int>(
                            tooltip: cyberTr(context, 'Actions', 'Действия'),
                            itemBuilder: (context) => [
                              PopupMenuItem(
                                value: 0,
                                child: ListTile(
                                  leading: const Icon(Icons.edit_outlined),
                                  title: Text(
                                    cyberTr(context, 'Edit', 'Редактирай'),
                                  ),
                                ),
                              ),
                              PopupMenuItem(
                                value: 1,
                                child: ListTile(
                                  leading: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.redAccent,
                                  ),
                                  title: Text(
                                    cyberTr(context, 'Delete', 'Изтрий'),
                                  ),
                                ),
                              ),
                            ],
                            onSelected: (value) async {
                              if (value == 0) {
                                await (() async {
                                  final changed = await showDialog<bool>(
                                    context: context,
                                    builder: (_) =>
                                        _IngredientDialog(existing: r),
                                  );
                                  if (changed == true) {
                                    _refresh();
                                    widget.onChanged();
                                  }
                                })();
                              } else {
                                await (() async {
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  final ok = await _confirmDeleteDialog(
                                    context,
                                    title: 'DELETE INGREDIENT',
                                    body: name,
                                  );
                                  if (!ok) return;
                                  try {
                                    final deleted = await _client
                                        .from('ingredients')
                                        .delete()
                                        .eq('id', id)
                                        .select('id');
                                    if (deleted.isNotEmpty) {
                                      await removeOwnedProductPhoto(
                                        _client,
                                        r['photo_path'],
                                      );
                                    }
                                    if (!mounted) return;
                                    setState(() {
                                      _future = _load();
                                    });
                                    widget.onChanged();
                                  } catch (e) {
                                    if (!mounted) return;
                                    messenger.showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          supabaseWriteErrorMessage(e),
                                        ),
                                        backgroundColor: Colors.redAccent,
                                        showCloseIcon: true,
                                      ),
                                    );
                                    setState(() {
                                      _future = _load();
                                    });
                                  }
                                })();
                              }
                            },
                          )
                        : null,
                  ),
                );
              },
            );
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: BioCyberSearchBar(
                controller: _searchCtrl,
                hintText: cyberTr(
                  context,
                  'Search ingredients',
                  'Търси съставки',
                ),
                onChanged: (_) => setState(() {}),
                isLookupBusy: _barcodeLookupBusy,
                suffix: IconButton(
                  tooltip: 'Scan barcode / GTIN',
                  icon: const Icon(Icons.document_scanner_outlined),
                  color: AppColors.cyberGold,
                  onPressed: _barcodeLookupBusy ? null : _scanBarcodeToFilter,
                ),
              ),
            ),
            Expanded(child: body),
          ],
        );
      },
    );
  }
}

class _RecipesTab extends StatefulWidget {
  final VoidCallback onChanged;
  final String initialSearch;

  const _RecipesTab({
    super.key,
    required this.onChanged,
    this.initialSearch = "",
  });

  @override
  State<_RecipesTab> createState() => _RecipesTabState();
}

class _RecipesTabState extends State<_RecipesTab> {
  final _client = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _future;
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Widget _ownershipBadge(Object? userId) {
    const cyan = Color(0xFF00E5E8);
    final uid = _client.auth.currentUser?.id;
    final isSystem = userId == null;
    final isPersonal = !isSystem && uid != null && userId.toString() == uid;
    final label = isSystem
        ? cyberTr(context, 'Catalog', 'Каталог')
        : (isPersonal
              ? cyberTr(context, 'Personal', 'Личен')
              : cyberTr(context, 'Shared', 'Споделен'));
    final color = isSystem
        ? const Color(0xFF757575)
        : (isPersonal ? cyan : const Color(0xFF88CCFF));
    return CyberStatusChip(label: label, color: color);
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final data = await _client
        .from('recipes')
        .select(
          '*, recipe_ingredients(*, ingredients(name,protein_per_100g,carbs_per_100g,fat_per_100g,calories_per_100g))',
        )
        .order('name');
    return (data as List).cast<Map<String, dynamic>>();
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.text = widget.initialSearch;
    _future = _load();
  }

  void _refresh() => setState(() {
    _future = _load();
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        Widget body;
        if (!snap.hasData) {
          if (snap.hasError) {
            body = Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                snap.error.toString(),
                style: const TextStyle(color: Color(0xFFE6EDF3)),
              ),
            );
          } else {
            body = const Center(child: CircularProgressIndicator());
          }
        } else {
          final rows = List<Map<String, dynamic>>.from(snap.data!);
          final visible = _filterLibraryRowsByName(rows, _searchCtrl.text);
          if (rows.isEmpty) {
            body = const Center(
              child: Text(
                'No recipes',
                style: TextStyle(
                  color: Color(0xFFE6EDF3),
                  fontFamily: 'monospace',
                ),
              ),
            );
          } else if (visible.isEmpty) {
            body = const Center(
              child: Text(
                'NO MATCHES',
                style: TextStyle(
                  color: Color(0xFFE6EDF3),
                  fontFamily: 'monospace',
                ),
              ),
            );
          } else {
            body = ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final r = visible[index];
                final id = (r['id'] ?? '').toString();
                final name = (r['name'] ?? '').toString();
                final uid = _client.auth.currentUser?.id;
                final ownerId = r['user_id'];
                final isSystem = ownerId == null;
                final canEditDelete =
                    !isSystem && uid != null && ownerId.toString() == uid;
                return CyberProductCard(
                  child: ListTile(
                    leading: ProductPhoto(
                      url: catalogPhotoUrl(r['image_url']),
                      path: r['photo_path']?.toString(),
                      fallback: Icons.menu_book_outlined,
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(
                        color: Color(0xFFE6EDF3),

                        letterSpacing: 0.6,
                      ),
                    ),
                    subtitle: () {
                      final ri = r['recipe_ingredients'];
                      double tp = 0, tc = 0, tf = 0, tcal = 0;
                      final parts = <String>[];
                      double totalGrams = 0.0;
                      if (ri is List) {
                        for (final x in ri) {
                          if (x is! Map<String, dynamic>) continue;
                          final ing = x['ingredients'];
                          final ingName = ing is Map<String, dynamic>
                              ? (ing['name'] ?? '').toString()
                              : '';
                          final g = MacroDisplay.asDouble(x['amount_grams']);
                          totalGrams += g;
                          if (ing is Map<String, dynamic>) {
                            final factor = g / 100.0;
                            tp +=
                                MacroDisplay.asDouble(ing['protein_per_100g']) *
                                factor;
                            tc +=
                                MacroDisplay.asDouble(ing['carbs_per_100g']) *
                                factor;
                            tf +=
                                MacroDisplay.asDouble(ing['fat_per_100g']) *
                                factor;
                            tcal +=
                                MacroDisplay.asDouble(
                                  ing['calories_per_100g'],
                                ) *
                                factor;
                          }
                          if (ingName.isNotEmpty) {
                            parts.add('$ingName (${MacroDisplay.fmt(g)}g)');
                          }
                        }
                      }
                      final macroLine = MacroDisplay.macroLine(
                        tp,
                        tc,
                        tf,
                        tcal,
                      );
                      final detail =
                          'Total weight: ${MacroDisplay.fmt(totalGrams)}g | ${parts.join(', ')}';
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          _ownershipBadge(ownerId),
                          const SizedBox(height: 6),
                          Text(
                            'Recipe total: $macroLine',
                            style: const TextStyle(
                              color: Color(0xFF757575),

                              fontSize: 12,
                            ),
                          ),
                          if (parts.isNotEmpty)
                            Text(
                              detail,
                              style: const TextStyle(
                                color: Color(0xFF314453),

                                fontSize: 11,
                              ),
                            ),
                        ],
                      );
                    }(),
                    trailing: canEditDelete
                        ? PopupMenuButton<int>(
                            tooltip: cyberTr(context, 'Actions', 'Действия'),
                            itemBuilder: (context) => [
                              PopupMenuItem(
                                value: 0,
                                child: ListTile(
                                  leading: const Icon(Icons.edit_outlined),
                                  title: Text(
                                    cyberTr(context, 'Edit', 'Редактирай'),
                                  ),
                                ),
                              ),
                              PopupMenuItem(
                                value: 1,
                                child: ListTile(
                                  leading: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.redAccent,
                                  ),
                                  title: Text(
                                    cyberTr(context, 'Delete', 'Изтрий'),
                                  ),
                                ),
                              ),
                            ],
                            onSelected: (value) async {
                              if (value == 0) {
                                await (() async {
                                  const bg = Color(0xFF070B12);
                                  final changed =
                                      await showModalBottomSheet<bool>(
                                        context: context,
                                        isScrollControlled: true,
                                        backgroundColor: bg,
                                        shape: const RoundedRectangleBorder(
                                          borderRadius: BorderRadius.zero,
                                        ),
                                        builder: (_) => _RecipeBuilderSheet(
                                          existingRecipe: r,
                                        ),
                                      );
                                  if (changed == true) {
                                    _refresh();
                                    widget.onChanged();
                                  }
                                })();
                              } else {
                                await (() async {
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  final ok = await _confirmDeleteDialog(
                                    context,
                                    title: 'DELETE RECIPE',
                                    body: name,
                                  );
                                  if (!ok) return;
                                  try {
                                    final deleted = await _client
                                        .from('recipes')
                                        .delete()
                                        .eq('id', id)
                                        .select('id');
                                    if (deleted.isNotEmpty) {
                                      await removeOwnedProductPhoto(
                                        _client,
                                        r['photo_path'],
                                      );
                                    }
                                    if (!mounted) return;
                                    widget.onChanged();
                                  } catch (e) {
                                    if (!mounted) return;
                                    messenger.showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          supabaseWriteErrorMessage(e),
                                        ),
                                        backgroundColor: Colors.redAccent,
                                        showCloseIcon: true,
                                      ),
                                    );
                                  }
                                  if (mounted) _refresh();
                                })();
                              }
                            },
                          )
                        : null,
                  ),
                );
              },
            );
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: BioCyberSearchBar(
                controller: _searchCtrl,
                hintText: 'SEARCH RECIPES…',
                onChanged: (_) => setState(() {}),
              ),
            ),
            Expanded(child: body),
          ],
        );
      },
    );
  }
}

class _SupplementsTab extends StatefulWidget {
  final VoidCallback onChanged;
  final String initialSearch;

  const _SupplementsTab({
    super.key,
    required this.onChanged,
    this.initialSearch = "",
  });

  @override
  State<_SupplementsTab> createState() => _SupplementsTabState();
}

class _SupplementsTabState extends State<_SupplementsTab> {
  final _client = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _future;
  List<Map<String, dynamic>> _rows = const [];
  final _searchCtrl = TextEditingController();
  bool _barcodeLookupBusy = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanBarcodeToFilter() async {
    await _runLibraryBarcodeScanFlow(
      context,
      client: _client,
      tab: LibraryBarcodeScanTab.supplements,
      setLookupBusy: (b) {
        if (mounted) setState(() => _barcodeLookupBusy = b);
      },
      onReload: () {
        unawaited(_refresh());
        widget.onChanged();
      },
      searchController: _searchCtrl,
    );
  }

  Widget _ownershipBadge(Object? userId) {
    const cyan = Color(0xFF00E5E8);
    final uid = _client.auth.currentUser?.id;
    final isSystem = userId == null;
    final isPersonal = !isSystem && uid != null && userId.toString() == uid;
    final label = isSystem
        ? cyberTr(context, 'Catalog', 'Каталог')
        : (isPersonal
              ? cyberTr(context, 'Personal', 'Личен')
              : cyberTr(context, 'Shared', 'Споделен'));
    final color = isSystem
        ? const Color(0xFF757575)
        : (isPersonal ? cyan : const Color(0xFF88CCFF));
    return CyberStatusChip(label: label, color: color);
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final data = await _client.from('supplements').select().order('name');
    return (data as List).cast<Map<String, dynamic>>();
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.text = widget.initialSearch;
    _future = _load();
  }

  Future<void> _refresh() async {
    final data = await _load();
    if (!mounted) return;
    setState(() {
      _rows = data;
      _future = Future.value(data);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        Widget body;
        if (!snap.hasData) {
          if (snap.hasError) {
            body = Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                snap.error.toString(),
                style: const TextStyle(color: Color(0xFFE6EDF3)),
              ),
            );
          } else {
            body = const Center(child: CircularProgressIndicator());
          }
        } else {
          final rows = List<Map<String, dynamic>>.from(snap.data!);
          _rows = rows;
          final visible = _filterSupplementRows(rows, _searchCtrl.text);
          if (rows.isEmpty) {
            body = const Center(
              child: Text(
                'No supplements',
                style: TextStyle(
                  color: Color(0xFFE6EDF3),
                  fontFamily: 'monospace',
                ),
              ),
            );
          } else if (visible.isEmpty) {
            body = const Center(
              child: Text(
                'NO MATCHES',
                style: TextStyle(
                  color: Color(0xFFE6EDF3),
                  fontFamily: 'monospace',
                ),
              ),
            );
          } else {
            body = ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final r = visible[index];
                final id = (r['id'] ?? '').toString();
                final name = (r['name'] ?? '').toString();
                final dosage = (r['daily_dosage'] ?? '').toString();
                final unit = (r['unit_type'] ?? '').toString();
                final time = (r['scheduled_time'] ?? '').toString();
                final label = [
                  if (time.isNotEmpty) time,
                  name,
                  if (dosage.isNotEmpty || unit.isNotEmpty)
                    '$dosage $unit'.trim(),
                ].join(' - ');
                final sup = Supplement.fromJson(Map<String, dynamic>.from(r));
                final uid = _client.auth.currentUser?.id;
                final ownerId = r['user_id'];
                final isSystem = ownerId == null;
                final canEditDelete =
                    !isSystem && uid != null && ownerId.toString() == uid;

                return CyberProductCard(
                  child: ListTile(
                    leading: ProductPhoto(
                      url: catalogPhotoUrl(r['image_url']),
                      path: r['photo_path']?.toString(),
                      fallback: Icons.medication_outlined,
                    ),
                    title: Text(
                      label,
                      style: const TextStyle(
                        color: Color(0xFFE6EDF3),

                        letterSpacing: 0.6,
                      ),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        _ownershipBadge(ownerId),
                        const SizedBox(height: 6),
                        Text(
                          MacroDisplay.macroLine(
                            sup.protein,
                            sup.carbs,
                            sup.fat,
                            sup.calories,
                          ),
                          style: const TextStyle(
                            color: Color(0xFF757575),

                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 4),
                        DietIndicatorBadges(
                          isGlutenFree: sup.isGlutenFree,
                          glycemicIndex: sup.lowGlycemicIndex ? 55 : null,
                          allergenLevel: sup.allergenLevel,
                        ),
                      ],
                    ),
                    isThreeLine: true,
                    trailing: canEditDelete
                        ? PopupMenuButton<int>(
                            tooltip: cyberTr(context, 'Actions', 'Действия'),
                            itemBuilder: (context) => [
                              PopupMenuItem(
                                value: 0,
                                child: ListTile(
                                  leading: const Icon(Icons.edit_outlined),
                                  title: Text(
                                    cyberTr(context, 'Edit', 'Редактирай'),
                                  ),
                                ),
                              ),
                              PopupMenuItem(
                                value: 1,
                                child: ListTile(
                                  leading: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.redAccent,
                                  ),
                                  title: Text(
                                    cyberTr(context, 'Delete', 'Изтрий'),
                                  ),
                                ),
                              ),
                            ],
                            onSelected: (value) async {
                              if (value == 0) {
                                await (() async {
                                  final changed = await showDialog<bool>(
                                    context: context,
                                    builder: (_) =>
                                        _SupplementDialog(existing: r),
                                  );
                                  if (changed == true) {
                                    await _refresh();
                                    widget.onChanged();
                                  }
                                })();
                              } else {
                                await (() async {
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  final ok = await _confirmDeleteDialog(
                                    context,
                                    title:
                                        l10n.libraryDeleteDailyEssentialTitle,
                                    body: name,
                                  );
                                  if (!ok) return;
                                  setState(() {
                                    _rows = _rows
                                        .where(
                                          (x) =>
                                              (x['id'] ?? '').toString() != id,
                                        )
                                        .toList(growable: false);
                                    _future = Future.value(_rows);
                                  });
                                  try {
                                    final deleted = await _client
                                        .from('supplements')
                                        .delete()
                                        .eq('id', r['id'])
                                        .select('id');
                                    if (deleted.isNotEmpty) {
                                      await removeOwnedProductPhoto(
                                        _client,
                                        r['photo_path'],
                                      );
                                    }
                                    if (mounted) _refresh();
                                  } on PostgrestException catch (e) {
                                    if (!mounted) return;
                                    if (e.code == '23503') {
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Грешка: Не може да изтриете добавка, която вече е записана в дневника ви с приеми.',
                                          ),
                                          backgroundColor: Colors.redAccent,
                                          duration: Duration(seconds: 4),
                                        ),
                                      );
                                    } else {
                                      messenger.showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'DB Error: ${e.message}',
                                          ),
                                          backgroundColor: Colors.red,
                                        ),
                                      );
                                    }
                                  } catch (e) {
                                    if (!mounted) return;
                                    messenger.showSnackBar(
                                      SnackBar(
                                        content: Text('Error: $e'),
                                        backgroundColor: Colors.red,
                                      ),
                                    );
                                  }
                                })();
                              }
                            },
                          )
                        : null,
                  ),
                );
              },
            );
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: BioCyberSearchBar(
                controller: _searchCtrl,
                hintText: l10n.librarySearchDailyEssentialsHint,
                onChanged: (_) => setState(() {}),
                isLookupBusy: _barcodeLookupBusy,
                suffix: IconButton(
                  tooltip: 'Scan barcode / GTIN',
                  icon: const Icon(Icons.document_scanner_outlined),
                  color: AppColors.cyberGold,
                  onPressed: _barcodeLookupBusy ? null : _scanBarcodeToFilter,
                ),
              ),
            ),
            Expanded(child: body),
          ],
        );
      },
    );
  }
}

class _IngredientDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  final String? prefilledBarcode;

  /// Open Food Facts, OpenFDA, or NIH DSLD payload from [GlobalCatalogProduct.toCatalogMap].
  final Map<String, dynamic>? catalogProduct;

  const _IngredientDialog({
    this.existing,
    this.prefilledBarcode,
    this.catalogProduct,
  });

  @override
  State<_IngredientDialog> createState() => _IngredientDialogState();
}

class _IngredientDialogState extends State<_IngredientDialog> {
  final _client = Supabase.instance.client;
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _cal;
  late final TextEditingController _p;
  late final TextEditingController _c;
  late final TextEditingController _f;
  late final TextEditingController _gi;
  late final TextEditingController _brand;
  late final TextEditingController _ingredientsLabel;

  bool _glutenFree = false;
  int _allergenLevel = 1;

  bool _saving = false;
  late final ProductPhotoDraft _photo;

  bool get _showBrandAndLabelFields =>
      widget.catalogProduct != null || widget.existing != null;

  static String _fmtOffNum(dynamic v) {
    if (v == null) return '';
    if (v is num) {
      final d = v.toDouble();
      return d == d.roundToDouble() ? '${d.toInt()}' : '$d';
    }
    return v.toString();
  }

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final cat = widget.catalogProduct;
    _photo = ProductPhotoDraft(e, catalogUrl: cat?['image_url']);

    if (e != null) {
      _name = TextEditingController(text: (e['name'] ?? '').toString());
      _cal = TextEditingController(
        text: (e['calories_per_100g'] ?? '').toString(),
      );
      _p = TextEditingController(
        text: (e['protein_per_100g'] ?? '').toString(),
      );
      _c = TextEditingController(text: (e['carbs_per_100g'] ?? '').toString());
      _f = TextEditingController(text: (e['fat_per_100g'] ?? '').toString());
      _gi = TextEditingController(text: (e['glycemic_index'] ?? '').toString());
      final ing = Ingredient.fromJson(Map<String, dynamic>.from(e));
      _glutenFree = ing.isGlutenFree;
      _allergenLevel = ing.allergenLevel;
      _gi.text = (ing.glycemicIndex ?? '').toString();
      _brand = TextEditingController(text: (e['brand'] ?? '').toString());
      _ingredientsLabel = TextEditingController(
        text: (e['ingredients_list'] ?? '').toString(),
      );
    } else if (cat != null) {
      _name = TextEditingController(text: (cat['name'] ?? '').toString());
      _cal = TextEditingController(text: _fmtOffNum(cat['calories']));
      _p = TextEditingController(text: _fmtOffNum(cat['proteins']));
      _c = TextEditingController(text: _fmtOffNum(cat['carbs']));
      _f = TextEditingController(text: _fmtOffNum(cat['fats']));
      _gi = TextEditingController();
      _glutenFree = false;
      _allergenLevel = 1;
      _brand = TextEditingController(text: (cat['brand'] ?? '').toString());
      _ingredientsLabel = TextEditingController(
        text: (cat['ingredients_text'] ?? '').toString(),
      );
    } else {
      _name = TextEditingController();
      _cal = TextEditingController();
      _p = TextEditingController();
      _c = TextEditingController();
      _f = TextEditingController();
      _gi = TextEditingController();
      _glutenFree = false;
      _allergenLevel = 1;
      _brand = TextEditingController();
      _ingredientsLabel = TextEditingController();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _cal.dispose();
    _p.dispose();
    _c.dispose();
    _f.dispose();
    _gi.dispose();
    _brand.dispose();
    _ingredientsLabel.dispose();
    super.dispose();
  }

  double _d(String v) => double.tryParse(v.trim().replaceAll(',', '.')) ?? 0.0;

  int? _giOrNull() {
    final raw = _gi.text.trim();
    if (raw.isEmpty) return null;
    final v = int.tryParse(raw);
    if (v == null) return null;
    return v.clamp(0, 100);
  }

  Future<void> _save() async {
    final form = _formKey.currentState;
    if (_photo.picking || _saving || form == null || !form.validate()) return;
    setState(() => _saving = true);
    try {
      final photoFields = await _photo.prepare(_client);
      final payload = {
        ...photoFields,
        'name': _name.text.trim(),
        'calories_per_100g': _d(_cal.text),
        'protein_per_100g': _d(_p.text),
        'carbs_per_100g': _d(_c.text),
        'fat_per_100g': _d(_f.text),
        'is_gluten_free': _glutenFree,
        'glycemic_index': _giOrNull(),
        'allergen_level': _allergenLevel,
      };

      final id = widget.existing?['id'];
      if (id == null || id.toString().isEmpty) {
        final uid = _client.auth.currentUser?.id;
        final bc = (widget.prefilledBarcode ?? '').trim();
        final base = {
          ...payload,
          'user_id': uid,
          if (bc.isNotEmpty) 'barcode': bc,
        };
        await _supabaseInsertPreferringOptionalBrandFields(
          _client,
          'ingredients',
          base,
          brand: _brand.text,
          ingredientsList: _ingredientsLabel.text,
        );
      } else {
        await _supabaseUpdatePreferringOptionalBrandFields(
          _client,
          'ingredients',
          {
            ...payload,
            // Values the user has corrected are no longer an AI estimate.
            if (widget.existing!['is_estimated'] == true &&
                const [
                  'calories_per_100g',
                  'protein_per_100g',
                  'carbs_per_100g',
                  'fat_per_100g',
                ].any(
                  (k) =>
                      MacroDisplay.asDouble(widget.existing![k]) != payload[k],
                ))
              'is_estimated': false,
          },
          id,
          brand: _brand.text,
          ingredientsList: _ingredientsLabel.text,
        );
      }
      await _photo.commit(_client, photoFields);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      await _photo.rollback(_client);
      if (!mounted) return;
      _showSaveError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF070B12);
    final title = widget.existing == null
        ? 'ADD INGREDIENT'
        : 'EDIT INGREDIENT';
    return AlertDialog(
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      title: Text(
        title,
        style: const TextStyle(
          color: Color(0xFFE6EDF3),
          fontFamily: 'monospace',
        ),
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ProductPhotoEditor(
                draft: _photo,
                barcode:
                    (widget.existing?['barcode'] ?? widget.prefilledBarcode)
                        ?.toString(),
                enabled: !_saving,
                onChanged: () => setState(() {}),
              ),
              TextFormField(
                controller: _name,
                style: const TextStyle(fontFamily: 'monospace'),
                decoration: const InputDecoration(labelText: 'Name'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              if (_showBrandAndLabelFields) ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: _brand,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    labelText: 'Brand (optional)',
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _ingredientsLabel,
                  minLines: 2,
                  maxLines: 6,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Ingredients / label text',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextFormField(
                controller: _cal,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Calories per 100g',
                ),
                validator: (v) =>
                    double.tryParse((v ?? '').trim().replaceAll(',', '.')) ==
                        null
                    ? 'Number'
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _p,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Protein per 100g',
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _c,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Carbs per 100g'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _f,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Fats per 100g'),
              ),
              const SizedBox(height: 14),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Gluten-Free',
                  style: TextStyle(
                    color: Color(0xFFE6EDF3),
                    fontFamily: 'monospace',
                  ),
                ),
                value: _glutenFree,
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _glutenFree = v),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _gi,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Glycemic Index (0-100)',
                ),
                validator: (v) {
                  final raw = (v ?? '').trim();
                  if (raw.isEmpty) return null;
                  final n = int.tryParse(raw);
                  if (n == null) return 'Number';
                  if (n < 0 || n > 100) return '0–100';
                  return null;
                },
              ),
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: _allergenLevel,
                decoration: const InputDecoration(
                  labelText: 'Allergen level (1–5)',
                ),
                items: List.generate(
                  5,
                  (i) =>
                      DropdownMenuItem(value: i + 1, child: Text('${i + 1}')),
                ),
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _allergenLevel = v ?? 1),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('CANCEL'),
        ),
        TextButton(
          onPressed: _saving || _photo.picking ? null : _save,
          child: _saving ? const Text('...') : const Text('SAVE'),
        ),
      ],
    );
  }
}

class _SupplementDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  final String? initialBarcode;
  final Map<String, dynamic>? catalogProduct;

  const _SupplementDialog({
    this.existing,
    this.initialBarcode,
    this.catalogProduct,
  });

  @override
  State<_SupplementDialog> createState() => _SupplementDialogState();
}

class _SupplementDialogState extends State<_SupplementDialog> {
  final _client = Supabase.instance.client;
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _dosage;
  late final TextEditingController _brand;
  late final TextEditingController _ingredientsLabel;
  String? _barcode;
  String _unit = 'drops';
  static const List<String> allowedUnits = [
    'g',
    'mg',
    'ml',
    'drops',
    'capsules',
  ];

  bool _glutenFree = false;
  bool _lowGlycemicIndex = false;
  int _allergenLevel = 1;

  bool _saving = false;
  late final ProductPhotoDraft _photo;
  bool _barcodeBusy = false;

  bool get _showBrandAndLabelFields =>
      widget.catalogProduct != null || widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final cat = widget.catalogProduct;
    _photo = ProductPhotoDraft(e, catalogUrl: cat?['image_url']);
    _name = TextEditingController(text: (e?['name'] ?? '').toString());
    if (e == null &&
        cat != null &&
        (cat['name'] ?? '').toString().trim().isNotEmpty) {
      _name.text = (cat['name'] ?? '').toString().trim();
    }
    _dosage = TextEditingController(
      text: (e?['daily_dosage'] ?? '').toString(),
    );
    if (e == null &&
        (widget.catalogProduct != null) &&
        _dosage.text.trim().isEmpty) {
      _dosage.text = '1';
    }
    _brand = TextEditingController(
      text: (e?['brand'] ?? cat?['brand'] ?? '').toString(),
    );
    _ingredientsLabel = TextEditingController(
      text: (e?['ingredients_list'] ?? cat?['ingredients_text'] ?? '')
          .toString(),
    );
    _barcode = (e?['barcode'] ?? '').toString().trim().isEmpty
        ? null
        : (e?['barcode'] ?? '').toString().trim();
    if (e == null && (widget.initialBarcode ?? '').trim().isNotEmpty) {
      _barcode = widget.initialBarcode!.trim();
    }

    // Sanitize legacy DB values to prevent DropdownButton value crashes.
    String dbUnit = e?['unit_type']?.toString() ?? 'g';
    if (dbUnit == 'гр' || dbUnit == 'гр.') dbUnit = 'g';
    if (dbUnit == 'мл') dbUnit = 'ml';
    if (dbUnit == 'капки') dbUnit = 'drops';
    if (dbUnit == 'капсули' || dbUnit == 'табл') dbUnit = 'capsules';
    if (!allowedUnits.contains(dbUnit)) {
      dbUnit = 'g';
    }
    _unit = dbUnit;
    if (e != null) {
      final s = Supplement.fromJson(Map<String, dynamic>.from(e));
      _glutenFree = s.isGlutenFree;
      _lowGlycemicIndex = s.lowGlycemicIndex;
      _allergenLevel = s.allergenLevel;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _dosage.dispose();
    _brand.dispose();
    _ingredientsLabel.dispose();
    super.dispose();
  }

  double _d(String v) => double.tryParse(v.trim().replaceAll(',', '.')) ?? 0.0;

  Future<void> _scanBarcodeAndFill() async {
    if (_barcodeBusy || _saving) return;
    // Code only: the lookup below also covers supplement and medicine databases.
    final res = await BarcodeScannerScreen.pushForResult(
      context,
      pickCodeOnly: true,
    );
    if (res == null || !mounted) return;
    final code = (res['barcode'] ?? '').toString().trim();
    if (code.isEmpty) return;

    setState(() => _barcodeBusy = true);
    try {
      final hit = await GlobalBarcodeLookupService.lookupExternal(
        code,
        tab: GlobalBarcodeLibraryTab.supplements,
      );
      if (!mounted) return;
      _barcode = code;
      if (hit != null) {
        final name = hit.name.trim();
        if (name.isNotEmpty) _name.text = name;
        _photo.chooseCatalog(hit.imageUrl);
        _brand.text = (hit.brand ?? '').trim();
        _ingredientsLabel.text = hit.ingredientsSearchText.trim();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Auto-filled from global databases.')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Product not found. Please enter manually.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _barcodeBusy = false);
    }
  }

  Future<void> _save() async {
    final form = _formKey.currentState;
    if (_photo.picking || _saving || form == null || !form.validate()) return;
    setState(() => _saving = true);
    try {
      final photoFields = await _photo.prepare(_client);
      final id = widget.existing?['id'];
      if (id != null && id.toString().isNotEmpty) {
        final payload = {
          ...photoFields,
          'name': _name.text.trim(),
          if ((_barcode ?? '').trim().isNotEmpty) 'barcode': _barcode,
          'is_gluten_free': _glutenFree,
          'low_glycemic_index': _lowGlycemicIndex,
          'allergen_level': _allergenLevel,
        };
        await _supabaseUpdatePreferringOptionalBrandFields(
          _client,
          'supplements',
          payload,
          widget.existing!['id'],
          brand: _brand.text,
          ingredientsList: _ingredientsLabel.text,
        );
      } else {
        final uid = _client.auth.currentUser?.id;
        final base = {
          ...photoFields,
          'name': _name.text.trim(),
          'daily_dosage': _d(_dosage.text),
          'unit_type': _unit,
          if ((_barcode ?? '').trim().isNotEmpty) 'barcode': _barcode,
          'is_gluten_free': _glutenFree,
          'low_glycemic_index': _lowGlycemicIndex,
          'allergen_level': _allergenLevel,
          'is_active': false,
          'user_id': uid,
        };
        await _supabaseInsertPreferringOptionalBrandFields(
          _client,
          'supplements',
          base,
          brand: _brand.text,
          ingredientsList: _ingredientsLabel.text,
        );
      }
      await _photo.commit(_client, photoFields);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      await _photo.rollback(_client);
      if (!mounted) return;
      _showSaveError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF070B12);
    const gold = AppColors.cyberGold;
    final loc = AppLocalizations.of(context)!;
    final title = widget.existing == null
        ? loc.addSupplementTitle
        : loc.supsEditLogTitle;
    return AlertDialog(
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      title: Text(
        title,
        style: const TextStyle(
          color: Color(0xFFE6EDF3),
          fontFamily: 'monospace',
        ),
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ProductPhotoEditor(
                draft: _photo,
                barcode: _barcode,
                enabled: !_saving,
                onChanged: () => setState(() {}),
              ),
              TextFormField(
                controller: _name,
                style: const TextStyle(fontFamily: 'monospace'),
                decoration: InputDecoration(
                  labelText: 'Name',
                  suffixIcon: IconButton(
                    tooltip: 'Scan barcode',
                    onPressed: _barcodeBusy ? null : _scanBarcodeAndFill,
                    icon: const Icon(Icons.qr_code_scanner),
                    color: gold,
                  ),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              if (_showBrandAndLabelFields) ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: _brand,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    labelText: 'Brand (optional)',
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _ingredientsLabel,
                  minLines: 2,
                  maxLines: 6,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Ingredients / label text',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
              if ((_barcode ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                TextFormField(
                  initialValue: _barcode,
                  readOnly: true,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    labelText: 'Barcode (read-only)',
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextFormField(
                controller: _dosage,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Daily dosage'),
                validator: (v) =>
                    double.tryParse((v ?? '').trim().replaceAll(',', '.')) ==
                        null
                    ? 'Number'
                    : null,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _unit,
                items: allowedUnits
                    .map(
                      (u) => DropdownMenuItem<String>(value: u, child: Text(u)),
                    )
                    .toList(growable: false),
                onChanged: (v) => setState(() => _unit = v ?? _unit),
                decoration: const InputDecoration(labelText: 'Unit type'),
              ),
              const SizedBox(height: 14),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Gluten-Free',
                  style: TextStyle(
                    color: Color(0xFFE6EDF3),
                    fontFamily: 'monospace',
                  ),
                ),
                value: _glutenFree,
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _glutenFree = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Low glycemic index',
                  style: TextStyle(
                    color: Color(0xFFE6EDF3),
                    fontFamily: 'monospace',
                  ),
                ),
                subtitle: const Text(
                  'Food with a low glycemic index (Low-GI).',
                  style: TextStyle(fontSize: 11, color: Color(0xFF757575)),
                ),
                value: _lowGlycemicIndex,
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _lowGlycemicIndex = v),
              ),
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: _allergenLevel,
                decoration: const InputDecoration(
                  labelText: 'Allergen level (1–5)',
                ),
                items: List.generate(
                  5,
                  (i) =>
                      DropdownMenuItem(value: i + 1, child: Text('${i + 1}')),
                ),
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _allergenLevel = v ?? 1),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('CANCEL'),
        ),
        TextButton(
          onPressed: _saving || _photo.picking ? null : _save,
          child: _saving ? const Text('...') : const Text('SAVE'),
        ),
      ],
    );
  }
}

class _MedicationDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  final String? initialBarcode;
  final Map<String, dynamic>? catalogProduct;

  const _MedicationDialog({
    this.existing,
    this.initialBarcode,
    this.catalogProduct,
  });

  @override
  State<_MedicationDialog> createState() => _MedicationDialogState();
}

class _MedicationDialogState extends State<_MedicationDialog> {
  final _client = Supabase.instance.client;
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _brand;
  late final TextEditingController _ingredientsLabel;
  String? _barcode;
  bool _saving = false;
  late final ProductPhotoDraft _photo;
  bool _barcodeBusy = false;

  bool get _showBrandAndLabelFields =>
      widget.catalogProduct != null || widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final cat = widget.catalogProduct;
    _photo = ProductPhotoDraft(e, catalogUrl: cat?['image_url']);
    _name = TextEditingController(text: (e?['name'] ?? '').toString());
    if (e == null &&
        cat != null &&
        (cat['name'] ?? '').toString().trim().isNotEmpty) {
      _name.text = (cat['name'] ?? '').toString().trim();
    }
    _brand = TextEditingController(
      text: (e?['brand'] ?? cat?['brand'] ?? '').toString(),
    );
    _ingredientsLabel = TextEditingController(
      text: (e?['ingredients_list'] ?? cat?['ingredients_text'] ?? '')
          .toString(),
    );
    _barcode = (e?['barcode'] ?? '').toString().trim().isEmpty
        ? null
        : (e?['barcode'] ?? '').toString().trim();
    if (e == null && (widget.initialBarcode ?? '').trim().isNotEmpty) {
      _barcode = widget.initialBarcode!.trim();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _brand.dispose();
    _ingredientsLabel.dispose();
    super.dispose();
  }

  Future<void> _scanBarcodeAndFill() async {
    if (_barcodeBusy || _saving) return;
    // Code only: the lookup below also covers supplement and medicine databases.
    final res = await BarcodeScannerScreen.pushForResult(
      context,
      pickCodeOnly: true,
    );
    if (res == null || !mounted) return;
    final code = (res['barcode'] ?? '').toString().trim();
    if (code.isEmpty) return;

    setState(() => _barcodeBusy = true);
    try {
      final hit = await GlobalBarcodeLookupService.lookupExternal(
        code,
        tab: GlobalBarcodeLibraryTab.medications,
      );
      if (!mounted) return;
      _barcode = code;
      if (hit != null) {
        final name = hit.name.trim();
        if (name.isNotEmpty) _name.text = name;
        _photo.chooseCatalog(hit.imageUrl);
        _brand.text = (hit.brand ?? '').trim();
        _ingredientsLabel.text = hit.ingredientsSearchText.trim();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Auto-filled from global databases.')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Product not found. Please enter manually.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _barcodeBusy = false);
    }
  }

  Future<void> _save() async {
    final form = _formKey.currentState;
    if (_photo.picking || _saving || form == null || !form.validate()) return;
    setState(() => _saving = true);
    try {
      final photoFields = await _photo.prepare(_client);
      final id = widget.existing?['id'];
      if (id != null && id.toString().isNotEmpty) {
        final payload = {
          ...photoFields,
          'name': _name.text.trim(),
          if ((_barcode ?? '').trim().isNotEmpty) 'barcode': _barcode,
        };
        await _supabaseUpdatePreferringOptionalBrandFields(
          _client,
          'medications',
          payload,
          id,
          brand: _brand.text,
          ingredientsList: _ingredientsLabel.text,
        );
      } else {
        final uid = _client.auth.currentUser?.id;
        final base = {
          ...photoFields,
          'name': _name.text.trim(),
          if ((_barcode ?? '').trim().isNotEmpty) 'barcode': _barcode,
          'user_id': uid,
        };
        await _supabaseInsertPreferringOptionalBrandFields(
          _client,
          'medications',
          base,
          brand: _brand.text,
          ingredientsList: _ingredientsLabel.text,
        );
      }
      await _photo.commit(_client, photoFields);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      await _photo.rollback(_client);
      if (!mounted) return;
      _showSaveError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF070B12);
    const gold = AppColors.cyberGold;
    final title = widget.existing == null ? 'ADD MED' : 'EDIT MED';
    return AlertDialog(
      scrollable: true,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      title: Text(
        title,
        style: const TextStyle(
          color: Color(0xFFE6EDF3),
          fontFamily: 'monospace',
        ),
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ProductPhotoEditor(
              draft: _photo,
              barcode: _barcode,
              enabled: !_saving,
              onChanged: () => setState(() {}),
            ),
            TextFormField(
              controller: _name,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: InputDecoration(
                labelText: 'Name',
                suffixIcon: IconButton(
                  tooltip: 'Scan barcode',
                  onPressed: _barcodeBusy ? null : _scanBarcodeAndFill,
                  icon: const Icon(Icons.qr_code_scanner),
                  color: gold,
                ),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            if (_showBrandAndLabelFields) ...[
              const SizedBox(height: 10),
              TextFormField(
                controller: _brand,
                style: const TextStyle(fontFamily: 'monospace'),
                decoration: const InputDecoration(
                  labelText: 'Brand (optional)',
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _ingredientsLabel,
                minLines: 2,
                maxLines: 6,
                style: const TextStyle(fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'Ingredients / label text',
                  alignLabelWithHint: true,
                ),
              ),
            ],
            if ((_barcode ?? '').trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              TextFormField(
                initialValue: _barcode,
                readOnly: true,
                style: const TextStyle(fontFamily: 'monospace'),
                decoration: const InputDecoration(
                  labelText: 'Barcode (read-only)',
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('CANCEL'),
        ),
        TextButton(
          onPressed: _saving || _photo.picking ? null : _save,
          child: _saving ? const Text('...') : const Text('SAVE'),
        ),
      ],
    );
  }
}

class _RecipeBuilderSheet extends StatefulWidget {
  final Map<String, dynamic>? existingRecipe;

  const _RecipeBuilderSheet({this.existingRecipe});

  @override
  State<_RecipeBuilderSheet> createState() => _RecipeBuilderSheetState();
}

class _RecipeBuilderSheetState extends State<_RecipeBuilderSheet> {
  final _client = Supabase.instance.client;
  final _name = TextEditingController();
  final _grams = TextEditingController();
  final _ingredientSearchCtrl = TextEditingController();

  bool _loadingIngredients = true;
  bool _saving = false;
  late final ProductPhotoDraft _photo;
  bool _nameMissing = false;
  List<Map<String, dynamic>> _ingredients = const [];
  Map<String, dynamic>? _selectedIngredient;
  final List<Map<String, dynamic>> _pendingIngredients = [];
  bool _barcodeBusy = false;

  /// Saving replaces the whole list, so it waits until the saved one is shown.
  late bool _existingLoaded = widget.existingRecipe?['id'] == null;

  void _onGramsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _photo = ProductPhotoDraft(widget.existingRecipe);
    _grams.addListener(_onGramsChanged);
    _name.text = (widget.existingRecipe?['name'] ?? '').toString();
    _loadIngredients();
    _loadExistingRecipeIngredients();
  }

  @override
  void dispose() {
    _grams.removeListener(_onGramsChanged);
    _name.dispose();
    _grams.dispose();
    _ingredientSearchCtrl.dispose();
    super.dispose();
  }

  /// Same name filter as the main food log list (`_filterLibraryRowsByName`).
  List<Map<String, dynamic>> get _filteredIngredients =>
      _filterLibraryRowsByName(_ingredients, _ingredientSearchCtrl.text);

  Future<void> _loadIngredients() async {
    setState(() => _loadingIngredients = true);
    try {
      final data = await _client
          .from('ingredients')
          .select(
            'id,name,barcode,protein_per_100g,carbs_per_100g,fat_per_100g,calories_per_100g',
          )
          .order('name');
      final rows = (data as List).cast<Map<String, dynamic>>();
      final sorted = List<Map<String, dynamic>>.from(rows);
      sorted.sort(
        (a, b) => (a['name'] ?? '').toString().compareTo(
          (b['name'] ?? '').toString(),
        ),
      );
      if (!mounted) return;
      setState(() {
        _ingredients = sorted;
        _loadingIngredients = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingIngredients = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  double _d(String v) => double.tryParse(v.trim().replaceAll(',', '.')) ?? 0.0;

  /// Macros already saved in the in-progress list (double precision).
  ({double p, double c, double f, double cal}) _pendingCommittedTotals() {
    double p = 0, c = 0, f = 0, cal = 0;
    for (final item in _pendingIngredients) {
      final grams = item['amount_grams'] is num
          ? (item['amount_grams'] as num).toDouble()
          : MacroDisplay.asDouble(item['amount_grams']);
      if (grams <= 0) continue;
      final factor = grams / 100.0;
      p += MacroDisplay.asDouble(item['protein_per_100g']) * factor;
      c += MacroDisplay.asDouble(item['carbs_per_100g']) * factor;
      f += MacroDisplay.asDouble(item['fat_per_100g']) * factor;
      cal += MacroDisplay.asDouble(item['calories_per_100g']) * factor;
    }
    return (p: p, c: c, f: f, cal: cal);
  }

  /// Macros for the selected ingredient at the amount in the field (not yet added).
  ({double p, double c, double f, double cal}) _currentIngredientLineTotals() {
    final sel = _selectedIngredient;
    if (sel == null) return (p: 0, c: 0, f: 0, cal: 0);
    final grams = _d(_grams.text);
    if (grams <= 0) return (p: 0, c: 0, f: 0, cal: 0);
    return MacroDisplay.scaledFromIngredientRow(sel, grams);
  }

  Widget _macroPreviewBar({required String title, required String macroLine}) {
    return CyberProductCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: Color(0xFF757575),

              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            macroLine,
            style: const TextStyle(color: Color(0xFFE6EDF3), fontSize: 12),
          ),
        ],
      ),
    );
  }

  /// Merges grams into an existing pending line with the same [ingredient_id], otherwise appends.
  void _mergePendingIngredient(Map<String, dynamic> ing, double grams) {
    final id = (ing['id'] ?? '').toString();
    if (id.isEmpty || grams <= 0) return;
    final idx = _pendingIngredients.indexWhere(
      (e) => (e['ingredient_id'] ?? '').toString() == id,
    );
    if (idx >= 0) {
      final existing = _pendingIngredients[idx];
      final g0 = existing['amount_grams'] is num
          ? (existing['amount_grams'] as num).toDouble()
          : MacroDisplay.asDouble(existing['amount_grams']);
      _pendingIngredients[idx] = {...existing, 'amount_grams': g0 + grams};
    } else {
      _pendingIngredients.add({
        'ingredient_id': ing['id'],
        'ingredient_name': (ing['name'] ?? '').toString(),
        'amount_grams': grams,
        'protein_per_100g': MacroDisplay.asDouble(ing['protein_per_100g']),
        'carbs_per_100g': MacroDisplay.asDouble(ing['carbs_per_100g']),
        'fat_per_100g': MacroDisplay.asDouble(ing['fat_per_100g']),
        'calories_per_100g': MacroDisplay.asDouble(ing['calories_per_100g']),
      });
    }
  }

  void _ensureIngredientInCacheNoSetState(Map<String, dynamic> ing) {
    final id = (ing['id'] ?? '').toString();
    if (id.isEmpty) return;
    if (_ingredients.any((e) => (e['id'] ?? '').toString() == id)) return;
    final next = List<Map<String, dynamic>>.from(_ingredients)
      ..add(Map<String, dynamic>.from(ing));
    next.sort(
      (a, b) =>
          (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()),
    );
    _ingredients = next;
  }

  Future<void> _scanRecipeIngredientBarcode() async {
    if (_barcodeBusy || _loadingIngredients) return;
    final loc = AppLocalizations.of(context)!;
    setState(() => _barcodeBusy = true);
    try {
      final res = await BarcodeScannerScreen.pushForResult(
        context,
        pickCodeOnly: true,
      );
      if (!mounted) return;
      if (res == null) return;
      final code = (res['barcode'] ?? '').toString().trim();
      if (code.isEmpty) return;

      final hit = await _lookupBarcodeInLibraryTables(_client, code);
      if (!mounted) return;
      if (hit == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(loc.recipeBarcodeNotFound)));
        return;
      }
      if (hit.kind != _BarcodeHitKind.ingredient) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(loc.recipeBarcodeWrongKind)));
        return;
      }

      final ing = Map<String, dynamic>.from(hit.row);
      final grams = _d(_grams.text) > 0 ? _d(_grams.text) : 100.0;

      setState(() {
        _ensureIngredientInCacheNoSetState(ing);
        _mergePendingIngredient(ing, grams);
        _ingredientSearchCtrl.clear();
        _selectedIngredient = null;
      });

      if (!mounted) return;
      final gramsLabel = grams == grams.roundToDouble()
          ? grams.toInt().toString()
          : grams.toStringAsFixed(1);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            loc.recipeIngredientBarcodeAdded(
              (ing['name'] ?? '').toString(),
              gramsLabel,
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _barcodeBusy = false);
    }
  }

  void _addPending() {
    final ing = _selectedIngredient;
    if (ing == null) return;
    final grams = _d(_grams.text);
    if (grams <= 0) return;
    setState(() {
      _mergePendingIngredient(ing, grams);
      _grams.clear();
    });
  }

  Future<void> _loadExistingRecipeIngredients() async {
    final existing = widget.existingRecipe;
    final recipeId = existing?['id'];
    if (recipeId == null) return;

    try {
      final data = await _client
          .from('recipe_ingredients')
          .select(
            'ingredient_id,amount_grams,ingredients(name,protein_per_100g,carbs_per_100g,fat_per_100g,calories_per_100g)',
          )
          .eq('recipe_id', recipeId);

      final rows = (data as List).cast<Map<String, dynamic>>();
      final pending = <Map<String, dynamic>>[];
      for (final r in rows) {
        final ing = r['ingredients'];
        final ingMap = ing is Map<String, dynamic> ? ing : <String, dynamic>{};
        final grams = (r['amount_grams'] is num)
            ? (r['amount_grams'] as num).toDouble()
            : double.tryParse((r['amount_grams'] ?? '').toString()) ?? 0.0;
        pending.add({
          'ingredient_id': r['ingredient_id'],
          'ingredient_name': (ingMap['name'] ?? '').toString(),
          'amount_grams': grams,
          'protein_per_100g': MacroDisplay.asDouble(ingMap['protein_per_100g']),
          'carbs_per_100g': MacroDisplay.asDouble(ingMap['carbs_per_100g']),
          'fat_per_100g': MacroDisplay.asDouble(ingMap['fat_per_100g']),
          'calories_per_100g': MacroDisplay.asDouble(
            ingMap['calories_per_100g'],
          ),
        });
      }

      if (!mounted) return;
      setState(() {
        _pendingIngredients
          ..clear()
          ..addAll(pending);
        _existingLoaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _saveRecipe() async {
    if (_saving || _photo.picking || !_existingLoaded) return;
    final recipeName = _name.text.trim();
    if (recipeName.isEmpty) {
      if (!mounted) return;
      setState(() => _nameMissing = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a recipe name.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }
    if (_pendingIngredients.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add at least one ingredient.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    bool photoLinked = false;
    try {
      final photoFields = await _photo.prepare(_client);
      final existing = widget.existingRecipe;
      final existingId = existing?['id'];
      final ingredients = [
        for (final item in _pendingIngredients)
          {
            'ingredient_id': item['ingredient_id'],
            'amount_grams': item['amount_grams'],
          },
      ];

      if (existingId == null) {
        // NEW RECIPE (strict sequence)
        final uid = _client.auth.currentUser?.id;
        final recipeResponse = await _client
            .from('recipes')
            .insert({'name': recipeName, 'user_id': uid, ...photoFields})
            .select('id')
            .single();
        photoLinked = true;
        final realRecipeId = recipeResponse['id'];

        try {
          await SupabaseRecipeIngredients(
            _client,
            realRecipeId as Object,
          ).insert(ingredients);
        } catch (_) {
          // Do not leave an empty recipe behind; trying again adds a new one.
          try {
            final deleted = await _client
                .from('recipes')
                .delete()
                .eq('id', realRecipeId)
                .select('id');
            if (deleted.isNotEmpty) {
              photoLinked = false;
            }
          } catch (_) {}
          rethrow;
        }
        await _photo.commit(_client, photoFields);
      } else {
        // EDIT RECIPE (strict sequence)
        await _client
            .from('recipes')
            .update({'name': recipeName, ...photoFields})
            .eq('id', existingId);
        photoLinked = true;
        await _photo.commit(_client, photoFields);

        await replaceRecipeIngredients(
          SupabaseRecipeIngredients(_client, existingId as Object),
          ingredients,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!photoLinked) await _photo.rollback(_client);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF070B12);
    const cyan = Color(0xFF00E5E8);
    final loc = AppLocalizations.of(context)!;
    final sheetH = MediaQuery.sizeOf(context).height * 0.92;

    return SizedBox(
      height: sheetH,
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Color(0xFF314453), width: 1),
                    ),
                  ),
                  child: const Text(
                    'RECIPE BUILDER',
                    style: TextStyle(
                      color: Color(0xFFE6EDF3),

                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _saving
                      ? null
                      : () async {
                          await showModalBottomSheet<void>(
                            context: context,
                            builder: (ctx) => SafeArea(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: StatefulBuilder(
                                  builder: (ctx, refresh) => ProductPhotoEditor(
                                    draft: _photo,
                                    enabled: true,
                                    onChanged: () {
                                      refresh(() {});
                                      if (mounted) setState(() {});
                                    },
                                  ),
                                ),
                              ),
                            ),
                          );
                          if (mounted) setState(() {});
                        },
                  icon: ProductPhoto(
                    url: _photo.remote,
                    path: _photo.path,
                    bytes: _photo.bytes,
                    size: 32,
                    fallback: Icons.photo_camera_outlined,
                  ),
                  label: Text(
                    cyberTr(context, "Recipe photo", "Снимка на рецептата"),
                  ),
                ),
                TextField(
                  controller: _name,
                  onChanged: (_) {
                    if (_nameMissing && _name.text.trim().isNotEmpty) {
                      setState(() => _nameMissing = false);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Recipe name',
                    errorText: (_nameMissing && _name.text.trim().isEmpty)
                        ? 'Please enter a recipe name.'
                        : null,
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  flex: 3,
                  child: _loadingIngredients
                      ? const Center(child: LinearProgressIndicator())
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _ingredientSearchCtrl,
                              autofocus: false,
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(color: Color(0xFFE6EDF3)),
                              decoration: InputDecoration(
                                hintText: loc.recipeIngredientSearchHint,
                                hintStyle: const TextStyle(
                                  color: Color(0xFF757575),

                                  fontSize: 13,
                                ),
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon: SizedBox(
                                  width: 100,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: loc.searchClearTooltip,
                                        onPressed: () {
                                          _ingredientSearchCtrl.clear();
                                          setState(() {});
                                        },
                                        icon: const Icon(Icons.clear, size: 20),
                                        color: cyan,
                                        style: IconButton.styleFrom(
                                          minimumSize: const Size(40, 40),
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                          padding: EdgeInsets.zero,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: loc.scanBarcodeTooltip,
                                        onPressed:
                                            _loadingIngredients || _barcodeBusy
                                            ? null
                                            : _scanRecipeIngredientBarcode,
                                        icon: Icon(
                                          Icons.qr_code_scanner,
                                          size: 22,
                                          color: AppColors.cyberGold,
                                        ),
                                        style: IconButton.styleFrom(
                                          minimumSize: const Size(44, 44),
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                          padding: const EdgeInsets.all(4),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                enabledBorder: const OutlineInputBorder(
                                  borderRadius: BorderRadius.zero,
                                  borderSide: BorderSide(
                                    color: Color(0xFF314453),
                                    width: 1,
                                  ),
                                ),
                                focusedBorder: const OutlineInputBorder(
                                  borderRadius: BorderRadius.zero,
                                  borderSide: BorderSide(
                                    color: cyan,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                            if (_selectedIngredient != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                '${loc.ingredient}: '
                                '${(_selectedIngredient!['name'] ?? '').toString()}',
                                style: const TextStyle(
                                  color: Color(0xFF8A9BAD),

                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Expanded(
                              child: _filteredIngredients.isEmpty
                                  ? Center(
                                      child: Text(
                                        loc.noItemsFound,
                                        style: const TextStyle(
                                          color: Color(0xFF8A9BAD),
                                        ),
                                      ),
                                    )
                                  : ListView.separated(
                                      itemCount: _filteredIngredients.length,
                                      separatorBuilder: (context, _) => Divider(
                                        height: 1,
                                        color: cyan.withValues(alpha: 0.2),
                                      ),
                                      itemBuilder: (context, index) {
                                        final item =
                                            _filteredIngredients[index];
                                        final id = (item['id'] ?? '')
                                            .toString();
                                        final selId =
                                            (_selectedIngredient?['id'] ?? '')
                                                .toString();
                                        final selected =
                                            id.isNotEmpty && id == selId;
                                        return ListTile(
                                          selected: selected,
                                          selectedTileColor: const Color(
                                            0xFF243340,
                                          ),
                                          title: Text(
                                            (item['name'] ?? '').toString(),
                                            style: const TextStyle(
                                              color: Color(0xFFE6EDF3),

                                              letterSpacing: 0.6,
                                            ),
                                          ),
                                          onTap: () => setState(
                                            () => _selectedIngredient = item,
                                          ),
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _grams,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: const TextStyle(fontFamily: 'monospace'),
                        decoration: const InputDecoration(
                          labelText: 'Amount (grams)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: _addPending,
                        child: const Text('ADD INGREDIENT'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Builder(
                  builder: (context) {
                    final cur = _currentIngredientLineTotals();
                    final base = _pendingCommittedTotals();
                    final runP = base.p + cur.p;
                    final runC = base.c + cur.c;
                    final runF = base.f + cur.f;
                    final runCal = base.cal + cur.cal;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _macroPreviewBar(
                          title: 'Current ingredient total',
                          macroLine: MacroDisplay.macroLine(
                            cur.p,
                            cur.c,
                            cur.f,
                            cur.cal,
                          ),
                        ),
                        _macroPreviewBar(
                          title: 'Recipe total (with this line)',
                          macroLine: MacroDisplay.macroLine(
                            runP,
                            runC,
                            runF,
                            runCal,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                Expanded(
                  flex: 2,
                  child: ListView.builder(
                    itemCount: _pendingIngredients.length,
                    itemBuilder: (context, index) {
                      final p = _pendingIngredients[index];
                      final name = (p['ingredient_name'] ?? '').toString();
                      final grams = (p['amount_grams'] is num)
                          ? (p['amount_grams'] as num).toDouble()
                          : double.tryParse(
                                  (p['amount_grams'] ?? '').toString(),
                                ) ??
                                0.0;
                      return ListTile(
                        title: Text(
                          '$name - ${grams.toStringAsFixed(0)}g',
                          style: const TextStyle(
                            color: Color(0xFFE6EDF3),

                            letterSpacing: 0.6,
                          ),
                        ),
                        trailing: IconButton(
                          onPressed: () => setState(
                            () => _pendingIngredients.removeAt(index),
                          ),
                          icon: const Icon(Icons.delete, color: Colors.red),
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _saving || _photo.picking || !_existingLoaded
                        ? null
                        : _saveRecipe,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: cyan,
                      foregroundColor: Colors.black,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.zero,
                      ),
                      textStyle: const TextStyle(
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                      ),
                    ),
                    child: _saving
                        ? const Text('...')
                        : const Text('SAVE RECIPE'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Pending ingredients are kept as Map<String, dynamic> with:
// { ingredient_id, amount_grams, ingredient_name, protein_per_100g, ... } (NO recipe_id stored locally).

class _CatalogSearchDelegate extends SearchDelegate<(int, String)?> {
  _CatalogSearchDelegate(BuildContext context)
    : super(
        searchFieldLabel: cyberTr(
          context,
          'Search entire library',
          'Търси в цялата библиотека',
        ),
      );
  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
  ];
  @override
  Widget buildLeading(BuildContext context) => IconButton(
    icon: const Icon(Icons.arrow_back),
    onPressed: () => close(context, null),
  );
  @override
  Widget buildResults(BuildContext context) {
    final needle = query.trim();
    if (needle.isEmpty) {
      return Center(
        child: Text(
          cyberTr(context, 'Enter a product name', 'Въведи име на продукт'),
        ),
      );
    }
    return FutureBuilder<List<(int, String)>>(
      key: ValueKey(needle),
      future: _fetch(needle),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Text(
              cyberTr(
                context,
                'Search unavailable. Try again.',
                'Търсенето е недостъпно. Опитай пак.',
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final hits = snap.data!;
        final l = AppLocalizations.of(context)!;
        final labels = [
          l.libraryTabIngredients,
          l.libraryTabRecipes,
          l.navSupps,
          l.navMeds,
        ];
        if (hits.isEmpty) {
          return Center(
            child: Text(cyberTr(context, 'No matches', 'Няма резултати')),
          );
        }
        return ListView(
          children: [
            for (final hit in hits)
              CyberProductCard(
                child: ListTile(
                  title: Text(hit.$2),
                  subtitle: Text(labels[hit.$1]),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => close(context, hit),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget buildSuggestions(BuildContext context) => buildResults(context);
  Future<List<(int, String)>> _fetch(String needle) async {
    final client = Supabase.instance.client;
    final tables = ['ingredients', 'recipes', 'supplements', 'medications'];
    final groups = await Future.wait([
      for (final table in tables)
        client
            .from(table)
            .select('name')
            .ilike('name', '%$needle%')
            .order('name')
            .limit(20),
    ]);
    return [
      for (var i = 0; i < groups.length; i++)
        for (final row in groups[i]) (i, row['name'].toString()),
    ];
  }
}
