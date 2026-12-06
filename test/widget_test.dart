import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ezan_vakti/app.dart';
import 'package:ezan_vakti/data/services/theme_settings_service.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const EzanVaktiApp());
    await tester.pump();

    expect(find.byType(EzanVaktiApp), findsOneWidget);
  });

  testWidgets(
    'Android navigation style follows theme changes without a scrim',
    (tester) async {
      final theme = ThemeSettingsService.instance.themeModeNotifier;
      final initialMode = theme.value;
      addTearDown(() => theme.value = initialMode);

      void expectNavigationStyle(Brightness brightness) {
        final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.ancestor(
            of: find.byType(Navigator),
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          ),
        );
        expect(region.value.systemNavigationBarIconBrightness, brightness);
        expect(region.value.systemNavigationBarContrastEnforced, isFalse);
        expect(region.value.statusBarIconBrightness, isNull);
      }

      theme.value = ThemeMode.light;
      await tester.pumpWidget(const EzanVaktiApp());
      expectNavigationStyle(Brightness.dark);

      theme.value = ThemeMode.dark;
      await tester.pump();
      await tester.pump(kThemeAnimationDuration);
      expectNavigationStyle(Brightness.light);

      theme.value = ThemeMode.light;
      await tester.pump();
      await tester.pump(kThemeAnimationDuration);
      expectNavigationStyle(Brightness.dark);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
}
