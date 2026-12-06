import 'dart:async';

import 'package:ezan_vakti/data/services/location_service.dart';
import 'package:ezan_vakti/data/services/qibla_service.dart';
import 'package:ezan_vakti/data/turkey_cities_districts.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('Android requests a bounded medium-accuracy fix', () async {
    final platform = _Locator();
    final location = await LocationService(
      platform: platform,
    ).getCurrentLocation();
    expect(location.latitude, 36.9539);
    expect(platform.settings?.accuracy, LocationAccuracy.medium);
    expect(platform.settings?.timeLimit, const Duration(seconds: 15));
  });

  test('iOS keeps its high-accuracy settings', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final platform = _Locator();
    await LocationService(platform: platform).getCurrentLocation();
    expect(platform.settings?.accuracy, LocationAccuracy.high);
    expect(platform.settings?.timeLimit, isNull);
  });

  for (final (permission, message) in [
    (LocationPermission.denied, 'Konum izni reddedildi.'),
    (LocationPermission.deniedForever, 'Konum izni kalıcı olarak reddedildi.'),
  ]) {
    test('handles $permission without asking for a fix', () async {
      final platform = _Locator()
        ..permission = LocationPermission.denied
        ..requestedPermission = permission;
      await expectLater(
        LocationService(platform: platform).getCurrentLocation(),
        throwsA(
          isA<LocationServiceException>().having(
            (error) => error.message,
            'message',
            message,
          ),
        ),
      );
      expect(platform.requests, 1);
      expect(platform.settings, isNull);
    });
  }

  test('disabled location stops before requesting permission', () async {
    final platform = _Locator()
      ..enabled = false
      ..permission = LocationPermission.denied;
    await expectLater(
      LocationService(platform: platform).getCurrentLocation(),
      throwsA(
        predicate((error) => error.toString() == 'Konum servisi kapalı.'),
      ),
    );
    expect(platform.requests, 0);
    expect(platform.settings, isNull);
  });

  test('timeout becomes a user-facing location error', () async {
    final platform = _Locator()..timeout = true;
    await expectLater(
      LocationService(platform: platform).getCurrentLocation(),
      throwsA(
        predicate((error) => error.toString() == 'Konum alınırken süre doldu.'),
      ),
    );
  });

  for (final (district, expected) in [
    ('Aksu', 'Antalya / Aksu'),
    (null, 'Antalya'),
    ('Unknown district', 'Antalya'),
  ]) {
    test(
      'Antalya placemark with district $district resolves to $expected',
      () async {
        final service = LocationService(
          reverseGeocode: (latitude, longitude) async {
            expect(latitude, 36.9539);
            expect(longitude, 30.8478);
            return [
              Placemark(
                administrativeArea: 'Antalya',
                subAdministrativeArea: district,
              ),
            ];
          },
        );
        final place = await service.getLocationSelectionFromCoordinates(
          const DeviceLocation(latitude: 36.9539, longitude: 30.8478),
        );
        expect(place?.displayName, expected);
      },
    );
  }

  test('geocoding failure returns no suggestion', () async {
    final service = LocationService(
      reverseGeocode: (_, _) async => throw StateError('Unavailable'),
    );
    expect(
      await service.getLocationSelectionFromCoordinates(
        const DeviceLocation(latitude: 36.9539, longitude: 30.8478),
      ),
      isNull,
    );
  });

  test('selected Aksu coordinate is used for qibla bearing', () async {
    final service = QiblaService(
      locationService: LocationService(platform: _Locator()),
    );
    final bearing = await service.getSelectedLocationQiblaAngle(
      const TurkeyLocationSelection(province: 'Antalya', district: 'Aksu'),
    );
    expect(
      bearing,
      closeTo(
        service.calculateQiblaAngle(latitude: 36.9539, longitude: 30.8478),
        0.0001,
      ),
    );
  });
}

class _Locator extends GeolocatorPlatform {
  bool enabled = true;
  bool timeout = false;
  int requests = 0;
  LocationPermission permission = LocationPermission.whileInUse;
  LocationPermission requestedPermission = LocationPermission.whileInUse;
  LocationSettings? settings;

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    return requestedPermission;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    settings = locationSettings;
    if (timeout) {
      throw TimeoutException('No fix');
    }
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
