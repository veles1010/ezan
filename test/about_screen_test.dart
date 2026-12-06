import 'package:ezan_vakti/features/settings/presentation/about_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('dev.fluttercommunity.plus/package_info');
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets(
    'About shows the installed version and build with source credits',
    (tester) async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getAll');
        return {'version': '2.3.4', 'buildNumber': '19'};
      });
      await tester.pumpWidget(const MaterialApp(home: AboutScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Sürüm: 2.3.4+19'), findsOneWidget);
      await tester.tap(find.text('Koordinat kaynakları ve lisanslar'));
      await tester.pumpAndSettle();
      final credits = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(credits.data, contains('GeoNames'));
      expect(credits.data, contains('OCHA HDX'));
    },
  );

  testWidgets('About omits version when package information fails', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'unavailable');
    });
    await tester.pumpWidget(const MaterialApp(home: AboutScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sürüm:'), findsNothing);
    expect(find.text('Ezan Zamanı'), findsOneWidget);
  });
}
