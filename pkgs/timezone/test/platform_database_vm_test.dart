// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm')
library;

import 'dart:isolate';

import 'package:test/test.dart';
import 'package:timezone/src/env.dart' show resetToPlatformDatabase;
import 'package:timezone/src/location.dart' show LocationTransitions;
import 'package:timezone/src/os/windows_icu.dart';
import 'package:timezone/timezone.dart';

void main() {
  setUp(resetToPlatformDatabase);

  test(
    'host-platform Location populates zones and is sendable across isolates',
    () async {
      final ny = getLocation('America/New_York');
      expect(ny.zones, isNotEmpty);
      expect(ny.transitionAt, isNotEmpty);

      final dt = TZDateTime(ny, 2026, 7, 15, 12, 0);
      final roundTripped = await Isolate.run(() => (ny, dt));
      expect(roundTripped.$1, equals(ny));
      expect(roundTripped.$2, equals(dt));
      expect(roundTripped.$2.timeZoneOffset, const Duration(hours: -4));
    },
  );

  group('on Windows', () {
    test('lists only names which load', () {
      final names = WindowsIcuLoader.open()!.availableNames();
      expect(names, contains('Europe/Berlin'));
      // A listed name which did not load would be missing from `locations`.
      final locations = timeZoneDatabase.locations;
      expect(locations.keys.toSet(), names.toSet());
      for (final location in locations.values) {
        expect(location.transitionAt.first, minTime, reason: location.name);
      }
    });

    test('rejects a name with an embedded NUL', () {
      expect(
        () => getLocation('America/New_York\x00x'),
        throwsA(isA<LocationNotFoundException>()),
      );
    });

    test('abbreviations are the en_US short names of ICU', () {
      // Known limitation: ICU has no tz database abbreviations such as CET.
      final jan2026 = DateTime.utc(2026, 1, 15).millisecondsSinceEpoch;
      final jul2026 = DateTime.utc(2026, 7, 15).millisecondsSinceEpoch;

      final newYork = getLocation('America/New_York');
      expect(newYork.timeZone(jan2026).abbreviation, 'EST');
      expect(newYork.timeZone(jul2026).abbreviation, 'EDT');

      final berlin = getLocation('Europe/Berlin');
      expect(berlin.timeZone(jan2026).abbreviation, 'GMT+1');
      expect(berlin.timeZone(jul2026).abbreviation, 'GMT+2');
    });
  }, testOn: 'windows');
}
