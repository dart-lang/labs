// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:test/test.dart';
import 'package:timezone/data/latest.dart';
import 'package:timezone/timezone.dart';

Future<void> main() async {
  initializeTimeZones();
  final detroit = getLocation('America/Detroit');
  final la = getLocation('America/Los_Angeles');
  final newYork = getLocation('America/New_York');

  group('Constructors', () {
    test('Default', () {
      final t = TZDateTime(la, 2010, 1, 2, 3, 4, 5, 6);
      expect(t.toString(), equals('2010-01-02 03:04:05.006-0800'));
    });

    test('Default with microseconds', () {
      final t = TZDateTime(la, 2010, 1, 2, 3, 4, 5, 6, 7);
      expect(t.toString(), equals('2010-01-02 03:04:05.006007-0800'));
    }, testOn: '!js');

    test('Default, only year argument', () {
      final t = TZDateTime(la, 2010);
      expect(t.toString(), equals('2010-01-01 00:00:00.000-0800'));
    });

    test('from DateTime', () {
      final utcTime = DateTime.utc(2010, 1, 2, 3, 4, 5, 6);
      final t = TZDateTime.from(utcTime, newYork);
      expect(t.toString(), equals('2010-01-01 22:04:05.006-0500'));
    });

    test('from DateTime with microseconds', () {
      final utcTime = DateTime.utc(2010, 1, 2, 3, 4, 5, 6, 7);
      final t = TZDateTime.from(utcTime, newYork);
      expect(t.toString(), equals('2010-01-01 22:04:05.006007-0500'));
    }, testOn: '!js');

    test('from local DateTime', () {
      final localTime = DateTime(2010, 1, 2, 3, 4, 5, 6);
      final newYorkTime = TZDateTime.from(localTime, newYork);
      // New York time should be 5 hours behind UTC.
      expect(
        newYorkTime.hour,
        equals(localTime.toUtc().subtract(const Duration(hours: 5)).hour),
      );
    });

    test('from TZDateTime', () {
      final laTime = TZDateTime(la, 2010, 1, 2, 3, 4, 5, 6);
      final t = TZDateTime.from(laTime, newYork);
      expect(t.toString(), equals('2010-01-02 06:04:05.006-0500'));
    });

    test('from TZDateTime with microseconds', () {
      final laTime = TZDateTime(la, 2010, 1, 2, 3, 4, 5, 6, 7);
      final t = TZDateTime.from(laTime, newYork);
      expect(t.toString(), equals('2010-01-02 06:04:05.006007-0500'));
    }, testOn: '!js');

    test('fromMilliseconds', () {
      final t = TZDateTime.fromMillisecondsSinceEpoch(newYork, 1262430245006);
      expect(t.toString(), equals('2010-01-02 06:04:05.006-0500'));
    });

    test('fromMicroseconds', () {
      final t = TZDateTime.fromMicrosecondsSinceEpoch(
        newYork,
        1262430245006007,
      );
      expect(t.toString(), equals('2010-01-02 06:04:05.006007-0500'));
    }, testOn: '!js');

    test('utc', () {
      final t = TZDateTime.utc(2010, 1, 2, 3, 4, 5, 6);
      expect(t.toString(), equals('2010-01-02 03:04:05.006Z'));
    });

    test('utc with microseconds', () {
      final t = TZDateTime.utc(2010, 1, 2, 3, 4, 5, 6, 7);
      expect(t.toString(), equals('2010-01-02 03:04:05.006007Z'));
    }, testOn: '!js');

    test('isUtc holds for equal non-identical Location', () {
      final etcUtc = getLocation('Etc/UTC');
      expect(identical(etcUtc, UTC), isFalse);
      final t = TZDateTime(etcUtc, 2024, 1, 1);
      expect(t.isUtc, isTrue);
      expect(t.toIso8601String(), equals('2024-01-01T00:00:00.000Z'));
    });

    test('isLocal holds for equal non-identical Location', () {
      final etcUtc = getLocation('Etc/UTC');
      expect(identical(etcUtc, UTC), isFalse);
      expect(TZDateTime(etcUtc, 2024, 1, 1).isLocal, isTrue);

      final detroitCopy = Location(
        detroit.name,
        detroit.transitionAt,
        detroit.transitionZone,
        detroit.zones,
      );
      expect(identical(detroitCopy, detroit), isFalse);
      setLocalLocation(detroit);
      try {
        final localTime = TZDateTime(detroitCopy, 2024, 1, 1);
        expect(localTime.isLocal, isTrue);
      } finally {
        setLocalLocation(UTC);
      }
    });
  });

  group('parse', () {
    test('without UTC offset uses the given location', () {
      final t1 = TZDateTime.parse(la, '2010-01-02 03:04:05.006007');
      expect(t1.toString(), equals('2010-01-02 03:04:05.006007-0800'));
      final t2 = TZDateTime.parse(newYork, '20100102T030405');
      expect(t2.toString(), equals('2010-01-02 03:04:05.000-0500'));
      final t3 = TZDateTime.parse(la, '2010-01-02 03:04:05,006007');
      expect(t3.toString(), equals('2010-01-02 03:04:05.006007-0800'));
      final t4 = TZDateTime.parse(newYork, '2010-01-02T14');
      expect(t4.toString(), equals('2010-01-02 14:00:00.000-0500'));
    });

    test('without UTC offset, date only', () {
      final t1 = TZDateTime.parse(la, '2010-01-02');
      expect(t1.toString(), equals('2010-01-02 00:00:00.000-0800'));
      final t2 = TZDateTime.parse(la, '20100102');
      expect(t2.toString(), equals('2010-01-02 00:00:00.000-0800'));
      final t3 = TZDateTime.parse(UTC, '2010-01-02');
      expect(t3.isUtc, isTrue);
      expect(t3.toString(), equals('2010-01-02 00:00:00.000Z'));
    });

    test('without UTC offset, in a DST gap of the location', () {
      final t = TZDateTime.parse(newYork, '2010-03-14 02:30');
      expect(
        t.toString(),
        equals(TZDateTime(newYork, 2010, 3, 14, 2, 30).toString()),
      );
    });

    test('without UTC offset, in a DST gap of another time zone', () {
      // Europe/Berlin skips 02:30 on 2026-03-29, New York does not.
      final t = TZDateTime.parse(newYork, '2026-03-29 02:30');
      expect(t.toString(), equals('2026-03-29 02:30:00.000-0400'));
    });

    test('without UTC offset, in an ambiguous fall-back hour', () {
      final t = TZDateTime.parse(newYork, '2023-11-05 01:30:00');
      expect(
        t.toString(),
        equals(TZDateTime(newYork, 2023, 11, 5, 1, 30).toString()),
      );
    });

    test('with explicit UTC offset converts to location', () {
      final t1 = TZDateTime.parse(la, '2010-01-02T03:04:05Z');
      expect(t1.toString(), equals('2010-01-01 19:04:05.000-0800'));
      final t2 = TZDateTime.parse(newYork, '2002-02-27T14:00:00-0500');
      expect(t2.toString(), equals('2002-02-27 14:00:00.000-0500'));
      final t3 = TZDateTime.parse(la, '2010-01-02 03:04:05 z');
      expect(t3.toString(), equals('2010-01-01 19:04:05.000-0800'));
      final t4 = TZDateTime.parse(newYork, '2012-02-27T14+02:00');
      expect(t4.toString(), equals('2012-02-27 07:00:00.000-0500'));
      final t5 = TZDateTime.parse(newYork, '2012-02-27T14+02');
      expect(t5.toString(), equals('2012-02-27 07:00:00.000-0500'));
    });

    test('without UTC offset supports signed years and DateTime bounds', () {
      final signedNeg = TZDateTime.parse(UTC, '-123450101 00:00:00');
      expect(signedNeg.year, equals(-12345));
      final signedPos = TZDateTime.parse(UTC, '+20120227');
      expect(signedPos.toString(), equals('2012-02-27 00:00:00.000Z'));

      // One day inside the DateTime range, so that the string is also in
      // range in the time zone of the host.
      const day = 24 * 60 * 60 * 1000;
      final nearMax = TZDateTime.parse(UTC, '+275760-09-12 00:00:00');
      expect(nearMax.millisecondsSinceEpoch, equals(maxTime - day));
      final nearMin = TZDateTime.parse(UTC, '-271821-04-21 00:00:00');
      expect(nearMin.millisecondsSinceEpoch, equals(minTime + day));
    });

    test('invalid or out-of-range string throws FormatException', () {
      expect(() => TZDateTime.parse(la, '2010-01-02X'), throwsFormatException);
      expect(
        () => TZDateTime.parse(la, '2010-01-02 03:04:05 '),
        throwsFormatException,
      );
      expect(
        () => TZDateTime.parse(UTC, '+275760-09-13 01:00:00'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.source,
            'source',
            '+275760-09-13 01:00:00',
          ),
        ),
      );
      expect(
        () => TZDateTime.parse(newYork, '+275760-09-14 00:00:00'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.source,
            'source',
            '+275760-09-14 00:00:00',
          ),
        ),
      );
    });
  });

  group('Offsets', () {
    group('UTC to America/Detroit', () {
      group('Simple translations', () {
        final u1 = DateTime.utc(1975, 1, 1, 5);
        final x1 = TZDateTime.from(u1, detroit);

        test('$u1 => 1975-01-01 00:00:00.000-0500', () {
          expect(x1.toString(), equals('1975-01-01 00:00:00.000-0500'));
        });

        final u2 = u1.subtract(const Duration(milliseconds: 1));
        final x2 = TZDateTime.from(u2, detroit);

        test('$u2 => 1974-12-31 23:59:59.999-0500', () {
          expect(x2.toString(), equals('1974-12-31 23:59:59.999-0500'));
        });

        final u3 = u1.add(const Duration(milliseconds: 1));
        final x3 = TZDateTime.from(u3, detroit);

        test('$u3 => 1975-01-01 00:00:00.001-0500', () {
          expect(x3.toString(), equals('1975-01-01 00:00:00.001-0500'));
        });
      });

      group('EWT/EPT boundaries', () {
        final u1 = DateTime.utc(1945, 09, 30, 6);
        final x1 = TZDateTime.from(u1, detroit);

        test('$u1 => 1945-09-30 01:00:00.000-0500', () {
          expect(x1.toString(), '1945-09-30 01:00:00.000-0500');
        });

        final u2 = u1.subtract(const Duration(milliseconds: 1));
        final x2 = TZDateTime.from(u2, detroit);

        test('$u2 => 1945-09-30 01:59:59.999-0400', () {
          expect(x2.toString(), equals('1945-09-30 01:59:59.999-0400'));
        });

        final u3 = u1.add(const Duration(milliseconds: 1));
        final x3 = TZDateTime.from(u3, detroit);

        test('$u3 => 1945-09-30 01:00:00.001-0500', () {
          expect(x3.toString(), equals('1945-09-30 01:00:00.001-0500'));
        });
      });
    });

    group('America/Detroit to UTC', () {
      group('EWT/EPT boundaries', () {
        final x1 = TZDateTime(detroit, 1945, 9, 30, 1);
        final u1 = DateTime.fromMillisecondsSinceEpoch(
          x1.millisecondsSinceEpoch,
          isUtc: true,
        );

        test('$x1 => 1945-09-30 05:00:00.000Z', () {
          expect(u1.toString(), '1945-09-30 05:00:00.000Z');
        });

        final x2 = x1.subtract(const Duration(milliseconds: 1));
        final u2 = DateTime.fromMillisecondsSinceEpoch(
          x2.millisecondsSinceEpoch,
          isUtc: true,
        );

        test('$x2 => 1945-09-30 04:59:59.999Z', () {
          expect(u2.toString(), equals('1945-09-30 04:59:59.999Z'));
        });

        final x3 = x1.add(const Duration(milliseconds: 1));
        final u3 = DateTime.fromMillisecondsSinceEpoch(
          x3.millisecondsSinceEpoch,
          isUtc: true,
        );

        test('$x3 => 1945-09-30 05:00:00.001Z', () {
          expect(u3.toString(), equals('1945-09-30 05:00:00.001Z'));
        });

        final x4 = x1.add(const Duration(hours: 1));
        final u4 = DateTime.fromMillisecondsSinceEpoch(
          x4.millisecondsSinceEpoch,
          isUtc: true,
        );

        test('$x4 => 1945-09-30 06:00:00.000Z', () {
          expect(u4.toString(), equals('1945-09-30 06:00:00.000Z'));
        });

        final x5 = x2.add(const Duration(hours: 1));
        final u5 = DateTime.fromMillisecondsSinceEpoch(
          x5.millisecondsSinceEpoch,
          isUtc: true,
        );

        test('$x5 => 1945-09-30 05:59:59.999Z', () {
          expect(u5.toString(), equals('1945-09-30 05:59:59.999Z'));
        });
      });
    });

    group('America/Detroit DST (negative offset)', () {
      // https://www.timeanddate.com/time/change/usa/detroit?year=2023
      group('EST/EDT transition', () {
        test('2 months before transition', () {
          final datetime = TZDateTime(detroit, 2023, 1, 12, 4);
          expect(datetime.toString(), '2023-01-12 04:00:00.000-0500');
        });

        test('1 hour before transition', () {
          final datetime = TZDateTime(detroit, 2023, 3, 12, 1);
          expect(datetime.toString(), '2023-03-12 01:00:00.000-0500');
        });

        test('lower transition', () {
          final datetime = TZDateTime(detroit, 2023, 3, 12, 2);
          expect(datetime.toString(), '2023-03-12 03:00:00.000-0400');
        });

        test('upper transition', () {
          final datetime = TZDateTime(detroit, 2023, 3, 12, 3);
          expect(datetime.toString(), '2023-03-12 03:00:00.000-0400');
        });

        test('1 hour after transition', () {
          final datetime = TZDateTime(detroit, 2023, 3, 12, 4);
          expect(datetime.toString(), '2023-03-12 04:00:00.000-0400');
        });

        test('2 months after transition', () {
          final datetime = TZDateTime(detroit, 2023, 5, 12, 4);
          expect(datetime.toString(), '2023-05-12 04:00:00.000-0400');
        });
      });

      group('EDT/EST transition', () {
        test('2 months before transition', () {
          final datetime = TZDateTime(detroit, 2023, 9, 5, 1);
          expect(datetime.toString(), '2023-09-05 01:00:00.000-0400');
        });

        test('1 hour before transition', () {
          final datetime = TZDateTime(detroit, 2023, 11, 5);
          expect(datetime.toString(), '2023-11-05 00:00:00.000-0400');
        });

        test('lower transition', () {
          final datetime = TZDateTime(detroit, 2023, 11, 5, 1);
          expect(datetime.toString(), '2023-11-05 01:00:00.000-0400');
        });

        test('upper transition', () {
          final datetime = TZDateTime(detroit, 2023, 11, 5, 2);
          expect(datetime.toString(), '2023-11-05 02:00:00.000-0500');
        });

        test('1 hour after transition', () {
          final datetime = TZDateTime(detroit, 2023, 11, 5, 3);
          expect(datetime.toString(), '2023-11-05 03:00:00.000-0500');
        });

        test('2 months after transition', () {
          final datetime = TZDateTime(detroit, 2024, 1, 5, 2);
          expect(datetime.toString(), '2024-01-05 02:00:00.000-0500');
        });
      });
    });

    group('Europe/Berlin DST (positive offset)', () {
      // https://www.timeanddate.com/time/change/germany/berlin?year=2023
      final berlin = getLocation('Europe/Berlin');

      group('EST/EDT transition', () {
        test('2 months before transition', () {
          final datetime = TZDateTime(berlin, 2023, 1, 26, 2);
          expect(datetime.toString(), '2023-01-26 02:00:00.000+0100');
        });

        test('1 hour before transition', () {
          final datetime = TZDateTime(berlin, 2023, 3, 26, 1);
          expect(datetime.toString(), '2023-03-26 01:00:00.000+0100');
        });

        test('lower transition', () {
          final datetime = TZDateTime(berlin, 2023, 3, 26, 2);
          expect(datetime.toString(), '2023-03-26 03:00:00.000+0200');
        });

        test('upper transition', () {
          final datetime = TZDateTime(berlin, 2023, 3, 26, 3);
          expect(datetime.toString(), '2023-03-26 03:00:00.000+0200');
        });

        test('1 hour after transition', () {
          final datetime = TZDateTime(berlin, 2023, 3, 26, 4);
          expect(datetime.toString(), '2023-03-26 04:00:00.000+0200');
        });

        test('2 months after transition', () {
          final datetime = TZDateTime(berlin, 2023, 5, 26, 3);
          expect(datetime.toString(), '2023-05-26 03:00:00.000+0200');
        });
      });

      group('EDT/EST transition', () {
        test('2 months before transition', () {
          final datetime = TZDateTime(berlin, 2023, 8, 29, 2);
          expect(datetime.toString(), '2023-08-29 02:00:00.000+0200');
        });

        test('1 hour before transition', () {
          final datetime = TZDateTime(berlin, 2023, 10, 29, 1);
          expect(datetime.toString(), '2023-10-29 01:00:00.000+0200');
        });

        test('lower transition', () {
          final datetime = TZDateTime(berlin, 2023, 10, 29, 2);
          expect(datetime.toString(), '2023-10-29 02:00:00.000+0100');
        });

        test('upper transition', () {
          final datetime = TZDateTime(berlin, 2023, 10, 29, 3);
          expect(datetime.toString(), '2023-10-29 03:00:00.000+0100');
        });

        test('1 hour after transition', () {
          final datetime = TZDateTime(berlin, 2023, 10, 29, 4);
          expect(datetime.toString(), '2023-10-29 04:00:00.000+0100');
        });

        test('2 months after transition', () {
          final datetime = TZDateTime(berlin, 2024, 1, 29, 3);
          expect(datetime.toString(), '2024-01-29 03:00:00.000+0100');
        });
      });
    });
  });

  group('Timezones', () {
    test('getLocation throws $LocationNotFoundException for unrecognized '
        'timezone', () {
      expect(
        () => getLocation('non-existent-location'),
        throwsA(const TypeMatcher<LocationNotFoundException>()),
      );
    });
  });
}
