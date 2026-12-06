import 'dart:io';

import 'package:ezan_vakti/data/turkey_cities_districts.dart';
import 'package:ezan_vakti/data/turkey_location_coordinates.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';

const _legacy = {
  'Ankara': (39.9208, 32.8541),
  'Antalya': (36.8841, 30.7056),
  'Antalya / Aksu': (36.9539, 30.8478),
  'Antalya / Alanya': (36.5444, 31.9954),
  'Bursa': (40.1826, 29.0665),
  'İstanbul': (41.0082, 28.9784),
  'İzmir': (38.4237, 27.1428),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ezan_vakti/android_prayer_alarms');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'bundled catalog lists 886 unique canonical keys and preserves all 7',
    () async {
      final data = await rootBundle.loadString(TurkeyCoordinateCatalog.asset);
      expect(data, File(TurkeyCoordinateCatalog.asset).readAsStringSync());
      final rows = data.trimRight().split('\n').skip(1);
      final names = <String>{};
      final legacy = <String, (double, double)>{};
      final catalog = TurkeyCoordinateCatalog.parse(data);

      for (final row in rows) {
        final [name, latitude, longitude, origin] = row.split('\t');
        expect(names.add(name), isTrue);
        final place = TurkeyLocationSelection.tryParse(name);
        expect(place?.displayName, name);
        final coordinate = catalog.find(place!);
        expect(coordinate?.latitude, double.parse(latitude), reason: name);
        expect(coordinate?.longitude, double.parse(longitude), reason: name);
        if (origin == 'legacy') {
          legacy[name] = (coordinate!.latitude, coordinate.longitude);
        } else {
          expect(origin, 'geonames');
          expect(catalog.find(place, legacyOnly: true), isNull);
        }
      }
      expect(names.length, 886);
      expect(legacy, _legacy);
      expect(
        File(
          'android/app/src/main/assets/prayer-registered-coordinates.tsv',
        ).existsSync(),
        isFalse,
      );
    },
  );

  test(
    'offline catalog resolves Turkish names and distinguishes repeated districts',
    () async {
      final resolver = TurkeyLocationCoordinateResolver();
      final antalya = await resolver.resolve(
        const TurkeyLocationSelection(province: 'antalya', district: 'AKSU'),
      );
      final isparta = await resolver.resolve(
        const TurkeyLocationSelection(province: 'ısparta', district: 'Aksu'),
      );
      final istanbul = await resolver.resolve(
        const TurkeyLocationSelection(province: 'istanbul'),
      );

      expect((antalya.latitude, antalya.longitude), _legacy['Antalya / Aksu']);
      expect((isparta.latitude, isparta.longitude), (37.79889, 31.07111));
      expect((istanbul.latitude, istanbul.longitude), _legacy['İstanbul']);
    },
  );

  test('valid native coordinates win only for the requested place', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'storedPrayerCoordinates');
      final city = call.arguments['city'] as String;
      calls.add(city);
      return city == 'Antalya / Aksu' ? '36.96,30.85' : null;
    });
    final resolver = TurkeyLocationCoordinateResolver();
    final first = await resolver.resolve(
      const TurkeyLocationSelection(province: 'Antalya', district: 'Aksu'),
    );
    final next = await resolver.resolve(
      const TurkeyLocationSelection(province: 'Antalya', district: 'Alanya'),
    );
    expect((first.latitude, first.longitude), (36.96, 30.85));
    expect((next.latitude, next.longitude), _legacy['Antalya / Alanya']);
    expect(calls, ['Antalya / Aksu', 'Antalya / Alanya']);
  });

  test('invalid native coordinates fall back to the bundled record', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => 'NaN,30.85');
    final coordinate = await TurkeyLocationCoordinateResolver().resolve(
      const TurkeyLocationSelection(province: 'Antalya', district: 'Aksu'),
    );
    expect((
      coordinate.latitude,
      coordinate.longitude,
    ), _legacy['Antalya / Aksu']);
  });

  test('missing districts never inherit their province coordinate', () async {
    final catalog = await TurkeyCoordinateCatalog.bundled;
    expect(
      catalog.find(const TurkeyLocationSelection(province: 'Ankara')),
      isNotNull,
    );
    expect(
      catalog.find(
        const TurkeyLocationSelection(province: 'Ankara', district: 'Çankaya'),
      ),
      isNull,
    );
  });

  test(
    'a catalog miss uses the exact district address in foreground',
    () async {
      final addresses = <String>[];
      final resolver = TurkeyLocationCoordinateResolver(
        geocode: (address) async {
          addresses.add(address);
          return [];
        },
      );
      await resolver.resolve(const TurkeyLocationSelection(province: 'Ankara'));
      expect(addresses, isEmpty);
      await expectLater(
        resolver.resolve(
          const TurkeyLocationSelection(
            province: 'Ankara',
            district: 'Çankaya',
          ),
        ),
        throwsA(isA<PrayerLocationCoordinateException>()),
      );
      expect(addresses, ['Ankara / Çankaya, Türkiye']);
    },
  );

  test(
    'schema, malformed and duplicate rows fail closed for the affected place',
    () {
      const ankara = TurkeyLocationSelection(province: 'Ankara');
      const antalya = TurkeyLocationSelection(province: 'Antalya');
      expect(
        TurkeyCoordinateCatalog.parse(
          '# unsupported\nAnkara\t40\t32\tlegacy',
        ).find(ankara),
        isNull,
      );
      final corrupt = TurkeyCoordinateCatalog.parse(
        '# prayer-coordinate-catalog v1\n'
        'Ankara\t40\t32\tlegacy\n'
        'Ankara\t39\t32\tgeonames\n'
        'Antalya\tInfinity\t30\tlegacy\n',
      );
      expect(corrupt.find(ankara), isNull);
      expect(corrupt.find(antalya), isNull);
    },
  );

  test('iOS lookup retains the original built-in coordinates', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => fail('Android channel invoked'),
    );
    final addresses = <String>[];
    final resolver = TurkeyLocationCoordinateResolver(
      geocode: (address) async {
        addresses.add(address);
        return [
          Location(
            latitude: 38.50,
            longitude: 43.39,
            timestamp: DateTime.utc(2026),
          ),
        ];
      },
    );
    final coordinate = await resolver.resolve(
      const TurkeyLocationSelection(province: 'Ankara'),
    );
    expect((coordinate.latitude, coordinate.longitude), _legacy['Ankara']);
    final catalog = await TurkeyCoordinateCatalog.bundled;
    const newEntry = TurkeyLocationSelection(province: 'Van');
    expect(catalog.find(newEntry), isNotNull);
    expect(catalog.find(newEntry, legacyOnly: true), isNull);
    final fallback = await resolver.resolve(newEntry);
    expect((fallback.latitude, fallback.longitude), (38.50, 43.39));
    expect(addresses, ['Van, Türkiye']);
  });
}
