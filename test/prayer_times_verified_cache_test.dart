import 'package:ezan_vakti/data/services/prayer_time_zone.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:ezan_vakti/data/repositories/api_prayer_times_repository.dart';
import 'package:ezan_vakti/data/services/home_screen_widget_service.dart';
import 'package:ezan_vakti/data/services/home_widget_client.dart';
import 'package:ezan_vakti/data/models/prayer_time.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ezan_vakti/data/services/prayer_times_api_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final today = DateTime(2026, 12, 4);

  String response({
    String fajr = '06:22',
    String date = '04-12-2026',
    int method = 13,
    String zone = 'Europe/Istanbul',
  }) => jsonEncode({
    'data': {
      'date': {
        'gregorian': {'date': date},
      },
      'meta': {
        'timezone': zone,
        'method': {'id': method},
      },
      'timings': {
        'Fajr': fajr,
        'Sunrise': '07:45',
        'Dhuhr': '12:50',
        'Asr': '15:20',
        'Maghrib': '17:47',
        'Isha': '19:09',
      },
    },
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'offline uses verified data only for the same date and district',
    () async {
      var online = false;
      final service = PrayerTimesApiService(
        client: MockClient((uri) async {
          if (!online) throw http.ClientException('offline');
          return http.Response(response(), 200);
        }),
      );
      Future<void> load(String district, DateTime day) =>
          service.fetchDailyPrayerTimes(
            city: 'Antalya',
            district: district,
            date: day,
          );

      await expectLater(
        load('Aksu', today),
        throwsA(isA<http.ClientException>()),
      );
      online = true;
      await load('Aksu', today);
      online = false;
      final cached = await service.fetchDailyPrayerTimes(
        city: 'Antalya',
        district: 'Aksu',
        date: today,
      );
      expect(cached.prayerTimes.first.formattedTime, '06:22');
      await expectLater(
        load('Alanya', today),
        throwsA(isA<http.ClientException>()),
      );
      await expectLater(
        load('Aksu', DateTime(2026, 12, 5)),
        throwsA(isA<http.ClientException>()),
      );
    },
  );

  test(
    'malformed, incomplete, and wrong-date responses cannot seed cache',
    () async {
      var body = response(fajr: '25:15');
      final service = PrayerTimesApiService(
        client: MockClient((uri) async => http.Response(body, 200)),
      );
      Future<void> load() => service.fetchDailyPrayerTimes(
        city: 'Antalya',
        district: 'Aksu',
        date: today,
      );
      for (final invalid in [
        body,
        '{',
        '{"data":{}}',
        response(date: '03-12-2026'),
        response(method: 2),
        response(zone: 'UTC'),
      ]) {
        body = invalid;
        await expectLater(load(), throwsA(isA<PrayerTimesApiException>()));
      }
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    },
  );

  testWidgets('HTTP timeout does not promote a legacy cache record', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'prayer_times_cache': response()});
    final pending = Completer<http.Response>();
    final service = PrayerTimesApiService(
      client: MockClient((_) => pending.future),
    );
    final outcome = expectLater(
      service.fetchDailyPrayerTimes(
        city: 'Antalya',
        district: 'Aksu',
        date: today,
      ),
      throwsA(isA<TimeoutException>()),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 12));
    await outcome;
    expect((await SharedPreferences.getInstance()).getKeys(), {
      'prayer_times_cache',
    });
  });

  test(
    'Android widget publishes verified offline data only for the selected place',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({
        'selected_city': 'Antalya / Aksu',
      });
      var online = true;
      final api = PrayerTimesApiService(
        client: MockClient((uri) async {
          if (!online) throw http.ClientException('offline');
          final decoded = jsonDecode(response(date: uri.url.pathSegments.last));
          for (final key in (decoded['data']['timings'] as Map).keys) {
            decoded['data']['timings'][key] = '23:59';
          }
          return http.Response(jsonEncode(decoded), 200);
        }),
      );
      final client = _WidgetClient();
      final widget = HomeScreenWidgetService(
        repository: ApiPrayerTimesRepository(apiService: api),
        homeWidgetClient: client,
        now: () => DateTime.utc(2026, 12, 3, 22),
      );
      await widget.updatePrayerTimesWidgetFromSelectedCity();
      final key = HomeScreenWidgetService.widgetPrayerScheduleKey;
      final verified = client.values[key];
      final entries = (jsonDecode(verified!) as Map)['entries'] as List;
      expect(entries.first, containsPair('day', '2026-12-04'));
      expect(entries.first, containsPair('name', 'İmsak'));
      expect(
        entries.first,
        containsPair(
          'epoch',
          DateTime.utc(2026, 12, 4, 20, 59).millisecondsSinceEpoch,
        ),
      );
      online = false;
      await widget.updatePrayerTimesWidgetFromSelectedCity();
      expect(client.values[key], verified);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('selected_city', 'Antalya / Alanya');
      await widget.updatePrayerTimesWidgetFromSelectedCity();
      expect((jsonDecode(client.values[key]!) as Map)['entries'], isEmpty);
    },
  );

  test(
    'widget clears its previous Istanbul day when no new day is cached',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({
        'selected_city': 'Antalya / Aksu',
      });
      var now = DateTime.utc(2026, 12, 3, 20, 59);
      var online = true;
      final api = PrayerTimesApiService(
        client: MockClient((request) async {
          final date = request.url.pathSegments.last;
          if (!online || date != '03-12-2026') {
            throw http.ClientException('offline');
          }
          return http.Response(response(date: date), 200);
        }),
      );
      final client = _WidgetClient();
      final widget = HomeScreenWidgetService(
        repository: ApiPrayerTimesRepository(apiService: api),
        homeWidgetClient: client,
        now: () => now,
      );
      const key = HomeScreenWidgetService.widgetPrayerScheduleKey;
      await widget.updatePrayerTimesWidgetFromSelectedCity();
      final old = jsonDecode(client.values[key]!) as Map;
      expect((old['entries'] as List).first, containsPair('day', '2026-12-03'));
      now = DateTime.utc(2026, 12, 3, 21);
      online = false;
      await widget.updatePrayerTimesWidgetFromSelectedCity();
      expect((jsonDecode(client.values[key]!) as Map)['entries'], isEmpty);
    },
  );
  test(
    'Istanbul midnight selects one API date and one offline key across regions',
    () async {
      const zones = [
        'Europe/Istanbul',
        'UTC',
        'Europe/Berlin',
        'America/New_York',
        'Asia/Tokyo',
      ];
      final before = DateTime.utc(2026, 12, 3, 20, 59, 59);
      final after = before.add(const Duration(seconds: 1));
      final previousDay = prayerDayAt(before);
      final requests = <Uri>[];
      var online = true;
      final api = PrayerTimesApiService(
        client: MockClient((request) async {
          requests.add(request.url);
          if (!online) throw http.ClientException('offline');
          return http.Response(
            response(date: request.url.pathSegments.last),
            200,
          );
        }),
      );
      final repository = ApiPrayerTimesRepository(apiService: api);
      await repository.getDailyPrayerTimes(
        city: 'Antalya / Aksu',
        date: previousDay,
      );
      for (final zone in zones) {
        final location = tz.getLocation(zone);
        final day = prayerDayAt(tz.TZDateTime.from(after, location));
        final schedule = await repository.getDailyPrayerTimes(
          city: 'Antalya / Aksu',
          date: day,
        );
        expect(schedule.prayerTimes.map((prayer) => prayer.formattedTime), [
          '06:22',
          '07:45',
          '12:50',
          '15:20',
          '17:47',
          '19:09',
        ]);
        expect(
          schedule.prayerTimes.first.dateTimeOn(day).toUtc(),
          DateTime.utc(2026, 12, 4, 3, 22),
        );
        expect(requests.last.pathSegments.last, '04-12-2026');
        expect(requests.last.queryParameters['method'], '13');
        online = false;
        final cached = await repository.getDailyPrayerTimes(
          city: 'Antalya / Aksu',
          date: day,
        );
        expect(cached.date, day);
        online = true;
      }
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((key) => key.startsWith('prayer.aladhan.v1.')),
        hasLength(2),
      );
    },
  );
  test(
    'device regions and DST cannot change the Istanbul day or prayer instant',
    () {
      prayerDayAt(DateTime.utc(2026));
      final samples = [
        DateTime.utc(2026, 12, 3, 20, 59, 59),
        DateTime.utc(2026, 12, 3, 21),
        DateTime.utc(2026, 12, 4, 15),
        DateTime.utc(2026, 3, 29, 0, 59),
        DateTime.utc(2026, 3, 29, 1),
        DateTime.utc(2026, 10, 25, 0, 59),
        DateTime.utc(2026, 10, 25, 1),
      ];
      final expectedDays = [3, 4, 4, 29, 29, 25, 25];
      const prayer = PrayerTime(name: 'İmsak', hour: 6, minute: 22);
      for (final zone in [
        'Europe/Istanbul',
        'UTC',
        'Europe/Berlin',
        'America/New_York',
        'Asia/Tokyo',
      ]) {
        final locale = tz.getLocation(zone);
        for (var index = 0; index < samples.length; index++) {
          final instant = samples[index];
          final day = prayerDayAt(tz.TZDateTime.from(instant, locale));
          expect(day.day, expectedDays[index], reason: zone);
          expect(
            prayer.dateTimeOn(day).toUtc(),
            DateTime.utc(day.year, day.month, day.day, 3, 22),
          );
          expect(prayer.formattedTime, '06:22');
        }
      }
      final first = DateTime.utc(2026, 10, 20);
      final days = List.generate(30, (index) => prayerCivilDay(first, index));
      expect(days.toSet(), hasLength(30));
      expect(days.last, DateTime.utc(2026, 11, 18));
    },
  );
  test(
    'Istanbul prayer wall time and UTC device wall time are different instants',
    () {
      tz.initializeTimeZones();
      final instant = DateTime.utc(2026, 12, 3, 22);
      final istanbul = tz.getLocation('Europe/Istanbul');
      expect(tz.TZDateTime.from(instant, istanbul).day, 4);
      expect(instant.day, 3);
      const prayer = PrayerTime(name: 'İmsak', hour: 6, minute: 22);
      final wallTime = prayer.dateTimeOn(DateTime.utc(2026, 12, 4));
      final source = tz.TZDateTime(
        istanbul,
        2026,
        12,
        4,
        wallTime.hour,
        wallTime.minute,
      );
      final utcDevice = DateTime.utc(
        2026,
        12,
        4,
        wallTime.hour,
        wallTime.minute,
      );
      expect(utcDevice.difference(source), const Duration(hours: 3));
    },
  );
}

class _WidgetClient extends HomeWidgetClient {
  final values = <String, String>{};

  @override
  Future<void> saveWidgetData(String key, String value) async =>
      values[key] = value;

  @override
  Future<void> updateWidget({required String qualifiedAndroidName}) async {}
}
