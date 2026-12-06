import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/daily_prayer_times.dart';
import '../models/prayer_time.dart';
import '../turkey_location_coordinates.dart';
import '../turkey_cities_districts.dart';

import 'prayer_time_zone.dart';

class PrayerTimesApiService {
  PrayerTimesApiService({
    http.Client? client,
    TurkeyLocationCoordinateResolver? coordinateResolver,
  }) : _client = client ?? http.Client(),
       _coordinateResolver =
           coordinateResolver ?? TurkeyLocationCoordinateResolver();

  static const String _baseUrl = 'https://api.aladhan.com/v1/timings';
  static const String _method = '13';

  final http.Client _client;
  final TurkeyLocationCoordinateResolver _coordinateResolver;

  Future<DailyPrayerTimes> fetchDailyPrayerTimes({
    required String city,
    String? district,
    DateTime? date,
  }) async {
    final location = _resolveLocation(city: city, district: district);
    return _fetchDailyPrayerTimesForResolvedLocation(
      location: location,
      date: date,
    );
  }

  Future<List<DailyPrayerTimes>> fetchThirtyDayPrayerTimes({
    required String city,
    required DateTime startDate,
  }) async {
    final location = _resolveLocation(city: city);
    final firstDay = prayerCivilDay(startDate);
    final prayerTimes = <DailyPrayerTimes>[];

    for (var dayOffset = 0; dayOffset < 30; dayOffset++) {
      final date = prayerCivilDay(firstDay, dayOffset);
      prayerTimes.add(
        await _fetchDailyPrayerTimesForResolvedLocationWithRetry(
          location: location,
          date: date,
        ),
      );
    }

    return prayerTimes;
  }

  Future<DailyPrayerTimes> _fetchDailyPrayerTimesForResolvedLocation({
    required TurkeyLocationSelection location,
    DateTime? date,
  }) async {
    final requested = date ?? prayerDayAt(DateTime.now());
    final day = _formatApiDate(requested);
    final key =
        'prayer.aladhan.v1.Europe-Istanbul.$_method.${location.displayName}.$day';
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {
      // Network data is still usable if storage is unavailable.
    }
    try {
      final coordinate = await _coordinateResolver
          .resolve(location)
          .timeout(const Duration(seconds: 10));
      final uri = _buildTimingsUri(date: requested, coordinate: coordinate);
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        throw PrayerTimesApiException(
          'Aladhan API hata kodu: ${response.statusCode}',
        );
      }
      final result = _decodeDaily(response.body, location, requested);
      try {
        await prefs?.setString(key, response.body);
      } catch (_) {
        // A cache write failure must not discard a valid network result.
      }
      return result;
    } catch (_) {
      final cached = prefs?.get(key);
      if (cached is String) return _decodeDaily(cached, location, requested);
      rethrow;
    }
  }

  DailyPrayerTimes _decodeDaily(
    String body,
    TurkeyLocationSelection location,
    DateTime requested,
  ) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const PrayerTimesApiException('Aladhan API cevabı geçersiz.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const PrayerTimesApiException('Aladhan API cevabı geçersiz.');
    }

    final data = decoded['data'];
    if (data is! Map<String, dynamic>) {
      throw const PrayerTimesApiException('Aladhan API veri alanı geçersiz.');
    }

    final actual = _parseGregorianDate(data);
    final meta = data['meta'];
    final method = meta is Map ? meta['method'] : null;
    if (actual == null ||
        _formatApiDate(actual) != _formatApiDate(requested) ||
        meta is! Map ||
        meta['timezone'] != prayerTimeZoneName ||
        method is! Map ||
        method['id'].toString() != _method) {
      throw const PrayerTimesApiException(
        'Aladhan tarih veya yöntem bilgisi uyuşmuyor.',
      );
    }
    final timings = data['timings'];
    if (timings is! Map<String, dynamic>) {
      throw const PrayerTimesApiException('Aladhan API vakitleri geçersiz.');
    }

    return DailyPrayerTimes(
      city: location.displayName,
      date: actual,
      hijriDateText: _parseHijriDateText(data),
      prayerTimes: <PrayerTime>[
        _parsePrayerTime('İmsak', timings['Fajr']),
        _parsePrayerTime('Güneş', timings['Sunrise']),
        _parsePrayerTime('Öğle', timings['Dhuhr']),
        _parsePrayerTime('İkindi', timings['Asr']),
        _parsePrayerTime('Akşam', timings['Maghrib']),
        _parsePrayerTime('Yatsı', timings['Isha']),
      ],
    );
  }

  Future<DailyPrayerTimes> _fetchDailyPrayerTimesForResolvedLocationWithRetry({
    required TurkeyLocationSelection location,
    required DateTime date,
  }) async {
    try {
      return await _fetchDailyPrayerTimesForResolvedLocation(
        location: location,
        date: date,
      );
    } catch (error, stackTrace) {
      debugPrint(
        '[PRAYER_TIMES] Takvim günü yüklenemedi, tekrar deneniyor: '
        'date=${_formatApiDate(date)}, '
        'hata=$error',
      );
      debugPrintStack(stackTrace: stackTrace);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return _fetchDailyPrayerTimesForResolvedLocation(
        location: location,
        date: date,
      );
    }
  }

  Uri _buildTimingsUri({
    required TurkeyLocationCoordinate coordinate,
    DateTime? date,
  }) {
    final apiDate = _formatApiDate(date ?? prayerDayAt(DateTime.now()));
    final endpoint = '$_baseUrl/$apiDate';
    final queryParameters = <String, String>{
      'latitude': coordinate.latitude.toString(),
      'longitude': coordinate.longitude.toString(),
      'method': _method,
    };

    return Uri.parse('$endpoint?${_encodedQueryParameters(queryParameters)}');
  }

  TurkeyLocationSelection _resolveLocation({
    required String city,
    String? district,
  }) {
    if (district != null && district.isNotEmpty) {
      final location = TurkeyLocationSelection.tryParse('$city / $district');
      if (location != null) {
        return location;
      }

      return TurkeyLocationSelection(province: city, district: district);
    }

    return TurkeyLocationSelection.tryParse(city) ??
        TurkeyLocationSelection(province: city);
  }

  PrayerTime _parsePrayerTime(String name, Object? value) {
    if (value is! String) {
      throw PrayerTimesApiException('$name vakti eksik.');
    }

    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value);
    if (match == null) {
      throw PrayerTimesApiException('$name vakti okunamadı.');
    }

    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);

    if (hour > 23 || minute > 59) {
      throw PrayerTimesApiException('$name vakti geçersiz.');
    }
    return PrayerTime(name: name, hour: hour, minute: minute);
  }

  DateTime? _parseGregorianDate(Map<String, dynamic> data) {
    final date = data['date'];
    if (date is! Map<String, dynamic>) {
      return null;
    }

    final gregorian = date['gregorian'];
    if (gregorian is! Map<String, dynamic>) {
      return null;
    }

    final value = gregorian['date'];
    if (value is! String) {
      return null;
    }

    final parts = value.split('-');
    if (parts.length != 3) {
      return null;
    }

    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) {
      return null;
    }

    final parsed = DateTime.utc(year, month, day);
    return parsed.year == year && parsed.month == month && parsed.day == day
        ? parsed
        : null;
  }

  String? _parseHijriDateText(Map<String, dynamic> data) {
    final date = data['date'];
    if (date is! Map<String, dynamic>) {
      return null;
    }

    final hijri = date['hijri'];
    if (hijri is! Map<String, dynamic>) {
      return null;
    }

    final day = _parseInt(hijri['day']);
    final year = _parseInt(hijri['year']);
    final month = hijri['month'];
    if (month is! Map<String, dynamic>) {
      return null;
    }

    final monthNumber = _parseInt(month['number']);
    if (day == null || year == null || monthNumber == null) {
      return null;
    }

    const monthNames = <int, String>{
      1: 'Muharrem',
      2: 'Safer',
      3: 'Rebiülevvel',
      4: 'Rebiülahir',
      5: 'Cemaziyelevvel',
      6: 'Cemaziyelahir',
      7: 'Recep',
      8: 'Şaban',
      9: 'Ramazan',
      10: 'Şevval',
      11: 'Zilkade',
      12: 'Zilhicce',
    };
    final monthName = monthNames[monthNumber];
    if (monthName == null) {
      return null;
    }

    return '$day $monthName $year';
  }

  String _formatApiDate(DateTime date) {
    return '${_twoDigits(date.day)}-${_twoDigits(date.month)}-${date.year}';
  }

  String _encodedQueryParameters(Map<String, String> queryParameters) {
    return queryParameters.entries
        .map(
          (entry) =>
              '${Uri.encodeComponent(entry.key)}='
              '${Uri.encodeComponent(entry.value)}',
        )
        .join('&');
  }

  int? _parseInt(Object? value) {
    if (value is int) {
      return value;
    }

    if (value is String) {
      return int.tryParse(value.trim());
    }

    return null;
  }

  String _twoDigits(int value) {
    return value.toString().padLeft(2, '0');
  }
}

class PrayerTimesApiException implements Exception {
  const PrayerTimesApiException(this.message);

  final String message;

  @override
  String toString() => message;
}
