// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'location.dart';

const int _msPerSecond = 1000;
const int _secondsPerDay = 86400;
const int _defaultTransitionTimeSeconds = 2 * 3600;

/// A parsed RFC 9636 Section 3.3.1 (POSIX TZ) time zone rule.
///
/// TZif version 2, 3, and 4 files append a newline-delimited POSIX TZ string
/// after the binary transition table to describe recurring DST rules beyond
/// the last explicit transition timestamp.
final class PosixTzRule {
  final TimeZone standard;
  final TimeZone? daylight;
  final _DstRule? _startRule;
  final _DstRule? _endRule;

  const PosixTzRule._({
    required this.standard,
    this.daylight,
    _DstRule? startRule,
    _DstRule? endRule,
  }) : _startRule = startRule,
       _endRule = endRule;

  /// Whether this rule alternates between standard and daylight saving time.
  bool get hasDst => daylight != null && _startRule != null && _endRule != null;

  /// Parses a POSIX TZ string, returning `null` if the string is empty or
  /// malformed.
  static PosixTzRule? tryParse(String input) {
    final s = input.trim();
    if (s.isEmpty) return null;

    final parser = _PosixTzParser(s);
    final stdName = parser.readAbbreviation();
    if (stdName == null) return null;

    final stdOffsetWest = parser.readOffset(allowExtendedHours: false);
    if (stdOffsetWest == null) return null;

    final standard = TimeZone(
      Duration(seconds: -stdOffsetWest),
      isDst: false,
      abbreviation: stdName,
    );

    if (parser.isAtEnd) {
      return PosixTzRule._(standard: standard);
    }

    final dstName = parser.readAbbreviation();
    if (dstName == null) return null;

    final int dstOffsetEast;
    if (!parser.isAtEnd && parser.peek() != ',') {
      final dstOffsetWest = parser.readOffset(allowExtendedHours: false);
      if (dstOffsetWest == null) return null;
      dstOffsetEast = -dstOffsetWest;
    } else {
      // Per POSIX / RFC 9636, omitted DST offset defaults to 1 hour ahead of
      // standard time.
      dstOffsetEast = -stdOffsetWest + 3600;
    }

    final daylight = TimeZone(
      Duration(seconds: dstOffsetEast),
      isDst: true,
      abbreviation: dstName,
    );

    if (parser.isAtEnd) {
      // A DST name without explicit transition dates is not valid for
      // predictable RFC 9636 evaluation.
      return null;
    }

    if (!parser.consumeChar(',')) return null;
    final startRule = parser.readDstRule();
    if (startRule == null) return null;

    if (!parser.consumeChar(',')) return null;
    final endRule = parser.readDstRule();
    if (endRule == null) return null;

    if (!parser.isAtEnd) return null;

    return PosixTzRule._(
      standard: standard,
      daylight: daylight,
      startRule: startRule,
      endRule: endRule,
    );
  }

  /// Resolves the [TzInstant] active at [millisecondsSinceEpoch] UTC.
  ///
  /// When [afterMs] is supplied (the last explicit TZif transition), the
  /// returned interval's `start` is clamped so it never precedes [afterMs].
  TzInstant lookup(int millisecondsSinceEpoch, {int? afterMs}) {
    final minStart = afterMs ?? minTime;
    if (!hasDst) {
      return TzInstant(standard, minStart, maxTime);
    }

    final dst = daylight!;
    final start = _startRule!;
    final end = _endRule!;
    final stdOffsetSec = standard.offset.inSeconds;
    final dstOffsetSec = dst.offset.inSeconds;

    final days = _floorDiv(millisecondsSinceEpoch, _secondsPerDay * 1000);
    final year = _civilYearFromDays(days);

    // Evaluate transitions for year - 1, year, and year + 1 so both northern
    // and southern hemisphere rules as well as transition times outside
    // [00:00, 24:00) always bracket [millisecondsSinceEpoch].
    final transitions = <({int atMs, TimeZone zone, bool isStart})>[];
    for (var y = year - 1; y <= year + 1; y++) {
      final startSec = start.transitionUtcSeconds(y, stdOffsetSec);
      final endSec = end.transitionUtcSeconds(y, dstOffsetSec);
      transitions.add((
        atMs: startSec * _msPerSecond,
        zone: dst,
        isStart: true,
      ));
      transitions.add((
        atMs: endSec * _msPerSecond,
        zone: standard,
        isStart: false,
      ));
    }

    // Sort by timestamp; on ties (e.g. permanent-DST rules where end(Y) equals
    // start(Y + 1)), order DST start after DST end so the active start wins.
    transitions.sort((a, b) {
      final cmp = a.atMs.compareTo(b.atMs);
      if (cmp != 0) return cmp;
      if (a.isStart == b.isStart) return 0;
      return a.isStart ? 1 : -1;
    });

    var activeIndex = -1;
    for (var i = 0; i < transitions.length; i++) {
      if (transitions[i].atMs <= millisecondsSinceEpoch) {
        activeIndex = i;
      } else {
        break;
      }
    }

    if (activeIndex == -1) {
      final first = transitions.first;
      final zone = first.isStart ? standard : dst;
      final intervalEnd = first.atMs.clamp(minStart, maxTime);
      return TzInstant(zone, minStart, intervalEnd);
    }

    final current = transitions[activeIndex];
    final rawStart = current.atMs;
    final intervalStart = rawStart < minStart ? minStart : rawStart;

    var intervalEnd = maxTime;
    for (var i = activeIndex + 1; i < transitions.length; i++) {
      if (transitions[i].atMs > current.atMs) {
        intervalEnd = transitions[i].atMs > maxTime
            ? maxTime
            : transitions[i].atMs;
        break;
      }
    }

    return TzInstant(current.zone, intervalStart, intervalEnd);
  }
}

sealed class _DstRule {
  final int timeSeconds;

  const _DstRule(this.timeSeconds);

  int dayInYear(int year);

  int transitionUtcSeconds(int year, int activeOffsetSeconds) {
    final epochDay = dayInYear(year);
    return epochDay * _secondsPerDay + timeSeconds - activeOffsetSeconds;
  }
}

/// `Jn` rule: 1-based Julian day (1..365), never counting Feb 29.
final class _JulianNoLeapRule extends _DstRule {
  final int day;

  const _JulianNoLeapRule(this.day, super.timeSeconds);

  @override
  int dayInYear(int year) {
    var offset = day - 1;
    if (_isLeapYear(year) && day >= 60) {
      offset += 1;
    }
    return _daysFromCivil(year, 1, 1) + offset;
  }
}

/// `n` rule: 0-based Julian day (0..365), counting Feb 29 in leap years.
final class _ZeroBasedJulianRule extends _DstRule {
  final int day;

  const _ZeroBasedJulianRule(this.day, super.timeSeconds);

  @override
  int dayInYear(int year) => _daysFromCivil(year, 1, 1) + day;
}

/// `Mm.w.d` rule: week [week] (1..5, where 5 means last) of weekday [weekday]
/// (0=Sunday..6=Saturday) in [month] (1..12).
final class _MonthWeekDayRule extends _DstRule {
  final int month;
  final int week;
  final int weekday;

  const _MonthWeekDayRule(
    this.month,
    this.week,
    this.weekday,
    super.timeSeconds,
  );

  @override
  int dayInYear(int year) {
    final firstDay = _daysFromCivil(year, month, 1);
    // 1970-01-01 was a Thursday (weekday 4). Dart `%` is non-negative.
    final firstWeekday = (firstDay + 4) % 7;
    final delta = (weekday - firstWeekday) % 7;
    var dayOfMonth = 1 + delta + (week - 1) * 7;
    final maxDay = _daysInMonth(year, month);
    if (dayOfMonth > maxDay) {
      dayOfMonth -= 7;
    }
    return firstDay + dayOfMonth - 1;
  }
}

final class _PosixTzParser {
  final String _input;
  int _index = 0;

  _PosixTzParser(this._input);

  bool get isAtEnd => _index >= _input.length;

  String peek() => _input[_index];

  bool consumeChar(String char) {
    if (!isAtEnd && _input[_index] == char) {
      _index++;
      return true;
    }
    return false;
  }

  String? readAbbreviation() {
    if (isAtEnd) return null;
    if (_input[_index] == '<') {
      _index++;
      final start = _index;
      while (!isAtEnd && _input[_index] != '>') {
        final code = _input.codeUnitAt(_index);
        final valid =
            (code >= 0x30 && code <= 0x39) || // 0-9
            (code >= 0x41 && code <= 0x5a) || // A-Z
            (code >= 0x61 && code <= 0x7a) || // a-z
            code == 0x2b || // +
            code == 0x2d; // -
        if (!valid) return null;
        _index++;
      }
      if (isAtEnd || _index - start < 3) return null;
      final abbr = _input.substring(start, _index);
      _index++; // consume '>'
      return abbr;
    }

    final start = _index;
    while (!isAtEnd) {
      final code = _input.codeUnitAt(_index);
      final isLetter =
          (code >= 0x41 && code <= 0x5a) || (code >= 0x61 && code <= 0x7a);
      if (!isLetter) break;
      _index++;
    }
    if (_index - start < 3) return null;
    return _input.substring(start, _index);
  }

  int? readOffset({required bool allowExtendedHours}) {
    if (isAtEnd) return null;
    var sign = 1;
    if (_input[_index] == '+') {
      _index++;
    } else if (_input[_index] == '-') {
      sign = -1;
      _index++;
    }

    final maxHours = allowExtendedHours ? 167 : 24;
    final hours = _readInt(maxDigits: allowExtendedHours ? 3 : 2);
    if (hours == null || hours > maxHours) return null;

    var minutes = 0;
    var seconds = 0;
    if (consumeChar(':')) {
      final m = _readInt(maxDigits: 2);
      if (m == null || m >= 60) return null;
      minutes = m;
      if (consumeChar(':')) {
        final s = _readInt(maxDigits: 2);
        if (s == null || s >= 60) return null;
        seconds = s;
      }
    }

    return sign * (hours * 3600 + minutes * 60 + seconds);
  }

  _DstRule? readDstRule() {
    if (isAtEnd) return null;

    final ch = _input[_index];
    if (ch == 'M') {
      _index++;
      final month = _readInt(maxDigits: 2);
      if (month == null || month < 1 || month > 12) return null;
      if (!consumeChar('.')) return null;
      final week = _readInt(maxDigits: 1);
      if (week == null || week < 1 || week > 5) return null;
      if (!consumeChar('.')) return null;
      final weekday = _readInt(maxDigits: 1);
      if (weekday == null || weekday < 0 || weekday > 6) return null;
      final time = _readOptionalTransitionTime();
      if (time == null) return null;
      return _MonthWeekDayRule(month, week, weekday, time);
    }

    if (ch == 'J') {
      _index++;
      final day = _readInt(maxDigits: 3);
      if (day == null || day < 1 || day > 365) return null;
      final time = _readOptionalTransitionTime();
      if (time == null) return null;
      return _JulianNoLeapRule(day, time);
    }

    final day = _readInt(maxDigits: 3);
    if (day == null || day < 0 || day > 365) return null;
    final time = _readOptionalTransitionTime();
    if (time == null) return null;
    return _ZeroBasedJulianRule(day, time);
  }

  int? _readOptionalTransitionTime() {
    if (!consumeChar('/')) return _defaultTransitionTimeSeconds;
    return readOffset(allowExtendedHours: true);
  }

  int? _readInt({required int maxDigits}) {
    final start = _index;
    var value = 0;
    while (!isAtEnd && _index - start < maxDigits) {
      final code = _input.codeUnitAt(_index);
      if (code < 0x30 || code > 0x39) break;
      value = value * 10 + (code - 0x30);
      _index++;
    }
    if (_index == start) return null;
    return value;
  }
}

int _floorDiv(int a, int b) {
  final q = a ~/ b;
  final r = a.remainder(b);
  if (r != 0 && (r < 0) != (b < 0)) {
    return q - 1;
  }
  return q;
}

bool _isLeapYear(int year) =>
    year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);

int _daysInMonth(int year, int month) => switch (month) {
  2 => _isLeapYear(year) ? 29 : 28,
  4 || 6 || 9 || 11 => 30,
  _ => 31,
};

/// Days since 1970-01-01 using Howard Hinnant's civil calendar algorithm.
int _daysFromCivil(int year, int month, int day) {
  final y = year - (month <= 2 ? 1 : 0);
  final era = (y >= 0 ? y : y - 399) ~/ 400;
  final yoe = y - era * 400;
  final doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) ~/ 5 + day - 1;
  final doe = yoe * 365 + yoe ~/ 4 - yoe ~/ 100 + doy;
  return era * 146097 + doe - 719468;
}

/// Proleptic Gregorian year for days since 1970-01-01.
int _civilYearFromDays(int days) {
  final z = days + 719468;
  final era = (z >= 0 ? z : z - 146096) ~/ 146097;
  final doe = z - era * 146097;
  final yoe = (doe - doe ~/ 1460 + doe ~/ 36524 - doe ~/ 146096) ~/ 365;
  final y = yoe + era * 400;
  final doy = doe - (365 * yoe + yoe ~/ 4 - yoe ~/ 100);
  final mp = (5 * doy + 2) ~/ 153;
  final month = mp + (mp < 10 ? 3 : -9);
  return y + (month <= 2 ? 1 : 0);
}
