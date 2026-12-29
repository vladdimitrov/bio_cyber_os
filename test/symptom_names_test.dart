import 'package:bio_cyber_os/features/vitals/symptom_names.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a shared and a personal row with one name show once', () {
    expect(
      symptomNames(['Nausea', 'Headache', 'Headache', ' ', 'headache']),
      ['Check-in', 'Headache', 'Nausea'],
    );
  });

  test('the selected name is always in the list exactly as written', () {
    expect(
      symptomNames(['Headache'], selected: 'headache'),
      ['Check-in', 'headache'],
    );
    expect(
      symptomNames([], selected: 'Главоболие'),
      ['Check-in', 'Главоболие'],
    );
  });

  test('works with an empty dictionary and nothing selected', () {
    expect(symptomNames([]), [defaultSymptomName]);
    expect(symptomNames([], selected: ''), [defaultSymptomName]);
  });
}
