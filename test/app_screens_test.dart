import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

/// Every screen of the real app opens and fits, in both languages, on a small
/// phone and with large system text.
void main() {
  setUpAll(AppHarness.setUpAll);

  for (final lang in ['en', 'bg']) {
    for (final (size, scale) in [
      (const Size(412, 915), 1.0),
      (const Size(320, 640), 1.0),
      (const Size(360, 740), 1.5),
    ]) {
      testWidgets('all screens: $lang ${size.width} x$scale', (tester) async {
        final problems = <String>[];
        var at = 'start';
        final old = FlutterError.onError;
        FlutterError.onError = (d) =>
            problems.add('$at: ${d.exceptionAsString().split('\n').first}');
        await AppHarness.start(
          tester,
          locale: Locale(lang),
          size: size,
          textScale: scale,
        );
        final nav = find.byType(NavigationDestination);
        for (final i in [0, 1, 2, 3, 4]) {
          at = 'tab $i';
          await tester.tap(nav.at(i));
          await AppHarness.settle(tester);
        }
        for (final icon in [
          Icons.insights_outlined,
          Icons.library_books_outlined,
          Icons.settings_outlined,
        ]) {
          at = 'more ${icon.codePoint}';
          await tester.tap(nav.at(4));
          await AppHarness.settle(tester);
          await tester.tap(find.byIcon(icon));
          await AppHarness.settle(tester);
        }
        await AppHarness.stop(tester);
        FlutterError.onError = old;
        expect(problems.toSet().toList(), isEmpty);
      });
    }
  }
}
