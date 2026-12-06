import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../../data/services/ad_service.dart';
import '../../../data/services/notification_service.dart';
import '../../../data/services/notification_settings_service.dart';
import '../../../data/services/theme_settings_service.dart';
import 'about_screen.dart';
import 'privacy_policy_screen.dart';

import '../../../data/models/prayer_time.dart';
import '../../prayer_times/presentation/widgets/prayer_notification_sheet.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.prayerTimes,
    required this.notificationService,
    required this.onSavePrayer,
  });

  final List<PrayerTime> prayerTimes;
  final NotificationService notificationService;
  final Future<void> Function(String, PrayerNotificationSetting) onSavePrayer;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final NotificationSettingsService _settingsService =
      NotificationSettingsService();
  NotificationService get _notificationService => widget.notificationService;
  final ThemeSettingsService _themeSettingsService =
      ThemeSettingsService.instance;

  bool _isLoading = true;
  Map<String, PrayerNotificationSetting> _prayerSettings =
      NotificationSettings.defaults.prayerSettings;
  ThemeMode _themeMode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settings = await _settingsService.readSettings();
    final themeMode = await _themeSettingsService.readThemeMode();
    if (!mounted) {
      return;
    }

    setState(() {
      _prayerSettings = Map<String, PrayerNotificationSetting>.from(
        settings.prayerSettings,
      );
      _themeMode = themeMode;
      _isLoading = false;
    });
  }

  Future<void> _openExactAlarmSettings() async {
    if (!mounted) {
      return;
    }

    final shouldOpen = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kesin alarm izni'),
        content: const Text(
          'Android 12 ve üzeri cihazlarda namaz hatırlatmalarının zamanında '
          'gelmesi için Kesin Alarm iznini açmanız gerekir. Açılan Android '
          'ayarında Ezan Zamanı için izni etkinleştirin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Ayarı aç'),
          ),
        ],
      ),
    );

    if (shouldOpen != true) {
      return;
    }

    final isGranted = await _notificationService.openExactAlarmSettings();
    if (!mounted) {
      return;
    }

    final message = isGranted == true
        ? 'Kesin Alarm izni açık görünüyor.'
        : NotificationService.exactAlarmPermissionMessage;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setThemeMode(ThemeMode themeMode) async {
    setState(() {
      _themeMode = themeMode;
    });
    await _themeSettingsService.saveThemeMode(themeMode);
  }

  Future<void> _openAbout() async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => const AboutScreen()));
  }

  Future<void> _openPrivacyPolicy() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const PrivacyPolicyScreen()),
    );
  }

  Future<void> _openPrivacyOptions() async {
    await AdService.showPrivacyOptionsForm();
  }

  Future<void> _editPrayer(String prayerName) async {
    final allowed = await _notificationService.notificationsAllowed();
    if (!mounted) return;

    String? time;
    for (final prayer in widget.prayerTimes) {
      if (prayer.name == prayerName) {
        time = prayer.formattedTime;
        break;
      }
    }
    await showPrayerNotificationSheet(
      context: context,
      prayerName: prayerName,
      time: time,
      setting:
          _prayerSettings[prayerName] ??
          NotificationSettings.defaultPrayerSetting,
      notificationsAllowed: allowed,
      onSave: (setting) async {
        try {
          await widget.onSavePrayer(prayerName, setting);
        } finally {
          await _loadSettings();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                const _SectionTitle(title: 'Namaz vakti bildirimleri'),
                for (final prayerName in NotificationSettings.prayerNames)
                  _PrayerNotificationSettingsTile(
                    prayerName: prayerName,
                    setting:
                        _prayerSettings[prayerName] ??
                        NotificationSettings.defaultPrayerSetting,
                    onTap: () => _editPrayer(prayerName),
                  ),
                if (!kIsWeb &&
                    defaultTargetPlatform == TargetPlatform.android) ...[
                  const Divider(height: 24),
                  const _SectionTitle(title: 'Gelişmiş bildirim ayarları'),
                  ListTile(
                    leading: const Icon(Icons.alarm_on_outlined),
                    title: const Text('Kesin alarm izni'),
                    subtitle: const Text(
                      'Android 12+ cihazlarda hatırlatmaların zamanında '
                      'gelmesi için gerekebilir.',
                    ),
                    onTap: _openExactAlarmSettings,
                  ),
                ],
                const Divider(height: 24),
                const _SectionTitle(title: 'Tema'),
                RadioGroup<ThemeMode>(
                  groupValue: _themeMode,
                  onChanged: (value) {
                    if (value == null) {
                      return;
                    }
                    _setThemeMode(value);
                  },
                  child: Column(
                    children: [
                      RadioListTile<ThemeMode>(
                        title: const Text('Sistem varsayılanı'),
                        value: ThemeMode.system,
                        selected: _themeMode == ThemeMode.system,
                      ),
                      RadioListTile<ThemeMode>(
                        title: const Text('Açık tema'),
                        value: ThemeMode.light,
                        selected: _themeMode == ThemeMode.light,
                      ),
                      RadioListTile<ThemeMode>(
                        title: const Text('Koyu tema'),
                        value: ThemeMode.dark,
                        selected: _themeMode == ThemeMode.dark,
                      ),
                    ],
                  ),
                ),
                const Divider(height: 24),
                ValueListenableBuilder<PrivacyOptionsRequirementStatus>(
                  valueListenable: AdService.privacyOptionsRequirementStatus,
                  builder: (context, status, child) {
                    if (status != PrivacyOptionsRequirementStatus.required) {
                      return const SizedBox.shrink();
                    }

                    return ListTile(
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: const Text('Gizlilik seçenekleri'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _openPrivacyOptions,
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('Hakkında'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _openAbout,
                ),
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('Gizlilik Politikası'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _openPrivacyPolicy,
                ),
              ],
            ),
    );
  }
}

class _PrayerNotificationSettingsTile extends StatelessWidget {
  const _PrayerNotificationSettingsTile({
    required this.prayerName,
    required this.setting,
    required this.onTap,
  });

  final String prayerName;
  final PrayerNotificationSetting setting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final atTime = setting.atTimeEnabled ? 'Açık' : 'Kapalı';
    final reminder = setting.enabled
        ? formatPrayerReminderDuration(setting.minutesBefore)
        : 'Kapalı';
    return ListTile(
      title: Text(prayerName),
      subtitle: Text('Vakit bildirimi: $atTime\nÖnceden hatırlat: $reminder'),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}
