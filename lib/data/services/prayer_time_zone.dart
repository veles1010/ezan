import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

const prayerTimeZoneName = 'Europe/Istanbul';
final prayerTimeZone = _loadPrayerTimeZone();

tz.Location _loadPrayerTimeZone() {
  if (!tz.timeZoneDatabase.isInitialized) tz.initializeTimeZones();
  return tz.getLocation(prayerTimeZoneName);
}

tz.TZDateTime prayerLocalTime(DateTime instant) =>
    tz.TZDateTime.from(instant, prayerTimeZone);

/// A UTC date carrier whose fields identify a civil day, with no event instant.
DateTime prayerCivilDay(DateTime date, [int offset = 0]) =>
    DateTime.utc(date.year, date.month, date.day + offset);

DateTime prayerDayAt(DateTime instant) =>
    prayerCivilDay(prayerLocalTime(instant));
