// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:test/test.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart';

void main() {
  const winter = TimeZone(
    Duration(hours: 2),
    isDst: false,
    abbreviation: 'IST',
  );
  const summer = TimeZone(Duration(hours: 3), isDst: true, abbreviation: 'IDT');

  test('timeZone agrees with lookupTimeZone across transition boundaries', () {
    final first = DateTime.utc(2026, 3, 27).millisecondsSinceEpoch;
    final second = DateTime.utc(2026, 10, 25).millisecondsSinceEpoch;
    final location = Location('test/jerusalem', [first, second], [1, 0], [
      winter,
      summer,
    ]);
    for (final timestamp in [
      minTime,
      first - 1,
      first,
      first + 1,
      second - 1,
      second,
      second + 1,
      maxTime - 1,
    ]) {
      expect(
        location.timeZone(timestamp),
        location.lookupTimeZone(timestamp).timeZone,
        reason: 'timeZone mismatch at $timestamp',
      );
    }
    expect(location.timeZone(first - 1), winter);
    expect(location.timeZone(first), summer);
    expect(location.timeZone(second), winter);
  });

  test('timeZone honors overrides of lookupTimeZone', () {
    expect(_CustomLocation(winter).timeZone(0), winter);
  });

  test('pre-transition lookups see changes to the supplied zones', () {
    final zones = [winter];
    final location = Location('test/mutable', [], [], zones);
    expect(location.timeZone(0), winter);
    zones[0] = summer;
    expect(location.timeZone(0), summer);
    expect(location.lookupTimeZone(0).timeZone, summer);
  });

  test('cached current interval matches its exact transition boundaries', () {
    final now = DateTime.now().millisecondsSinceEpoch;
    final location = Location(
      'test/current',
      [now - 60000, now + 60000],
      [0, 1],
      [winter, summer],
    );
    expect(location.timeZone(now), winter);
    expect(location.lookupTimeZone(now).start, now - 60000);
    expect(location.lookupTimeZone(now).end, now + 60000);
    expect(location.timeZone(now + 60000), summer);
  });

  group('cached current interval with many transitions', () {
    const hour = 3600000;
    const zones = [
      winter,
      summer,
      TimeZone(Duration(hours: 4), isDst: true, abbreviation: 'X4'),
      TimeZone(Duration(hours: 5), isDst: false, abbreviation: 'X5'),
    ];

    void expectMatchesLinearScan(Location location, int now) {
      final at = location.transitionAt;
      final probes = {
        now,
        for (final t in at) ...[t - 1, t, t + 1],
      };
      for (final t in probes) {
        var index = -1;
        for (var i = 0; i < at.length; i++) {
          if (at[i] <= t) index = i;
        }
        final expected = index == -1
            ? zones[0]
            : zones[location.transitionZone[index]];
        expect(location.timeZone(t), expected, reason: 'zone at $t');
      }
    }

    test('now in a middle interval', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final location = Location(
        'test/middle',
        [for (var i = -3; i <= 3; i++) now + i * hour - hour ~/ 2],
        [0, 1, 2, 3, 2, 1, 0],
        zones,
      );
      final current = location.lookupTimeZone(now);
      expect(current.timeZone, zones[3]);
      expect(current.start, now - hour ~/ 2);
      expect(current.end, now + hour ~/ 2);
      expectMatchesLinearScan(location, now);
    });

    test('now after the last transition', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final location = Location(
        'test/after-last',
        [for (var i = 6; i >= 1; i--) now - i * hour],
        [0, 1, 2, 3, 2, 1],
        zones,
      );
      final current = location.lookupTimeZone(now);
      expect(current.timeZone, zones[1]);
      expect(current.start, now - hour);
      expect(current.end, maxTime);
      expectMatchesLinearScan(location, now);
    });

    test('duplicate transition timestamp uses the later entry', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final duplicate = now - hour;
      final location = Location(
        'test/duplicate',
        [
          now - 3 * hour,
          now - 2 * hour,
          duplicate,
          duplicate,
          now + hour,
          now + 2 * hour,
        ],
        [0, 1, 2, 3, 1, 0],
        zones,
      );
      final current = location.lookupTimeZone(now);
      expect(current.timeZone, zones[3]);
      expect(current.start, duplicate);
      expect(current.end, now + hour);
      expect(location.timeZone(duplicate), zones[3]);
      expectMatchesLinearScan(location, now);
    });
  });

  test(
    'pre-first and transitionless locations preserve their initial zone',
    () {
      final later = DateTime.utc(2035).millisecondsSinceEpoch;
      final beforeFirst = Location('test/pre-first', [later], [1], [
        winter,
        summer,
      ]);
      expect(beforeFirst.timeZone(later - 1), winter);
      expect(beforeFirst.lookupTimeZone(later - 1).timeZone, winter);
      expect(beforeFirst.timeZone(later), summer);

      final fixed = Location('test/fixed', [], [], [winter]);
      expect(fixed.timeZone(0), winter);
      expect(fixed.lookupTimeZone(0).timeZone, winter);
      final empty = Location('test/empty', [], [], []);
      expect(empty.timeZone(0), TimeZone.UTC);
      expect(empty.lookupTimeZone(0).timeZone, TimeZone.UTC);
    },
  );

  group('translateToUtc and timeZoneFromLocal', () {
    setUpAll(tz_data.initializeTimeZones);

    test('negative-offset DST spring-forward pushes forward consistently', () {
      final detroit = getLocation('America/Detroit');
      final localMs = DateTime.utc(2023, 3, 12, 2, 30).millisecondsSinceEpoch;
      final utcMs = detroit.translateToUtc(localMs);
      expect(
        utcMs,
        equals(TZDateTime(detroit, 2023, 3, 12, 2, 30).millisecondsSinceEpoch),
      );
      expect(
        detroit.timeZoneFromLocal(localMs),
        equals(detroit.timeZone(utcMs)),
      );
    });

    test(
      'positive-offset DST spring-forward matches TZDateTime and DST zone',
      () {
        final berlin = getLocation('Europe/Berlin');
        final berlinLocal = DateTime.utc(
          2023,
          3,
          26,
          2,
          30,
        ).millisecondsSinceEpoch;
        final berlinUtc = berlin.translateToUtc(berlinLocal);
        expect(
          berlinUtc,
          equals(TZDateTime(berlin, 2023, 3, 26, 2, 30).millisecondsSinceEpoch),
        );
        expect(
          berlinUtc,
          equals(DateTime.utc(2023, 3, 26, 1, 30).millisecondsSinceEpoch),
        );
        expect(
          berlin.timeZoneFromLocal(berlinLocal).abbreviation,
          equals('CEST'),
        );

        final berlinBoundary = DateTime.utc(
          2023,
          3,
          26,
          2,
        ).millisecondsSinceEpoch;
        expect(
          berlin.translateToUtc(berlinBoundary),
          equals(DateTime.utc(2023, 3, 26, 1).millisecondsSinceEpoch),
        );
        expect(
          berlin.timeZoneFromLocal(berlinBoundary).abbreviation,
          equals('CEST'),
        );

        final london = getLocation('Europe/London');
        final londonLocal = DateTime.utc(
          2023,
          3,
          26,
          1,
          30,
        ).millisecondsSinceEpoch;
        final londonUtc = london.translateToUtc(londonLocal);
        expect(
          londonUtc,
          equals(TZDateTime(london, 2023, 3, 26, 1, 30).millisecondsSinceEpoch),
        );
        expect(
          londonUtc,
          equals(DateTime.utc(2023, 3, 26, 1, 30).millisecondsSinceEpoch),
        );
        expect(
          london.timeZoneFromLocal(londonLocal).abbreviation,
          equals('BST'),
        );
      },
    );

    test(
      'negative-offset DST fall-back resolves consistently with TZDateTime',
      () {
        final detroit = getLocation('America/Detroit');
        final localMs = DateTime.utc(2023, 11, 5, 1, 30).millisecondsSinceEpoch;
        final utcMs = detroit.translateToUtc(localMs);
        expect(
          utcMs,
          equals(
            TZDateTime(detroit, 2023, 11, 5, 1, 30).millisecondsSinceEpoch,
          ),
        );
        expect(detroit.timeZoneFromLocal(localMs).abbreviation, equals('EDT'));
      },
    );

    test('positive-offset DST fall-back resolves to the earlier time', () {
      final berlin = getLocation('Europe/Berlin');
      final localMs = DateTime.utc(2023, 10, 29, 2, 30).millisecondsSinceEpoch;
      expect(
        berlin.translateToUtc(localMs),
        equals(DateTime.utc(2023, 10, 29, 0, 30).millisecondsSinceEpoch),
      );
      expect(berlin.timeZoneFromLocal(localMs).abbreviation, equals('CEST'));
    });

    test('handles closely spaced transitions smaller than the offset', () {
      const z0 = TimeZone(
        Duration(hours: 10),
        isDst: false,
        abbreviation: 'Z0',
      );
      const z1 = TimeZone(
        Duration(hours: 11),
        isDst: false,
        abbreviation: 'Z1',
      );
      const z2 = TimeZone(
        Duration(hours: 12),
        isDst: false,
        abbreviation: 'Z2',
      );
      final loc = Location('test/close', [0, 3600000], [1, 2], [z0, z1, z2]);
      // True UTC = -5h is in z0 (+10h), so local = +5h.
      const localMs = 5 * 3600000;
      expect(loc.translateToUtc(localMs), equals(-5 * 3600000));
      expect(loc.timeZoneFromLocal(localMs), equals(z0));
    });

    test('agree with TZDateTime around every transition', () {
      final mismatches = <String>[];
      for (final location in timeZoneDatabase.locations.values) {
        for (final transition in location.transitionAt) {
          if (transition == minTime) continue;
          final offsets = [
            location.timeZone(transition - 1).offset.inMilliseconds,
            location.timeZone(transition).offset.inMilliseconds,
          ]..sort();
          // The local times which this transition skips or repeats start at
          // first and end before last.
          final first = transition + offsets.first;
          final last = transition + offsets.last;
          for (final localMs in [
            first - 1,
            first,
            (first + last) ~/ 2,
            last - 1,
            last,
          ]) {
            final localTime = DateTime.fromMillisecondsSinceEpoch(
              localMs,
              isUtc: true,
            );
            final expected = TZDateTime(
              location,
              localTime.year,
              localTime.month,
              localTime.day,
              localTime.hour,
              localTime.minute,
              localTime.second,
              localTime.millisecond,
            );
            if (location.translateToUtc(localMs) !=
                    expected.millisecondsSinceEpoch ||
                location.timeZoneFromLocal(localMs) != expected.timeZone) {
              mismatches.add('${location.name} $localTime');
            }
          }
        }
      }
      expect(mismatches.take(10), isEmpty);
    });
  });
}

class _CustomLocation extends Location {
  _CustomLocation(this.zone) : super('test/custom', [], [], []);
  final TimeZone zone;

  @override
  TzInstant lookupTimeZone(int millisecondsSinceEpoch) =>
      TzInstant(zone, minTime, maxTime);
}
