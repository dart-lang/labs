// Copyright (c) 2014, the timezone project authors. Please see the AUTHORS
// file for details. All rights reserved. Use of this source code is governed
// by a BSD-style license that can be found in the LICENSE file.

/// TimeZone Location Info.
///
/// Most of this code were taken from the go standard library
/// [http://golang.org/src/pkg/time/zoneinfo.go](time/zoneinfo.go)
/// and ported to Dart.
library;

import 'posix_tz.dart';

/// Maximum value for time instants.
const int maxTime = 8640000000000000;

/// Minimum value for time instants.
const int minTime = -maxTime;

/// A [Location] maps time instants to the zone in use at that time.
/// Typically, the Location represents the collection of time offsets
/// in use in a geographical area, such as CEST and CET for central Europe.
class Location {
  /// [Location] name.
  final String name;

  // Transition times, in milliseconds since 1970 UTC.
  final List<int> _transitionAt;

  // The index of the zone that goes into effect at each transition time.
  final List<int> _transitionZone;

  // The time zones at this location.
  final List<TimeZone> _zones;

  /// [TimeZone] for the current time.
  TimeZone get currentTimeZone =>
      timeZone(DateTime.now().millisecondsSinceEpoch);

  // Most lookups will be for the current time.
  // To avoid the binary search through tx, keep a
  // static one-element cache that gives the correct
  // zone for the time when the Location was created.
  // if cacheStart <= t <= cacheEnd,
  // lookup can return cacheZone.
  // The units for cacheStart and cacheEnd are milliseconds
  // since January 1, 1970 UTC, to match the argument
  // to lookup.
  static final int _cacheNow = DateTime.now().millisecondsSinceEpoch;
  int _cacheStart = 0;
  int _cacheEnd = 0;
  late TimeZone _cacheZone;
  final PosixTzRule? _footerRule;
  final TzInstant Function(int millisecondsSinceEpoch)? _dynamicLookup;

  /// Creates a location with the given [name] from its transitions.
  ///
  /// [transitionAt] holds the transition times in milliseconds since 1970 UTC,
  /// in ascending order. [transitionZone] holds, for each of these times, the
  /// index in [zones] of the time zone that goes into effect at that time.
  Location(
    this.name,
    List<int> transitionAt,
    List<int> transitionZone,
    List<TimeZone> zones,
  ) : _transitionAt = transitionAt,
      _transitionZone = transitionZone,
      _zones = zones,
      _footerRule = null,
      _dynamicLookup = null {
    _initCache();
  }

  Location._withFooter(
    this.name,
    this._transitionAt,
    this._transitionZone,
    this._zones,
    this._footerRule,
  ) : _dynamicLookup = null {
    _initCache();
  }

  Location._dynamic(this.name, this._dynamicLookup)
    : _transitionAt = const [],
      _transitionZone = const [],
      _zones = const [],
      _footerRule = null;

  void _initCache() {
    // Each loaded location can have hundreds of transitions. Find today's
    // interval by binary search instead of scanning the entire list.
    if (_zones.isNotEmpty &&
        _transitionAt.isNotEmpty &&
        _cacheNow >= _transitionAt.first) {
      final index = _transitionIndex(_cacheNow);
      if (index + 1 < _transitionAt.length || _footerRule == null) {
        _cacheStart = _transitionAt[index];
        _cacheEnd = index + 1 < _transitionAt.length
            ? _transitionAt[index + 1]
            : maxTime;
        _cacheZone = _zones[_transitionZone[index]];
      } else {
        final instant = _footerRule.lookup(
          _cacheNow,
          afterMs: _transitionAt.last,
        );
        _cacheStart = instant.start;
        _cacheEnd = instant.end;
        _cacheZone = instant.timeZone;
      }
    }
  }

  // Find the last transition no later than [millisecondsSinceEpoch].
  // Call only when the transition list is nonempty and the timestamp is
  // on or after the first transition.
  int _transitionIndex(int millisecondsSinceEpoch) {
    var lo = 0;
    var hi = _transitionAt.length;
    while (hi - lo > 1) {
      final mid = lo + (hi - lo) ~/ 2;
      if (millisecondsSinceEpoch < _transitionAt[mid]) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return lo;
  }

  /// translate instant in time expressed as milliseconds since
  /// January 1, 1970 00:00:00 UTC to this [Location].
  int translate(int millisecondsSinceEpoch) {
    return millisecondsSinceEpoch +
        timeZone(millisecondsSinceEpoch).offset.inMilliseconds;
  }

  /// translate instant in time expressed as milliseconds since
  /// January 1, 1970 00:00:00 to UTC.
  int translateToUtc(int millisecondsSinceEpoch) {
    final t = lookupTimeZone(millisecondsSinceEpoch);
    final tz = t.timeZone;
    final start = t.start;
    final end = t.end;

    var utc = millisecondsSinceEpoch;

    final offset = tz.offset.inMilliseconds;
    if (offset != 0) {
      utc -= offset;

      if (utc < start) {
        utc =
            millisecondsSinceEpoch -
            lookupTimeZone(start - 1).timeZone.offset.inMilliseconds;
      } else if (utc >= end) {
        utc =
            millisecondsSinceEpoch -
            lookupTimeZone(end).timeZone.offset.inMilliseconds;
      }
    }

    return utc;
  }

  /// lookup for [TimeZone] and its boundaries for an instant in time expressed
  /// as milliseconds since January 1, 1970 00:00:00 UTC.
  TzInstant lookupTimeZone(int millisecondsSinceEpoch) {
    if (_dynamicLookup case final dynamicLookup?) {
      return dynamicLookup(millisecondsSinceEpoch);
    }

    if (_zones.isEmpty) {
      return const TzInstant(TimeZone.UTC, minTime, maxTime);
    }

    if (millisecondsSinceEpoch >= _cacheStart &&
        millisecondsSinceEpoch < _cacheEnd) {
      return TzInstant(_cacheZone, _cacheStart, _cacheEnd);
    }

    if (_transitionAt.isEmpty) {
      if (_footerRule case final footerRule? when footerRule.hasDst) {
        return footerRule.lookup(millisecondsSinceEpoch);
      }
      return TzInstant(_firstZone(), minTime, maxTime);
    }

    if (millisecondsSinceEpoch < _transitionAt.first) {
      return TzInstant(_firstZone(), minTime, _transitionAt.first);
    }

    final index = _transitionIndex(millisecondsSinceEpoch);
    if (index + 1 == _transitionAt.length) {
      if (_footerRule case final footerRule?) {
        return footerRule.lookup(
          millisecondsSinceEpoch,
          afterMs: _transitionAt.last,
        );
      }
      return TzInstant(
        _zones[_transitionZone[index]],
        _transitionAt[index],
        maxTime,
      );
    }
    return TzInstant(
      _zones[_transitionZone[index]],
      _transitionAt[index],
      _transitionAt[index + 1],
    );
  }

  /// timeZone method returns [TimeZone] in use at an instant in time expressed
  /// as milliseconds since January 1, 1970 00:00:00 UTC.
  TimeZone timeZone(int millisecondsSinceEpoch) {
    return lookupTimeZone(millisecondsSinceEpoch).timeZone;
  }

  /// timeZoneFromLocal method returns [TimeZone] in use at an instant in time
  /// expressed as milliseconds since January 1, 1970 00:00:00.
  TimeZone timeZoneFromLocal(int millisecondsSinceEpoch) {
    final t = lookupTimeZone(millisecondsSinceEpoch);
    var tz = t.timeZone;
    final start = t.start;
    final end = t.end;

    final offset = tz.offset.inMilliseconds;
    if (offset != 0) {
      final utc = millisecondsSinceEpoch - offset;

      if (utc < start) {
        tz = lookupTimeZone(start - 1).timeZone;
      } else if (utc >= end) {
        tz = lookupTimeZone(end).timeZone;
      }
    }

    return tz;
  }

  /// This method returns the [TimeZone] to use for times before the first
  /// transition time, or when there are no transition times.
  ///
  /// The reference implementation in localtime.c from
  /// http://www.iana.org/time-zones/repository/releases/tzcode2013g.tar.gz
  /// implements the following algorithm for these cases:
  ///
  /// 1. If the first zone is unused by the transitions, use it.
  /// 2. Otherwise, if there are transition times, and the first
  ///    transition is to a zone in daylight time, find the first
  ///    non-daylight-time zone before and closest to the first transition
  ///    zone.
  /// 3. Otherwise, use the first zone that is not daylight time, if
  ///    there is one.
  /// 4. Otherwise, use the first zone.
  ///
  TimeZone _firstZone() {
    // case 1
    if (!_firstZoneIsUsed()) {
      return _zones.first;
    }

    // case 2
    if (_transitionZone.isNotEmpty && _zones[_transitionZone.first].isDst) {
      for (var zi = _transitionZone.first - 1; zi >= 0; zi--) {
        final z = _zones[zi];
        if (!z.isDst) {
          return z;
        }
      }
    }

    // case 3
    for (final zi in _transitionZone) {
      final z = _zones[zi];
      if (!z.isDst) {
        return z;
      }
    }

    // case 4
    return _zones.first;
  }

  /// firstZoneUsed returns whether the first zone is used by some transition.
  bool _firstZoneIsUsed() {
    for (final i in _transitionZone) {
      if (i == 0) {
        return true;
      }
    }

    return false;
  }

  @override
  String toString() => name;

  // Override equals and hashCode to support comparing
  // Locations created in different isolates.

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is Location &&
            runtimeType == other.runtimeType &&
            name == other.name;
  }

  @override
  int get hashCode {
    return name.hashCode;
  }
}

/// A [TimeZone] represents a single time zone such as CEST or CET.
class TimeZone {
  // ignore: constant_identifier_names
  static const TimeZone UTC = TimeZone(
    Duration.zero,
    isDst: false,
    abbreviation: 'UTC',
  );

  /// Milliseconds east of UTC.
  final Duration offset;

  /// Is this [TimeZone] Daylight Savings Time?
  final bool isDst;

  /// Abbreviated name, "CET".
  final String abbreviation;

  const TimeZone(
    this.offset, {
    required this.isDst,
    required this.abbreviation,
  });

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is TimeZone &&
            offset == other.offset &&
            isDst == other.isDst &&
            abbreviation == other.abbreviation;
  }

  @override
  int get hashCode {
    var result = 17;
    result = 37 * result + offset.hashCode;
    result = 37 * result + isDst.hashCode;
    result = 37 * result + abbreviation.hashCode;
    return result;
  }

  @override
  String toString() => '[$abbreviation offset=$offset dst=$isDst]';
}

/// A [TzInstant] represents a timezone and an instant in time.
class TzInstant {
  final TimeZone timeZone;
  final int start;
  final int end;

  const TzInstant(this.timeZone, this.start, this.end);
}

/// Package-internal access to the transitions a [Location] was created with.
///
/// These lists do not describe every location: a location that continues
/// with a POSIX TZ rule has more transitions than are listed, and a location
/// that is resolved dynamically lists none.
extension LocationTransitions on Location {
  /// Transition times, in milliseconds since 1970 UTC.
  List<int> get transitionAt => _transitionAt;

  /// The index of the zone that goes into effect at each transition time.
  List<int> get transitionZone => _transitionZone;

  /// The time zones at this location.
  List<TimeZone> get zones => _zones;
}

/// Package-internal factory for creating a [Location] with an optional
/// [PosixTzRule] for timestamps at or after the last explicit transition.
Location createLocationWithFooter(
  String name,
  List<int> transitionAt,
  List<int> transitionZone,
  List<TimeZone> zones,
  PosixTzRule? footerRule,
) =>
    Location._withFooter(name, transitionAt, transitionZone, zones, footerRule);

/// Package-internal factory for creating a [Location] whose transitions are
/// resolved dynamically via [lookup].
Location createDynamicLocation(
  String name,
  TzInstant Function(int millisecondsSinceEpoch) lookup,
) => Location._dynamic(name, lookup);
