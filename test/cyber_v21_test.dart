import 'package:bio_cyber_os/core/theme/app_theme.dart';
import 'package:bio_cyber_os/core/theme/cyber_theme_settings.dart';
import 'package:bio_cyber_os/core/widgets/bio_cyber_search_bar.dart';
import 'package:bio_cyber_os/core/widgets/cyber_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Busy CyberButton cannot submit twice', (tester) async {
    int submissions = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forPalette(CyberPalette.neural),
        home: Scaffold(
          body: CyberButton(
            label: 'Save',
            busy: true,
            onPressed: () => submissions++,
          ),
        ),
      ),
    );
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    expect(submissions, 0);
  });

  testWidgets('Search clear also clears the active filter', (tester) async {
    final controller = TextEditingController(text: 'oats');
    String? value;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BioCyberSearchBar(
            controller: controller,
            onChanged: (v) => value = v,
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.clear));
    await tester.pump();
    expect(value, '');
    expect(controller.text, '');
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('Full screen dialog is usable on a narrow device', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const CyberDialog(
                  title: Text('Check-in'),
                  content: Text('Sleep'),
                  actions: [Text('Save')],
                  fullScreenOnMobile: true,
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Check-in'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
