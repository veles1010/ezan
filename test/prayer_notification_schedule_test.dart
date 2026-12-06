import 'package:ezan_vakti/data/models/daily_prayer_times.dart';
import 'package:ezan_vakti/data/models/prayer_time.dart';
import 'package:ezan_vakti/data/services/notification_service.dart';
import 'package:ezan_vakti/data/services/notification_settings_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tzdata;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tzdata.initializeTimeZones();

  const reminder = PrayerNotificationSetting(enabled: true, minutesBefore: 10);
  final day = DailyPrayerTimes(
    city: 'Ankara',
    date: DateTime(2026, 12, 3),
    prayerTimes: const [
      PrayerTime(name: 'İmsak', hour: 6, minute: 20),
      PrayerTime(name: 'Güneş', hour: 7, minute: 45),
    ],
  );

  test(
    'targeted updates cancel only that prayer and never duplicate either type',
    () async {
      SharedPreferences.setMockInitialValues({
        'prayer_reminder_notification_ids': ['100001', '100002'],
      });
      final plugin = _Plugin()
        ..pending[100001] = const PendingNotificationRequest(
          100001,
          'İmsak vakti yaklaşıyor',
          null,
          null,
        )
        ..pending[100002] = const PendingNotificationRequest(
          100002,
          'Güneş vakti yaklaşıyor',
          null,
          null,
        );
      final service = NotificationService.forTesting(
        plugin,
        () => DateTime.utc(2026, 12, 3, 2),
      );
      final both = reminder.copyWith(atTimeEnabled: true);

      await Future.wait([
        service.schedulePrayerSetting(day, 'İmsak', both),
        service.schedulePrayerSetting(day, 'İmsak', both),
      ]);
      expect(plugin.canceled, contains(100001));
      expect(plugin.canceled, isNot(contains(100002)));
      expect(
        plugin.pending.values.map((request) => request.title),
        unorderedEquals([
          'Güneş vakti yaklaşıyor',
          'İmsak vakti yaklaşıyor',
          'İmsak vakti',
        ]),
      );
      expect(
        plugin.dates.values.map((date) => date.millisecondsSinceEpoch),
        unorderedEquals([
          DateTime.utc(2026, 12, 3, 3, 10).millisecondsSinceEpoch,
          DateTime.utc(2026, 12, 3, 3, 20).millisecondsSinceEpoch,
        ]),
      );

      await service.schedulePrayerSetting(
        day,
        'İmsak',
        both.copyWith(enabled: false),
      );
      expect(
        plugin.pending.values.map((request) => request.title),
        unorderedEquals(['Güneş vakti yaklaşıyor', 'İmsak vakti']),
      );
      await service.schedulePrayerSetting(
        day,
        'İmsak',
        both.copyWith(enabled: false, atTimeEnabled: false),
      );
      expect(plugin.pending.keys, [100002]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('prayer_reminder_notification_ids'), [
        '100002',
      ]);
    },
  );

  test(
    'targeted save skips elapsed reminders and still schedules the upcoming prayer',
    () async {
      SharedPreferences.setMockInitialValues({});
      final plugin = _Plugin();
      final service = NotificationService.forTesting(
        plugin,
        () => DateTime.utc(2026, 12, 3, 3, 11),
      );
      await service.schedulePrayerSetting(
        day,
        'İmsak',
        reminder.copyWith(atTimeEnabled: true),
      );
      expect(plugin.pending.values.single.title, 'İmsak vakti');
      expect(
        plugin.dates.values.single.millisecondsSinceEpoch,
        DateTime.utc(2026, 12, 3, 3, 20).millisecondsSinceEpoch,
      );
    },
  );

  test(
    'full schedule preserves the legacy reminder default and both types when opted in',
    () async {
      SharedPreferences.setMockInitialValues({});
      final plugin = _Plugin();
      final service = NotificationService.forTesting(
        plugin,
        () => DateTime.utc(2026, 12, 3, 2),
      );
      await service.schedulePrayerReminders(
        day,
        prayerSettings: {'İmsak': reminder.copyWith(atTimeEnabled: true)},
      );
      expect(
        plugin.pending.values.map((request) => request.title),
        unorderedEquals([
          'İmsak vakti',
          'İmsak vakti yaklaşıyor',
          'Güneş vakti yaklaşıyor',
        ]),
      );
    },
  );

  test(
    'Android first launch does not recreate a reminder after its due time',
    () async {
      final originalPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = originalPlatform);
      SharedPreferences.setMockInitialValues({
        'prayer_reminder_notification_ids': ['300000'],
      });
      final plugin = _Plugin();
      final service = NotificationService.forTesting(
        plugin,
        () => DateTime.utc(2026, 12, 3, 3, 10, 25),
      );
      await service.schedulePrayerReminders(
        day,
        prayerSettings: {'İmsak': reminder.copyWith(atTimeEnabled: true)},
      );
      expect(plugin.pending.keys, unorderedEquals([300001, 300002]));
      expect(plugin.dates[300001]?.toUtc(), DateTime.utc(2026, 12, 3, 3, 20));
    },
  );

  test(
    'Istanbul migration retries failed legacy cancellation and preserves preferences',
    () async {
      SharedPreferences.setMockInitialValues({
        'prayer_reminder_notification_ids': [
          '100010',
          '100011',
          '300000',
          '900001',
        ],
        'friday_prayer_reminder_notification_ids': ['200012'],
        'notification_imsak_minutes_before': 66,
      });
      final plugin = _Plugin()..failedCancellation = 100011;
      final service = NotificationService.forTesting(
        plugin,
        () => DateTime.utc(2026, 12, 3),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(await service.migrateLegacyPrayerAlarms(), isFalse);
      expect(plugin.canceled, [100010, 100011, 300000, 200012]);
      expect(prefs.getStringList('prayer_reminder_notification_ids'), [
        '100011',
      ]);
      expect(prefs.getBool('istanbul_prayer_alarm_migration_v2'), isNull);
      plugin.failedCancellation = null;
      expect(await service.migrateLegacyPrayerAlarms(), isTrue);
      expect(prefs.getInt('notification_imsak_minutes_before'), 66);
      await service.schedulePrayerSetting(day, 'İmsak', reminder);
      final canceled = List<int>.of(plugin.canceled);
      expect(await service.migrateLegacyPrayerAlarms(), isTrue);
      expect(plugin.canceled, canceled);
      expect(plugin.dates.values.single.location.name, 'Europe/Istanbul');
      expect(
        plugin.pending.values.single.payload,
        'verified_istanbul_prayer_v3',
      );
    },
  );
}

class _Plugin extends Fake implements FlutterLocalNotificationsPlugin {
  final pending = <int, PendingNotificationRequest>{};
  final dates = <int, tz.TZDateTime>{};
  final canceled = <int>[];
  int? failedCancellation;

  @override
  Future<void> cancel(int id, {String? tag}) async {
    canceled.add(id);
    if (id == failedCancellation) throw StateError('cancel failed');
    pending.remove(id);
    dates.remove(id);
  }

  @override
  Future<List<PendingNotificationRequest>>
  pendingNotificationRequests() async => pending.values.toList();

  @override
  Future<void> zonedSchedule(
    int id,
    String? title,
    String? body,
    tz.TZDateTime scheduledDate,
    NotificationDetails notificationDetails, {
    required UILocalNotificationDateInterpretation
    uiLocalNotificationDateInterpretation,
    bool androidAllowWhileIdle = false,
    AndroidScheduleMode? androidScheduleMode,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    if (pending.containsKey(id)) throw StateError('Duplicate platform request');
    pending[id] = PendingNotificationRequest(id, title, body, payload);
    dates[id] = scheduledDate;
  }
}
