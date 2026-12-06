import 'package:flutter/material.dart';

import '../../../../data/services/notification_settings_service.dart';
import 'prayer_time_card.dart';

const _reminderChoices = [2, 5, 10, 30];

String formatPrayerReminderDuration(int totalMinutes) {
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes.remainder(60);
  if (hours == 0) return '$minutes dakika önce';
  if (minutes == 0) return '$hours saat önce';
  return '$hours saat $minutes dakika önce';
}

Future<void> showPrayerNotificationSheet({
  required BuildContext context,
  required String prayerName,
  required String? time,
  required PrayerNotificationSetting setting,
  required bool? notificationsAllowed,
  required Future<void> Function(PrayerNotificationSetting) onSave,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _PrayerNotificationSheet(
    prayerName: prayerName,
    time: time,
    initialSetting: setting,
    notificationsAllowed: notificationsAllowed,
    onSave: onSave,
  ),
);

class _PrayerNotificationSheet extends StatefulWidget {
  const _PrayerNotificationSheet({
    required this.prayerName,
    required this.time,
    required this.initialSetting,
    required this.notificationsAllowed,
    required this.onSave,
  });

  final String prayerName;
  final String? time;
  final PrayerNotificationSetting initialSetting;
  final bool? notificationsAllowed;
  final Future<void> Function(PrayerNotificationSetting) onSave;

  @override
  State<_PrayerNotificationSheet> createState() =>
      _PrayerNotificationSheetState();
}

class _PrayerNotificationSheetState extends State<_PrayerNotificationSheet> {
  late var _draft = widget.initialSetting;
  bool _saving = false;
  bool _saveFailed = false;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.onSave(_draft);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveFailed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = widget.prayerName;
    final time = widget.time;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                PrayerTimeIcon(name: name, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    time == null ? name : '$name · $time',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            if (widget.notificationsAllowed == false) ...[
              const SizedBox(height: 12),
              const Text(
                'Sistem bildirim izni kapalı. İzin açılana kadar bildirim gösterilmez.',
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Vakit bildirimi'),
              value: _draft.atTimeEnabled,
              onChanged: _saving
                  ? null
                  : (value) => setState(
                      () => _draft = _draft.copyWith(atTimeEnabled: value),
                    ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Önceden hatırlat'),
              value: _draft.enabled,
              onChanged: _saving
                  ? null
                  : (value) => setState(
                      () => _draft = _draft.copyWith(enabled: value),
                    ),
            ),
            if (!_reminderChoices.contains(_draft.minutesBefore))
              Text(
                'Kayıtlı süre · ${formatPrayerReminderDuration(_draft.minutesBefore)}',
              ),
            if (_draft.enabled)
              Wrap(
                spacing: 8,
                children: [
                  for (final minutes in _reminderChoices)
                    ChoiceChip(
                      label: Text('$minutes dakika'),
                      selected: _draft.minutesBefore == minutes,
                      onSelected: _saving
                          ? null
                          : (selected) {
                              if (selected) {
                                setState(
                                  () => _draft = _draft.copyWith(
                                    minutesBefore: minutes,
                                  ),
                                );
                              }
                            },
                    ),
                ],
              ),
            if (_saveFailed)
              const Text('Bildirimler güncellenemedi. Tekrar deneyebilirsin.'),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Kaydediliyor…' : 'Kaydet'),
            ),
          ],
        ),
      ),
    );
  }
}
