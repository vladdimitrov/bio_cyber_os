import 'package:bio_cyber_os/features/food/screens/meal_photo_screen.dart';
import 'package:bio_cyber_os/features/food/services/meal_photo_service.dart';
import 'package:bio_cyber_os/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recognized foods are parsed and unusable entries dropped', () {
    final res = MealAnalysis.fromJson({
      'items': [
        {
          'name': 'Печена сьомга',
          'grams': 140,
          'grams_min': 110,
          'grams_max': 170,
          'kcal_per_100g': 206,
          'protein_per_100g': 22.1,
          'carbs_per_100g': 0,
          'fat_per_100g': 12.4,
        },
        {'name': '', 'grams': 50},
        {'name': 'Краставица', 'grams': 0},
      ],
      'scale_reference': 'hand',
    });
    expect(res.scaleReference, 'hand');
    expect(res.items.single.name, 'Печена сьомга');
    expect(res.items.single.protein, 22.1);
    expect(res.items.single.withGrams(200).grams, 200);
  });

  test('impossible hand sizes are ignored', () {
    final hand = HandSize.fromJson({
      'middle_finger_length_cm': 8.2,
      'index_finger_length_cm': 80,
      'index_finger_width_cm': null,
    });
    expect(hand.values, {'middle_finger_length_cm': 8.2});
  });

  test('server replies map to messages the user can act on', () {
    MealPhotoError of(int s, [String? code]) => MealPhotoException.fromResponse(
      s,
      code == null ? 'text' : {'error': code},
    ).error;
    expect(of(404), MealPhotoError.notConfigured);
    expect(of(503, 'not_configured'), MealPhotoError.notConfigured);
    expect(of(429, 'daily_limit'), MealPhotoError.dailyLimit);
    expect(of(401), MealPhotoError.signIn);
    expect(of(502, 'no_result'), MealPhotoError.failed);
  });

  for (final locale in const [Locale('bg'), Locale('en')]) {
    testWidgets('hand scale screen fits a small phone (${locale.languageCode})', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HandCalibrationScreen(
            initial: HandSize.fromJson({'middle_finger_length_cm': 8.2}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('8.2'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.enterText(find.byType(TextField).first, '80');
      final save = find.byIcon(Icons.check);
      await tester.scrollUntilVisible(save, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(save);
      await tester.pump();
      expect(find.byType(HandCalibrationScreen), findsOneWidget);
    });
  }
}
