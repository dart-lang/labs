// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:timezone/src/posix_tz.dart';
import 'package:timezone/src/tools.dart';
import 'package:timezone/timezone.dart';
import 'package:timezone/tzdata.dart' as tzdata;

void main() {
  group('PosixTzRule.tryParse', () {
    test('parses fixed-offset rules', () {
      final utc = PosixTzRule.tryParse('UTC0')!;
      expect(utc.hasDst, isFalse);
      expect(utc.standard.abbreviation, 'UTC');
      expect(utc.standard.offset, Duration.zero);
      expect(utc.standard.isDst, isFalse);

      final jst = PosixTzRule.tryParse('JST-9')!;
      expect(jst.hasDst, isFalse);
      expect(jst.standard.abbreviation, 'JST');
      expect(jst.standard.offset, const Duration(hours: 9));

      final quotedNeg = PosixTzRule.tryParse('<-03>3')!;
      expect(quotedNeg.hasDst, isFalse);
      expect(quotedNeg.standard.abbreviation, '-03');
      expect(quotedNeg.standard.offset, const Duration(hours: -3));

      final quotedPos = PosixTzRule.tryParse('<+0530>-5:30')!;
      expect(quotedPos.hasDst, isFalse);
      expect(quotedPos.standard.abbreviation, '+0530');
      expect(quotedPos.standard.offset, const Duration(hours: 5, minutes: 30));
    });

    test('rejects invalid strings', () {
      expect(PosixTzRule.tryParse(''), isNull);
      expect(PosixTzRule.tryParse('AB0'), isNull);
      expect(PosixTzRule.tryParse('EST5EDT'), isNull);
      expect(PosixTzRule.tryParse('EST5EDT,M13.1.0,M11.1.0'), isNull);
      expect(PosixTzRule.tryParse('EST5EDT,M3.2.0,M11.1.0,extra'), isNull);
      expect(PosixTzRule.tryParse('<bad!>0'), isNull);
      expect(PosixTzRule.tryParse(' UTC0'), isNull);
      expect(PosixTzRule.tryParse('UTC0 '), isNull);
    });
  });

  group('PosixTzRule.lookup', () {
    test('northern hemisphere Mm.w.d rule (America/New_York)', () {
      final rule = PosixTzRule.tryParse('EST5EDT,M3.2.0,M11.1.0')!;
      expect(rule.hasDst, isTrue);

      // 2026: 2nd Sunday of March is Mar 8 at 02:00 EST (07:00 UTC).
      // 1st Sunday of November is Nov 1 at 02:00 EDT (06:00 UTC).
      final spring2026 = DateTime.utc(2026, 3, 8, 7).millisecondsSinceEpoch;
      final fall2026 = DateTime.utc(2026, 11, 1, 6).millisecondsSinceEpoch;

      final beforeSpring = rule.lookup(spring2026 - 1);
      expect(beforeSpring.timeZone.abbreviation, 'EST');
      expect(beforeSpring.timeZone.offset, const Duration(hours: -5));
      expect(beforeSpring.timeZone.isDst, isFalse);
      expect(beforeSpring.end, spring2026);

      final atSpring = rule.lookup(spring2026);
      expect(atSpring.timeZone.abbreviation, 'EDT');
      expect(atSpring.timeZone.offset, const Duration(hours: -4));
      expect(atSpring.timeZone.isDst, isTrue);
      expect(atSpring.start, spring2026);
      expect(atSpring.end, fall2026);

      final atFall = rule.lookup(fall2026);
      expect(atFall.timeZone.abbreviation, 'EST');
      expect(atFall.timeZone.offset, const Duration(hours: -5));
      expect(atFall.timeZone.isDst, isFalse);
      expect(atFall.start, fall2026);

      // Post-2038: 2045-03-12 07:00 UTC (2nd Sunday of March 2045).
      final spring2045 = DateTime.utc(2045, 3, 12, 7).millisecondsSinceEpoch;
      expect(
        rule.lookup(spring2045 - 1).timeZone.offset,
        const Duration(hours: -5),
      );
      expect(
        rule.lookup(spring2045).timeZone.offset,
        const Duration(hours: -4),
      );
    });

    test('Europe/Berlin last-Sunday rule with explicit end hour', () {
      final rule = PosixTzRule.tryParse('CET-1CEST,M3.5.0,M10.5.0/3')!;

      // 2026: last Sunday of March is Mar 29 at 01:00 UTC;
      // last Sunday of October is Oct 25 at 01:00 UTC.
      final spring = DateTime.utc(2026, 3, 29, 1).millisecondsSinceEpoch;
      final fall = DateTime.utc(2026, 10, 25, 1).millisecondsSinceEpoch;

      expect(rule.lookup(spring - 1).timeZone.abbreviation, 'CET');
      expect(rule.lookup(spring).timeZone.abbreviation, 'CEST');
      expect(rule.lookup(fall - 1).timeZone.abbreviation, 'CEST');
      expect(rule.lookup(fall).timeZone.abbreviation, 'CET');
    });

    test('southern hemisphere rule (Australia/Sydney)', () {
      final rule = PosixTzRule.tryParse('AEST-10AEDT,M10.1.0,M4.1.0/3')!;

      // 2026: 1st Sunday of April is Apr 5 at 03:00 AEDT (Apr 4 16:00 UTC).
      // 1st Sunday of October is Oct 4 at 02:00 AEST (Oct 3 16:00 UTC).
      final fall = DateTime.utc(2026, 4, 4, 16).millisecondsSinceEpoch;
      final spring = DateTime.utc(2026, 10, 3, 16).millisecondsSinceEpoch;

      // January is summer (AEDT, +11).
      final jan = rule.lookup(DateTime.utc(2026, 1, 15).millisecondsSinceEpoch);
      expect(jan.timeZone.abbreviation, 'AEDT');
      expect(jan.timeZone.offset, const Duration(hours: 11));
      expect(jan.timeZone.isDst, isTrue);
      expect(jan.end, fall);

      // July is winter (AEST, +10).
      final jul = rule.lookup(DateTime.utc(2026, 7, 15).millisecondsSinceEpoch);
      expect(jul.timeZone.abbreviation, 'AEST');
      expect(jul.timeZone.offset, const Duration(hours: 10));
      expect(jul.timeZone.isDst, isFalse);
      expect(jul.start, fall);
      expect(jul.end, spring);

      // December is summer again (AEDT, +11).
      final dec = rule.lookup(
        DateTime.utc(2026, 12, 15).millisecondsSinceEpoch,
      );
      expect(dec.timeZone.abbreviation, 'AEDT');
      expect(dec.timeZone.offset, const Duration(hours: 11));
      expect(dec.start, spring);
    });

    test('sub-hour offset and explicit DST offset (Australia/Lord_Howe)', () {
      final rule = PosixTzRule.tryParse(
        '<+1030>-10:30<+11>-11,M10.1.0,M4.1.0',
      )!;
      final winter = rule.lookup(
        DateTime.utc(2026, 7, 1).millisecondsSinceEpoch,
      );
      expect(winter.timeZone.offset, const Duration(hours: 10, minutes: 30));
      expect(winter.timeZone.abbreviation, '+1030');

      final summer = rule.lookup(
        DateTime.utc(2026, 1, 1).millisecondsSinceEpoch,
      );
      expect(summer.timeZone.offset, const Duration(hours: 11));
      expect(summer.timeZone.abbreviation, '+11');
    });

    test('negative DST rule (Europe/Dublin)', () {
      final rule = PosixTzRule.tryParse('IST-1GMT0,M10.5.0,M3.5.0/1')!;

      // Summer 2026: IST (+1).
      expect(
        rule
            .lookup(DateTime.utc(2026, 7, 1).millisecondsSinceEpoch)
            .timeZone
            .offset,
        const Duration(hours: 1),
      );
      // Winter 2026: GMT (0).
      expect(
        rule
            .lookup(DateTime.utc(2026, 1, 15).millisecondsSinceEpoch)
            .timeZone
            .offset,
        Duration.zero,
      );
    });

    test('extended transition times (< 0 and >= 24 hours)', () {
      // Asia/Jerusalem: 4th Thursday of March at 26:00 (= Friday 02:00 IST =
      // Friday 00:00 UTC). In 2026, 4th Thursday of March is Mar 26, so
      // transition is Mar 27 00:00 UTC.
      final jerusalem = PosixTzRule.tryParse('IST-2IDT,M3.4.4/26,M10.5.0')!;
      final spring = DateTime.utc(2026, 3, 27, 0).millisecondsSinceEpoch;
      expect(
        jerusalem.lookup(spring - 1).timeZone.offset,
        const Duration(hours: 2),
      );
      expect(
        jerusalem.lookup(spring).timeZone.offset,
        const Duration(hours: 3),
      );

      // America/Nuuk: last Sunday of March at -2:00 (-03) = Saturday 22:00
      // local = Sunday 01:00 UTC.
      final nuuk = PosixTzRule.tryParse('<-03>3<-02>,M3.5.0/-2,M10.5.0/-1')!;
      final nuukSpring = DateTime.utc(2026, 3, 29, 1).millisecondsSinceEpoch;
      expect(
        nuuk.lookup(nuukSpring - 1).timeZone.offset,
        const Duration(hours: -3),
      );
      expect(
        nuuk.lookup(nuukSpring).timeZone.offset,
        const Duration(hours: -2),
      );
    });

    test('Jn and zero-based n Julian day rules across leap years', () {
      // J60 is always March 1 (leap or non-leap).
      final jRule = PosixTzRule.tryParse('STD0DST,J60/0,J300/0')!;
      final mar1Leap = DateTime.utc(2024, 3, 1, 0).millisecondsSinceEpoch;
      final mar1NonLeap = DateTime.utc(2025, 3, 1, 0).millisecondsSinceEpoch;
      expect(jRule.lookup(mar1Leap - 1).timeZone.isDst, isFalse);
      expect(jRule.lookup(mar1Leap).timeZone.isDst, isTrue);
      expect(jRule.lookup(mar1NonLeap - 1).timeZone.isDst, isFalse);
      expect(jRule.lookup(mar1NonLeap).timeZone.isDst, isTrue);

      // 59 (zero-based) is Feb 29 in leap year 2024, Mar 1 in non-leap 2025.
      final nRule = PosixTzRule.tryParse('STD0DST,59/0,300/0')!;
      final feb29Leap = DateTime.utc(2024, 2, 29, 0).millisecondsSinceEpoch;
      expect(nRule.lookup(feb29Leap - 1).timeZone.isDst, isFalse);
      expect(nRule.lookup(feb29Leap).timeZone.isDst, isTrue);
      expect(nRule.lookup(mar1NonLeap - 1).timeZone.isDst, isFalse);
      expect(nRule.lookup(mar1NonLeap).timeZone.isDst, isTrue);
    });
  });

  group('Slim TZif integration', () {
    test(
      'evaluates footer rules beyond the last explicit transition',
      testOn: 'vm',
      () {
        final bytes = _buildSlimTzif(
          lastTransitionSec:
              DateTime.utc(2007, 11, 4, 6).millisecondsSinceEpoch ~/ 1000,
          offsetSec: -5 * 3600,
          abbreviation: 'EST',
          footer: 'EST5EDT,M3.2.0,M11.1.0',
        );
        final parsed = tzdata.Location.fromBytes('America/New_York', bytes);
        expect(parsed.footer, 'EST5EDT,M3.2.0,M11.1.0');

        final location = tzfileLocationToNativeLocation(parsed);
        expect(location.runtimeType, Location);

        final summer2026 = DateTime.utc(2026, 7, 1, 12).millisecondsSinceEpoch;
        final winter2026 = DateTime.utc(2026, 1, 15, 12).millisecondsSinceEpoch;
        expect(location.timeZone(summer2026).offset, const Duration(hours: -4));
        expect(location.timeZone(summer2026).isDst, isTrue);
        expect(location.timeZone(winter2026).offset, const Duration(hours: -5));
        expect(location.timeZone(winter2026).isDst, isFalse);

        // Verify translateToUtc and timeZoneFromLocal round-trip cleanly.
        final localSummer = TZDateTime(location, 2026, 7, 1, 8, 0);
        expect(localSummer.toUtc(), DateTime.utc(2026, 7, 1, 12, 0));
        final localWinter = TZDateTime(location, 2026, 1, 15, 7, 0);
        expect(localWinter.toUtc(), DateTime.utc(2026, 1, 15, 12, 0));
      },
    );

    test('ignores a footer that is not a POSIX TZ string', testOn: 'vm', () {
      final lastTransition = DateTime.utc(2007, 11, 4, 6);
      final bytes = _buildSlimTzif(
        lastTransitionSec: lastTransition.millisecondsSinceEpoch ~/ 1000,
        offsetSec: -5 * 3600,
        abbreviation: 'EST',
        footer: 'EST5EDT,M13.2.0,M11.1.0',
      );
      final location = tzfileLocationToNativeLocation(
        tzdata.Location.fromBytes('America/New_York', bytes),
      );

      final summer2026 = DateTime.utc(2026, 7, 1, 12).millisecondsSinceEpoch;
      final instant = location.lookupTimeZone(summer2026);
      expect(instant.timeZone.offset, const Duration(hours: -5));
      expect(instant.start, lastTransition.millisecondsSinceEpoch);
      expect(instant.end, maxTime);
    });
  });

  test('handles extreme extended-hour rules across year boundaries', () {
    final rule = PosixTzRule.tryParse('STD0DST-1,J365/167,J365/166')!;
    // In a non-leap year, J365/166 (DST +1) is Jan 6 21:00 UTC of the next year
    // and J365/167 (STD +0) is Jan 6 23:00 UTC of the next year. So 2040-01-02
    // falls inside the DST interval that started from 2038's rule on
    // 2039-01-06 23:00 UTC and ends on 2040-01-06 21:00 UTC.
    final jan2 = DateTime.utc(2040, 1, 2).millisecondsSinceEpoch;
    final instant = rule.lookup(jan2);
    expect(instant.timeZone.abbreviation, 'DST');
    expect(instant.start, DateTime.utc(2039, 1, 6, 23).millisecondsSinceEpoch);
    expect(instant.end, DateTime.utc(2040, 1, 6, 21).millisecondsSinceEpoch);

    final jan6 = DateTime.utc(2040, 1, 6, 22).millisecondsSinceEpoch;
    final stdInstant = rule.lookup(jan6);
    expect(stdInstant.timeZone.abbreviation, 'STD');
    expect(
      stdInstant.start,
      DateTime.utc(2040, 1, 6, 21).millisecondsSinceEpoch,
    );
    expect(stdInstant.end, DateTime.utc(2040, 1, 6, 23).millisecondsSinceEpoch);
  });

  test('finds the next transition among those of two years later', () {
    // DST runs from Dec 25 01:00 UTC to Dec 27 19:00 UTC of the year before
    // the rule's year. On 2039-12-30 the previous transition is from the rule
    // for 2040 and the next one from the rule for 2041.
    final rule = PosixTzRule.tryParse('STD0DST-1,0/-167,J1/-100')!;
    final dec30 = DateTime.utc(2039, 12, 30).millisecondsSinceEpoch;
    final instant = rule.lookup(dec30);
    expect(instant.timeZone.abbreviation, 'STD');
    expect(
      instant.start,
      DateTime.utc(2039, 12, 27, 19).millisecondsSinceEpoch,
    );
    expect(instant.end, DateTime.utc(2040, 12, 25, 1).millisecondsSinceEpoch);
  });

  test('evaluates rules at the limits of the time range', () {
    final rule = PosixTzRule.tryParse('EST5EDT,M3.2.0,M11.1.0')!;
    final first = rule.lookup(minTime);
    expect(first.timeZone.abbreviation, 'EDT');
    expect(first.start, minTime);

    final last = rule.lookup(maxTime);
    expect(last.timeZone.abbreviation, 'EDT');
    expect(last.end, maxTime);
  });

  test('does not start an interval before afterMs', () {
    final rule = PosixTzRule.tryParse('EST5EDT,M3.2.0,M11.1.0')!;
    final spring = DateTime.utc(2026, 3, 8, 7).millisecondsSinceEpoch;
    final may = DateTime.utc(2026, 5).millisecondsSinceEpoch;
    final july = DateTime.utc(2026, 7).millisecondsSinceEpoch;
    expect(rule.lookup(july, afterMs: may).start, may);
    expect(rule.lookup(july, afterMs: spring - 1).start, spring);

    final fixed = PosixTzRule.tryParse('JST-9')!;
    expect(fixed.lookup(july, afterMs: may).start, may);
  });

  test('handles permanent DST tie-breaking and hh:mm:ss offsets', () {
    final perm = PosixTzRule.tryParse('STD0DST-1,0/0,J365/25')!;
    final mid = DateTime.utc(2040, 6, 15).millisecondsSinceEpoch;
    expect(perm.lookup(mid).timeZone.isDst, isTrue);

    final hms = PosixTzRule.tryParse('LMT-01:23:45')!;
    expect(
      hms.lookup(0).timeZone.offset,
      const Duration(hours: 1, minutes: 23, seconds: 45),
    );
  });
}

Uint8List _buildSlimTzif({
  required int lastTransitionSec,
  required int offsetSec,
  required String abbreviation,
  required String footer,
}) {
  final abbrBytes = [...abbreviation.codeUnits, 0];

  Uint8List makeHeader(int version) {
    final h = Uint8List(44);
    final bd = ByteData.sublistView(h);
    bd.setUint32(0, 0x545a6966);
    h[4] = version;
    bd.setInt32(20, 0); // isutcnt
    bd.setInt32(24, 0); // isstdcnt
    bd.setInt32(28, 0); // leapcnt
    bd.setInt32(32, 1); // timecnt
    bd.setInt32(36, 1); // typecnt
    bd.setInt32(40, abbrBytes.length); // charcnt
    return h;
  }

  Uint8List makeBody({required bool extended}) {
    final timeLen = extended ? 8 : 4;
    final b = Uint8List(timeLen + 1 + 6 + abbrBytes.length);
    final bd = ByteData.sublistView(b);
    if (extended) {
      bd.setInt64(0, lastTransitionSec);
    } else {
      bd.setInt32(0, lastTransitionSec);
    }
    b[timeLen] = 0;
    final typeOff = timeLen + 1;
    bd.setInt32(typeOff, offsetSec);
    b[typeOff + 4] = 0;
    b[typeOff + 5] = 0;
    b.setRange(typeOff + 6, typeOff + 6 + abbrBytes.length, abbrBytes);
    return b;
  }

  final builder = BytesBuilder()
    ..add(makeHeader(50))
    ..add(makeBody(extended: false))
    ..add(makeHeader(50))
    ..add(makeBody(extended: true))
    ..addByte(0x0a)
    ..add(footer.codeUnits)
    ..addByte(0x0a);
  return builder.takeBytes();
}
