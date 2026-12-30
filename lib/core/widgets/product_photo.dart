import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/product_photo.dart';
import '../services/open_food_facts_service.dart';
import 'cyber_ui.dart';
import 'food_illustration.dart';

class ProductPhoto extends StatefulWidget {
  const ProductPhoto({
    super.key,
    this.url,
    this.path,
    this.bytes,
    this.size = 48,
    this.fallback = Icons.inventory_2_outlined,
    this.showSource = false,
    this.foodIllustrationIndex,
  });
  final String? url, path;
  final Uint8List? bytes;
  final double size;
  final IconData fallback;
  final bool showSource;
  final int? foodIllustrationIndex;

  @override
  State<ProductPhoto> createState() => _ProductPhotoState();
}

class _ProductPhotoState extends State<ProductPhoto> {
  Future<String?>? _signed;
  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant ProductPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) _resolve();
  }

  void _resolve() {
    final path = widget.path;
    _signed = path == null || path.isEmpty ? null : _signedUrl(path);
  }

  Future<String?> _signedUrl(String path) async {
    try {
      final client = Supabase.instance.client;
      final uid = client.auth.currentUser?.id;
      if (uid == null || !path.startsWith('$uid/')) return null;
      return await client.storage
          .from(productPhotoBucket)
          .createSignedUrl(path, 3600);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget fallback() => ColoredBox(
      color: theme.colorScheme.surface,
      child: Center(
        child: Icon(widget.fallback, color: theme.colorScheme.primary),
      ),
    );
    Widget network(String? url) => url == null
        ? fallback()
        : Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => fallback(),
            loadingBuilder: (_, child, progress) =>
                progress == null ? child : fallback(),
          );
    final bytes = widget.bytes;
    final remote = catalogPhotoUrl(widget.url);
    final generated =
        bytes == null &&
        (widget.path ?? '').isEmpty &&
        remote == null &&
        widget.foodIllustrationIndex != null;
    final image = generated
        ? FoodIllustration(
            index: widget.foodIllustrationIndex!,
            size: widget.size,
            fallback: fallback(),
          )
        : bytes != null
        ? Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => fallback(),
          )
        : _signed != null
        ? FutureBuilder<String?>(
            future: _signed,
            builder: (_, snap) => network(snap.data),
          )
        : network(remote);
    final thumbnail = SizedBox(
      width: widget.size,
      height: widget.size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: ColoredBox(color: theme.colorScheme.surface, child: image),
      ),
    );
    if (!widget.showSource) {
      if (generated) {
        return Tooltip(
          message: cyberTr(
            context,
            'AI illustration, not a product photo',
            'AI илюстрация, не продуктова снимка',
          ),
          child: thumbnail,
        );
      }
      return remote == null
          ? thumbnail
          : Tooltip(message: 'Photo: Open Food Facts', child: thumbnail);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        thumbnail,
        if (widget.showSource &&
            remote != null &&
            bytes == null &&
            _signed == null)
          const Padding(
            padding: EdgeInsets.only(top: 5),
            child: Text(
              'Photo: Open Food Facts',
              style: TextStyle(fontSize: 10),
            ),
          ),
      ],
    );
  }
}

class ProductPhotoEditor extends StatelessWidget {
  const ProductPhotoEditor({
    super.key,
    required this.draft,
    required this.onChanged,
    required this.enabled,
    this.barcode,
  });
  final ProductPhotoDraft draft;
  final VoidCallback onChanged;
  final bool enabled;
  final String? barcode;

  Future<void> _catalog(BuildContext context) async {
    final code = barcode?.trim();
    if (draft.picking || code == null || code.isEmpty) return;
    draft.picking = true;
    onChanged();
    try {
      final result = await OpenFoodFactsService.fetchByBarcode(code);
      if (!context.mounted) return;
      final url = catalogPhotoUrl(result?['image_url']);
      if (url == null) throw StateError('No catalog photo');
      draft.chooseCatalog(url);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              cyberTr(
                context,
                'No catalog photo available for this barcode.',
                'Няма налична снимка за този баркод.',
              ),
            ),
          ),
        );
      }
    } finally {
      draft.picking = false;
      if (context.mounted) onChanged();
    }
  }

  Future<void> _pick(BuildContext context, ImageSource source) async {
    if (draft.picking) return;
    draft.picking = true;
    onChanged();
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 85,
      );
      if (file == null || !context.mounted) return;
      if (await file.length() > productPhotoMaxBytes) {
        throw const FormatException('Photo too large');
      }
      final bytes = await file.readAsBytes();
      if (!context.mounted) return;
      draft.chooseLocal(bytes);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              cyberTr(
                context,
                'Choose a JPEG, PNG or WebP under 5 MB.',
                'Избери JPEG, PNG или WebP до 5 MB.',
              ),
            ),
          ),
        );
      }
    } finally {
      draft.picking = false;
      if (context.mounted) onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = enabled && !draft.picking;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          ProductPhoto(
            url: draft.remote,
            path: draft.path,
            bytes: draft.bytes,
            size: 96,
            showSource: true,
            fallback: Icons.add_a_photo_outlined,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              if ((barcode ?? '').trim().isNotEmpty &&
                  draft.bytes == null &&
                  draft.path == null &&
                  draft.remote == null)
                OutlinedButton.icon(
                  onPressed: ready ? () => _catalog(context) : null,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(
                    cyberTr(context, 'Catalog photo', 'Снимка от каталог'),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: ready
                    ? () => _pick(context, ImageSource.camera)
                    : null,
                icon: const Icon(Icons.camera_alt_outlined),
                label: Text(cyberTr(context, 'Camera', 'Камера')),
              ),
              OutlinedButton.icon(
                onPressed: ready
                    ? () => _pick(context, ImageSource.gallery)
                    : null,
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(cyberTr(context, 'Gallery', 'Галерия')),
              ),
              if (draft.remote != null ||
                  draft.path != null ||
                  draft.bytes != null)
                IconButton(
                  onPressed: ready
                      ? () {
                          draft.clear();
                          onChanged();
                        }
                      : null,
                  tooltip: cyberTr(context, 'Remove photo', 'Премахни снимка'),
                  icon: const Icon(Icons.delete_outline),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
