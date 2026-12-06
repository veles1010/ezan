import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

import '../turkey_cities_districts.dart';

class DeviceLocation {
  const DeviceLocation({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

class LocationService {
  LocationService({
    GeolocatorPlatform? platform,
    Future<List<Placemark>> Function(double, double)? reverseGeocode,
  }) : _platform = platform,
       _reverseGeocode = reverseGeocode ?? placemarkFromCoordinates;

  final GeolocatorPlatform? _platform;
  final Future<List<Placemark>> Function(double, double) _reverseGeocode;

  GeolocatorPlatform get _locator => _platform ?? GeolocatorPlatform.instance;

  static bool get usesApproximateAndroidLocation =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<DeviceLocation> getCurrentLocation() async {
    try {
      final serviceEnabled = await _locator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw const LocationServiceException('Konum servisi kapalı.');
      }

      var permission = await _locator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await _locator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        throw const LocationServiceException('Konum izni reddedildi.');
      }

      if (permission == LocationPermission.deniedForever) {
        throw const LocationServiceException(
          'Konum izni kalıcı olarak reddedildi.',
        );
      }

      final position = await _locator.getCurrentPosition(
        locationSettings: usesApproximateAndroidLocation
            ? const LocationSettings(
                accuracy: LocationAccuracy.medium,
                timeLimit: Duration(seconds: 15),
              )
            : const LocationSettings(accuracy: LocationAccuracy.high),
      );

      return DeviceLocation(
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } on TimeoutException {
      throw const LocationServiceException('Konum alınırken süre doldu.');
    } on LocationServiceException {
      rethrow;
    } catch (_) {
      throw const LocationServiceException('Konum alınamadı.');
    }
  }

  Future<String?> getCityNameFromCoordinates(DeviceLocation location) async {
    final locationSelection = await getLocationSelectionFromCoordinates(
      location,
    );
    return locationSelection?.displayName;
  }

  Future<TurkeyLocationSelection?> getLocationSelectionFromCoordinates(
    DeviceLocation location,
  ) async {
    try {
      if (kIsWeb) {
        return null;
      }

      final lookup = _reverseGeocode(location.latitude, location.longitude);
      final placemarks = usesApproximateAndroidLocation
          ? await lookup.timeout(const Duration(seconds: 10))
          : await lookup;

      if (placemarks.isEmpty) {
        debugPrint('Geocoding sonucu boş döndü.');
        return null;
      }

      for (final placemark in placemarks) {
        final locationSelection = _matchTurkeyLocation(placemark);
        if (locationSelection != null) {
          return locationSelection;
        }
      }

      debugPrint('Geocoding sonucu il/ilçe alanı eşleşmedi.');
      return null;
    } catch (_) {
      return null;
    }
  }

  TurkeyLocationSelection? _matchTurkeyLocation(Placemark placemark) {
    final province = _firstMatchedProvince(<String?>[
      placemark.administrativeArea,
      placemark.subAdministrativeArea,
      placemark.locality,
      placemark.subLocality,
      placemark.name,
    ]);
    if (province == null) {
      return null;
    }

    final district = _firstMatchedDistrict(province.name, <String?>[
      placemark.subAdministrativeArea,
      placemark.locality,
      placemark.subLocality,
      placemark.name,
    ]);

    return TurkeyLocationSelection(province: province.name, district: district);
  }

  TurkeyProvince? _firstMatchedProvince(Iterable<String?> values) {
    for (final value in values) {
      final trimmedValue = _trimOrNull(value);
      if (trimmedValue == null) {
        continue;
      }

      final province = findTurkeyProvince(trimmedValue);
      if (province != null) {
        return province;
      }
    }

    return null;
  }

  String? _firstMatchedDistrict(String provinceName, Iterable<String?> values) {
    final normalizedProvinceName = normalizeTurkeyLocationText(provinceName);
    for (final value in values) {
      final trimmedValue = _trimOrNull(value);
      if (trimmedValue == null ||
          normalizeTurkeyLocationText(trimmedValue) == normalizedProvinceName) {
        continue;
      }

      final district = findTurkeyDistrictName(provinceName, trimmedValue);
      if (district != null) {
        return district;
      }
    }

    return null;
  }

  String? _trimOrNull(String? value) {
    final trimmedValue = value?.trim();
    if (trimmedValue == null || trimmedValue.isEmpty) {
      return null;
    }

    return trimmedValue;
  }
}

class LocationServiceException implements Exception {
  const LocationServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}
