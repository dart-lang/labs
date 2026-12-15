// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import '../location.dart';
import '../location_database.dart';

const int _stepMs = 14 * 86400 * 1000;
const int _maxSteps = 28;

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
final class BrowserIntlLoader implements LocationLoader {
  @override
  Location? load(String name) {
    if (name.isEmpty ||
        name == 'Etc/Unknown' ||
        name.startsWith('/') ||
        name.startsWith('+') ||
        name.startsWith('-') ||
        name.contains('..')) {
      return null;
    }

    final _JsDateTimeFormat offsetFormatter;
    final _JsDateTimeFormat shortNameFormatter;
    try {
      offsetFormatter = _JsDateTimeFormat(
        'en-US'.toJS,
        _JsDateTimeFormatOptions(
          timeZone: name.toJS,
          timeZoneName: 'longOffset'.toJS,
        ),
      );
      shortNameFormatter = _JsDateTimeFormat(
        'en-US'.toJS,
        _JsDateTimeFormatOptions(
          timeZone: name.toJS,
          timeZoneName: 'short'.toJS,
        ),
      );
    } on Object {
      return null;
    }

    final handle = _BrowserLocationHandle(
      name: name,
      offsetFormatter: offsetFormatter,
      shortNameFormatter: shortNameFormatter,
    );
    return createDynamicLocation(name, handle.lookup);
  }

  @override
  Iterable<String> availableNames() {
    final names = <String>[];
    if (_intl.has('supportedValuesOf')) {
      try {
        final result = _intl.callMethod<JSArray<JSString>>(
          'supportedValuesOf'.toJS,
          'timeZone'.toJS,
        );
        for (final value in result.toDart) {
          names.add(value.toDart);
        }
      } on Object {
        // Fall back to empty list plus Etc/UTC.
      }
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
  final Map<int, Duration> _standardOffsetsByYear = {};
  TzInstant? _cached;

  _BrowserLocationHandle({
    required this.name,
    required this.offsetFormatter,
    required this.shortNameFormatter,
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
    final tz = _zoneAt(t, offset);

    // Search backwards for the previous offset change.
    var prevHi = t;
    var prevLo = t;
    var foundPrev = false;
    for (var i = 0; i < _maxSteps && prevLo > minTime; i++) {
      final probe = prevLo - _stepMs < minTime ? minTime : prevLo - _stepMs;
      if (_offsetAt(probe) != offset) {
        prevLo = probe;
        foundPrev = true;
        break;
      }
      prevHi = probe;
      prevLo = probe;
    }

    final int start;
    if (foundPrev) {
      while (prevHi - prevLo > 1) {
        final mid = prevLo + (prevHi - prevLo) ~/ 2;
        if (_offsetAt(mid) == offset) {
          prevHi = mid;
        } else {
          prevLo = mid;
        }
      }
      start = prevHi;
    } else {
      start = prevLo;
    }

    // Search forwards for the next offset change.
    var nextLo = t;
    var nextHi = t;
    var foundNext = false;
    for (var i = 0; i < _maxSteps && nextHi < maxTime; i++) {
      final probe = nextHi + _stepMs > maxTime ? maxTime : nextHi + _stepMs;
      if (_offsetAt(probe) != offset) {
        nextHi = probe;
        foundNext = true;
        break;
      }
      nextLo = probe;
      nextHi = probe;
    }

    if (foundNext) {
      while (nextHi - nextLo > 1) {
        final mid = nextLo + (nextHi - nextLo) ~/ 2;
        if (_offsetAt(mid) == offset) {
          nextLo = mid;
        } else {
          nextHi = mid;
        }
      }
    }
    final end = nextHi;

    final instant = TzInstant(tz, start, end);
    _cached = instant;
    return instant;
  }

  TimeZone _zoneAt(int millisecondsSinceEpoch, Duration offset) {
    final abbr =
        _extractTimeZoneName(shortNameFormatter, millisecondsSinceEpoch) ??
        name;
    final isDst = _isDstAt(millisecondsSinceEpoch, offset);
    return TimeZone(offset, isDst: isDst, abbreviation: abbr);
  }

  bool _isDstAt(int millisecondsSinceEpoch, Duration offset) {
    final year = DateTime.fromMillisecondsSinceEpoch(
      millisecondsSinceEpoch,
      isUtc: true,
    ).year;
    if (year <= -271821 || year >= 275760) return false;
    final standardOffset = _standardOffsetsByYear.putIfAbsent(year, () {
      final jan = _offsetAt(DateTime.utc(year, 1, 15).millisecondsSinceEpoch);
      final jul = _offsetAt(DateTime.utc(year, 7, 15).millisecondsSinceEpoch);
      return jan <= jul ? jan : jul;
    });
    return offset > standardOffset;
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
