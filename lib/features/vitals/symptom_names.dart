/// The entry every user has, also with an empty dictionary.
const defaultSymptomName = 'Check-in';

/// Names for the symptom dropdown: sorted, and each one once.
///
/// The dictionary holds shared rows and the user's own rows, so the same name
/// can come twice, and a dropdown must not have two equal values. When names
/// differ only by case, [selected] wins, because the dropdown needs its value
/// to be in the list exactly as written.
List<String> symptomNames(Iterable<String> stored, {String? selected}) {
  final byKey = <String, String>{};
  for (final raw in [?selected, ...stored, defaultSymptomName]) {
    final name = raw.trim();
    if (name.isNotEmpty) byKey.putIfAbsent(name.toLowerCase(), () => name);
  }
  final keys = byKey.keys.toList()..sort();
  return [for (final key in keys) byKey[key]!];
}
