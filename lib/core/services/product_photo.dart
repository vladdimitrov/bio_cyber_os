import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

const productPhotoBucket = 'product-photos';
const productPhotoMaxBytes = 5 * 1024 * 1024;

/// Only use HTTPS images returned by the trusted catalog, not arbitrary URLs.
String? catalogPhotoUrl(Object? raw) {
  final uri = Uri.tryParse(raw?.toString().trim() ?? '');
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      !const {
        'images.openfoodfacts.org',
        'static.openfoodfacts.org',
      }.contains(uri.host)) {
    return null;
  }
  return uri.toString();
}

String? imageMime(Uint8List bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 255 &&
      bytes[1] == 216 &&
      bytes[2] == 255) {
    return 'image/jpeg';
  }
  if (bytes.length >= 8 &&
      [
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
      ].asMap().entries.every((p) => bytes[p.key] == p.value)) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
    return 'image/webp';
  }
  return null;
}

class ProductPhotoDraft {
  ProductPhotoDraft(Map<String, dynamic>? existing, {Object? catalogUrl})
    : remote = catalogPhotoUrl(existing?['image_url'] ?? catalogUrl),
      path = existing?['photo_path']?.toString(),
      _originalPath = existing?['photo_path']?.toString(),
      changed = existing == null && catalogPhotoUrl(catalogUrl) != null;

  String? remote, path;
  String? _originalPath;
  Uint8List? bytes;
  bool changed, picking = false;
  String? uploadedPath;

  void chooseCatalog(Object? url) {
    final valid = catalogPhotoUrl(url);
    if (valid == null || bytes != null || path != null) return;
    remote = valid;
    changed = true;
  }

  void chooseLocal(Uint8List value) {
    if (value.length > productPhotoMaxBytes || imageMime(value) == null) {
      throw const FormatException('Unsupported image or image exceeds 5 MB');
    }
    bytes = value;
    remote = null;
    path = null;
    changed = true;
  }

  void clear() {
    bytes = null;
    remote = null;
    path = null;
    changed = true;
  }

  Future<Map<String, dynamic>> prepare(SupabaseClient client) async {
    if (!changed) return {};
    final local = bytes;
    if (local != null) {
      final uid = client.auth.currentUser?.id;
      if (uid == null) throw StateError('Sign in before uploading a photo');
      final mime = imageMime(local)!;
      final ext = mime == 'image/jpeg' ? 'jpg' : mime.split('/').last;
      final random = Random.secure();
      final token = List.generate(
        20,
        (_) => random.nextInt(16).toRadixString(16),
      ).join();
      final key = '$uid/$token.$ext';
      await client.storage
          .from(productPhotoBucket)
          .uploadBinary(
            key,
            local,
            fileOptions: FileOptions(contentType: mime, upsert: false),
          );
      uploadedPath = key;
      return {'image_url': null, 'photo_path': key};
    }
    return {'image_url': remote, 'photo_path': path};
  }

  /// Keep the saved image, and remove a replaced private object only after
  /// its owning database row has been successfully written.
  Future<void> commit(
    SupabaseClient client,
    Map<String, dynamic> fields,
  ) async {
    if (fields.isEmpty) return;
    final previous = _originalPath;
    uploadedPath = null;
    path = fields['photo_path'] as String?;
    _originalPath = path;
    remote = fields['image_url'] as String?;
    bytes = null;
    changed = false;
    final uid = client.auth.currentUser?.id;
    if (previous != null &&
        previous != path &&
        uid != null &&
        previous.startsWith('$uid/')) {
      try {
        await client.storage.from(productPhotoBucket).remove([previous]);
      } catch (_) {}
    }
  }

  /// Roll back an unused upload when the row write fails.
  Future<void> rollback(SupabaseClient client) async {
    final key = uploadedPath;
    uploadedPath = null;
    if (key == null) return;
    try {
      await client.storage.from(productPhotoBucket).remove([key]);
    } catch (_) {}
  }
}

/// Cleanup after a confirmed row deletion. The storage policy rejects
/// other users' folders, and the app additionally verifies the path.
Future<void> removeOwnedProductPhoto(
  SupabaseClient client,
  Object? rawPath,
) async {
  final path = rawPath?.toString();
  final uid = client.auth.currentUser?.id;
  if (path == null || uid == null || !path.startsWith('$uid/')) return;
  try {
    await client.storage.from(productPhotoBucket).remove([path]);
  } catch (_) {}
}
