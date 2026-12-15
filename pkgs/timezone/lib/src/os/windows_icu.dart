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
const int _ucalTzTransitionPreviousInclusive = 3;
const int _uBufferOverflowError = 15;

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
  final NativeFinalizer _calendarFinalizer;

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
          .lookupFunction<_UEnumCloseNative, _UEnumCloseDart>('uenum_close'),
      _calendarFinalizer = NativeFinalizer(
        i18nLib.lookup<NativeFunction<_UCalCloseNative>>('ucal_close').cast(),
      );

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
    if (!_isKnownSystemTimeZone(name)) return null;

    final idUnits = name.codeUnits;
    final idPtr = calloc<Uint16>(idUnits.length + 1);
    final localePtr = 'en_US'.toNativeUtf8();
    final statusPtr = calloc<Int32>();
    try {
      idPtr.asTypedList(idUnits.length).setAll(0, idUnits);
      idPtr[idUnits.length] = 0;

      final cal = _ucalOpen(
        idPtr,
        idUnits.length,
        localePtr,
        _ucalGregorian,
        statusPtr,
      );
      if (cal == nullptr || statusPtr.value > 0) {
        if (cal != nullptr) _ucalClose(cal);
        return null;
      }

      final handle = _IcuCalendarHandle(this, name, cal);
      return createDynamicLocation(name, handle.lookup);
    } finally {
      calloc.free(idPtr);
      calloc.free(localePtr);
      calloc.free(statusPtr);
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
        names.add(next.toDartString(length: lenPtr.value));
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

  String _readAbbreviation(Pointer<Void> cal, {required bool isDst}) {
    final type = isDst ? _ucalShortDst : _ucalShortStandard;
    const capacity = 64;
    final buf = calloc<Uint16>(capacity);
    final localePtr = 'en_US'.toNativeUtf8();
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
      calloc.free(localePtr);
      calloc.free(statusPtr);
    }
  }
}

final class _IcuCalendarHandle implements Finalizable {
  final WindowsIcuLoader _loader;
  final String _name;
  final Pointer<Void> _cal;
  TzInstant? _cached;

  _IcuCalendarHandle(this._loader, this._name, this._cal) {
    _loader._calendarFinalizer.attach(this, _cal, detach: this);
  }

  TzInstant lookup(int millisecondsSinceEpoch) {
    final cached = _cached;
    if (cached != null &&
        millisecondsSinceEpoch >= cached.start &&
        millisecondsSinceEpoch < cached.end) {
      return cached;
    }

    final clamped = millisecondsSinceEpoch.clamp(minTime, maxTime);
    final statusPtr = calloc<Int32>();
    final transPtr = calloc<Double>();
    try {
      _loader._ucalSetMillis(_cal, clamped.toDouble(), statusPtr);
      if (statusPtr.value > 0) {
        return const TzInstant(TimeZone.UTC, minTime, maxTime);
      }

      statusPtr.value = 0;
      final rawOffsetMs = _loader._ucalGet(_cal, _ucalZoneOffset, statusPtr);
      statusPtr.value = 0;
      final dstOffsetMs = _loader._ucalGet(_cal, _ucalDstOffset, statusPtr);
      final isDst = dstOffsetMs != 0;

      var abbr = _loader._readAbbreviation(_cal, isDst: isDst);
      if (abbr.isEmpty) abbr = _name;

      var start = minTime;
      statusPtr.value = 0;
      if (_loader._ucalGetTimeZoneTransitionDate(
                _cal,
                _ucalTzTransitionPreviousInclusive,
                transPtr,
                statusPtr,
              ) !=
              0 &&
          statusPtr.value <= 0) {
        final prev = transPtr.value.round();
        if (prev <= clamped) {
          start = prev < minTime ? minTime : prev;
        }
      }

      var end = maxTime;
      statusPtr.value = 0;
      if (_loader._ucalGetTimeZoneTransitionDate(
                _cal,
                _ucalTzTransitionNext,
                transPtr,
                statusPtr,
              ) !=
              0 &&
          statusPtr.value <= 0) {
        final next = transPtr.value.round();
        if (next > clamped) {
          end = next > maxTime ? maxTime : next;
        }
      }

      final instant = TzInstant(
        TimeZone(
          Duration(milliseconds: rawOffsetMs + dstOffsetMs),
          isDst: isDst,
          abbreviation: abbr,
        ),
        start,
        end,
      );
      _cached = instant;
      return instant;
    } finally {
      calloc.free(statusPtr);
      calloc.free(transPtr);
    }
  }
}
