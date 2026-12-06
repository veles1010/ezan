import 'dart:io';

import 'package:ezan_vakti/core/theme/app_theme.dart';
import 'package:ezan_vakti/core/widgets/banner_ad_widget.dart';
import 'package:ezan_vakti/data/models/daily_prayer_times.dart';
import 'package:ezan_vakti/data/models/prayer_time.dart';
import 'package:ezan_vakti/data/repositories/mock_prayer_times_repository.dart';
import 'package:ezan_vakti/data/services/home_screen_widget_service.dart';
import 'package:ezan_vakti/data/services/location_service.dart';
import 'package:ezan_vakti/data/services/notification_service.dart';
import 'package:ezan_vakti/data/services/notification_settings_service.dart';
import 'package:ezan_vakti/data/services/selected_city_service.dart';
import 'package:ezan_vakti/data/turkey_location_coordinates.dart';
import 'package:ezan_vakti/features/prayer_times/presentation/prayer_times_home_screen.dart';
import 'package:ezan_vakti/features/prayer_times/presentation/widgets/prayer_time_card.dart';
import 'package:ezan_vakti/features/qibla/presentation/qibla_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  late _Locator locator;
  late _Repository repository;
  late _WidgetService widgetService;
  late _NotificationService notifications;
  late GeolocatorPlatform originalLocator;
  final cityService = SelectedCityService();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'selected_city': 'Ankara'});
    locator = _Locator();
    originalLocator = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = locator;
    repository = _Repository();
    widgetService = _WidgetService();
    notifications = _NotificationService();
  });
  tearDown(() => GeolocatorPlatform.instance = originalLocator);

  Future<void> openApp(
    WidgetTester tester, {
    String? district = 'Aksu',
    DateTime Function()? now,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PrayerTimesHomeScreen(
          now: now ?? () => DateTime.utc(2026, 12, 3, 15),
          repository: repository,
          widgetService: widgetService,
          notificationService: notifications,
          locationService: LocationService(
            reverseGeocode: (_, _) async => [
              Placemark(
                administrativeArea: 'Antalya',
                subAdministrativeArea: district,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(locator.fixes, 0);
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> expectCities(List<String> cities) async {
    expect(await cityService.readSelectedCity(), cities.last);
    expect(repository.cities, cities);
    expect(widgetService.cities, cities);
    expect(notifications.cities, cities);
  }

  testWidgets('offline home shows no times and retry loads verified data', (
    tester,
  ) async {
    repository.unavailable = true;
    await openApp(tester);
    final cards = tester.widgetList<PrayerTimeCard>(
      find.byType(PrayerTimeCard),
    );
    expect(cards, hasLength(6));
    expect(cards.every((card) => card.unavailable), isTrue);
    expect(notifications.cities, isEmpty);
    expect(await cityService.readSelectedCity(), 'Ankara');

    repository.unavailable = false;
    final retry = find.text('Tekrar dene');
    await tester.ensureVisible(retry);
    final onPressed = tester
        .widget<TextButton>(
          find.ancestor(of: retry, matching: find.byType(TextButton)),
        )
        .onPressed!;
    onPressed();
    onPressed();
    await tester.pumpAndSettle();
    expect(repository.cities, ['Ankara', 'Ankara']);
    expect(notifications.cities, ['Ankara']);
    expect(find.text('Tekrar dene'), findsNothing);
  }, variant: android);

  for (final brightness in Brightness.values) {
    for (final size in [const Size(320, 720), const Size(720, 320)]) {
      testWidgets('offline home at 200% $brightness and $size', (tester) async {
        repository.unavailable = true;
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
            home: PrayerTimesHomeScreen(
              repository: repository,
              notificationService: notifications,
              widgetService: widgetService,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final retry = find.text('Tekrar dene');
        await tester.scrollUntilVisible(retry, 120);
        await Scrollable.ensureVisible(tester.element(retry), alignment: .5);
        await tester.pumpAndSettle();
        expect(retry.hitTestable(), findsOneWidget);
        await tester.scrollUntilVisible(find.byType(PrayerTimeCard).first, 120);
        expect(find.byType(PrayerTimeCard), findsNWidgets(6));
        expect(tester.takeException(), isNull);
      }, variant: android);
    }
  }
  for (final width in [320.0, 360.0, 375.0, 412.0]) {
    for (final scale in [1.0, 1.3, 1.5, 2.0]) {
      for (final dark in [false, true]) {
        for (final landscape in [false, true]) {
          testWidgets('home dates $width dp $scale $dark $landscape', (
            tester,
          ) async {
            final size = landscape ? Size(800, width) : Size(width, 800);
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = size;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            final semantics = tester.ensureSemantics();
            try {
              await tester.pumpWidget(
                MaterialApp(
                  theme: dark ? AppTheme.dark() : AppTheme.light(),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!,
                  ),
                  home: PrayerTimesHomeScreen(
                    now: () => DateTime.utc(2026, 12, 3, 15),
                    repository: repository,
                    widgetService: widgetService,
                    notificationService: notifications,
                  ),
                ),
              );
              await tester.pumpAndSettle();

              expect(
                find.ancestor(
                  of: find.byType(BannerAdWidget),
                  matching: find.byType(SafeArea),
                ),
                findsOneWidget,
              );
              final bar = find.byType(AppBar);
              final info = find.byKey(const ValueKey('home-information'));
              if (scale == 1 && width >= 360) {
                expect(tester.widget<AppBar>(bar).toolbarHeight, 56);
              }
              final settings = find.byTooltip('Ayarlar');
              expect(settings.hitTestable(), findsOneWidget);
              final shortcuts = [
                'Şehir Seç',
                'Konumum',
                'Kıble',
                'Takvim',
                'Cuma',
                'Ramazan',
                'Paylaş',
              ];
              for (final label in shortcuts) {
                final action = find.text(label);
                await tester.ensureVisible(action);
                await tester.pump();
                expect(action.hitTestable(), findsOneWidget);
              }
              for (final label in [
                'Ezan Zamanı',
                '3 Aralık 2026 Perşembe',
                '23 Cemaziyelahir 1448',
              ]) {
                final text = find.descendant(
                  of: label == 'Ezan Zamanı' ? bar : info,
                  matching: find.text(label),
                );
                await tester.ensureVisible(text);
                await tester.pump();
                final rect = tester.getRect(
                  label == 'Ezan Zamanı' ? bar : info,
                );
                final paragraph = tester.renderObject<RenderParagraph>(text);
                expect(paragraph.didExceedMaxLines, isFalse);
                final origin = paragraph.localToGlobal(Offset.zero);
                for (final word in RegExp(r'\S+').allMatches(label)) {
                  final glyphs = paragraph.getBoxesForSelection(
                    TextSelection(
                      baseOffset: word.start,
                      extentOffset: word.end,
                    ),
                  );
                  expect(glyphs, isNotEmpty);
                  for (final box in glyphs) {
                    final bounds = box.toRect().shift(origin);
                    expect(bounds.left, greaterThanOrEqualTo(rect.left - 1));
                    expect(bounds.right, lessThanOrEqualTo(rect.right + 1));
                    expect(bounds.bottom, lessThanOrEqualTo(rect.bottom + 1));
                  }
                }
                expect(
                  find.bySemanticsLabel(RegExp(RegExp.escape(label))),
                  findsWidgets,
                );
              }
              await tester.scrollUntilVisible(
                find.byWidgetPredicate(
                  (widget) =>
                      widget is PrayerTimeCard &&
                      widget.prayerTime.name == 'İmsak',
                ),
                120,
              );
              final cards = tester
                  .widgetList<PrayerTimeCard>(find.byType(PrayerTimeCard))
                  .toList();
              expect(cards.map((card) => card.prayerTime.name), [
                'İmsak',
                'Güneş',
                'Öğle',
                'İkindi',
                'Akşam',
                'Yatsı',
              ]);
              expect(
                cards.singleWhere((card) => card.isNextPrayer).prayerTime.name,
                'Akşam',
              );
              expect(cards.every((card) => card.notificationsEnabled), isTrue);
              expect(tester.takeException(), isNull);
            } finally {
              semantics.dispose();
            }
          }, variant: android);
        }
      }
    }
  }

  testWidgets('home countdown crosses the final minute, Yatsı and midnight', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 3, 17, 15);
    SharedPreferences.setMockInitialValues({
      'selected_city': 'Ankara',
      'notification_yatsi_enabled': false,
    });
    await openApp(tester, now: () => now);
    expect(find.text('Yatsı · 21:59'), findsOneWidget);
    expect(find.text('1 saat 44 dakika'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byWidgetPredicate(
        (widget) =>
            widget is PrayerTimeCard && widget.prayerTime.name == 'Yatsı',
      ),
      100,
    );
    expect(
      tester
          .widget<PrayerTimeCard>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is PrayerTimeCard && widget.prayerTime.name == 'Yatsı',
            ),
          )
          .notificationsEnabled,
      isFalse,
    );
    await tester.ensureVisible(find.text('Yatsı · 21:59'));
    await tester.pumpAndSettle();
    expect(repository.requestedDates.map((date) => date.day), [3, 4]);
    final indicator = find.byType(LinearProgressIndicator);
    double progress() =>
        tester.widget<LinearProgressIndicator>(indicator).value!;
    expect(progress(), 0);
    Future<void> tick(DateTime target, Duration elapsed) async {
      now = target;
      await tester.pump(elapsed);
      await tester.pump();
    }

    await tick(DateTime.utc(2026, 12, 3, 18, 58), const Duration(minutes: 1));
    expect(find.text('1 dakika'), findsOneWidget);
    expect(progress(), inInclusiveRange(0, 1));
    await tick(
      DateTime.utc(2026, 12, 3, 18, 58, 1),
      const Duration(seconds: 1),
    );
    expect(find.text('1 dakikadan az'), findsOneWidget);
    expect(find.text('0 dakika'), findsNothing);
    expect(
      find.textContaining(RegExp(r'\d{2}:\d{2}:\d{2}|saniye')),
      findsNothing,
    );

    await tick(DateTime.utc(2026, 12, 3, 18, 59), const Duration(seconds: 59));
    expect(find.text('İmsak · 03:24'), findsOneWidget);
    expect(progress(), 0);
    expect(find.text('Sıradaki vakit · Yarın'), findsOneWidget);
    expect(
      tester
          .widgetList<PrayerTimeCard>(find.byType(PrayerTimeCard))
          .any((card) => card.isNextPrayer),
      isFalse,
    );
    await tick(DateTime.utc(2026, 12, 3, 21), const Duration(minutes: 1));
    expect(find.text('4 Aralık 2026 Cuma'), findsOneWidget);
    expect(find.text('Sıradaki vakit · Yarın'), findsNothing);
    expect(find.text('İmsak · 03:24'), findsOneWidget);
    expect(progress(), allOf(greaterThan(0), lessThan(1)));
    expect(repository.requestedDates.map((date) => date.day), [3, 4]);
    expect(notifications.cities, ['Ankara', 'Ankara']);
  }, variant: android);

  testWidgets('after Yatsı with no tomorrow data, no countdown is fabricated', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 3, 19);
    repository.unavailableDays.add(4);
    await openApp(tester, now: () => now);
    expect(find.text('Sıradaki vakit · Yarın'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(
      tester
          .widgetList<PrayerTimeCard>(find.byType(PrayerTimeCard))
          .every((card) => !card.unavailable && !card.isNextPrayer),
      isTrue,
    );
    now = DateTime.utc(2026, 12, 3, 21);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<PrayerTimeCard>(find.byType(PrayerTimeCard))
          .every((card) => card.unavailable),
      isTrue,
    );
    expect(notifications.cities, ['Ankara']);
  }, variant: android);

  Finder prayerCard(String name) => find.byWidgetPredicate(
    (widget) => widget is PrayerTimeCard && widget.prayerTime.name == name,
  );

  Future<void> openPrayerCard(WidgetTester tester, String name) async {
    final target = prayerCard(name);
    await tester.scrollUntilVisible(target, 120);
    final label = find.descendant(of: target, matching: find.text(name));
    await Scrollable.ensureVisible(tester.element(label), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(label.hitTestable());
    await tester.pumpAndSettle();
  }

  testWidgets('all six prayer cards open their own notification panel', (
    tester,
  ) async {
    await openApp(tester);
    for (final name in NotificationSettings.prayerNames) {
      await openPrayerCard(tester, name);
      final prayer = tester.widget<PrayerTimeCard>(prayerCard(name)).prayerTime;
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('$name · ${prayer.formattedTime}'),
        ),
        findsOneWidget,
      );
      expect(find.text('Vakit bildirimi'), findsOneWidget);
      expect(find.text('Önceden hatırlat'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(notifications.updatedPrayers, isEmpty);
  }, variant: android);

  testWidgets(
    'saving independent alert choices syncs Settings and survives reopening',
    (tester) async {
      final settings = NotificationSettingsService();
      await openApp(tester);
      await openPrayerCard(tester, 'İmsak');
      final atTime = find.widgetWithText(SwitchListTile, 'Vakit bildirimi');
      final before = find.widgetWithText(SwitchListTile, 'Önceden hatırlat');
      await tester.tap(atTime);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(before).value, isTrue);
      for (final value in [2, 5, 10, 30]) {
        final choice = find.widgetWithText(ChoiceChip, '$value dakika');
        await tester.tap(choice);
        await tester.pumpAndSettle();
        expect(
          tester
              .widgetList<ChoiceChip>(find.byType(ChoiceChip))
              .where((chip) => chip.selected)
              .single
              .label,
          isA<Text>().having((text) => text.data, 'label', '$value dakika'),
        );
      }
      await tester.tap(before);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(atTime).value, isTrue);
      expect(find.byType(ChoiceChip), findsNothing);
      await tap(tester, 'Kaydet');
      expect(notifications.updatedPrayers, ['İmsak']);

      await tester.tap(find.byTooltip('Ayarlar'));
      await tester.pumpAndSettle();
      expect(
        find.text('Vakit bildirimi: Açık\nÖnceden hatırlat: Kapalı'),
        findsOneWidget,
      );
      await tap(tester, 'İmsak');
      await tester.tap(before);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '30 dakika'))
            .selected,
        isTrue,
      );
      await tap(tester, 'Kaydet');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(notifications.updatedPrayers, ['İmsak', 'İmsak']);

      await tester.pumpWidget(const SizedBox());
      await openApp(tester);
      await openPrayerCard(tester, 'İmsak');
      expect(tester.widget<SwitchListTile>(atTime).value, isTrue);
      expect(tester.widget<SwitchListTile>(before).value, isTrue);
      final saved = await settings.readSettings();
      expect(saved.prayerSettings['İmsak']?.minutesBefore, 30);
      expect(saved.prayerSettings['Güneş']?.minutesBefore, 10);
      expect(saved.prayerSettings['Güneş']?.atTimeEnabled, isFalse);
    },
    variant: android,
  );

  testWidgets(
    'legacy duration is preserved and denied permission mutes the bell',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'selected_city': 'Ankara',
        'notification_imsak_minutes_before': 66,
      });
      notifications.allowed = false;
      await openApp(tester);
      final card = prayerCard('İmsak');
      await tester.scrollUntilVisible(card, 120);
      expect(
        find.descendant(
          of: card,
          matching: find.byIcon(Icons.notifications_off_outlined),
        ),
        findsOneWidget,
      );
      await openPrayerCard(tester, 'İmsak');
      expect(
        find.textContaining('Sistem bildirim izni kapalı'),
        findsOneWidget,
      );
      expect(find.text('Kayıtlı süre · 1 saat 6 dakika önce'), findsOneWidget);
      final atTime = find.widgetWithText(SwitchListTile, 'Vakit bildirimi');
      await tester.tap(atTime);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(notifications.updatedPrayers, isEmpty);
      var saved = (await NotificationSettingsService().readSettings())
          .prayerSettings['İmsak']!;
      expect(saved.atTimeEnabled, isFalse);
      expect(saved.minutesBefore, 66);
      await openPrayerCard(tester, 'İmsak');
      await tester.tap(atTime);
      await tester.pumpAndSettle();
      await tap(tester, 'Kaydet');
      saved = (await NotificationSettingsService().readSettings())
          .prayerSettings['İmsak']!;
      expect(saved.atTimeEnabled, isTrue);
      expect(saved.minutesBefore, 66);
      await openPrayerCard(tester, 'İmsak');
      expect(find.text('Kayıtlı süre · 1 saat 6 dakika önce'), findsOneWidget);
      await tap(tester, '5 dakika');
      await tap(tester, 'Kaydet');
      saved = (await NotificationSettingsService().readSettings())
          .prayerSettings['İmsak']!;
      expect(saved.minutesBefore, 5);
    },
    variant: android,
  );

  for (final width in [320.0, 360.0, 375.0, 412.0]) {
    for (final landscape in [false, true]) {
      testWidgets(
        'notification sheet at 200%, width $width, landscape $landscape',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          final size = landscape ? Size(720, width) : Size(width, 720);
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.dark(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(2),
                  padding: const EdgeInsets.only(bottom: 24),
                ),
                child: child!,
              ),
              home: PrayerTimesHomeScreen(
                now: () => DateTime.utc(2026, 12, 3, 15),
                repository: repository,
                widgetService: widgetService,
                notificationService: notifications,
              ),
            ),
          );
          await tester.pumpAndSettle();
          await openPrayerCard(tester, 'İmsak');
          final save = find.widgetWithText(FilledButton, 'Kaydet');
          await tester.ensureVisible(save);
          await tester.pumpAndSettle();
          expect(save.hitTestable(), findsOneWidget);
          expect(
            tester.getRect(save).bottom,
            lessThanOrEqualTo(size.height - 24),
          );
          expect(tester.takeException(), isNull);
        },
        variant: android,
      );
    }
  }

  testWidgets('only confirmation updates place, times, widget and reminders', (
    tester,
  ) async {
    await openApp(tester);
    await tap(tester, 'Konumum');
    expect(find.textContaining('Antalya / Aksu'), findsOneWidget);
    expect(locator.fixes, 1);
    await expectCities(['Ankara']);
    await tap(tester, 'Onayla');
    await expectCities(['Ankara', 'Antalya / Aksu']);
    expect(notifications.events, ['Ankara', 'cancel', 'Antalya / Aksu']);
  }, variant: android);

  testWidgets('cancel leaves the prior place and downstream data intact', (
    tester,
  ) async {
    await openApp(tester);
    await tap(tester, 'Konumum');
    await tap(tester, 'İptal');
    await expectCities(['Ankara']);
  }, variant: android);

  for (final district in ['Alanya', null]) {
    testWidgets('can select Aksu when suggested district is $district', (
      tester,
    ) async {
      await openApp(tester, district: district);
      await tap(tester, 'Konumum');
      if (district == null) {
        final confirm = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Onayla'),
        );
        expect(confirm.onPressed, isNull);
      }
      await tap(tester, 'Değiştir');
      await tap(tester, 'Aksu');
      expect(find.textContaining('Antalya / Aksu'), findsOneWidget);
      await expectCities(['Ankara']);
      await tap(tester, 'Onayla');
      await expectCities(['Ankara', 'Antalya / Aksu']);
    }, variant: android);
  }

  testWidgets(
    'leaving the correction picker preserves preferences and downstream data',
    (tester) async {
      await openApp(tester);
      await tap(tester, 'Konumum');
      await tap(tester, 'Değiştir');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await expectCities(['Ankara']);
    },
    variant: android,
  );

  testWidgets(
    'Android qibla uses the selected place without checking location',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('hemanthraj/flutter_compass');
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const coordinatesChannel = MethodChannel(
        'ezan_vakti/android_prayer_alarms',
      );
      messenger.setMockMethodCallHandler(coordinatesChannel, (_) async => null);
      addTearDown(
        () => messenger.setMockMethodCallHandler(coordinatesChannel, null),
      );
      final catalog = ByteData.sublistView(
        File(TurkeyCoordinateCatalog.asset).readAsBytesSync(),
      );
      messenger.setMockMessageHandler('flutter/assets', (message) async {
        return const StringCodec().decodeMessage(message) ==
                TurkeyCoordinateCatalog.asset
            ? catalog
            : null;
      });
      addTearDown(
        () => messenger.setMockMessageHandler('flutter/assets', null),
      );
      await openApp(tester);
      await tap(tester, 'Kıble');
      expect(
        find.text('Ankara'),
        findsWidgets,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join('|'),
      );
      expect(find.text('Kâbe yönü'), findsOneWidget);
      expect(find.text('Konumu değiştir'), findsOneWidget);
      expect(locator.serviceChecks, 0);
      expect(locator.fixes, 0);
      await tap(tester, 'Konumu değiştir');
      await tester.enterText(find.byType(TextField), 'Antal');
      await tester.pumpAndSettle();
      await tap(tester, 'Antalya');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      await tester.enterText(find.byType(TextField), 'Aks');
      await tester.pumpAndSettle();
      expect(find.text('Aksu'), findsOneWidget);
      await tester.tap(find.byTooltip('İl listesine dön'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      await tester.enterText(find.byType(TextField), 'Antal');
      await tester.pumpAndSettle();
      await tap(tester, 'Antalya');
      await tap(tester, 'Aksu');
      expect(find.text('Antalya / Aksu'), findsWidgets);
      await expectCities(['Ankara', 'Antalya / Aksu']);
      expect(locator.serviceChecks, 0);
      expect(locator.fixes, 0);
    },
    variant: android,
  );

  testWidgets('Android qibla shows an error when no place is selected', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: QiblaScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('kıble yönü hesaplanamadı'), findsOneWidget);
    expect(find.text('Kâbe yönü'), findsNothing);
    expect(locator.serviceChecks, 0);
  }, variant: android);
}

class _Locator extends GeolocatorPlatform {
  int fixes = 0;
  int serviceChecks = 0;

  @override
  Future<bool> isLocationServiceEnabled() async {
    serviceChecks++;
    return true;
  }

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    fixes++;
    return Position(
      longitude: 30.8478,
      latitude: 36.9539,
      timestamp: DateTime(2026),
      accuracy: 500,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}

class _Repository extends MockPrayerTimesRepository {
  bool unavailable = false;
  final unavailableDays = <int>{};
  final cities = <String>[];
  final requestedDates = <DateTime>[];

  @override
  Future<DailyPrayerTimes> getDailyPrayerTimes({
    required String city,
    required DateTime date,
  }) {
    cities.add(city);
    requestedDates.add(date);
    if (unavailable || unavailableDays.contains(date.day)) {
      return Future.error(StateError('offline'));
    }
    return super
        .getDailyPrayerTimes(city: city, date: date)
        .then(
          (value) => DailyPrayerTimes(
            city: value.city,
            date: date,
            prayerTimes: date.day == 4
                ? [
                    const PrayerTime(name: 'İmsak', hour: 3, minute: 24),
                    ...value.prayerTimes.skip(1),
                  ]
                : value.prayerTimes,
            hijriDateText: '23 Cemaziyelahir 1448',
          ),
        );
  }
}

class _WidgetService extends HomeScreenWidgetService {
  final cities = <String>[];

  @override
  Future<void> updatePrayerTimesWidgetFromSelectedCity() async {
    cities.add((await SelectedCityService().readSelectedCity())!);
  }
}

class _NotificationService extends Fake implements NotificationService {
  final cities = <String>[];

  @override
  Future<void> cancelPrayerReminders() async => events.add('cancel');

  final events = <String>[];

  bool allowed = true;

  @override
  Future<bool?> notificationsAllowed() async => allowed;

  final updatedPrayers = <String>[];

  @override
  Future<NotificationScheduleResult> schedulePrayerSetting(
    DailyPrayerTimes? day,
    String prayerName,
    PrayerNotificationSetting setting,
  ) async {
    updatedPrayers.add(prayerName);
    return const NotificationScheduleResult(scheduledAny: true);
  }

  @override
  Future<NotificationScheduleResult> schedulePrayerReminders(
    DailyPrayerTimes dailyPrayerTimes, {
    required Map<String, PrayerNotificationSetting> prayerSettings,
    int fridayReminderMinutesBefore = 0,
    bool allowPastDuePrayerReminders = false,
    String? pastDuePrayerName,
  }) async {
    cities.add(dailyPrayerTimes.city);
    events.add(dailyPrayerTimes.city);
    return const NotificationScheduleResult(scheduledAny: false);
  }
}
