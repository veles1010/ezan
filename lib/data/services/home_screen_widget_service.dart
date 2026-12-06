import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/daily_prayer_times.dart';
import '../repositories/api_prayer_times_repository.dart';
import '../repositories/prayer_times_repository.dart';
import 'home_widget_client.dart';
import 'prayer_time_zone.dart';
import 'selected_city_service.dart';

class HomeScreenWidgetService {
  HomeScreenWidgetService({
    SelectedCityService? selectedCityService,
    PrayerTimesRepository? repository,
    HomeWidgetClient? homeWidgetClient,
    DateTime Function()? now,
  }) : _selectedCityService = selectedCityService ?? SelectedCityService(),
       _repository = repository ?? ApiPrayerTimesRepository(),
       _homeWidgetClient = homeWidgetClient ?? const HomeWidgetClient(),
       _now = now ?? DateTime.now;

  static const widgetPrayerScheduleKey = 'widget_verified_prayer_schedule_v2';
  static const androidWidgetProviderName =
      'com.veles.ezanvakti.PrayerTimesWidgetProvider';

  final SelectedCityService _selectedCityService;
  final PrayerTimesRepository _repository;
  final HomeWidgetClient _homeWidgetClient;
  final DateTime Function() _now;
  int _generation = 0;
  String? _publishedCity;

  Future<void> updatePrayerTimesWidgetFromSelectedCity() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final generation = ++_generation;
    final city = await _selectedCityService.readSelectedCity();
    if (generation != _generation) return;
    try {
      if (city != _publishedCity || city == null || city.isEmpty) {
        await _publish(generation, city, []);
      }
      if (generation != _generation || city == null || city.isEmpty) return;

      final now = _now();
      final today = prayerDayAt(now);
      final entries = <Map<String, Object>>[];
      final schedule = await _repository.getDailyPrayerTimes(
        city: city,
        date: today,
      );
      if (prayerCivilDay(schedule.date) != today || generation != _generation) {
        return;
      }
      _appendSchedule(entries, schedule, today);
      final prayers = schedule.prayerTimes;
      if (prayers.length >= 2 &&
          !now.isBefore(prayers[prayers.length - 2].dateTimeOn(today))) {
        final tomorrow = prayerCivilDay(today, 1);
        try {
          final next = await _repository.getDailyPrayerTimes(
            city: city,
            date: tomorrow,
          );
          if (prayerCivilDay(next.date) == tomorrow) {
            _appendSchedule(entries, next, tomorrow);
          }
        } catch (_) {
          // Keep today's verified entries when tomorrow is unavailable.
        }
      }
      await _publish(generation, city, entries);
    } catch (error) {
      debugPrint('Android widget vakitleri güncellenemedi: $error');
      try {
        await _publish(generation, city, []);
      } catch (error) {
        debugPrint('Android widget güvenli verisi yazılamadı: $error');
      }
    }
  }

  void _appendSchedule(
    List<Map<String, Object>> entries,
    DailyPrayerTimes schedule,
    DateTime day,
  ) {
    final date = day.toIso8601String().substring(0, 10);
    for (final prayer in schedule.prayerTimes) {
      entries.add({
        'day': date,
        'name': prayer.name,
        'time': prayer.formattedTime,
        'epoch': prayer.dateTimeOn(day).millisecondsSinceEpoch,
      });
    }
  }

  Future<void> _publish(
    int generation,
    String? city,
    List<Map<String, Object>> entries,
  ) async {
    if (generation != _generation) return;
    await _homeWidgetClient.saveWidgetData(
      widgetPrayerScheduleKey,
      jsonEncode({
        'zone': prayerTimeZoneName,
        'city': city,
        'entries': entries,
      }),
    );
    if (generation != _generation) return;
    _publishedCity = city;
    await _homeWidgetClient.updateWidget(
      qualifiedAndroidName: androidWidgetProviderName,
    );
  }
}
