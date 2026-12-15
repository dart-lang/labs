// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import '../location.dart';
import '../location_database.dart';

const int _dayMs = 86400 * 1000;
const int _maxYearCacheEntries = 64;

// Transitions are found by probing the UTC offset at fixed steps. The two
// closest offset changes in the tz database are 95 hours and 40 minutes apart,
// in Africa/Freetown in September 1939, so a three day step cannot skip over a
// period with a different offset.
const int _probeStepMs = 3 * _dayMs;

// How many steps to look for a transition in each direction: about a year,
// which is enough to find the transitions of zones with yearly DST.
const int _maxProbes = 122;

final RegExp _offsetPattern = RegExp(
  r'([+\-\u2212])(\d{2}):(\d{2})(?::(\d{2}))?$',
);

@JS('Intl')
external JSObject get _intl;

@JS('Date')
extension type _JsDate._(JSObject _) implements JSObject {
  external factory _JsDate(double millisecondsSinceEpoch);
}

@JS('Intl.DateTimeFormat')
extension type _JsDateTimeFormat._(JSObject _) implements JSObject {
  external factory _JsDateTimeFormat(
    JSString locale,
    _JsDateTimeFormatOptions options,
  );

  external JSArray<_JsFormatPart> formatToParts(_JsDate date);
  external _JsResolvedOptions resolvedOptions();
}

extension type _JsResolvedOptions._(JSObject _) implements JSObject {
  external JSString get timeZone;
}

extension type _JsDateTimeFormatOptions._(JSObject _) implements JSObject {
  external factory _JsDateTimeFormatOptions({
    JSString timeZone,
    JSString timeZoneName,
  });
}

extension type _JsFormatPart._(JSObject _) implements JSObject {
  external JSString get type;
  external JSString get value;
}

LocationLoader? createPlatformLocationLoader() => BrowserIntlLoader();

/// Loads [Location]s lazily in web environments using the browser's
/// `Intl.DateTimeFormat` API.
///
/// `Intl` only answers what the UTC offset and the name of a zone are at a
/// given instant, so these locations differ from ones built from TZif data:
///
/// - [Location.transitionAt], [Location.transitionZone] and [Location.zones]
///   are empty. Lookups go through [Location.lookupTimeZone].
/// - [TzInstant.start] and [TzInstant.end] are transitions only if the offset
///   changes within about a year of the instant. Otherwise they are the limits
///   of the range which was probed.
/// - [TimeZone.abbreviation] is the short name `Intl` uses in the `en-US`
///   locale, for example `EST`, or `GMT+1` instead of `CET`.
/// - [TimeZone.isDst] is a guess, as `Intl` has no DST flag. It is wrong for
///   periods which `Intl` has no name for and in which the offset does not
///   alternate between two values, such as year-round DST, and for zones
///   such as Europe/Dublin, where the tz database treats winter time as DST.
final class BrowserIntlLoader implements LocationLoader {
  @override
  Location? load(String name) {
    if (name.isEmpty ||
        name == 'Etc/Unknown' ||
        name.startsWith('/') ||
        name.startsWith('+') ||
        name.startsWith('-') ||
        name.startsWith('\u2212') ||
        name.contains('..') ||
        name.contains('\x00')) {
      return null;
    }

    final _JsDateTimeFormat offsetFormatter;
    final _JsDateTimeFormat shortNameFormatter;
    final _JsDateTimeFormat longNameFormatter;
    try {
      offsetFormatter = _JsDateTimeFormat(
        'en-US'.toJS,
        _JsDateTimeFormatOptions(
          timeZone: name.toJS,
          timeZoneName: 'longOffset'.toJS,
        ),
      );
      // `Intl` accepts UTC offsets and ignores case. The case check only
      // catches canonical names: for a link such as `us/eastern`, browsers may
      // resolve to the name of its target instead, which hides the difference.
      final resolved = offsetFormatter.resolvedOptions().timeZone.toDart;
      if (resolved == 'Etc/Unknown' ||
          resolved.startsWith('+') ||
          resolved.startsWith('-') ||
          resolved.startsWith('\u2212') ||
          (name != resolved && name.toLowerCase() == resolved.toLowerCase())) {
        return null;
      }
      shortNameFormatter = _JsDateTimeFormat(
        'en-US'.toJS,
        _JsDateTimeFormatOptions(
          timeZone: name.toJS,
          timeZoneName: 'short'.toJS,
        ),
      );
      longNameFormatter = _JsDateTimeFormat(
        'en-US'.toJS,
        _JsDateTimeFormatOptions(
          timeZone: name.toJS,
          timeZoneName: 'long'.toJS,
        ),
      );
    } on Object {
      return null;
    }

    final handle = _BrowserLocationHandle(
      name: name,
      offsetFormatter: offsetFormatter,
      shortNameFormatter: shortNameFormatter,
      longNameFormatter: longNameFormatter,
    );
    return createDynamicLocation(name, handle.lookup);
  }

  @override
  Iterable<String> availableNames() {
    final names = <String>[];
    try {
      if (_intl.has('supportedValuesOf')) {
        final result = _intl.callMethod<JSArray<JSString>>(
          'supportedValuesOf'.toJS,
          'timeZone'.toJS,
        );
        for (final value in result.toDart) {
          names.add(value.toDart);
        }
      }
    } on Object {
      // Fall back to empty list plus Etc/UTC.
    }
    if (!names.contains('Etc/UTC')) {
      names.add('Etc/UTC');
    }
    return names;
  }
}

final class _BrowserLocationHandle {
  final String name;
  final _JsDateTimeFormat offsetFormatter;
  final _JsDateTimeFormat shortNameFormatter;
  final _JsDateTimeFormat longNameFormatter;
  final Map<int, ({Duration standardOffset, bool oscillates})> _yearDstInfo =
      {};
  TzInstant? _cached;

  _BrowserLocationHandle({
    required this.name,
    required this.offsetFormatter,
    required this.shortNameFormatter,
    required this.longNameFormatter,
  });

  TzInstant lookup(int millisecondsSinceEpoch) {
    final cached = _cached;
    if (cached != null &&
        millisecondsSinceEpoch >= cached.start &&
        millisecondsSinceEpoch < cached.end) {
      return cached;
    }

    final t = millisecondsSinceEpoch.clamp(minTime, maxTime);
    final offset = _offsetAt(t);
    final instant = TzInstant(
      _zoneAt(t, offset),
      _findBoundary(t, offset, -_probeStepMs),
      _findBoundary(t, offset, _probeStepMs),
    );
    _cached = instant;
    return instant;
  }

  /// Returns the start, for a negative [step], or the end, for a positive
  /// [step], of a period around [t] in which the UTC offset is [offset].
  ///
  /// This is the instant of a transition if the offset changes within
  /// [_maxProbes] steps of [t], and the last instant probed otherwise.
  int _findBoundary(int t, Duration offset, int step) {
    var same = t;
    for (var i = 0; i < _maxProbes; i++) {
      final probe = (same + step).clamp(minTime, maxTime);
      if (probe == same) break;
      if (_offsetAt(probe) != offset) {
        var other = probe;
        while ((other - same).abs() > 1) {
          final mid = same + (other - same) ~/ 2;
          if (_offsetAt(mid) == offset) {
            same = mid;
          } else {
            other = mid;
          }
        }
        // A period starts at its first instant and ends at the first instant
        // of the next one.
        return step < 0 ? same : other;
      }
      same = probe;
    }
    return same;
  }

  TimeZone _zoneAt(int millisecondsSinceEpoch, Duration offset) {
    final abbr =
        _extractTimeZoneName(shortNameFormatter, millisecondsSinceEpoch) ??
        name;
    final isDst = _isDstAt(millisecondsSinceEpoch, offset);
    return TimeZone(offset, isDst: isDst, abbreviation: abbr);
  }

  bool _isDstAt(int millisecondsSinceEpoch, Duration offset) {
    final longName = _extractTimeZoneName(
      longNameFormatter,
      millisecondsSinceEpoch,
    );
    if (longName != null) {
      if (longName.contains('Daylight') || longName.contains('Summer')) {
        return true;
      }
      if (longName.contains('Standard')) {
        return false;
      }
    }

    final year = DateTime.fromMillisecondsSinceEpoch(
      millisecondsSinceEpoch,
      isUtc: true,
    ).year;
    if (year <= -271821 || year >= 275760) return false;

    final info = _yearDstInfo.putIfAbsent(year, () {
      if (_yearDstInfo.length >= _maxYearCacheEntries) {
        _yearDstInfo.clear();
      }
      final jan = _offsetAt(DateTime.utc(year, 1, 15).millisecondsSinceEpoch);
      final jul = _offsetAt(DateTime.utc(year, 7, 15).millisecondsSinceEpoch);
      if (jan == jul) {
        return (standardOffset: jan, oscillates: false);
      }
      // Distinguish recurring seasonal DST from a permanent one-way offset
      // change (e.g. Asia/Almaty shifting from +06 to +05 in March 2024).
      final nextJan = _offsetAt(
        DateTime.utc(year + 1, 1, 15).millisecondsSinceEpoch,
      );
      final prevJul = _offsetAt(
        DateTime.utc(year - 1, 7, 15).millisecondsSinceEpoch,
      );
      final oscillates = nextJan == jan || prevJul == jul;
      return (standardOffset: jan <= jul ? jan : jul, oscillates: oscillates);
    });
    return info.oscillates && offset > info.standardOffset;
  }

  Duration _offsetAt(int millisecondsSinceEpoch) {
    final raw = _extractTimeZoneName(offsetFormatter, millisecondsSinceEpoch);
    if (raw == null || raw == 'GMT' || raw == 'UTC') {
      return Duration.zero;
    }
    final match = _offsetPattern.firstMatch(raw);
    if (match == null) return Duration.zero;
    final sign = (match.group(1) == '-' || match.group(1) == '\u2212') ? -1 : 1;
    final hours = int.parse(match.group(2)!);
    final minutes = int.parse(match.group(3)!);
    final seconds = int.parse(match.group(4) ?? '0');
    return Duration(hours: hours, minutes: minutes, seconds: seconds) * sign;
  }

  String? _extractTimeZoneName(
    _JsDateTimeFormat formatter,
    int millisecondsSinceEpoch,
  ) {
    final parts = formatter.formatToParts(
      _JsDate(millisecondsSinceEpoch.toDouble()),
    );
    for (final part in parts.toDart) {
      if (part.type.toDart == 'timeZoneName') {
        return part.value.toDart;
      }
    }
    return null;
  }
}
