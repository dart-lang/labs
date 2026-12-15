// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm && (linux || mac-os)')
library;

import 'package:test/test.dart';
import 'package:timezone/data/latest.dart' as embedded;
import 'package:timezone/src/env.dart' show resetToPlatformDatabase;
import 'package:timezone/timezone.dart';

void main() {
  group('default host-platform database', () {
    setUp(resetToPlatformDatabase);

    test('is initialized by default with UTC as local', () {
      expect(timeZoneDatabase.isInitialized, isTrue);
      expect(identical(local, UTC), isTrue);
      expect(getLocation('Etc/UTC'), equals(UTC));
    });

    test('caches loaded locations', () {
      final first = getLocation('America/New_York');
      final second = getLocation('America/New_York');
      expect(identical(first, second), isTrue);
      expect(first.name, 'America/New_York');
    });

    test('throws LocationNotFoundException for unknown or invalid names', () {
      for (final invalid in [
        '',
        'non-existent-location',
        '../etc/passwd',
        '/etc/passwd',
        'Etc/Unknown',
      ]) {
        expect(
          () => getLocation(invalid),
          throwsA(isA<LocationNotFoundException>()),
          reason: 'expected failure for "$invalid"',
        );
      }
    });

    test('locations holds the time zones of the host', () {
      final map = timeZoneDatabase.locations;
      expect(map.containsKey('America/New_York'), isTrue);
      expect(map.containsKey('Europe/Berlin'), isTrue);
      expect(map.containsKey('non-existent-location'), isFalse);
      expect(map.keys, containsAll(['America/New_York', 'Asia/Tokyo']));
      expect(map['Australia/Sydney']?.name, 'Australia/Sydney');
    });

    test('lists the zoneinfo directory on macOS', () {
      final names = timeZoneDatabase.locations.keys;
      expect(names, containsAll(['Etc/UTC', 'US/Eastern']));
      expect(names, isNot(contains('+VERSION')));
    }, testOn: 'mac-os');

    test('supports TZDateTime conversions across DST transitions', () {
      final ny = getLocation('America/New_York');

      final winter = TZDateTime(ny, 2026, 1, 15, 12, 0);
      expect(winter.timeZoneOffset, const Duration(hours: -5));
      expect(winter.toUtc(), DateTime.utc(2026, 1, 15, 17, 0));

      final summer = TZDateTime(ny, 2026, 7, 15, 12, 0);
      expect(summer.timeZoneOffset, const Duration(hours: -4));
      expect(summer.toUtc(), DateTime.utc(2026, 7, 15, 16, 0));

      // Post-2038 DST handling.
      final futureSummer = TZDateTime(ny, 2045, 7, 15, 12, 0);
      expect(futureSummer.timeZoneOffset, const Duration(hours: -4));
    });

    test('agrees with embedded database on offsets and DST flags', () {
      const zones = [
        'Etc/UTC',
        'America/New_York',
        'America/Los_Angeles',
        'America/Detroit',
        'Europe/Berlin',
        'Europe/London',
        'Asia/Tokyo',
        'Australia/Sydney',
      ];
      final timestamps = [
        DateTime.utc(2024, 1, 15, 12).millisecondsSinceEpoch,
        DateTime.utc(2024, 7, 15, 12).millisecondsSinceEpoch,
        DateTime.utc(2026, 1, 15, 12).millisecondsSinceEpoch,
        DateTime.utc(2026, 3, 29, 0, 30).millisecondsSinceEpoch,
        DateTime.utc(2026, 3, 29, 2, 30).millisecondsSinceEpoch,
        DateTime.utc(2026, 7, 15, 12).millisecondsSinceEpoch,
        DateTime.utc(2026, 10, 25, 0, 30).millisecondsSinceEpoch,
        DateTime.utc(2026, 10, 25, 2, 30).millisecondsSinceEpoch,
        DateTime.utc(2035, 7, 15, 12).millisecondsSinceEpoch,
      ];

      final platformResults = <String, List<(Duration, bool)>>{};
      for (final zone in zones) {
        final loc = getLocation(zone);
        platformResults[zone] = [
          for (final ts in timestamps)
            (loc.timeZone(ts).offset, loc.timeZone(ts).isDst),
        ];
      }

      embedded.initializeTimeZones();
      for (final zone in zones) {
        final embeddedLoc = getLocation(zone);
        final expected = [
          for (final ts in timestamps)
            (embeddedLoc.timeZone(ts).offset, embeddedLoc.timeZone(ts).isDst),
        ];
        expect(
          platformResults[zone],
          equals(expected),
          reason: 'mismatch for $zone',
        );
      }
    });

    test('explicit initializeTimeZones overrides platform loader', () {
      final platformNy = getLocation('America/New_York');
      embedded.initializeTimeZones();
      final embeddedNy = getLocation('America/New_York');
      expect(identical(platformNy, embeddedNy), isFalse);
      expect(embeddedNy.name, 'America/New_York');
    });
  });
}
