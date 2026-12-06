import '../../../data/services/prayer_time_zone.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/widgets/banner_ad_widget.dart';
import '../../../data/models/daily_prayer_times.dart';
import '../../../data/models/prayer_time.dart';
import '../../../data/repositories/api_prayer_times_repository.dart';
import '../../../data/repositories/prayer_times_repository.dart';
import '../../../data/services/home_screen_widget_service.dart';
import '../../../data/services/location_service.dart';
import '../../../data/services/notification_service.dart';
import '../../../data/services/notification_settings_service.dart';
import '../../../data/services/selected_city_service.dart';
import '../../../data/turkey_cities_districts.dart';
import '../../city_selection/presentation/city_selection_screen.dart';
import '../../friday/presentation/friday_screen.dart';
import '../../prayer_calendar/presentation/prayer_calendar_screen.dart';
import '../../qibla/presentation/qibla_screen.dart';
import '../../ramadan/presentation/ramadan_screen.dart';
import '../../settings/presentation/settings_screen.dart';
import 'widgets/location_confirmation.dart';
import 'widgets/prayer_time_card.dart';
import 'widgets/prayer_notification_sheet.dart';

class PrayerTimesHomeScreen extends StatefulWidget {
  const PrayerTimesHomeScreen({
    super.key,
    this.repository,
    this.locationService,
    this.widgetService,
    this.notificationService,
    this.now = DateTime.now,
  });

  final PrayerTimesRepository? repository;
  final LocationService? locationService;
  final HomeScreenWidgetService? widgetService;
  final NotificationService? notificationService;
  final DateTime Function() now;

  @override
  State<PrayerTimesHomeScreen> createState() => _PrayerTimesHomeScreenState();
}

class _PrayerTimesHomeScreenState extends State<PrayerTimesHomeScreen>
    with WidgetsBindingObserver {
  late final PrayerTimesRepository _repository =
      widget.repository ?? ApiPrayerTimesRepository();
  final SelectedCityService _selectedCityService = SelectedCityService();
  late final LocationService _locationService =
      widget.locationService ?? LocationService();
  final NotificationSettingsService _notificationSettingsService =
      NotificationSettingsService();
  late final NotificationService _notificationService =
      widget.notificationService ?? NotificationService.instance;
  late final HomeScreenWidgetService _homeScreenWidgetService =
      widget.widgetService ?? HomeScreenWidgetService();

  DailyPrayerTimes? _dailyPrayerTimes;
  String? _selectedCity;
  String? _errorText;
  bool _isLoading = true;
  bool _locationInProgress = false;
  bool? _notificationsAllowed;
  bool _notificationEditorOpen = false;
  Timer? _countdownTimer;
  final _adjacentDays = <DateTime, DailyPrayerTimes>{};
  final _requestedDays = <DateTime>{};
  final _failedDays = <DateTime>{};
  int _scheduleGeneration = 0;
  NotificationSettings _notificationSettings = NotificationSettings.defaults;

  List<String> get _availableCities => _repository.availableCities;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startCountdownTimer();
    _loadInitialData();
    unawaited(_refreshNotificationPermission());
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _requestedDays.removeAll(_failedDays);
      _failedDays.clear();
      _refreshPrayerDisplay();
      unawaited(_refreshNotificationPermission());
    }
  }

  void _startCountdownTimer() {
    _countdownTimer?.cancel();
    const minute = Duration.microsecondsPerMinute;
    final now = prayerLocalTime(widget.now());
    final elapsed = now.microsecondsSinceEpoch % minute;
    var delay = Duration(microseconds: minute - elapsed);
    final schedule = _dailyPrayerTimes;
    final target = schedule == null ? null : _findNextPrayerInfo(schedule, now);
    if (target != null) {
      final finalMinute = target.dateTime.subtract(const Duration(seconds: 59));
      final boundary = finalMinute.difference(now);
      if (boundary > Duration.zero && boundary < delay) delay = boundary;
    }
    _countdownTimer = Timer(delay, _refreshPrayerDisplay);
  }

  void _refreshPrayerDisplay() {
    if (!mounted) return;
    if (_dailyPrayerTimes != null && !_isLoading) {
      _syncDisplayDays();
      setState(() {});
    }
    _startCountdownTimer();
  }

  DateTime _day(DateTime date, [int offset = 0]) =>
      prayerCivilDay(date, offset);

  void _syncDisplayDays() {
    final schedule = _dailyPrayerTimes;
    if (schedule == null || _isLoading) return;
    final now = prayerLocalTime(widget.now());
    final today = _day(now);
    if (_day(schedule.date) != today) {
      final current = _adjacentDays.remove(today);
      if (current == null) {
        unawaited(_fetchDisplayDay(today, schedule.city));
        return;
      }
      _adjacentDays[_day(schedule.date)] = schedule;
      _dailyPrayerTimes = current;
      unawaited(
        _homeScreenWidgetService.updatePrayerTimesWidgetFromSelectedCity(),
      );
      unawaited(_applyNotificationSettings(current, _notificationSettings));
    }

    final prayers = _dailyPrayerTimes!.prayerTimes;
    if (prayers.isEmpty) return;
    final previous = _day(today, -1);
    final tomorrow = _day(today, 1);
    _adjacentDays.removeWhere(
      (date, _) => date != previous && date != tomorrow,
    );
    _requestedDays.removeWhere(
      (date) => date.isBefore(previous) || date.isAfter(tomorrow),
    );
    if (now.isBefore(prayers.first.dateTimeOn(today))) {
      unawaited(_fetchDisplayDay(previous, schedule.city));
    }
    // Load tomorrow before the last prayer passes so the rollover is immediate.
    final penultimate = prayers[prayers.length > 1 ? prayers.length - 2 : 0];
    if (!now.isBefore(penultimate.dateTimeOn(today))) {
      unawaited(_fetchDisplayDay(tomorrow, schedule.city));
    }
  }

  Future<void> _fetchDisplayDay(DateTime day, String city) async {
    if (_adjacentDays.containsKey(day) || !_requestedDays.add(day)) return;
    final generation = _scheduleGeneration;
    try {
      final result = await _repository.getDailyPrayerTimes(
        city: city,
        date: day,
      );
      if (!mounted || generation != _scheduleGeneration) return;
      _adjacentDays[day] = result;
      _syncDisplayDays();
      _startCountdownTimer();
      setState(() {});
    } catch (_) {
      if (mounted && generation == _scheduleGeneration) _failedDays.add(day);
    }
  }

  Future<void> _loadInitialData() async {
    try {
      final storedCity = await _selectedCityService.readSelectedCity();
      final hasStoredCity =
          storedCity != null && isSupportedTurkeyLocation(storedCity);
      final city = hasStoredCity
          ? storedCity
          : (_availableCities.contains('İstanbul')
                ? 'İstanbul'
                : _availableCities.first);
      await _loadCity(city: city, persistCity: !hasStoredCity);
    } catch (error, stackTrace) {
      debugPrint('İlk veriler yüklenirken hata: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }
      setState(() {
        _errorText = error.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _loadCity({
    required String city,
    bool persistCity = true,
  }) async {
    if (!mounted) {
      return;
    }
    _scheduleGeneration++;
    _adjacentDays.clear();
    _requestedDays.clear();
    _failedDays.clear();
    setState(() {
      _isLoading = true;
      _errorText = null;
    });

    try {
      if (persistCity) {
        final previousCity = await _selectedCityService.readSelectedCity();
        await _selectedCityService.saveSelectedCity(city);
        if (previousCity != null && previousCity != city) {
          await _notificationService.cancelPrayerReminders();
        }
      }
      final date = prayerDayAt(widget.now());
      unawaited(
        _homeScreenWidgetService.updatePrayerTimesWidgetFromSelectedCity(),
      );
      final dailyPrayerTimes = await _repository.getDailyPrayerTimes(
        city: city,
        date: date,
      );

      if (!mounted) return;
      if (date != prayerDayAt(widget.now())) {
        await _loadCity(city: city, persistCity: false);
        return;
      }

      var notificationSettings = _notificationSettings;
      NotificationScheduleResult? notificationScheduleResult;
      try {
        notificationSettings = await _notificationSettingsService
            .readSettings();
        notificationScheduleResult = await _applyNotificationSettings(
          dailyPrayerTimes,
          notificationSettings,
        );
      } catch (notificationError, stackTrace) {
        debugPrint('Bildirim ayarlari uygulanirken hata: $notificationError');
        debugPrintStack(stackTrace: stackTrace);
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _selectedCity = city;
        _dailyPrayerTimes = dailyPrayerTimes;
        _notificationSettings = notificationSettings;
        _isLoading = false;
      });
      _syncDisplayDays();
      _startCountdownTimer();
      _showExactAlarmPermissionMessageIfNeeded(notificationScheduleResult);
    } catch (error, stackTrace) {
      debugPrint('Şehir verisi yüklenirken hata: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }
      setState(() {
        _selectedCity = city;
        _dailyPrayerTimes = null;
        _errorText = error.toString();
        _isLoading = false;
      });
    }
  }

  Future<NotificationScheduleResult?> _applyNotificationSettings(
    DailyPrayerTimes dailyPrayerTimes,
    NotificationSettings notificationSettings,
  ) async {
    return _notificationService.schedulePrayerReminders(
      dailyPrayerTimes,
      prayerSettings: notificationSettings.prayerSettings,
      fridayReminderMinutesBefore:
          notificationSettings.fridayReminderMinutesBefore,
    );
  }

  void _showExactAlarmPermissionMessageIfNeeded(
    NotificationScheduleResult? result,
  ) {
    final message = result?.userMessage;
    if (message == null || !mounted) {
      return;
    }

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openCitySelection() async {
    if (LocationService.usesApproximateAndroidLocation && _isLoading) {
      return;
    }
    final selectedCity = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => CitySelectionScreen(currentCity: _selectedCity),
      ),
    );

    if (selectedCity == null || selectedCity == _selectedCity) {
      return;
    }

    await _loadCity(city: selectedCity);
  }

  Future<void> _goToCurrentLocation() async {
    final isAndroid = LocationService.usesApproximateAndroidLocation;
    if (isAndroid && (_locationInProgress || _isLoading)) {
      return;
    }
    if (isAndroid) {
      setState(() => _locationInProgress = true);
    }
    try {
      final location = await _locationService.getCurrentLocation();
      if (!mounted) {
        return;
      }
      final locationSelection = await _locationService
          .getLocationSelectionFromCoordinates(location);
      if (!mounted ||
          (isAndroid &&
              (_isLoading || ModalRoute.of(context)?.isCurrent == false))) {
        return;
      }
      if (isAndroid) {
        final confirmedCity = await confirmLocationSuggestion(
          context,
          suggestion: locationSelection,
          currentCity: _selectedCity,
        );
        if (confirmedCity != null && confirmedCity != _selectedCity) {
          await _loadCity(city: confirmedCity);
        }
      } else if (locationSelection != null) {
        await _loadCity(city: locationSelection.displayName);
      } else {
        debugPrint('Konumdan il/ilçe bulunamadı, mevcut seçim korunuyor.');
      }
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is LocationServiceException
                ? error.message
                : 'Konum alınamadı.',
          ),
          action: isAndroid
              ? SnackBarAction(label: 'Elle seç', onPressed: _openCitySelection)
              : null,
        ),
      );
    } finally {
      if (isAndroid && mounted) {
        setState(() => _locationInProgress = false);
      }
    }
  }

  Future<void> _refreshNotificationPermission() async {
    final allowed = await _notificationService.notificationsAllowed();
    if (mounted && allowed != _notificationsAllowed) {
      setState(() => _notificationsAllowed = allowed);
    }
  }

  Future<void> _savePrayerNotification(
    String name,
    PrayerNotificationSetting setting,
  ) async {
    await _notificationSettingsService.savePrayerSetting(name, setting);
    final current = await _notificationSettingsService.readSettings();
    if (mounted) setState(() => _notificationSettings = current);
    final result = await _notificationService.schedulePrayerSetting(
      _dailyPrayerTimes,
      name,
      setting,
    );
    _showExactAlarmPermissionMessageIfNeeded(result);
    if (result.failed) throw StateError('Bildirim planlanamadı.');
  }

  Future<void> _editPrayerNotification(PrayerTime prayer) async {
    if (_notificationEditorOpen) return;
    _notificationEditorOpen = true;
    try {
      await _refreshNotificationPermission();
      if (!mounted) return;
      await showPrayerNotificationSheet(
        context: context,
        prayerName: prayer.name,
        time: prayer.formattedTime,
        setting:
            _notificationSettings.prayerSettings[prayer.name] ??
            NotificationSettings.defaultPrayerSetting,
        notificationsAllowed: _notificationsAllowed,
        onSave: (setting) => _savePrayerNotification(prayer.name, setting),
      );
    } finally {
      _notificationEditorOpen = false;
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          prayerTimes: _dailyPrayerTimes?.prayerTimes ?? [],
          notificationService: _notificationService,
          onSavePrayer: _savePrayerNotification,
        ),
      ),
    );
    final settings = await _notificationSettingsService.readSettings();
    if (mounted) setState(() => _notificationSettings = settings);
  }

  Future<void> _openQibla() async {
    final isAndroid = LocationService.usesApproximateAndroidLocation;
    if (isAndroid && _isLoading) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => QiblaScreen(
          onLocationChanged: isAndroid ? (city) => _loadCity(city: city) : null,
        ),
      ),
    );
  }

  Future<void> _openFriday() async {
    final dailyPrayerTimes = _dailyPrayerTimes;
    if (dailyPrayerTimes == null ||
        _day(dailyPrayerTimes.date) != prayerDayAt(widget.now())) {
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => FridayScreen(dailyPrayerTimes: dailyPrayerTimes),
      ),
    );

    final notificationSettings = await _notificationSettingsService
        .readSettings();
    if (!mounted) {
      return;
    }

    setState(() {
      _notificationSettings = notificationSettings;
    });
  }

  Future<void> _openPrayerCalendar() async {
    final city = _selectedCity ?? _dailyPrayerTimes?.city;
    if (city == null) {
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => PrayerCalendarScreen(city: city)),
    );
  }

  Future<void> _openRamadan() async {
    final city = _selectedCity ?? _dailyPrayerTimes?.city;
    if (city == null) {
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => RamadanScreen(city: city)),
    );
  }

  Future<void> _shareTodayPrayerTimes() async {
    final dailyPrayerTimes = _dailyPrayerTimes;
    if (dailyPrayerTimes == null ||
        _day(dailyPrayerTimes.date) != prayerDayAt(widget.now())) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Paylaşılacak namaz vakti bulunamadı.')),
      );
      return;
    }

    try {
      final renderObject = context.findRenderObject();
      final sharePositionOrigin = renderObject is RenderBox
          ? renderObject.localToGlobal(Offset.zero) & renderObject.size
          : null;

      await SharePlus.instance.share(
        ShareParams(
          text: _buildPrayerTimesShareText(dailyPrayerTimes),
          title: '${dailyPrayerTimes.city} Namaz Vakitleri',
          subject: '${dailyPrayerTimes.city} Namaz Vakitleri',
          sharePositionOrigin: sharePositionOrigin,
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('Namaz vakitleri paylaşılamadı: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Namaz vakitleri paylaşılırken bir hata oluştu.'),
        ),
      );
    }
  }

  String _buildPrayerTimesShareText(DailyPrayerTimes dailyPrayerTimes) {
    final hijriDateText = dailyPrayerTimes.hijriDateText;

    return <String>[
      '${dailyPrayerTimes.city} Namaz Vakitleri',
      _formatDate(dailyPrayerTimes.date),
      if (hijriDateText != null && hijriDateText.isNotEmpty) hijriDateText,
      '',
      _formatPrayerShareLine(dailyPrayerTimes, 'İmsak'),
      _formatPrayerShareLine(dailyPrayerTimes, 'Güneş'),
      _formatPrayerShareLine(dailyPrayerTimes, 'Öğle'),
      _formatPrayerShareLine(dailyPrayerTimes, 'İkindi'),
      _formatPrayerShareLine(dailyPrayerTimes, 'Akşam'),
      _formatPrayerShareLine(dailyPrayerTimes, 'Yatsı'),
      '',
      'Ezan Zamanı uygulaması ile paylaşıldı.',
    ].join('\n');
  }

  String _formatPrayerShareLine(
    DailyPrayerTimes dailyPrayerTimes,
    String prayerName,
  ) {
    for (final prayerTime in dailyPrayerTimes.prayerTimes) {
      if (prayerTime.name == prayerName) {
        return '$prayerName: ${prayerTime.formattedTime}';
      }
    }

    return '$prayerName: --:--';
  }

  @override
  Widget build(BuildContext context) {
    final schedule = _dailyPrayerTimes;
    final now = prayerLocalTime(widget.now());
    final isCurrentDay = schedule != null && _day(schedule.date) == _day(now);
    final period = schedule == null ? null : _findNextPrayerInfo(schedule, now);
    final nextPrayerIsTomorrow =
        period != null && _day(period.dateTime) != _day(now);
    final scaler = MediaQuery.textScalerOf(context);
    final textTheme = Theme.of(context).textTheme;

    final titleStyle = textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w800,
    );
    final titleWidth =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal -
        80;
    final titleHeight = _measureText(
      'Ezan Zamanı',
      titleStyle,
      scaler,
      Directionality.of(context),
      maxWidth: titleWidth,
    ).height;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: (titleHeight + 16).clamp(56, double.infinity).toDouble(),
        centerTitle: false,
        title: Text(
          'Ezan Zamanı',
          textScaler: scaler,
          style: titleStyle,
          softWrap: true,
          overflow: TextOverflow.visible,
        ),
        actions: [
          IconButton(
            tooltip: 'Ayarlar',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SafeArea(
              top: false,
              bottom: false,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                children: [
                  _QuickActionMenu(
                    onCitySelectionPressed: _openCitySelection,
                    onCurrentLocationPressed: _locationInProgress
                        ? null
                        : _goToCurrentLocation,
                    locationInProgress: _locationInProgress,
                    onQiblaPressed: _openQibla,
                    onPrayerCalendarPressed: _openPrayerCalendar,
                    onFridayPressed: _openFriday,
                    onRamadanPressed: _openRamadan,
                    onSharePressed: _shareTodayPrayerTimes,
                  ),
                  const SizedBox(height: 10),
                  if (_isLoading)
                    const Center(child: CircularProgressIndicator())
                  else if (!isCurrentDay || _errorText != null) ...[
                    _HeaderCard(
                      city: _selectedCity ?? 'Ezan Zamanı',
                      date: _formatHomeDate(now),
                      hijriDate: null,
                      nextPrayer: null,
                      nextPrayerIsTomorrow: false,
                      remaining: null,
                      progress: null,
                    ),
                    const Text(
                      'Namaz vakitleri alınamadı. İnternet bağlantınızı kontrol edip tekrar deneyiniz.',
                    ),
                    if (_selectedCity case final city?)
                      TextButton(
                        onPressed: () {
                          if (!_isLoading) {
                            _loadCity(city: city, persistCity: false);
                          }
                        },
                        child: const Text('Tekrar dene'),
                      ),
                    _PrayerGrid(
                      prayers: [
                        for (final name in NotificationSettings.prayerNames)
                          PrayerTime(name: name, hour: 0, minute: 0),
                      ],
                      unavailable: true,
                      nextPrayer: null,
                      settings: _notificationSettings,
                      notificationsAllowed: _notificationsAllowed,
                      onPrayerTap: (_) {},
                    ),
                  ] else ...[
                    _HeaderCard(
                      city: schedule.city,
                      date: _formatHomeDate(now),
                      hijriDate: isCurrentDay ? schedule.hijriDateText : null,
                      nextPrayer: period?.prayerTime,
                      nextPrayerIsTomorrow: nextPrayerIsTomorrow,
                      remaining: period?.dateTime.difference(now),
                      progress: period?.progressAt(
                        now.subtract(
                          Duration(
                            seconds: now.second,
                            milliseconds: now.millisecond,
                            microseconds: now.microsecond,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Günlük Namaz Vakitleri',
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (isCurrentDay)
                      _PrayerGrid(
                        prayers: schedule.prayerTimes,
                        nextPrayer: nextPrayerIsTomorrow
                            ? null
                            : period?.prayerTime.name,
                        settings: _notificationSettings,
                        notificationsAllowed: _notificationsAllowed,
                        onPrayerTap: _editPrayerNotification,
                      )
                    else
                      const Text('Bugünün vakitleri henüz kullanılamıyor.'),
                  ],
                ],
              ),
            ),
          ),
          const SafeArea(top: false, child: BannerAdWidget()),
        ],
      ),
    );
  }

  _NextPrayerInfo? _findNextPrayerInfo(
    DailyPrayerTimes schedule,
    DateTime now,
  ) {
    if (_day(schedule.date) != _day(now)) return null;
    final yesterday = _adjacentDays[_day(now, -1)];
    DateTime? previous = yesterday == null || yesterday.prayerTimes.isEmpty
        ? null
        : yesterday.prayerTimes.last.dateTimeOn(yesterday.date);

    for (final prayer in schedule.prayerTimes) {
      final time = prayer.dateTimeOn(schedule.date);
      if (time.isAfter(now)) {
        return _NextPrayerInfo(prayer, time, previous);
      }
      previous = time;
    }

    final tomorrow = _adjacentDays[_day(now, 1)];
    if (tomorrow == null || tomorrow.prayerTimes.isEmpty) return null;
    final first = tomorrow.prayerTimes.first;
    return _NextPrayerInfo(first, first.dateTimeOn(tomorrow.date), previous);
  }

  String _formatHomeDate(DateTime date) {
    const weekdays = <String>[
      'Pazartesi',
      'Salı',
      'Çarşamba',
      'Perşembe',
      'Cuma',
      'Cumartesi',
      'Pazar',
    ];
    const months = <String>[
      'Ocak',
      'Şubat',
      'Mart',
      'Nisan',
      'Mayıs',
      'Haziran',
      'Temmuz',
      'Ağustos',
      'Eylül',
      'Ekim',
      'Kasım',
      'Aralık',
    ];

    final weekday = weekdays[date.weekday - 1];
    final month = months[date.month - 1];
    return '${date.day} $month ${date.year} $weekday';
  }

  String _formatDate(DateTime date) {
    const weekdays = <String>[
      'Pazartesi',
      'Salı',
      'Çarşamba',
      'Perşembe',
      'Cuma',
      'Cumartesi',
      'Pazar',
    ];
    const months = <String>[
      'Ocak',
      'Şubat',
      'Mart',
      'Nisan',
      'Mayıs',
      'Haziran',
      'Temmuz',
      'Ağustos',
      'Eylül',
      'Ekim',
      'Kasım',
      'Aralık',
    ];

    final weekday = weekdays[date.weekday - 1];
    final month = months[date.month - 1];
    return '$weekday, ${date.day} $month ${date.year}';
  }
}

class _NextPrayerInfo {
  const _NextPrayerInfo(this.prayerTime, this.dateTime, this.previous);

  final PrayerTime prayerTime;
  final DateTime dateTime;
  final DateTime? previous;

  double? progressAt(DateTime now) {
    final start = previous;
    if (start == null || !dateTime.isAfter(start)) return null;
    final elapsed = now.difference(start).inMilliseconds;
    final interval = dateTime.difference(start).inMilliseconds;
    return (elapsed / interval).clamp(0, 1).toDouble();
  }
}

class _QuickActionMenu extends StatelessWidget {
  const _QuickActionMenu({
    required this.onCitySelectionPressed,
    required this.onCurrentLocationPressed,
    required this.locationInProgress,
    required this.onQiblaPressed,
    required this.onPrayerCalendarPressed,
    required this.onFridayPressed,
    required this.onRamadanPressed,
    required this.onSharePressed,
  });

  final VoidCallback onCitySelectionPressed;
  final VoidCallback? onCurrentLocationPressed;
  final bool locationInProgress;
  final VoidCallback onQiblaPressed;
  final VoidCallback onPrayerCalendarPressed;
  final VoidCallback onFridayPressed;
  final VoidCallback onRamadanPressed;
  final VoidCallback onSharePressed;

  @override
  Widget build(BuildContext context) {
    final labels = [
      'Şehir Seç',
      locationInProgress ? 'Konum aranıyor' : 'Konumum',
      'Kıble',
      'Takvim',
      'Cuma',
      'Ramazan',
      'Paylaş',
    ];
    final icons = [
      Icons.location_city,
      Icons.my_location,
      Icons.explore,
      Icons.calendar_month,
      Icons.event_available,
      Icons.nightlight_round,
      Icons.share,
    ];
    final actions = [
      onCitySelectionPressed,
      onCurrentLocationPressed,
      onQiblaPressed,
      onPrayerCalendarPressed,
      onFridayPressed,
      onRamadanPressed,
      onSharePressed,
    ];
    final style = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    // A two-word shortcut can wrap at the space without changing its scale.
    final widths = [
      for (final label in labels)
        label.split(' ').fold(48.0, (width, word) {
          final requiredWidth =
              _measureText(word, style, scaler, direction).width + 6;
          return width > requiredWidth ? width : requiredWidth;
        }),
    ];
    final totalWidth = widths.reduce((sum, width) => sum + width);
    final widest = widths.reduce(
      (first, second) => first > second ? first : second,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth;
        final singleRow = available >= totalWidth;
        final capacity = (available / widest).floor().clamp(1, labels.length);
        final rows = (labels.length / capacity).ceil();
        final columns = (labels.length / rows).ceil();
        final extra = (available - totalWidth) / labels.length;
        return Wrap(
          alignment: WrapAlignment.spaceEvenly,
          children: [
            for (var index = 0; index < labels.length; index++)
              SizedBox(
                width:
                    (singleRow ? widths[index] + extra : available / columns) -
                    .01,
                child: _QuickActionButton(
                  label: labels[index],
                  icon: icons[index],
                  onPressed: actions[index],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _QuickActionButton extends StatelessWidget {
  const _QuickActionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 21, color: colorScheme.onSurfaceVariant),
                const SizedBox(height: 3),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.city,
    required this.date,
    required this.hijriDate,
    required this.nextPrayer,
    required this.nextPrayerIsTomorrow,
    required this.remaining,
    required this.progress,
  });

  final String city;
  final String date;
  final String? hijriDate;
  final PrayerTime? nextPrayer;
  final bool nextPrayerIsTomorrow;
  final Duration? remaining;
  final double? progress;

  String? get remainingLabel {
    final time = remaining;
    if (time == null || time <= Duration.zero) return null;
    if (time.inMinutes == 0) return '1 dakikadan az';
    final minutes = time.inMinutes.remainder(60);
    if (time.inHours == 0) return '$minutes dakika';
    if (minutes == 0) return '${time.inHours} saat';
    return '${time.inHours} saat $minutes dakika';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prayer = nextPrayer;
    final countdown = remainingLabel;
    final ratio = progress;
    return Card(
      key: const ValueKey('home-information'),
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: colors.onPrimaryContainer),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                city,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: colors.onPrimaryContainer,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 5),
              Text(date),
              if (hijriDate case final date?) Text(date),
              Divider(
                height: 20,
                color: colors.onPrimaryContainer.withValues(alpha: .25),
              ),
              Text(
                nextPrayerIsTomorrow
                    ? 'Sıradaki vakit · Yarın'
                    : 'Sıradaki vakit',
              ),
              const SizedBox(height: 3),
              if (prayer == null)
                const Text('Vakit bilgisi kullanılamıyor')
              else
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${prayer.name} · ${prayer.formattedTime}',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    PrayerTimeIcon(
                      name: prayer.name,
                      color: colors.onPrimaryContainer,
                    ),
                  ],
                ),
              if (countdown != null) ...[
                const SizedBox(height: 10),
                const Text('Kalan süre'),
                Text(
                  countdown,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                ),
              ],
              if (ratio != null) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: ratio,
                  minHeight: 4,
                  borderRadius: BorderRadius.circular(4),
                  color: colors.onPrimaryContainer,
                  backgroundColor: colors.onPrimaryContainer.withValues(
                    alpha: .2,
                  ),
                  semanticsLabel: 'İki vakit arasında geçen süre',
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PrayerGrid extends StatelessWidget {
  const _PrayerGrid({
    required this.prayers,
    required this.nextPrayer,
    required this.settings,
    required this.notificationsAllowed,
    required this.onPrayerTap,
    this.unavailable = false,
  });

  final List<PrayerTime> prayers;
  final String? nextPrayer;
  final NotificationSettings settings;
  final bool? notificationsAllowed;
  final ValueChanged<PrayerTime> onPrayerTap;
  final bool unavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final rtl = Directionality.of(context);
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final minimumWidth = prayers.fold(0.0, (width, prayer) {
      final label = _measureText(prayer.name, theme.titleSmall, scaler, rtl);
      final time = _measureText(
        prayer.formattedTime,
        theme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        scaler,
        rtl,
      );
      final textWidth =
          (label.width > time.width ? label.width : time.width) + 20;
      // Keep the card close to square as the two text lines grow.
      final contentHeight = 24 + 4 + label.height + time.height + 16 + 8;
      final requiredWidth = textWidth > contentHeight
          ? textWidth
          : contentHeight;
      return width > requiredWidth ? width : requiredWidth;
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final width = constraints.maxWidth;
        final columns = (landscape ? [6, 3, 2, 1] : [3, 2, 1]).firstWhere(
          (count) =>
              count == 1 || (width - gap * (count - 1)) / count >= minimumWidth,
        );
        final tileWidth = (width - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final prayer in prayers)
              SizedBox(
                width: tileWidth,
                child: PrayerTimeCard(
                  prayerTime: prayer,
                  isNextPrayer: prayer.name == nextPrayer,
                  notificationsEnabled:
                      settings.prayerSettings[prayer.name]?.anyEnabled ?? false,
                  notificationsAllowed: notificationsAllowed,
                  onTap: unavailable ? null : () => onPrayerTap(prayer),
                  unavailable: unavailable,
                ),
              ),
          ],
        );
      },
    );
  }
}

Size _measureText(
  String text,
  TextStyle? style,
  TextScaler scaler,
  TextDirection direction, {
  double maxWidth = double.infinity,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textScaler: scaler,
    textDirection: direction,
  )..layout(maxWidth: maxWidth);
  final size = painter.size;
  painter.dispose();
  return size;
}
