import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';

import 'turkey_cities_districts.dart';

class TurkeyLocationCoordinate {
  const TurkeyLocationCoordinate({
    required this.latitude,
    required this.longitude,
  });

  final double latitude;
  final double longitude;

  static TurkeyLocationCoordinate? tryParse(String value) {
    final parts = value.split(',');
    if (parts.length != 2) return null;
    final latitude = double.tryParse(parts.first);
    final longitude = double.tryParse(parts.last);
    if (latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < 35 ||
        latitude > 43 ||
        longitude < 25 ||
        longitude > 46) {
      return null;
    }
    return TurkeyLocationCoordinate(latitude: latitude, longitude: longitude);
  }
}

class TurkeyLocationCoordinateResolver {
  TurkeyLocationCoordinateResolver({
    Future<List<Location>> Function(String)? geocode,
  }) : _geocode = geocode ?? locationFromAddress;

  static const _androidPrayerAlarms = MethodChannel(
    'ezan_vakti/android_prayer_alarms',
  );
  final Future<List<Location>> Function(String) _geocode;

  Future<TurkeyLocationCoordinate> resolve(
    TurkeyLocationSelection location,
  ) async {
    final canonical = TurkeyLocationSelection.tryParse(location.displayName);
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    if (android && canonical != null) {
      final stored = await _readStoredAndroidCoordinate(canonical.displayName);
      if (stored != null) return stored;
    }

    final registeredCoordinate = (await TurkeyCoordinateCatalog.bundled).find(
      canonical ?? location,
      legacyOnly: !android,
    );
    if (registeredCoordinate != null) {
      return registeredCoordinate;
    }

    if (kIsWeb) {
      throw PrayerLocationCoordinateException(
        '${location.displayName} için kayıtlı koordinat bulunamadı.',
      );
    }

    return _resolveWithPlatformGeocoder(location);
  }

  Future<TurkeyLocationCoordinate?> _readStoredAndroidCoordinate(
    String place,
  ) async {
    try {
      final stored = await _androidPrayerAlarms.invokeMethod<String>(
        'storedPrayerCoordinates',
        {'city': place},
      );
      return stored == null ? null : TurkeyLocationCoordinate.tryParse(stored);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<TurkeyLocationCoordinate> _resolveWithPlatformGeocoder(
    TurkeyLocationSelection location,
  ) async {
    try {
      final address = '${location.displayName}, Türkiye';
      final locations = await _geocode(address);
      if (locations.isEmpty) {
        throw PrayerLocationCoordinateException(
          '${location.displayName} için koordinat bulunamadı.',
        );
      }

      final resolvedLocation = locations.first;
      return TurkeyLocationCoordinate(
        latitude: resolvedLocation.latitude,
        longitude: resolvedLocation.longitude,
      );
    } catch (error, stackTrace) {
      debugPrint(
        '[PRAYER_TIMES] Koordinat geocoding ile çözülemedi: '
        '${location.displayName}, hata=$error',
      );
      debugPrintStack(stackTrace: stackTrace);
      if (error is PrayerLocationCoordinateException) {
        rethrow;
      }

      throw PrayerLocationCoordinateException(
        '${location.displayName} için koordinat çözülemedi.',
      );
    }
  }
}

class TurkeyCoordinateCatalog {
  TurkeyCoordinateCatalog._(this._entries);

  static const asset = 'assets/locations/prayer-coordinate-catalog.tsv';
  static const _header = '# prayer-coordinate-catalog v1';
  static final bundled = _load();

  final Map<String, (TurkeyLocationCoordinate, bool)> _entries;

  static Future<TurkeyCoordinateCatalog> _load() async {
    try {
      return TurkeyCoordinateCatalog.parse(await rootBundle.loadString(asset));
    } on FlutterError {
      return TurkeyCoordinateCatalog._({});
    }
  }

  factory TurkeyCoordinateCatalog.parse(String data) {
    final lines = data.split(RegExp(r'\r?\n'));
    final entries = <String, (TurkeyLocationCoordinate, bool)>{};
    if (lines.first != _header) return TurkeyCoordinateCatalog._(entries);
    final seen = <String>{};
    for (final line in lines.skip(1)) {
      final fields = line.split('\t');
      final key = TurkeyLocationSelection.tryParse(fields.first)?.displayName;
      if (key == null) continue;
      if (!seen.add(key)) {
        entries.remove(key);
        continue;
      }
      if (fields.first != key || fields.length != 4) continue;
      final legacy = fields[3] == 'legacy';
      if (!legacy && fields[3] != 'geonames') continue;
      final coordinate = TurkeyLocationCoordinate.tryParse(
        '${fields[1]},${fields[2]}',
      );
      if (coordinate != null) entries[key] = (coordinate, legacy);
    }
    return TurkeyCoordinateCatalog._(entries);
  }

  TurkeyLocationCoordinate? find(
    TurkeyLocationSelection place, {
    bool legacyOnly = false,
  }) {
    final entry = _entries[place.displayName];
    return entry == null || (legacyOnly && !entry.$2) ? null : entry.$1;
  }
}

class PrayerLocationCoordinateException implements Exception {
  const PrayerLocationCoordinateException(this.message);

  final String message;

  @override
  String toString() => message;
}
