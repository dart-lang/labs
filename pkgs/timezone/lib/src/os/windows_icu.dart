// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:ffi';

import 'package:ffi/ffi.dart';

import '../location.dart';
import '../location_database.dart';

const int _ucalGregorian = 1;
const int _ucalZoneOffset = 15;
const int _ucalDstOffset = 16;
const int _ucalShortStandard = 1;
const int _ucalShortDst = 3;
const int _ucalTzTransitionNext = 0;
const int _uBufferOverflowError = 15;

// Materialize explicit ICU transitions through 2150 so Windows Locations are
// pure-Dart, isolate-sendable, and populate `transitionAt`/`zones`.
final int _transitionHorizonMs = DateTime.utc(2150).millisecondsSinceEpoch;
final RegExp _gmtAbbrPattern = RegExp(r'^GMT([+-])(\d{1,2})(?::(\d{2}))?$');

typedef _UCalGetCanonicalTimeZoneIDNative =
    Int32 Function(
      Pointer<Uint16> id,
      Int32 len,
      Pointer<Uint16> result,
      Int32 resultCapacity,
      Pointer<Int8> isSystemId,
      Pointer<Int32> status,
    );
typedef _UCalGetCanonicalTimeZoneIDDart =
    int Function(
      Pointer<Uint16> id,
      int len,
      Pointer<Uint16> result,
      int resultCapacity,
      Pointer<Int8> isSystemId,
      Pointer<Int32> status,
    );

typedef _UCalOpenNative =
    Pointer<Void> Function(
      Pointer<Uint16> zoneId,
      Int32 len,
      Pointer<Utf8> locale,
      Int32 type,
      Pointer<Int32> status,
    );
typedef _UCalOpenDart =
    Pointer<Void> Function(
      Pointer<Uint16> zoneId,
      int len,
      Pointer<Utf8> locale,
      int type,
      Pointer<Int32> status,
    );

typedef _UCalCloseNative = Void Function(Pointer<Void> cal);
typedef _UCalCloseDart = void Function(Pointer<Void> cal);

typedef _UCalSetMillisNative =
    Void Function(Pointer<Void> cal, Double dateTime, Pointer<Int32> status);
typedef _UCalSetMillisDart =
    void Function(Pointer<Void> cal, double dateTime, Pointer<Int32> status);

typedef _UCalGetNative =
    Int32 Function(Pointer<Void> cal, Int32 field, Pointer<Int32> status);
typedef _UCalGetDart =
    int Function(Pointer<Void> cal, int field, Pointer<Int32> status);

typedef _UCalGetTimeZoneDisplayNameNative =
    Int32 Function(
      Pointer<Void> cal,
      Int32 type,
      Pointer<Utf8> locale,
      Pointer<Uint16> result,
      Int32 resultLength,
      Pointer<Int32> status,
    );
typedef _UCalGetTimeZoneDisplayNameDart =
    int Function(
      Pointer<Void> cal,
      int type,
      Pointer<Utf8> locale,
      Pointer<Uint16> result,
      int resultLength,
      Pointer<Int32> status,
    );

typedef _UCalGetTimeZoneTransitionDateNative =
    Int8 Function(
      Pointer<Void> cal,
      Int32 type,
      Pointer<Double> transition,
      Pointer<Int32> status,
    );
typedef _UCalGetTimeZoneTransitionDateDart =
    int Function(
      Pointer<Void> cal,
      int type,
      Pointer<Double> transition,
      Pointer<Int32> status,
    );

typedef _UCalOpenTimeZonesNative = Pointer<Void> Function(Pointer<Int32> ec);
typedef _UCalOpenTimeZonesDart = Pointer<Void> Function(Pointer<Int32> ec);

typedef _UEnumNextNative =
    Pointer<Utf8> Function(
      Pointer<Void> en,
      Pointer<Int32> resultLength,
      Pointer<Int32> status,
    );
typedef _UEnumNextDart =
    Pointer<Utf8> Function(
      Pointer<Void> en,
      Pointer<Int32> resultLength,
      Pointer<Int32> status,
    );

typedef _UEnumCloseNative = Void Function(Pointer<Void> en);
typedef _UEnumCloseDart = void Function(Pointer<Void> en);

/// Loads [Location]s lazily on Windows via the system ICU library (`icu.dll`,
/// or `icuin.dll` + `icuuc.dll` on older Windows 10 builds).
///
/// ICU does not expose the tz database as such, so a [Location] built here
/// differs from one built from TZif data:
///
/// - Transitions are listed up to the year 2150. Later instants keep the
///   zone of the last listed transition.
/// - ICU has no tz database abbreviations. [TimeZone.abbreviation] is ICU's
///   current `en_US` short name for standard or daylight time, for example
///   `EST`, or `GMT+1` instead of `CET`, and the same pair of names is used
///   for the whole history of the zone.
/// - ICU also knows IDs which are not in the tz database, such as `PST`.
final class WindowsIcuLoader implements LocationLoader {
  final _UCalGetCanonicalTimeZoneIDDart _ucalGetCanonicalTimeZoneID;
  final _UCalOpenDart _ucalOpen;
  final _UCalCloseDart _ucalClose;
  final _UCalSetMillisDart _ucalSetMillis;
  final _UCalGetDart _ucalGet;
  final _UCalGetTimeZoneDisplayNameDart _ucalGetTimeZoneDisplayName;
  final _UCalGetTimeZoneTransitionDateDart _ucalGetTimeZoneTransitionDate;
  final _UCalOpenTimeZonesDart _ucalOpenTimeZones;
  final _UEnumNextDart _uenumNext;
  final _UEnumCloseDart _uenumClose;

  WindowsIcuLoader._(DynamicLibrary i18nLib, DynamicLibrary commonLib)
    : _ucalGetCanonicalTimeZoneID = i18nLib
          .lookupFunction<
            _UCalGetCanonicalTimeZoneIDNative,
            _UCalGetCanonicalTimeZoneIDDart
          >('ucal_getCanonicalTimeZoneID'),
      _ucalOpen = i18nLib.lookupFunction<_UCalOpenNative, _UCalOpenDart>(
        'ucal_open',
      ),
      _ucalClose = i18nLib.lookupFunction<_UCalCloseNative, _UCalCloseDart>(
        'ucal_close',
      ),
      _ucalSetMillis = i18nLib
          .lookupFunction<_UCalSetMillisNative, _UCalSetMillisDart>(
            'ucal_setMillis',
          ),
      _ucalGet = i18nLib.lookupFunction<_UCalGetNative, _UCalGetDart>(
        'ucal_get',
      ),
      _ucalGetTimeZoneDisplayName = i18nLib
          .lookupFunction<
            _UCalGetTimeZoneDisplayNameNative,
            _UCalGetTimeZoneDisplayNameDart
          >('ucal_getTimeZoneDisplayName'),
      _ucalGetTimeZoneTransitionDate = i18nLib
          .lookupFunction<
            _UCalGetTimeZoneTransitionDateNative,
            _UCalGetTimeZoneTransitionDateDart
          >('ucal_getTimeZoneTransitionDate'),
      _ucalOpenTimeZones = i18nLib
          .lookupFunction<_UCalOpenTimeZonesNative, _UCalOpenTimeZonesDart>(
            'ucal_openTimeZones',
          ),
      _uenumNext = commonLib.lookupFunction<_UEnumNextNative, _UEnumNextDart>(
        'uenum_next',
      ),
      _uenumClose = commonLib
          .lookupFunction<_UEnumCloseNative, _UEnumCloseDart>('uenum_close');

  /// Opens the Windows system ICU DLL and returns a [WindowsIcuLoader], or
  /// `null` if unavailable.
  static WindowsIcuLoader? open() {
    try {
      final icu = DynamicLibrary.open('icu.dll');
      return WindowsIcuLoader._(icu, icu);
      // ignore: avoid_catching_errors
    } on ArgumentError {
      // Windows 10 versions 1703-1809 shipped split icuin.dll / icuuc.dll.
      try {
        final i18n = DynamicLibrary.open('icuin.dll');
        final common = DynamicLibrary.open('icuuc.dll');
        return WindowsIcuLoader._(i18n, common);
        // ignore: avoid_catching_errors
      } on ArgumentError {
        return null;
      }
    }
  }

  @override
  Location? load(String name) {
    if (name.isEmpty || name == 'Etc/Unknown') return null;
    // ICU looks IDs up as C strings: it would accept `Zone\x00junk` as `Zone`
    // in the check below and then open the unknown zone instead.
    if (name.contains('\x00')) return null;
    if (!_isKnownSystemTimeZone(name)) return null;

    final idUnits = name.codeUnits;
    final idPtr = calloc<Uint16>(idUnits.length + 1);
    final localePtr = 'en_US'.toNativeUtf8();
    final statusPtr = calloc<Int32>();
    final transPtr = calloc<Double>();
    Pointer<Void> cal = nullptr;
    try {
      idPtr.asTypedList(idUnits.length).setAll(0, idUnits);
      idPtr[idUnits.length] = 0;

      cal = _ucalOpen(
        idPtr,
        idUnits.length,
        localePtr,
        _ucalGregorian,
        statusPtr,
      );
      if (cal == nullptr || statusPtr.value > 0) return null;

      final stdAbbr = _readAbbreviation(cal, localePtr, isDst: false);
      final dstAbbr = _readAbbreviation(cal, localePtr, isDst: true);

      final zones = <TimeZone>[];
      final zoneIndex = <TimeZone, int>{};
      final transitionAt = <int>[];
      final transitionZone = <int>[];

      int internZone(TimeZone tz) => zoneIndex.putIfAbsent(tz, () {
        final index = zones.length;
        zones.add(tz);
        return index;
      });

      TimeZone? readZoneAt(int ms) {
        statusPtr.value = 0;
        _ucalSetMillis(cal, ms.toDouble(), statusPtr);
        if (statusPtr.value > 0) return null;

        statusPtr.value = 0;
        final rawOffsetMs = _ucalGet(cal, _ucalZoneOffset, statusPtr);
        if (statusPtr.value > 0) return null;

        statusPtr.value = 0;
        final dstOffsetMs = _ucalGet(cal, _ucalDstOffset, statusPtr);
        if (statusPtr.value > 0) return null;

        final isDst = dstOffsetMs != 0;
        final offset = Duration(milliseconds: rawOffsetMs + dstOffsetMs);
        final abbr = resolveAbbreviation(
          isDst ? dstAbbr : stdAbbr,
          offset,
          name,
        );
        return TimeZone(offset, isDst: isDst, abbreviation: abbr);
      }

      final initialZone = readZoneAt(minTime);
      if (initialZone == null) return null;
      transitionAt.add(minTime);
      transitionZone.add(internZone(initialZone));

      var cursor = minTime;
      while (cursor < _transitionHorizonMs) {
        statusPtr.value = 0;
        final hasNext = _ucalGetTimeZoneTransitionDate(
          cal,
          _ucalTzTransitionNext,
          transPtr,
          statusPtr,
        );
        if (hasNext == 0 || statusPtr.value > 0 || !transPtr.value.isFinite) {
          break;
        }
        final next = transPtr.value.round();
        if (next <= cursor || next > _transitionHorizonMs) break;

        final zone = readZoneAt(next);
        if (zone == null) break;
        final idx = internZone(zone);
        if (transitionZone.last != idx) {
          transitionAt.add(next);
          transitionZone.add(idx);
        }
        cursor = next;
      }

      return Location(name, transitionAt, transitionZone, zones);
    } finally {
      if (cal != nullptr) _ucalClose(cal);
      calloc.free(idPtr);
      calloc.free(localePtr);
      calloc.free(statusPtr);
      calloc.free(transPtr);
    }
  }

  @override
  Iterable<String> availableNames() {
    final statusPtr = calloc<Int32>();
    final lenPtr = calloc<Int32>();
    Pointer<Void> enumeration = nullptr;
    try {
      enumeration = _ucalOpenTimeZones(statusPtr);
      if (enumeration == nullptr || statusPtr.value > 0) return const [];

      final names = <String>[];
      while (true) {
        statusPtr.value = 0;
        final next = _uenumNext(enumeration, lenPtr, statusPtr);
        if (next == nullptr || statusPtr.value > 0) break;
        final name = next.toDartString(length: lenPtr.value);
        // ICU also lists placeholder IDs such as `Factory`, which [load]
        // rejects.
        if (_isKnownSystemTimeZone(name)) names.add(name);
      }
      return names;
    } finally {
      if (enumeration != nullptr) _uenumClose(enumeration);
      calloc.free(statusPtr);
      calloc.free(lenPtr);
    }
  }

  bool _isKnownSystemTimeZone(String name) {
    final idUnits = name.codeUnits;
    final idPtr = calloc<Uint16>(idUnits.length + 1);
    const capacity = 128;
    final outPtr = calloc<Uint16>(capacity);
    final isSystemIdPtr = calloc<Int8>();
    final statusPtr = calloc<Int32>();
    try {
      idPtr.asTypedList(idUnits.length).setAll(0, idUnits);
      idPtr[idUnits.length] = 0;

      final len = _ucalGetCanonicalTimeZoneID(
        idPtr,
        idUnits.length,
        outPtr,
        capacity,
        isSystemIdPtr,
        statusPtr,
      );
      if (statusPtr.value > 0 && statusPtr.value != _uBufferOverflowError) {
        return false;
      }
      if (isSystemIdPtr.value == 0 || len <= 0) return false;
      if (statusPtr.value <= 0) {
        final canonical = String.fromCharCodes(outPtr.asTypedList(len));
        if (canonical == 'Etc/Unknown') return false;
      }
      return true;
    } finally {
      calloc.free(idPtr);
      calloc.free(outPtr);
      calloc.free(isSystemIdPtr);
      calloc.free(statusPtr);
    }
  }

  String _readAbbreviation(
    Pointer<Void> cal,
    Pointer<Utf8> localePtr, {
    required bool isDst,
  }) {
    final type = isDst ? _ucalShortDst : _ucalShortStandard;
    const capacity = 64;
    final buf = calloc<Uint16>(capacity);
    final statusPtr = calloc<Int32>();
    try {
      final len = _ucalGetTimeZoneDisplayName(
        cal,
        type,
        localePtr,
        buf,
        capacity,
        statusPtr,
      );
      if (statusPtr.value <= 0 && len > 0) {
        return String.fromCharCodes(buf.asTypedList(len));
      }
      if (statusPtr.value == _uBufferOverflowError && len > 0) {
        final largeBuf = calloc<Uint16>(len + 1);
        try {
          statusPtr.value = 0;
          final actual = _ucalGetTimeZoneDisplayName(
            cal,
            type,
            localePtr,
            largeBuf,
            len + 1,
            statusPtr,
          );
          if (statusPtr.value <= 0 && actual > 0) {
            return String.fromCharCodes(largeBuf.asTypedList(actual));
          }
        } finally {
          calloc.free(largeBuf);
        }
      }
      return '';
    } finally {
      calloc.free(buf);
      calloc.free(statusPtr);
    }
  }

  /// Returns the abbreviation to use for a period with the given [offset],
  /// where [icuAbbr] is the short display name ICU reports for the zone.
  ///
  /// Public for testing.
  static String resolveAbbreviation(
    String icuAbbr,
    Duration offset,
    String fallbackName,
  ) {
    if (icuAbbr.isEmpty) return fallbackName;
    // `ucal_getTimeZoneDisplayName` computes GMT fallback labels from today's
    // offset rather than the queried historical instant; regenerate the label
    // when it disagrees with the actual offset.
    if (icuAbbr == 'GMT') {
      return offset == Duration.zero ? 'GMT' : _formatGmtOffset(offset);
    }
    final match = _gmtAbbrPattern.firstMatch(icuAbbr);
    if (match != null) {
      final sign = match.group(1) == '-' ? -1 : 1;
      final hours = int.parse(match.group(2)!);
      final minutes = int.parse(match.group(3) ?? '0');
      final parsed = Duration(hours: hours, minutes: minutes) * sign;
      if (parsed != offset) {
        return _formatGmtOffset(offset);
      }
    }
    return icuAbbr;
  }

  static String _formatGmtOffset(Duration offset) {
    if (offset == Duration.zero) return 'GMT';
    final sign = offset.isNegative ? '-' : '+';
    final totalSeconds = offset.inSeconds.abs();
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (seconds != 0) return 'GMT$sign$hours:$mm:$ss';
    if (minutes != 0) return 'GMT$sign$hours:$mm';
    return 'GMT$sign$hours';
  }
}
