// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../location.dart';
import '../location_database.dart';
import '../tools.dart';
import '../tzdata/zicfile.dart' as tzdata;

const int _kCFStringEncodingUTF8 = 0x08000100;

typedef _CFStringCreateWithBytesNative =
    Pointer<Void> Function(
      Pointer<Void> alloc,
      Pointer<Uint8> bytes,
      IntPtr numBytes,
      Uint32 encoding,
      Uint8 isExternalRepresentation,
    );
typedef _CFStringCreateWithBytesDart =
    Pointer<Void> Function(
      Pointer<Void> alloc,
      Pointer<Uint8> bytes,
      int numBytes,
      int encoding,
      int isExternalRepresentation,
    );

typedef _CFStringGetLengthNative = IntPtr Function(Pointer<Void> str);
typedef _CFStringGetLengthDart = int Function(Pointer<Void> str);

typedef _CFStringGetMaximumSizeForEncodingNative =
    IntPtr Function(IntPtr length, Uint32 encoding);
typedef _CFStringGetMaximumSizeForEncodingDart =
    int Function(int length, int encoding);

typedef _CFStringGetCStringNative =
    Uint8 Function(
      Pointer<Void> str,
      Pointer<Uint8> buffer,
      IntPtr bufferSize,
      Uint32 encoding,
    );
typedef _CFStringGetCStringDart =
    int Function(
      Pointer<Void> str,
      Pointer<Uint8> buffer,
      int bufferSize,
      int encoding,
    );

typedef _CFTimeZoneCreateWithNameNative =
    Pointer<Void> Function(
      Pointer<Void> allocator,
      Pointer<Void> name,
      Uint8 tryAbbrev,
    );
typedef _CFTimeZoneCreateWithNameDart =
    Pointer<Void> Function(
      Pointer<Void> allocator,
      Pointer<Void> name,
      int tryAbbrev,
    );

typedef _CFTimeZoneGetDataNative = Pointer<Void> Function(Pointer<Void> tz);
typedef _CFTimeZoneGetDataDart = Pointer<Void> Function(Pointer<Void> tz);

typedef _CFTimeZoneGetSecondsFromGMTNative =
    Double Function(Pointer<Void> tz, Double at);
typedef _CFTimeZoneGetSecondsFromGMTDart =
    double Function(Pointer<Void> tz, double at);

typedef _CFTimeZoneIsDaylightSavingTimeNative =
    Uint8 Function(Pointer<Void> tz, Double at);
typedef _CFTimeZoneIsDaylightSavingTimeDart =
    int Function(Pointer<Void> tz, double at);

typedef _CFTimeZoneCopyAbbreviationNative =
    Pointer<Void> Function(Pointer<Void> tz, Double at);
typedef _CFTimeZoneCopyAbbreviationDart =
    Pointer<Void> Function(Pointer<Void> tz, double at);

typedef _CFTimeZoneCopyKnownNamesNative = Pointer<Void> Function();
typedef _CFTimeZoneCopyKnownNamesDart = Pointer<Void> Function();

typedef _CFDataGetLengthNative = IntPtr Function(Pointer<Void> data);
typedef _CFDataGetLengthDart = int Function(Pointer<Void> data);

typedef _CFDataGetBytePtrNative = Pointer<Uint8> Function(Pointer<Void> data);
typedef _CFDataGetBytePtrDart = Pointer<Uint8> Function(Pointer<Void> data);

typedef _CFArrayGetCountNative = IntPtr Function(Pointer<Void> array);
typedef _CFArrayGetCountDart = int Function(Pointer<Void> array);

typedef _CFArrayGetValueAtIndexNative =
    Pointer<Void> Function(Pointer<Void> array, IntPtr idx);
typedef _CFArrayGetValueAtIndexDart =
    Pointer<Void> Function(Pointer<Void> array, int idx);

typedef _CFReleaseNative = Void Function(Pointer<Void> cf);
typedef _CFReleaseDart = void Function(Pointer<Void> cf);

/// Loads [Location]s lazily on macOS and iOS via CoreFoundation's `CFTimeZone`
/// C API (`CFTimeZoneCreateWithName` + `CFTimeZoneGetData`).
final class DarwinCFTimeZoneLoader implements LocationLoader {
  final _CFStringCreateWithBytesDart _cfStringCreateWithBytes;
  final _CFStringGetLengthDart _cfStringGetLength;
  final _CFStringGetMaximumSizeForEncodingDart
  _cfStringGetMaximumSizeForEncoding;
  final _CFStringGetCStringDart _cfStringGetCString;
  final _CFTimeZoneCreateWithNameDart _cfTimeZoneCreateWithName;
  final _CFTimeZoneGetDataDart _cfTimeZoneGetData;
  final _CFTimeZoneGetSecondsFromGMTDart _cfTimeZoneGetSecondsFromGMT;
  final _CFTimeZoneIsDaylightSavingTimeDart _cfTimeZoneIsDaylightSavingTime;
  final _CFTimeZoneCopyAbbreviationDart _cfTimeZoneCopyAbbreviation;
  final _CFTimeZoneCopyKnownNamesDart _cfTimeZoneCopyKnownNames;
  final _CFDataGetLengthDart _cfDataGetLength;
  final _CFDataGetBytePtrDart _cfDataGetBytePtr;
  final _CFArrayGetCountDart _cfArrayGetCount;
  final _CFArrayGetValueAtIndexDart _cfArrayGetValueAtIndex;
  final _CFReleaseDart _cfRelease;

  DarwinCFTimeZoneLoader._(DynamicLibrary lib)
    : _cfStringCreateWithBytes = lib
          .lookupFunction<
            _CFStringCreateWithBytesNative,
            _CFStringCreateWithBytesDart
          >('CFStringCreateWithBytes'),
      _cfStringGetLength = lib
          .lookupFunction<_CFStringGetLengthNative, _CFStringGetLengthDart>(
            'CFStringGetLength',
          ),
      _cfStringGetMaximumSizeForEncoding = lib
          .lookupFunction<
            _CFStringGetMaximumSizeForEncodingNative,
            _CFStringGetMaximumSizeForEncodingDart
          >('CFStringGetMaximumSizeForEncoding'),
      _cfStringGetCString = lib
          .lookupFunction<_CFStringGetCStringNative, _CFStringGetCStringDart>(
            'CFStringGetCString',
          ),
      _cfTimeZoneCreateWithName = lib
          .lookupFunction<
            _CFTimeZoneCreateWithNameNative,
            _CFTimeZoneCreateWithNameDart
          >('CFTimeZoneCreateWithName'),
      _cfTimeZoneGetData = lib
          .lookupFunction<_CFTimeZoneGetDataNative, _CFTimeZoneGetDataDart>(
            'CFTimeZoneGetData',
          ),
      _cfTimeZoneGetSecondsFromGMT = lib
          .lookupFunction<
            _CFTimeZoneGetSecondsFromGMTNative,
            _CFTimeZoneGetSecondsFromGMTDart
          >('CFTimeZoneGetSecondsFromGMT'),
      _cfTimeZoneIsDaylightSavingTime = lib
          .lookupFunction<
            _CFTimeZoneIsDaylightSavingTimeNative,
            _CFTimeZoneIsDaylightSavingTimeDart
          >('CFTimeZoneIsDaylightSavingTime'),
      _cfTimeZoneCopyAbbreviation = lib
          .lookupFunction<
            _CFTimeZoneCopyAbbreviationNative,
            _CFTimeZoneCopyAbbreviationDart
          >('CFTimeZoneCopyAbbreviation'),
      _cfTimeZoneCopyKnownNames = lib
          .lookupFunction<
            _CFTimeZoneCopyKnownNamesNative,
            _CFTimeZoneCopyKnownNamesDart
          >('CFTimeZoneCopyKnownNames'),
      _cfDataGetLength = lib
          .lookupFunction<_CFDataGetLengthNative, _CFDataGetLengthDart>(
            'CFDataGetLength',
          ),
      _cfDataGetBytePtr = lib
          .lookupFunction<_CFDataGetBytePtrNative, _CFDataGetBytePtrDart>(
            'CFDataGetBytePtr',
          ),
      _cfArrayGetCount = lib
          .lookupFunction<_CFArrayGetCountNative, _CFArrayGetCountDart>(
            'CFArrayGetCount',
          ),
      _cfArrayGetValueAtIndex = lib
          .lookupFunction<
            _CFArrayGetValueAtIndexNative,
            _CFArrayGetValueAtIndexDart
          >('CFArrayGetValueAtIndex'),
      _cfRelease = lib.lookupFunction<_CFReleaseNative, _CFReleaseDart>(
        'CFRelease',
      );

  /// Opens CoreFoundation and returns a [DarwinCFTimeZoneLoader], or `null` if
  /// unavailable.
  static DarwinCFTimeZoneLoader? open() {
    DynamicLibrary lib;
    try {
      lib = DynamicLibrary.open(
        '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
      );
      // ignore: avoid_catching_errors
    } on ArgumentError {
      lib = DynamicLibrary.process();
    }
    try {
      return DarwinCFTimeZoneLoader._(lib);
      // ignore: avoid_catching_errors
    } on ArgumentError {
      return null;
    }
  }

  @override
  Location? load(String name) {
    if (name.isEmpty ||
        name.startsWith('/') ||
        name.contains('..') ||
        name.contains('\x00')) {
      return null;
    }

    final cfName = _toCFString(name);
    if (cfName == nullptr) return null;

    Pointer<Void> cfTz = nullptr;
    try {
      cfTz = _cfTimeZoneCreateWithName(nullptr, cfName, 0);
      if (cfTz == nullptr) return null;

      final cfData = _cfTimeZoneGetData(cfTz);
      if (cfData != nullptr) {
        final length = _cfDataGetLength(cfData);
        if (length > 0) {
          final bytePtr = _cfDataGetBytePtr(cfData);
          if (bytePtr != nullptr) {
            final bytes = Uint8List.fromList(bytePtr.asTypedList(length));
            try {
              final parsed = tzdata.Location.fromBytes(name, bytes);
              return tzfileLocationToNativeLocation(parsed);
            } on tzdata.InvalidZoneInfoDataException {
              // Fall through to fixed-offset fallback below.
            }
          }
        }
      }

      // Fixed-offset zones (e.g. GMT/UTC on some OS versions) may omit a TZif
      // blob; construct a constant-offset Location directly.
      final offsetSeconds = _cfTimeZoneGetSecondsFromGMT(cfTz, 0.0).round();
      final isDst = _cfTimeZoneIsDaylightSavingTime(cfTz, 0.0) != 0;
      var abbreviation = name;
      final cfAbbr = _cfTimeZoneCopyAbbreviation(cfTz, 0.0);
      if (cfAbbr != nullptr) {
        try {
          abbreviation = _fromCFString(cfAbbr) ?? name;
        } finally {
          _cfRelease(cfAbbr);
        }
      }
      return Location(name, [minTime], [0], [
        TimeZone(
          Duration(seconds: offsetSeconds),
          isDst: isDst,
          abbreviation: abbreviation,
        ),
      ]);
    } finally {
      if (cfTz != nullptr) _cfRelease(cfTz);
      _cfRelease(cfName);
    }
  }

  @override
  Iterable<String> availableNames() {
    final array = _cfTimeZoneCopyKnownNames();
    if (array == nullptr) return const [];
    try {
      final count = _cfArrayGetCount(array);
      final names = <String>[];
      for (var i = 0; i < count; i++) {
        final cfStr = _cfArrayGetValueAtIndex(array, i);
        if (cfStr == nullptr) continue;
        final name = _fromCFString(cfStr);
        if (name != null) names.add(name);
      }
      return names;
    } finally {
      _cfRelease(array);
    }
  }

  Pointer<Void> _toCFString(String value) {
    final encoded = utf8.encode(value);
    final ptr = calloc<Uint8>(encoded.length);
    try {
      ptr.asTypedList(encoded.length).setAll(0, encoded);
      return _cfStringCreateWithBytes(
        nullptr,
        ptr,
        encoded.length,
        _kCFStringEncodingUTF8,
        0,
      );
    } finally {
      calloc.free(ptr);
    }
  }

  String? _fromCFString(Pointer<Void> cfStr) {
    final utf16Len = _cfStringGetLength(cfStr);
    final maxSize =
        _cfStringGetMaximumSizeForEncoding(utf16Len, _kCFStringEncodingUTF8) +
        1;
    final buf = calloc<Uint8>(maxSize);
    try {
      if (_cfStringGetCString(cfStr, buf, maxSize, _kCFStringEncodingUTF8) ==
          0) {
        return null;
      }
      return buf.cast<Utf8>().toDartString();
    } finally {
      calloc.free(buf);
    }
  }
}
