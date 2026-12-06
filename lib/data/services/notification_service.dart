import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../models/daily_prayer_times.dart';
import '../models/prayer_time.dart';
import '../turkey_cities_districts.dart';
import '../turkey_location_coordinates.dart';
import 'notification_settings_service.dart';
import 'prayer_time_zone.dart';

class NotificationService {
  NotificationService._({
    FlutterLocalNotificationsPlugin? plugin,
    DateTime Function()? now,
    bool initialized = false,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _now = now ?? DateTime.now,
       _isInitialized = initialized,
       _legacyPrayerAlarmsReady = initialized;

  @visibleForTesting
  NotificationService.forTesting(
    FlutterLocalNotificationsPlugin plugin,
    DateTime Function() now,
  ) : this._(plugin: plugin, now: now, initialized: true);

  static final NotificationService instance = NotificationService._();
  static const _androidPrayerAlarms = MethodChannel(
    'ezan_vakti/android_prayer_alarms',
  );
  static const String exactAlarmPermissionMessage =
      'Namaz hatırlatmalarının zamanında gelmesi için Kesin Alarm iznini '
      'açmanız gerekiyor.';
  static const String _exactAlarmPermissionErrorCode =
      'exact_alarms_not_permitted';
  static const String _prayerNotificationIdsPrefsKey =
      'prayer_reminder_notification_ids';
  static const String _fridayNotificationIdsPrefsKey =
      'friday_prayer_reminder_notification_ids';
  static const int _prayerNotificationIdBase = 100000;
  static const int _prayerNotificationIdRange = 100000;
  static const int _fridayNotificationIdBase = 200000;
  static const int _fridayNotificationIdRange = 100000;
  static const int _testNotificationIdBase = 900000;
  static const int _testNotificationIdRange = 100000;
  static const Duration _nearPastReminderTolerance = Duration(seconds: 90);
  static const Duration _safeShortScheduleDelay = Duration(seconds: 5);

  final FlutterLocalNotificationsPlugin _plugin;
  final DateTime Function() _now;
  Future<void> _scheduleTail = Future.value();

  bool _isInitialized;
  bool _legacyPrayerAlarmsReady;
  Set<int> _scheduledPrayerNotificationIds = <int>{};
  Set<int> _scheduledFridayNotificationIds = <int>{};

  Future<void> initialize() async {
    if (_isInitialized) {
      debugPrint('[NOTIFICATION] initialize skipped: already initialized.');
      return;
    }

    debugPrint(
      '[NOTIFICATION] initialize started. '
      'kIsWeb=$kIsWeb, platform=$defaultTargetPlatform',
    );

    if (kIsWeb) {
      debugPrint('[NOTIFICATION] initialize skipped: web platform.');
      _isInitialized = true;
      return;
    }

    await _prepareLocalTimezone();

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
      defaultPresentAlert: true,
      defaultPresentBadge: true,
      defaultPresentSound: true,
      defaultPresentBanner: true,
      defaultPresentList: true,
    );
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _plugin.initialize(initSettings);
    debugPrint('[NOTIFICATION] FlutterLocalNotificationsPlugin initialized.');
    if (!_usesNativePrayerAlarms) await migrateLegacyPrayerAlarms();
    await _requestRuntimePermissions();
    _isInitialized = true;
    debugPrint('[NOTIFICATION] initialize success.');
  }

  @visibleForTesting
  Future<bool> migrateLegacyPrayerAlarms() async {
    const key = 'istanbul_prayer_alarm_migration_v2';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(key) == true) {
        return _legacyPrayerAlarmsReady = true;
      }
      final prayerIds = await _readTrackedPrayerNotificationIds();
      final fridayIds = await _readTrackedFridayNotificationIds();
      final canceled = <int>{};
      for (final id in {...prayerIds, ...fridayIds}) {
        final isPrayerId =
            prayerIds.contains(id) &&
            (_isLegacyPrayerId(id) ||
                (id >= _prayerSlot(0, false) &&
                    id <=
                        _prayerSlot(
                          NotificationSettings.prayerNames.length - 1,
                          true,
                        )));
        final isFridayId =
            fridayIds.contains(id) &&
            id >= _fridayNotificationIdBase &&
            id < _fridayNotificationIdBase + _fridayNotificationIdRange;
        if (!isPrayerId && !isFridayId) {
          canceled.add(id);
          continue;
        }
        try {
          await _plugin.cancel(id);
          canceled.add(id);
        } catch (error) {
          debugPrint('Eski namaz alarmı iptal edilemedi: $id, $error');
        }
      }
      final remainingPrayer = prayerIds.difference(canceled);
      final remainingFriday = fridayIds.difference(canceled);
      await _saveTrackedPrayerNotificationIds(remainingPrayer);
      await _saveTrackedFridayNotificationIds(remainingFriday);
      if (remainingPrayer.isNotEmpty || remainingFriday.isNotEmpty) {
        return _legacyPrayerAlarmsReady = false;
      }
      return _legacyPrayerAlarmsReady = await prefs.setBool(key, true);
    } catch (error) {
      debugPrint('Namaz alarmı geçişi tamamlanamadı: $error');
      return _legacyPrayerAlarmsReady = false;
    }
  }

  Future<bool?> notificationsAllowed() async {
    if (kIsWeb) return false;
    try {
      if (_isAndroidPlatform) {
        return await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.areNotificationsEnabled();
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final permissions = await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        return permissions?.isEnabled;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<T> _serializeSchedule<T>(Future<T> Function() action) {
    final result = _scheduleTail.then((_) => action());
    _scheduleTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<NotificationScheduleResult> schedulePrayerReminders(
    DailyPrayerTimes dailyPrayerTimes, {
    required Map<String, PrayerNotificationSetting> prayerSettings,
    int fridayReminderMinutesBefore = 0,
    bool allowPastDuePrayerReminders = false,
    String? pastDuePrayerName,
  }) => _serializeSchedule(
    () => _usesNativePrayerAlarms
        ? _reconcileNativePrayerAlarms(dailyPrayerTimes.city, refresh: true)
        : _schedulePrayerReminders(
            dailyPrayerTimes,
            prayerSettings: prayerSettings,
            fridayReminderMinutesBefore: fridayReminderMinutesBefore,
            allowPastDuePrayerReminders: allowPastDuePrayerReminders,
            pastDuePrayerName: pastDuePrayerName,
          ),
  );

  Future<NotificationScheduleResult> schedulePrayerSetting(
    DailyPrayerTimes? day,
    String prayerName,
    PrayerNotificationSetting setting,
  ) => _serializeSchedule(() async {
    if (_usesNativePrayerAlarms) return _reconcileNativePrayerAlarms(day?.city);
    final index = NotificationSettings.prayerNames.indexOf(prayerName);
    final prayer = day == null ? null : _findPrayerTimeByName(day, prayerName);
    if (kIsWeb || index < 0) {
      return const NotificationScheduleResult(scheduledAny: false);
    }

    if (!_isInitialized) await initialize();
    if (!_legacyPrayerAlarmsReady && !await migrateLegacyPrayerAlarms()) {
      return const NotificationScheduleResult(scheduledAny: false);
    }
    final tracked = await _readTrackedPrayerNotificationIds();
    final outdated = {_prayerSlot(index, false), _prayerSlot(index, true)};
    // Older releases used a city/time hash. Recover only this prayer's
    // tracked legacy IDs from the platform's pending requests.
    if (tracked.any(_isLegacyPrayerId)) {
      for (final request in await _plugin.pendingNotificationRequests()) {
        if (tracked.contains(request.id) &&
            _isLegacyPrayerId(request.id) &&
            request.title == '$prayerName vakti yaklaşıyor') {
          outdated.add(request.id);
        }
      }
    }
    for (final id in outdated) {
      await _plugin.cancel(id);
      tracked.remove(id);
    }
    await _saveTrackedPrayerNotificationIds(tracked);
    if (prayer == null || day == null) {
      return const NotificationScheduleResult(scheduledAny: false);
    }
    final result = await _schedulePrayerTypes(
      day,
      prayer,
      setting,
      strictReminder: true,
    );
    tracked.addAll(result.ids);
    await _saveTrackedPrayerNotificationIds(tracked);
    return NotificationScheduleResult(
      scheduledAny: result.ids.isNotEmpty,
      exactAlarmPermissionRequired: result.exactRequired,
      failed: result.failed,
    );
  });

  Future<NotificationScheduleResult> _schedulePrayerReminders(
    DailyPrayerTimes dailyPrayerTimes, {
    required Map<String, PrayerNotificationSetting> prayerSettings,
    int fridayReminderMinutesBefore = 0,
    bool allowPastDuePrayerReminders = false,
    String? pastDuePrayerName,
  }) async {
    if (kIsWeb) {
      debugPrint('[NOTIFICATION] schedulePrayerReminders skipped: web.');
      return const NotificationScheduleResult(scheduledAny: false);
    }

    try {
      debugPrint(
        '[NOTIFICATION] schedulePrayerReminders started. '
        'city=${dailyPrayerTimes.city}, date=${dailyPrayerTimes.date}, '
        'prayerCount=${dailyPrayerTimes.prayerTimes.length}, '
        'prayerSettings=$prayerSettings, '
        'fridayReminderMinutesBefore=$fridayReminderMinutesBefore, '
        'allowPastDuePrayerReminders=$allowPastDuePrayerReminders, '
        'pastDuePrayerName=${pastDuePrayerName ?? '-'}',
      );

      if (!_isInitialized) {
        debugPrint(
          '[NOTIFICATION] schedulePrayerReminders initializing service.',
        );
        await initialize();
      }

      if (!_legacyPrayerAlarmsReady && !await migrateLegacyPrayerAlarms()) {
        return const NotificationScheduleResult(scheduledAny: false);
      }
      await _cancelTrackedPrayerReminderNotifications();
      await _cancelTrackedFridayPrayerReminderNotifications();
      await _debugPrintPendingNotificationRequests(
        'after canceling tracked prayer reminders',
      );
      var scheduledNotificationCount = 0;
      var scheduledFridayNotificationCount = 0;
      var exactAlarmPermissionRequired = false;
      final scheduledPrayerNotificationIds = <int>{};
      final scheduledFridayNotificationIds = <int>{};

      for (final prayerTime in dailyPrayerTimes.prayerTimes) {
        final result = await _schedulePrayerTypes(
          dailyPrayerTimes,
          prayerTime,
          prayerSettings[prayerTime.name] ??
              NotificationSettings.defaultPrayerSetting,
          allowPastDuePrayerReminders: allowPastDuePrayerReminders,
          pastDuePrayerName: pastDuePrayerName,
        );
        scheduledPrayerNotificationIds.addAll(result.ids);
        scheduledNotificationCount += result.ids.length;
        exactAlarmPermissionRequired |= result.exactRequired;
      }

      if (scheduledNotificationCount == 0) {
        debugPrint('Bugün için planlanacak bildirim kalmadı');
      }
      debugPrint(
        '[NOTIFICATION] Prayer reminders scheduled count: '
        '$scheduledNotificationCount',
      );
      final fridayScheduleResult = await _scheduleFridayPrayerReminderIfNeeded(
        dailyPrayerTimes,
        minutesBefore: fridayReminderMinutesBefore,
      );
      exactAlarmPermissionRequired =
          exactAlarmPermissionRequired ||
          fridayScheduleResult.exactAlarmPermissionRequired;
      if (fridayScheduleResult.notificationId != null) {
        scheduledFridayNotificationIds.add(
          fridayScheduleResult.notificationId!,
        );
      }
      if (fridayScheduleResult.scheduled) {
        scheduledFridayNotificationCount++;
      }

      await _saveTrackedPrayerNotificationIds(scheduledPrayerNotificationIds);
      await _saveTrackedFridayNotificationIds(scheduledFridayNotificationIds);
      await _debugPrintPendingNotificationRequests(
        'after scheduling prayer reminders',
      );
      debugPrint(
        '[NOTIFICATION] schedulePrayerReminders finished. '
        'prayerScheduled=$scheduledNotificationCount, '
        'fridayScheduled=$scheduledFridayNotificationCount, '
        'exactAlarmPermissionRequired=$exactAlarmPermissionRequired',
      );
      return NotificationScheduleResult(
        scheduledAny:
            scheduledNotificationCount > 0 ||
            scheduledFridayNotificationCount > 0,
        exactAlarmPermissionRequired: exactAlarmPermissionRequired,
      );
    } catch (error, stackTrace) {
      debugPrint('Namaz bildirimleri planlanamadı: $error');
      debugPrintStack(stackTrace: stackTrace);
      return NotificationScheduleResult(
        scheduledAny: false,
        exactAlarmPermissionRequired: _isExactAlarmPermissionError(error),
      );
    }
  }

  Future<({Set<int> ids, bool exactRequired, bool failed})>
  _schedulePrayerTypes(
    DailyPrayerTimes day,
    PrayerTime prayer,
    PrayerNotificationSetting setting, {
    bool strictReminder = false,
    bool allowPastDuePrayerReminders = false,
    String? pastDuePrayerName,
  }) async {
    final ids = <int>{};
    var exactRequired = false;
    var failed = false;
    final index = NotificationSettings.prayerNames.indexOf(prayer.name);
    if (index < 0 || !setting.anyEnabled) {
      return (ids: ids, exactRequired: false, failed: false);
    }
    final now = _now();
    final prayerDate = prayer.dateTimeOn(day.date);
    if (!prayerDate.isAfter(now)) {
      return (ids: ids, exactRequired: false, failed: false);
    }
    for (final atTime in [false, true]) {
      if (atTime ? !setting.atTimeEnabled : !setting.enabled) continue;
      final minutes = atTime ? 0 : setting.minutesBefore;
      final id = _prayerSlot(index, atTime);
      final planned = prayerDate.subtract(Duration(minutes: minutes));
      final date = planned.isAfter(now) || strictReminder
          ? planned
          : _resolvePrayerReminderScheduleDate(
              now: now,
              prayerDateTime: prayerDate,
              computedNotificationDate: planned,
              allowPastDuePrayerReminders: allowPastDuePrayerReminders,
              pastDuePrayerName: pastDuePrayerName,
              prayerName: prayer.name,
              notificationId: id,
            );
      if (date == null || !date.isAfter(_now())) continue;
      final attempt = await _schedulePrayerReminderWithFallback(
        notificationId: id,
        dailyPrayerTimes: day,
        prayerTime: prayer,
        notificationDate: prayerLocalTime(date),
        minutesBefore: minutes,
      );
      if (attempt.scheduled) ids.add(id);
      failed |= !attempt.scheduled;
      exactRequired |= attempt.exactAlarmPermissionRequired;
    }
    return (ids: ids, exactRequired: exactRequired, failed: failed);
  }

  Future<void> cancelPrayerReminders() =>
      _serializeSchedule(_cancelPrayerReminders);

  Future<void> _cancelPrayerReminders() async {
    if (_usesNativePrayerAlarms) {
      await _reconcileNativePrayerAlarms(null);
      return;
    }
    if (kIsWeb) {
      return;
    }

    if (!_isInitialized) {
      await initialize();
    }

    if (!_legacyPrayerAlarmsReady && !await migrateLegacyPrayerAlarms()) {
      return;
    }

    await _cancelTrackedPrayerReminderNotifications();
    await _cancelTrackedFridayPrayerReminderNotifications();
  }

  Future<void> showTestNotification() async {
    if (kIsWeb) {
      debugPrint('[NOTIFICATION] showTestNotification skipped: web.');
      return;
    }

    try {
      debugPrint('[NOTIFICATION] Showing immediate test notification...');
      if (!_isInitialized) {
        debugPrint('[NOTIFICATION] showTestNotification initializing service.');
        await initialize();
      }

      final notificationId = _nextTestNotificationId();
      debugPrint(
        '[NOTIFICATION] Immediate test notification id=$notificationId',
      );
      await _plugin.show(
        notificationId,
        'Ezan Zamanı Test',
        'Bildirim sistemi çalışıyor.',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'prayer_reminders',
            'Namaz Hatırlatmaları',
            channelDescription: 'Namaz vakitlerinden önce uyarı gönderir.',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
            presentBanner: true,
            presentList: true,
          ),
        ),
      );
      debugPrint('[NOTIFICATION] Immediate test notification success.');
    } catch (error, stackTrace) {
      debugPrint('Test bildirimi gönderilemedi: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<bool?> canScheduleExactAlarms() async {
    if (!_isAndroidPlatform) {
      debugPrint(
        '[NOTIFICATION] Exact alarm check skipped: not Android platform.',
      );
      return true;
    }

    try {
      debugPrint('[NOTIFICATION] Checking exact alarm permission...');
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidPlugin == null) {
        debugPrint(
          '[NOTIFICATION] Exact alarm check failed: Android plugin is null.',
        );
        return null;
      }

      final canSchedule = await androidPlugin.canScheduleExactNotifications();
      debugPrint('[NOTIFICATION] Exact alarm permission result: $canSchedule');
      return canSchedule;
    } catch (error, stackTrace) {
      debugPrint('Kesin alarm izni kontrol edilemedi: $error');
      debugPrintStack(stackTrace: stackTrace);
      return null;
    }
  }

  Future<bool?> openExactAlarmSettings() async {
    if (!_isAndroidPlatform) {
      debugPrint(
        '[NOTIFICATION] Exact alarm settings skipped: not Android platform.',
      );
      return true;
    }

    try {
      debugPrint('[NOTIFICATION] Opening exact alarm settings...');
      if (!_isInitialized) {
        await initialize();
      }

      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final isGranted = await androidPlugin?.requestExactAlarmsPermission();
      debugPrint(
        '[NOTIFICATION] Kesin alarm izin ekranı açıldı, '
        'izin durumu: $isGranted',
      );
      return isGranted;
    } catch (error, stackTrace) {
      debugPrint('Kesin alarm izin ekranı açılamadı: $error');
      debugPrintStack(stackTrace: stackTrace);
      return null;
    }
  }

  Future<NotificationScheduleResult>
  scheduleTestNotificationAfterOneMinute() async {
    if (kIsWeb) {
      debugPrint(
        '[NOTIFICATION] scheduleTestNotificationAfterOneMinute skipped: web.',
      );
      return const NotificationScheduleResult(scheduledAny: false);
    }

    try {
      debugPrint('[NOTIFICATION] Scheduling test notification...');
      if (!_isInitialized) {
        debugPrint(
          '[NOTIFICATION] scheduleTestNotificationAfterOneMinute '
          'initializing service.',
        );
        await initialize();
      }
      await _prepareLocalTimezone();

      final notificationId = _nextTestNotificationId();
      final notificationDate = tz.TZDateTime.now(
        tz.local,
      ).add(const Duration(minutes: 1));

      debugPrint('[NOTIFICATION] Scheduled for: $notificationDate');
      debugPrint('[NOTIFICATION] Test notification id=$notificationId');

      final attempt = await _scheduleTestNotificationWithFallback(
        notificationId: notificationId,
        notificationDate: notificationDate,
      );

      if (attempt.scheduled) {
        debugPrint(
          '[NOTIFICATION] Success. Planlı test bildirimi planlandı: '
          'zaman=$notificationDate, notification id=$notificationId',
        );
      } else {
        debugPrint(
          '[NOTIFICATION] Failed. Planlı test bildirimi planlanamadı: '
          'notification id=$notificationId',
        );
      }

      return NotificationScheduleResult(
        scheduledAny: attempt.scheduled,
        exactAlarmPermissionRequired: attempt.exactAlarmPermissionRequired,
      );
    } catch (error, stackTrace) {
      debugPrint('Planlı test bildirimi planlanamadı: $error');
      debugPrintStack(stackTrace: stackTrace);
      return NotificationScheduleResult(
        scheduledAny: false,
        exactAlarmPermissionRequired: _isExactAlarmPermissionError(error),
      );
    }
  }

  Future<void> _prepareLocalTimezone() async {
    debugPrint('[NOTIFICATION] Preparing local timezone...');
    tz.initializeTimeZones();
    await _configureLocalTimezone();
    debugPrint('[NOTIFICATION] Local timezone ready: ${tz.local.name}');
  }

  Future<void> _configureLocalTimezone() async {
    try {
      final dynamic timezoneInfo = await FlutterTimezone.getLocalTimezone();
      final timezoneName = timezoneInfo is String
          ? timezoneInfo
          : timezoneInfo.name as String;
      debugPrint('[NOTIFICATION] Device timezone: $timezoneName');
      tz.setLocalLocation(tz.getLocation(timezoneName));
    } catch (error, stackTrace) {
      debugPrint('[NOTIFICATION] Timezone configuration failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      // Varsayılan timezone ile devam edilir.
    }
  }

  Future<_ScheduleAttempt> _schedulePrayerReminderWithFallback({
    required int notificationId,
    required DailyPrayerTimes dailyPrayerTimes,
    required PrayerTime prayerTime,
    required tz.TZDateTime notificationDate,
    required int minutesBefore,
  }) async {
    var exactAlarmPermissionRequired = false;

    try {
      debugPrint(
        '[NOTIFICATION] Trying exact prayer reminder. '
        'id=$notificationId, name=${prayerTime.name}, '
        'scheduledFor=$notificationDate',
      );
      await _schedulePrayerReminder(
        notificationId: notificationId,
        dailyPrayerTimes: dailyPrayerTimes,
        prayerTime: prayerTime,
        notificationDate: notificationDate,
        minutesBefore: minutesBefore,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
      debugPrint(
        '[NOTIFICATION] Exact prayer reminder success. '
        'id=$notificationId',
      );
      return const _ScheduleAttempt(scheduled: true);
    } catch (error, stackTrace) {
      exactAlarmPermissionRequired = _isExactAlarmPermissionError(error);
      if (exactAlarmPermissionRequired) {
        debugPrint(exactAlarmPermissionMessage);
      }
      debugPrint(
        'Exact bildirim planlama hatası, inexact deneniyor: '
        '${prayerTime.name} ${prayerTime.formattedTime}, id=$notificationId, '
        'hata=$error',
      );
      debugPrintStack(stackTrace: stackTrace);
    }

    try {
      debugPrint(
        '[NOTIFICATION] Trying inexact prayer reminder. '
        'id=$notificationId, name=${prayerTime.name}, '
        'scheduledFor=$notificationDate',
      );
      await _schedulePrayerReminder(
        notificationId: notificationId,
        dailyPrayerTimes: dailyPrayerTimes,
        prayerTime: prayerTime,
        notificationDate: notificationDate,
        minutesBefore: minutesBefore,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      debugPrint(
        '[NOTIFICATION] Inexact prayer reminder success. '
        'id=$notificationId',
      );
      return _ScheduleAttempt(
        scheduled: true,
        exactAlarmPermissionRequired: exactAlarmPermissionRequired,
      );
    } catch (error, stackTrace) {
      debugPrint(
        'Inexact bildirim planlama da başarısız oldu: '
        '${prayerTime.name} ${prayerTime.formattedTime}, id=$notificationId, '
        'hata=$error',
      );
      debugPrintStack(stackTrace: stackTrace);
      return _ScheduleAttempt(
        scheduled: false,
        exactAlarmPermissionRequired:
            exactAlarmPermissionRequired || _isExactAlarmPermissionError(error),
      );
    }
  }

  Future<void> _schedulePrayerReminder({
    required int notificationId,
    required DailyPrayerTimes dailyPrayerTimes,
    required PrayerTime prayerTime,
    required tz.TZDateTime notificationDate,
    required int minutesBefore,
    required AndroidScheduleMode androidScheduleMode,
  }) async {
    final atTime = minutesBefore == 0;
    await _plugin.zonedSchedule(
      notificationId,
      atTime
          ? '${prayerTime.name} vakti'
          : '${prayerTime.name} vakti yaklaşıyor',
      atTime
          ? '${dailyPrayerTimes.city} · ${prayerTime.formattedTime}'
          : '${dailyPrayerTimes.city} için ${prayerTime.formattedTime} vaktine '
                '$minutesBefore dakika kaldı.',
      notificationDate,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'prayer_reminders',
          'Namaz Hatırlatmaları',
          channelDescription: 'Namaz vakitlerinden önce uyarı gönderir.',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          presentBanner: true,
          presentList: true,
        ),
      ),
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      androidScheduleMode: androidScheduleMode,
      payload: 'verified_istanbul_prayer_v3',
    );
    debugPrint(
      '[NOTIFICATION] zonedSchedule prayer success. id=$notificationId',
    );
  }

  Future<_FridayScheduleResult> _scheduleFridayPrayerReminderIfNeeded(
    DailyPrayerTimes dailyPrayerTimes, {
    required int minutesBefore,
  }) async {
    debugPrint(
      '[NOTIFICATION] Evaluating Friday reminder. '
      'city=${dailyPrayerTimes.city}, date=${dailyPrayerTimes.date}, '
      'minutesBefore=$minutesBefore',
    );

    if (minutesBefore <= 0) {
      debugPrint('Cuma hatırlatması planlanmadı: ayar kapalı.');
      return const _FridayScheduleResult(scheduled: false);
    }

    if (minutesBefore != 15 && minutesBefore != 30 && minutesBefore != 60) {
      debugPrint(
        'Cuma hatırlatması planlanmadı: geçersiz süre. '
        'dakika=$minutesBefore',
      );
      return const _FridayScheduleResult(scheduled: false);
    }

    if (dailyPrayerTimes.date.weekday != DateTime.friday) {
      debugPrint(
        'Cuma hatırlatması planlanmadı: bugün Cuma değil. '
        'tarih=${dailyPrayerTimes.date}',
      );
      return const _FridayScheduleResult(scheduled: false);
    }

    final dhuhrPrayerTime = _findPrayerTimeByName(dailyPrayerTimes, 'Öğle');
    if (dhuhrPrayerTime == null) {
      debugPrint('Cuma hatırlatması planlanmadı: Öğle vakti bulunamadı.');
      return const _FridayScheduleResult(scheduled: false);
    }

    final scheduledDate = dhuhrPrayerTime
        .dateTimeOn(dailyPrayerTimes.date)
        .subtract(Duration(minutes: minutesBefore));
    if (scheduledDate.isBefore(_now())) {
      debugPrint(
        'Cuma hatırlatması planlanmadı: bildirim zamanı geçti. '
        'cuma saati=${dhuhrPrayerTime.formattedTime}, '
        'bildirim zamanı=$scheduledDate',
      );
      return const _FridayScheduleResult(scheduled: false);
    }

    final notificationId = _fridayNotificationId(
      dailyPrayerTimes.city,
      dailyPrayerTimes.date,
    );
    final notificationDate = prayerLocalTime(scheduledDate);
    debugPrint(
      '[NOTIFICATION] Scheduling Friday reminder... '
      'id=$notificationId, scheduledFor=$notificationDate',
    );
    final attempt = await _scheduleFridayPrayerReminderWithFallback(
      notificationId: notificationId,
      notificationDate: notificationDate,
      minutesBefore: minutesBefore,
    );

    if (attempt.scheduled) {
      debugPrint(
        'Cuma hatırlatması planlandı: '
        'şehir=${dailyPrayerTimes.city}, '
        'cuma saati=${dhuhrPrayerTime.formattedTime}, '
        'bildirim zamanı=$notificationDate, '
        'notification id=$notificationId',
      );
    } else {
      debugPrint(
        'Cuma hatırlatması planlanmadı: bildirim planlama başarısız. '
        'notification id=$notificationId',
      );
    }

    return _FridayScheduleResult(
      scheduled: attempt.scheduled,
      exactAlarmPermissionRequired: attempt.exactAlarmPermissionRequired,
      notificationId: attempt.scheduled ? notificationId : null,
    );
  }

  Future<_ScheduleAttempt> _scheduleFridayPrayerReminderWithFallback({
    required int notificationId,
    required tz.TZDateTime notificationDate,
    required int minutesBefore,
  }) async {
    var exactAlarmPermissionRequired = false;

    try {
      debugPrint(
        '[NOTIFICATION] Trying exact Friday reminder. '
        'id=$notificationId, scheduledFor=$notificationDate',
      );
      await _scheduleFridayPrayerReminder(
        notificationId: notificationId,
        notificationDate: notificationDate,
        minutesBefore: minutesBefore,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
      debugPrint(
        '[NOTIFICATION] Exact Friday reminder success. id=$notificationId',
      );
      return const _ScheduleAttempt(scheduled: true);
    } catch (error, stackTrace) {
      exactAlarmPermissionRequired = _isExactAlarmPermissionError(error);
      if (exactAlarmPermissionRequired) {
        debugPrint(exactAlarmPermissionMessage);
      }
      debugPrint(
        'Cuma hatırlatması exact ile planlanamadı, inexact deneniyor: '
        'id=$notificationId, hata=$error',
      );
      debugPrintStack(stackTrace: stackTrace);
    }

    try {
      debugPrint(
        '[NOTIFICATION] Trying inexact Friday reminder. '
        'id=$notificationId, scheduledFor=$notificationDate',
      );
      await _scheduleFridayPrayerReminder(
        notificationId: notificationId,
        notificationDate: notificationDate,
        minutesBefore: minutesBefore,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      debugPrint(
        '[NOTIFICATION] Inexact Friday reminder success. id=$notificationId',
      );
      return _ScheduleAttempt(
        scheduled: true,
        exactAlarmPermissionRequired: exactAlarmPermissionRequired,
      );
    } catch (error, stackTrace) {
      debugPrint(
        'Cuma hatırlatması inexact ile de planlanamadı: '
        'id=$notificationId, hata=$error',
      );
      debugPrintStack(stackTrace: stackTrace);
      return _ScheduleAttempt(
        scheduled: false,
        exactAlarmPermissionRequired:
            exactAlarmPermissionRequired || _isExactAlarmPermissionError(error),
      );
    }
  }

  Future<void> _scheduleFridayPrayerReminder({
    required int notificationId,
    required tz.TZDateTime notificationDate,
    required int minutesBefore,
    required AndroidScheduleMode androidScheduleMode,
  }) async {
    debugPrint(
      '[NOTIFICATION] zonedSchedule Friday reminder. '
      'id=$notificationId, scheduledFor=$notificationDate, '
      'mode=$androidScheduleMode',
    );
    await _plugin.zonedSchedule(
      notificationId,
      '🕌 Cuma Namazı',
      'Cuma namazına $minutesBefore dakika kaldı.',
      notificationDate,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'prayer_reminders',
          'Namaz Hatırlatmaları',
          channelDescription: 'Namaz vakitlerinden önce uyarı gönderir.',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          presentBanner: true,
          presentList: true,
        ),
      ),
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      androidScheduleMode: androidScheduleMode,
      payload: 'verified_istanbul_prayer_v3',
    );
    debugPrint(
      '[NOTIFICATION] zonedSchedule Friday success. id=$notificationId',
    );
  }

  Future<_ScheduleAttempt> _scheduleTestNotificationWithFallback({
    required int notificationId,
    required tz.TZDateTime notificationDate,
  }) async {
    var exactAlarmPermissionRequired = false;

    try {
      debugPrint(
        '[NOTIFICATION] Trying exact test notification. '
        'id=$notificationId, scheduledFor=$notificationDate',
      );
      await _scheduleTestNotification(
        notificationId: notificationId,
        notificationDate: notificationDate,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
      debugPrint(
        '[NOTIFICATION] Exact test notification success. id=$notificationId',
      );
      return const _ScheduleAttempt(scheduled: true);
    } catch (error, stackTrace) {
      exactAlarmPermissionRequired = _isExactAlarmPermissionError(error);
      if (exactAlarmPermissionRequired) {
        debugPrint(exactAlarmPermissionMessage);
      }
      debugPrint(
        'Planlı test bildirimi exact ile planlanamadı, '
        'inexact deneniyor: $error',
      );
      debugPrintStack(stackTrace: stackTrace);
    }

    try {
      debugPrint(
        '[NOTIFICATION] Trying inexact test notification. '
        'id=$notificationId, scheduledFor=$notificationDate',
      );
      await _scheduleTestNotification(
        notificationId: notificationId,
        notificationDate: notificationDate,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      debugPrint(
        '[NOTIFICATION] Inexact test notification success. id=$notificationId',
      );
      return _ScheduleAttempt(
        scheduled: true,
        exactAlarmPermissionRequired: exactAlarmPermissionRequired,
      );
    } catch (error, stackTrace) {
      debugPrint('Planlı test bildirimi inexact ile de planlanamadı: $error');
      debugPrintStack(stackTrace: stackTrace);
      return _ScheduleAttempt(
        scheduled: false,
        exactAlarmPermissionRequired:
            exactAlarmPermissionRequired || _isExactAlarmPermissionError(error),
      );
    }
  }

  Future<void> _scheduleTestNotification({
    required int notificationId,
    required tz.TZDateTime notificationDate,
    required AndroidScheduleMode androidScheduleMode,
  }) async {
    debugPrint(
      '[NOTIFICATION] zonedSchedule test notification. '
      'id=$notificationId, scheduledFor=$notificationDate, '
      'mode=$androidScheduleMode',
    );
    await _plugin.zonedSchedule(
      notificationId,
      'Planlı Test',
      'Zamanlanmış bildirim çalıştı.',
      notificationDate,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'prayer_reminders',
          'Namaz Hatırlatmaları',
          channelDescription: 'Namaz vakitlerinden önce uyarı gönderir.',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          presentBanner: true,
          presentList: true,
        ),
      ),
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      androidScheduleMode: androidScheduleMode,
    );
    debugPrint('[NOTIFICATION] zonedSchedule test success. id=$notificationId');
  }

  Future<void> _requestRuntimePermissions() async {
    debugPrint(
      '[NOTIFICATION] Requesting runtime permissions. '
      'platform=$defaultTargetPlatform',
    );
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    try {
      debugPrint('[NOTIFICATION] Requesting Android POST_NOTIFICATIONS...');
      final notificationPermissionGranted = await androidPlugin
          ?.requestNotificationsPermission();
      debugPrint(
        '[NOTIFICATION] Android POST_NOTIFICATIONS result: '
        '$notificationPermissionGranted',
      );
    } catch (error, stackTrace) {
      debugPrint('Android bildirim izni istenemedi: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    final canScheduleExactAlarmNotifications = await canScheduleExactAlarms();
    debugPrint('Kesin alarm izni durumu: $canScheduleExactAlarmNotifications');

    final iosPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    try {
      debugPrint('[NOTIFICATION] Requesting iOS notification permissions...');
      final iosPermissionGranted = await iosPlugin?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      debugPrint(
        '[NOTIFICATION] iOS notification permission result: '
        '$iosPermissionGranted',
      );
    } catch (error, stackTrace) {
      debugPrint('iOS bildirim izni istenemedi: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> _cancelTrackedPrayerReminderNotifications() async {
    final notificationIds = await _readTrackedPrayerNotificationIds();
    if (notificationIds.isEmpty) {
      debugPrint('İptal edilecek namaz hatırlatma bildirimi yok.');
      return;
    }

    debugPrint(
      'Namaz hatırlatma bildirimleri iptal ediliyor: '
      '${notificationIds.length} kayıt.',
    );

    for (final notificationId in notificationIds) {
      try {
        await _plugin.cancel(notificationId);
        debugPrint(
          'Namaz hatırlatma bildirimi iptal edildi: id=$notificationId',
        );
      } catch (error, stackTrace) {
        debugPrint(
          'Namaz hatırlatma bildirimi iptal edilemedi: '
          'id=$notificationId, hata=$error',
        );
        debugPrintStack(stackTrace: stackTrace);
      }
    }

    await _saveTrackedPrayerNotificationIds(<int>{});
  }

  Future<void> _cancelTrackedFridayPrayerReminderNotifications() async {
    final notificationIds = await _readTrackedFridayNotificationIds();
    if (notificationIds.isEmpty) {
      debugPrint('İptal edilecek Cuma hatırlatma bildirimi yok.');
      return;
    }

    debugPrint(
      'Cuma hatırlatma bildirimleri iptal ediliyor: '
      '${notificationIds.length} kayıt.',
    );

    for (final notificationId in notificationIds) {
      try {
        await _plugin.cancel(notificationId);
        debugPrint(
          'Cuma hatırlatma bildirimi iptal edildi: id=$notificationId',
        );
      } catch (error, stackTrace) {
        debugPrint(
          'Cuma hatırlatma bildirimi iptal edilemedi: '
          'id=$notificationId, hata=$error',
        );
        debugPrintStack(stackTrace: stackTrace);
      }
    }

    await _saveTrackedFridayNotificationIds(<int>{});
  }

  Future<Set<int>> _readTrackedPrayerNotificationIds() async {
    final prefs = await SharedPreferences.getInstance();
    final storedIds =
        prefs.getStringList(_prayerNotificationIdsPrefsKey) ?? <String>[];
    final notificationIds = <int>{..._scheduledPrayerNotificationIds};

    for (final storedId in storedIds) {
      final notificationId = int.tryParse(storedId);
      if (notificationId != null) {
        notificationIds.add(notificationId);
      }
    }

    return notificationIds;
  }

  Future<Set<int>> _readTrackedFridayNotificationIds() async {
    final prefs = await SharedPreferences.getInstance();
    final storedIds =
        prefs.getStringList(_fridayNotificationIdsPrefsKey) ?? <String>[];
    final notificationIds = <int>{..._scheduledFridayNotificationIds};

    for (final storedId in storedIds) {
      final notificationId = int.tryParse(storedId);
      if (notificationId != null) {
        notificationIds.add(notificationId);
      }
    }

    return notificationIds;
  }

  Future<void> _saveTrackedPrayerNotificationIds(
    Set<int> notificationIds,
  ) async {
    _scheduledPrayerNotificationIds = <int>{...notificationIds};

    final prefs = await SharedPreferences.getInstance();
    if (notificationIds.isEmpty) {
      await prefs.remove(_prayerNotificationIdsPrefsKey);
      return;
    }

    await prefs.setStringList(
      _prayerNotificationIdsPrefsKey,
      notificationIds
          .map((notificationId) => notificationId.toString())
          .toList()
        ..sort(),
    );
  }

  Future<void> _saveTrackedFridayNotificationIds(
    Set<int> notificationIds,
  ) async {
    _scheduledFridayNotificationIds = <int>{...notificationIds};

    final prefs = await SharedPreferences.getInstance();
    if (notificationIds.isEmpty) {
      await prefs.remove(_fridayNotificationIdsPrefsKey);
      return;
    }

    await prefs.setStringList(
      _fridayNotificationIdsPrefsKey,
      notificationIds
          .map((notificationId) => notificationId.toString())
          .toList()
        ..sort(),
    );
  }

  DateTime? _resolvePrayerReminderScheduleDate({
    required DateTime now,
    required DateTime prayerDateTime,
    required DateTime computedNotificationDate,
    required bool allowPastDuePrayerReminders,
    required String? pastDuePrayerName,
    required String prayerName,
    required int notificationId,
  }) {
    if (computedNotificationDate.isAfter(now)) {
      return computedNotificationDate;
    }

    // Android may have already delivered this alarm while Flutter was closed.
    if (_isAndroidPlatform) return null;

    final pastDuration = now.difference(computedNotificationDate);
    if (pastDuration <= _nearPastReminderTolerance) {
      final safeDate = _safeScheduleDateBeforePrayer(
        now: now,
        prayerDateTime: prayerDateTime,
      );
      debugPrint(
        '[NOTIFICATION] Prayer reminder computed time is near past; '
        'scheduling safely. name=$prayerName, id=$notificationId, '
        'computedNotificationTime=$computedNotificationDate, now=$now, '
        'safeNotificationTime=$safeDate',
      );
      return safeDate;
    }

    final allowPastDueForThisPrayer =
        allowPastDuePrayerReminders &&
        (pastDuePrayerName == null || pastDuePrayerName == prayerName);
    if (allowPastDueForThisPrayer && prayerDateTime.isAfter(now)) {
      final safeDate = _safeScheduleDateBeforePrayer(
        now: now,
        prayerDateTime: prayerDateTime,
      );
      debugPrint(
        '[NOTIFICATION] Prayer reminder computed time is past, but prayer is '
        'still upcoming after a settings change; scheduling safely. '
        'name=$prayerName, id=$notificationId, '
        'computedNotificationTime=$computedNotificationDate, now=$now, '
        'prayerTime=$prayerDateTime, safeNotificationTime=$safeDate',
      );
      return safeDate;
    }

    debugPrint(
      '[NOTIFICATION] Prayer reminder skipped: computed time is past. '
      'name=$prayerName, id=$notificationId, '
      'computedNotificationTime=$computedNotificationDate, now=$now, '
      'prayerTime=$prayerDateTime, '
      'allowPastDuePrayerReminders=$allowPastDuePrayerReminders, '
      'pastDuePrayerName=${pastDuePrayerName ?? '-'}',
    );
    return null;
  }

  DateTime? _safeScheduleDateBeforePrayer({
    required DateTime now,
    required DateTime prayerDateTime,
  }) {
    final safeDate = now.add(_safeShortScheduleDelay);
    if (safeDate.isBefore(prayerDateTime)) {
      return safeDate;
    }

    final timeUntilPrayer = prayerDateTime.difference(now);
    if (timeUntilPrayer > const Duration(seconds: 1)) {
      return now.add(const Duration(seconds: 1));
    }

    return null;
  }

  Future<void> _debugPrintPendingNotificationRequests(String context) async {
    if (kIsWeb) {
      return;
    }

    try {
      final pendingRequests = await _plugin.pendingNotificationRequests();
      debugPrint(
        '[NOTIFICATION] Pending notification requests ($context): '
        '${pendingRequests.length}',
      );
      for (final request in pendingRequests) {
        debugPrint(
          '[NOTIFICATION] Pending request: '
          'id=${request.id}, title=${request.title}, body=${request.body}',
        );
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[NOTIFICATION] Pending notification requests could not be read '
        '($context): $error',
      );
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  int _prayerSlot(int index, bool atTime) =>
      300000 + index * 2 + (atTime ? 1 : 0);

  bool _isLegacyPrayerId(int id) =>
      id >= _prayerNotificationIdBase &&
      id < _prayerNotificationIdBase + _prayerNotificationIdRange;

  int _fridayNotificationId(String city, DateTime date) {
    final hash =
        '${city}_friday_${date.year}_${date.month}_${date.day}'.hashCode &
        0x7fffffff;
    return _fridayNotificationIdBase + hash % _fridayNotificationIdRange;
  }

  PrayerTime? _findPrayerTimeByName(
    DailyPrayerTimes dailyPrayerTimes,
    String prayerName,
  ) {
    for (final prayerTime in dailyPrayerTimes.prayerTimes) {
      if (prayerTime.name == prayerName) {
        return prayerTime;
      }
    }

    return null;
  }

  int _nextTestNotificationId() {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    return _testNotificationIdBase + timestamp % _testNotificationIdRange;
  }

  bool get _isAndroidPlatform {
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  bool get _usesNativePrayerAlarms =>
      _isAndroidPlatform && identical(this, instance);

  Future<NotificationScheduleResult> _reconcileNativePrayerAlarms(
    String? city, {
    bool refresh = false,
  }) async {
    try {
      if (!_isInitialized) await initialize();
      var plan = await _androidPrayerAlarms.invokeMapMethod<String, bool>(
        'reconcile',
        {'refresh': refresh},
      );
      final place = city == null
          ? null
          : TurkeyLocationSelection.tryParse(city);
      if (place != null && plan?['needsCoordinates'] == true) {
        try {
          final coordinate = await TurkeyLocationCoordinateResolver()
              .resolve(place)
              .timeout(const Duration(seconds: 10));
          plan = await _androidPrayerAlarms
              .invokeMapMethod<String, bool>('reconcile', {
                'city': place.displayName,
                'latitude': coordinate.latitude,
                'longitude': coordinate.longitude,
                'refresh': true,
              });
        } catch (_) {
          // The verified local plan is usable without a coordinate for refresh.
        }
      }
      return NotificationScheduleResult(
        scheduledAny: plan?['scheduledAny'] ?? false,
        exactAlarmPermissionRequired:
            plan?['exactAlarmPermissionRequired'] ?? false,
      );
    } on PlatformException {
      return const NotificationScheduleResult(
        scheduledAny: false,
        failed: true,
      );
    }
  }

  bool _isExactAlarmPermissionError(Object error) {
    return error is PlatformException &&
            error.code == _exactAlarmPermissionErrorCode ||
        error.toString().contains(_exactAlarmPermissionErrorCode);
  }
}

class NotificationScheduleResult {
  const NotificationScheduleResult({
    required this.scheduledAny,
    this.exactAlarmPermissionRequired = false,
    this.failed = false,
  });

  final bool scheduledAny;
  final bool failed;
  final bool exactAlarmPermissionRequired;

  String? get userMessage {
    if (exactAlarmPermissionRequired) {
      return NotificationService.exactAlarmPermissionMessage;
    }

    return null;
  }
}

class _ScheduleAttempt {
  const _ScheduleAttempt({
    required this.scheduled,
    this.exactAlarmPermissionRequired = false,
  });

  final bool scheduled;
  final bool exactAlarmPermissionRequired;
}

class _FridayScheduleResult {
  const _FridayScheduleResult({
    required this.scheduled,
    this.exactAlarmPermissionRequired = false,
    this.notificationId,
  });

  final bool scheduled;
  final bool exactAlarmPermissionRequired;
  final int? notificationId;
}
