// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('browser')
library;

import 'package:test/test.dart';
import 'package:timezone/src/env.dart' show resetToPlatformDatabase;
import 'package:timezone/src/location.dart' show LocationTransitions;
import 'package:timezone/timezone.dart';

void main() {
  setUp(resetToPlatformDatabase);

  test('rejects offset strings and canonical names in the wrong case', () {
    for (final bad in [
      '\u221205:00',
      '-05:00',
      '+05:00',
      'America/new_york',
      'europe/berlin',
    ]) {
      expect(
        () => getLocation(bad),
        throwsA(isA<LocationNotFoundException>()),
        reason: 'should reject "$bad"',
      );
    }
  });

  test('offsets do not depend on the order of lookups', () {
    // In late October, the previous winter lies between two probes of a
    // search which starts with small steps and then moves on a year at a
    // time. Such a search reports summer time for the whole year.
    final newYork = getLocation('America/New_York');
    final oct2026 = DateTime.utc(2026, 10, 20).millisecondsSinceEpoch;
    final jan2026 = DateTime.utc(2026, 1, 15).millisecondsSinceEpoch;
    expect(newYork.timeZone(oct2026).offset, const Duration(hours: -4));
    expect(newYork.timeZone(jan2026).offset, const Duration(hours: -5));
    expect(TZDateTime(newYork, 2026, 1, 15, 12).hour, 12);
    expect(
      TZDateTime(newYork, 2026, 1, 15, 12).timeZoneOffset,
      const Duration(hours: -5),
    );

    // Asia/Tokyo has been on +09:00 since 1951, but observed DST before.
    final tokyo = getLocation('Asia/Tokyo');
    final jun2026 = DateTime.utc(2026, 6, 15).millisecondsSinceEpoch;
    final jul1950 = DateTime.utc(1950, 7, 15).millisecondsSinceEpoch;
    expect(tokyo.timeZone(jun2026).offset, const Duration(hours: 9));
    expect(tokyo.timeZone(jul1950).offset, const Duration(hours: 10));
  });

  test('lookupTimeZone finds transitions within a year', () {
    final newYork = getLocation('America/New_York');
    final oct2026 = DateTime.utc(2026, 10, 20).millisecondsSinceEpoch;
    final instant = newYork.lookupTimeZone(oct2026);
    final dstStart = DateTime.utc(2026, 3, 8, 7).millisecondsSinceEpoch;
    final dstEnd = DateTime.utc(2026, 11, 1, 6).millisecondsSinceEpoch;
    expect(instant.start, dstStart);
    expect(instant.end, dstEnd);
  });

  test('lookupTimeZone bounds need not be transitions', () {
    // Known limitation: without an offset change within about a year, the
    // bounds are where the search stopped, not minTime, maxTime or the
    // transitions of 1951 and 1887.
    const year = 365 * Duration.millisecondsPerDay;
    final jun2026 = DateTime.utc(2026, 6, 15).millisecondsSinceEpoch;
    for (final name in ['Etc/UTC', 'Asia/Tokyo']) {
      final instant = getLocation(name).lookupTimeZone(jun2026);
      expect(instant.start, greaterThan(jun2026 - 2 * year));
      expect(instant.start, lessThan(jun2026 - year ~/ 2));
      expect(instant.end, greaterThan(jun2026 + year ~/ 2));
      expect(instant.end, lessThan(jun2026 + 2 * year));
    }
  });

  test('distinguishes permanent offset shifts and historical DST', () {
    // Asia/Almaty moved permanently from +06 to +05 on 2024-03-01 (not DST).
    final almaty = getLocation('Asia/Almaty');
    final jan2024 = DateTime.utc(2024, 1, 15).millisecondsSinceEpoch;
    expect(almaty.timeZone(jan2024).offset, const Duration(hours: 6));
    expect(almaty.timeZone(jan2024).isDst, isFalse);

    // Europe/Berlin 1893 shifted permanently from LMT to CET (not DST).
    final berlin = getLocation('Europe/Berlin');
    final jul1893 = DateTime.utc(1893, 7, 15).millisecondsSinceEpoch;
    expect(berlin.timeZone(jul1893).offset, const Duration(hours: 1));
    expect(berlin.timeZone(jul1893).isDst, isFalse);

    // Europe/London 1943 observed British Summer Time in winter (+01:00) and
    // Double Summer Time in summer (+02:00); the minimum offset heuristic alone
    // would miss January DST without checking the long time zone name.
    final london = getLocation('Europe/London');
    final jan1943 = DateTime.utc(1943, 1, 15).millisecondsSinceEpoch;
    expect(london.timeZone(jan1943).offset, const Duration(hours: 1));
    expect(london.timeZone(jan1943).isDst, isTrue);

    // Europe/London 1969 observed year-round British Standard Time (+01:00).
    final jan1969 = DateTime.utc(1969, 1, 15).millisecondsSinceEpoch;
    expect(london.timeZone(jan1969).offset, const Duration(hours: 1));
    expect(london.timeZone(jan1969).isDst, isFalse);
  });

  test('isDst is a guess where Intl gives no hint', () {
    // Known limitation: America/Detroit observed War Time all through 1943,
    // which is DST in the tz database. Intl has no name for that period and
    // the offset does not change within the year, so it looks like standard
    // time.
    final detroit = getLocation('America/Detroit');
    final jan1943 = DateTime.utc(1943, 1, 15).millisecondsSinceEpoch;
    expect(detroit.timeZone(jan1943).offset, const Duration(hours: -4));
    expect(detroit.timeZone(jan1943).isDst, isFalse);

    // Known limitation: Europe/Dublin is on Irish Standard Time in summer
    // and on GMT in winter. The tz database counts either the summer or the
    // winter as DST, depending on how it is built, but here neither is.
    final dublin = getLocation('Europe/Dublin');
    final jan2026 = DateTime.utc(2026, 1, 15).millisecondsSinceEpoch;
    final jul2026 = DateTime.utc(2026, 7, 15).millisecondsSinceEpoch;
    expect(dublin.timeZone(jan2026).offset, Duration.zero);
    expect(dublin.timeZone(jan2026).isDst, isFalse);
    expect(dublin.timeZone(jul2026).offset, const Duration(hours: 1));
    expect(dublin.timeZone(jul2026).isDst, isFalse);
  });

  test('abbreviations are the en-US short names of Intl', () {
    // Known limitation: Intl has no tz database abbreviations such as CET.
    final berlin = getLocation('Europe/Berlin');
    final jan2026 = DateTime.utc(2026, 1, 15).millisecondsSinceEpoch;
    expect(berlin.timeZone(jan2026).abbreviation, 'GMT+1');

    final newYork = getLocation('America/New_York');
    expect(newYork.timeZone(jan2026).abbreviation, 'EST');
  });

  test('locations have no transition or zone lists', () {
    final berlin = getLocation('Europe/Berlin');
    expect(berlin.transitionAt, isEmpty);
    expect(berlin.transitionZone, isEmpty);
    expect(berlin.zones, isEmpty);
  });
}
