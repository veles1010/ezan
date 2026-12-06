import 'dart:io';

import 'package:ezan_vakti/features/settings/presentation/privacy_policy_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('policy text and links match the web policy', (tester) async {
    final html = File('privacy-policy.html').readAsStringSync();
    await tester.pumpWidget(const MaterialApp(home: PrivacyPolicyScreen()));

    String visibleText(String markup) =>
        markup.replaceAll(RegExp(r'<[^>]+>'), '').replaceAll('&amp;', '&');

    final paragraphs = RegExp(r'<(h1|h2|p)\b[^>]*>(.*?)</\1>', dotAll: true);
    for (final block in paragraphs.allMatches(html)) {
      expect(find.text(visibleText(block[2]!)), findsOneWidget);
    }

    final links = RegExp(r'<a href="([^"]+)">([^<]+)</a>');
    final references = links.allMatches(html).toList();
    expect(references, hasLength(7));
    for (final link in references) {
      final text = '${visibleText(link[2]!)}\n${visibleText(link[1]!)}';
      expect(
        find.byWidgetPredicate(
          (widget) => widget is SelectableText && widget.data == text,
        ),
        findsOneWidget,
      );
    }
  });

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

        expect(find.text('Yürürlük tarihi: 6 Aralık 2026'), findsOneWidget);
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
