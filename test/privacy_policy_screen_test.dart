import 'package:ezan_vakti/features/settings/presentation/privacy_policy_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'privacy policy scrolls on a narrow ${brightness.name} screen',
      (tester) async {
        tester.view.physicalSize = const Size(320, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            builder: (context, child) => MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.5,
              maxScaleFactor: 1.5,
              child: child!,
            ),
            home: const PrivacyPolicyScreen(),
          ),
        );

        expect(
          find.text('Taslak yürürlük tarihi: 3 Aralık 2026'),
          findsOneWidget,
        );
        final contact = find.textContaining('veles10@gmail.com');
        expect(contact, findsOneWidget);
        final viewport = find.byType(SingleChildScrollView);
        expect(
          tester.getRect(contact).overlaps(tester.getRect(viewport)),
          isFalse,
        );
        await tester.ensureVisible(contact);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(contact).overlaps(tester.getRect(viewport)),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
