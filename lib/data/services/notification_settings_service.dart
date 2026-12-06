import 'package:shared_preferences/shared_preferences.dart';

class PrayerNotificationSetting {
  const PrayerNotificationSetting({
    required this.enabled,
    required this.minutesBefore,
    this.atTimeEnabled = false,
  });

  final bool enabled;
  final int minutesBefore;
  final bool atTimeEnabled;

  bool get anyEnabled => enabled || atTimeEnabled;

  PrayerNotificationSetting copyWith({
    bool? enabled,
    bool? atTimeEnabled,
    int? minutesBefore,
  }) {
    return PrayerNotificationSetting(
      enabled: enabled ?? this.enabled,
      atTimeEnabled: atTimeEnabled ?? this.atTimeEnabled,
      minutesBefore: minutesBefore ?? this.minutesBefore,
    );
  }

  @override
  String toString() {
    return 'PrayerNotificationSetting('
        'enabled: $enabled, atTimeEnabled: $atTimeEnabled, minutesBefore: $minutesBefore)';
  }
}

class NotificationSettings {
  const NotificationSettings({
    required this.prayerSettings,
    required this.fridayReminderMinutesBefore,
  });

  static const List<String> prayerNames = <String>[
    'İmsak',
    'Güneş',
    'Öğle',
    'İkindi',
    'Akşam',
    'Yatsı',
  ];

  static const int minPrayerReminderMinutes = 2;
  static const int maxPrayerReminderMinutes = 23 * 60 + 59;
  static const int defaultPrayerReminderMinutes = 10;
  static const PrayerNotificationSetting defaultPrayerSetting =
      PrayerNotificationSetting(
        enabled: true,
        minutesBefore: defaultPrayerReminderMinutes,
      );

  static const int fridayReminderOff = 0;
  static const List<int> allowedFridayReminderMinutes = <int>[
    fridayReminderOff,
    15,
    30,
    60,
  ];

  static const NotificationSettings defaults = NotificationSettings(
    prayerSettings: <String, PrayerNotificationSetting>{
      'İmsak': defaultPrayerSetting,
      'Güneş': defaultPrayerSetting,
      'Öğle': defaultPrayerSetting,
      'İkindi': defaultPrayerSetting,
      'Akşam': defaultPrayerSetting,
      'Yatsı': defaultPrayerSetting,
    },
    fridayReminderMinutesBefore: fridayReminderOff,
  );

  final Map<String, PrayerNotificationSetting> prayerSettings;
  final int fridayReminderMinutesBefore;

  bool get notificationsEnabled {
    return prayerSettings.values.any((setting) => setting.anyEnabled);
  }

  int get minutesBefore {
    return defaultPrayerSetting.minutesBefore;
  }

  NotificationSettings copyWith({
    Map<String, PrayerNotificationSetting>? prayerSettings,
    int? fridayReminderMinutesBefore,
  }) {
    return NotificationSettings(
      prayerSettings: prayerSettings ?? this.prayerSettings,
      fridayReminderMinutesBefore:
          fridayReminderMinutesBefore ?? this.fridayReminderMinutesBefore,
    );
  }
}

class NotificationSettingsService {
  static const String _fridayReminderMinutesBeforeKey =
      'friday_reminder_minutes_before';
  static const Map<String, String> _prayerPreferenceSlugs = <String, String>{
    'İmsak': 'imsak',
    'Güneş': 'gunes',
    'Öğle': 'ogle',
    'İkindi': 'ikindi',
    'Akşam': 'aksam',
    'Yatsı': 'yatsi',
  };

  Future<NotificationSettings> readSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final prayerSettings = <String, PrayerNotificationSetting>{};

    for (final prayerName in NotificationSettings.prayerNames) {
      final stored = prefs.getStringList(_prayerSettingKey(prayerName));
      if (stored != null && stored.length == 3) {
        prayerSettings[prayerName] = PrayerNotificationSetting(
          enabled: stored[0] == 'true',
          atTimeEnabled: stored[1] == 'true',
          minutesBefore: _normalizePrayerReminderMinutes(
            int.tryParse(stored[2]),
          ),
        );
      } else {
        prayerSettings[prayerName] = PrayerNotificationSetting(
          enabled:
              prefs.getBool(_prayerEnabledKey(prayerName)) ??
              NotificationSettings.defaultPrayerSetting.enabled,
          minutesBefore: _normalizePrayerReminderMinutes(
            prefs.getInt(_prayerMinutesBeforeKey(prayerName)),
          ),
        );
      }
    }

    final fridayReminderMinutesBefore =
        prefs.getInt(_fridayReminderMinutesBeforeKey) ??
        NotificationSettings.defaults.fridayReminderMinutesBefore;

    return NotificationSettings(
      prayerSettings: prayerSettings,
      fridayReminderMinutesBefore:
          NotificationSettings.allowedFridayReminderMinutes.contains(
            fridayReminderMinutesBefore,
          )
          ? fridayReminderMinutesBefore
          : NotificationSettings.defaults.fridayReminderMinutesBefore,
    );
  }

  Future<void> savePrayerSetting(
    String prayerName,
    PrayerNotificationSetting setting,
  ) async {
    if (!_isKnownPrayerName(prayerName)) return;
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setStringList(_prayerSettingKey(prayerName), [
      setting.enabled.toString(),
      setting.atTimeEnabled.toString(),
      _normalizePrayerReminderMinutes(setting.minutesBefore).toString(),
    ]);
    if (!saved) throw StateError('Bildirim tercihi kaydedilemedi.');
  }

  Future<void> saveFridayReminderMinutesBefore(int minutesBefore) async {
    if (!NotificationSettings.allowedFridayReminderMinutes.contains(
      minutesBefore,
    )) {
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_fridayReminderMinutesBeforeKey, minutesBefore);
  }

  bool _isKnownPrayerName(String prayerName) {
    return _prayerPreferenceSlugs.containsKey(prayerName);
  }

  String _prayerSettingKey(String prayerName) =>
      'notification_${_prayerPreferenceSlug(prayerName)}_setting';

  String _prayerEnabledKey(String prayerName) {
    return 'notification_${_prayerPreferenceSlug(prayerName)}_enabled';
  }

  String _prayerMinutesBeforeKey(String prayerName) {
    return 'notification_${_prayerPreferenceSlug(prayerName)}_minutes_before';
  }

  String _prayerPreferenceSlug(String prayerName) {
    return _prayerPreferenceSlugs[prayerName] ?? prayerName;
  }

  int _normalizePrayerReminderMinutes(int? minutesBefore) {
    final minutes =
        minutesBefore ?? NotificationSettings.defaultPrayerReminderMinutes;
    if (minutes < NotificationSettings.minPrayerReminderMinutes ||
        minutes > NotificationSettings.maxPrayerReminderMinutes) {
      return NotificationSettings.defaultPrayerReminderMinutes;
    }

    return minutes;
  }
}
