/// Extracts the product number from whatever a barcode, QR or DataMatrix holds.
///
/// Handles plain EAN/UPC numbers, GS1 codes on medicine packs
/// (`01` + 14 digits + batch, expiry…) and GS1 Digital Link QR codes
/// (`https://…/01/<number>`). Returns null for a code with no product number,
/// such as a web address or Wi-Fi details.
String? productCodeFromScan(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return null;

  final uri = Uri.tryParse(s);
  if (uri != null && (uri.isScheme('http') || uri.isScheme('https'))) {
    final parts = uri.pathSegments;
    for (var i = 0; i + 1 < parts.length; i++) {
      final digits = RegExp(r'^\d{8,14}').stringMatch(parts[i + 1]);
      if (digits == null) continue;
      final known =
          parts[i] == '01' ||
          parts[i] == 'gtin' ||
          (parts[i] == 'product' && uri.host.endsWith('openfoodfacts.org'));
      if (known && _hasValidCheckDigit(digits)) return _shortestGtin(digits);
    }
    return null;
  }

  // Symbology prefix (]d2, ]Q3…) and the leading group separator.
  s = s.replaceFirst(RegExp(r'^\][A-Za-z]\d'), '');
  s = s.replaceFirst(RegExp('^\u001d'), '');

  final gs1 = RegExp(r'^(?:\(01\)|01)(\d{14})').firstMatch(s);
  if (gs1 != null && _hasValidCheckDigit(gs1.group(1)!)) {
    return _shortestGtin(gs1.group(1)!);
  }

  if (RegExp(r'^\d+$').hasMatch(s)) {
    return s.length == 14 && _hasValidCheckDigit(s) ? _shortestGtin(s) : s;
  }

  // Shop or pharmacy labels such as "ABC-12345" still work as a private code.
  return RegExp(r'^[A-Za-z0-9._-]{4,48}$').hasMatch(s) ? s : null;
}

/// First usable product number among several codes seen at once.
String? firstProductCode(Iterable<String?> raws) {
  for (final raw in raws) {
    final code = raw == null ? null : productCodeFromScan(raw);
    if (code != null) return code;
  }
  return null;
}

/// A 14-digit number with a leading zero is the EAN-13 printed on the pack.
String _shortestGtin(String digits) =>
    digits.length == 14 && digits.startsWith('0') ? digits.substring(1) : digits;

bool _hasValidCheckDigit(String digits) {
  if (!const {8, 12, 13, 14}.contains(digits.length)) return false;
  var sum = 0;
  for (var i = digits.length - 2, weight = 3; i >= 0; i--, weight = 4 - weight) {
    sum += (digits.codeUnitAt(i) - 48) * weight;
  }
  return (10 - sum % 10) % 10 == digits.codeUnitAt(digits.length - 1) - 48;
}
