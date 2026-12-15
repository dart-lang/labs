// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:io';
import 'dart:typed_data';

import '../location.dart';
import '../location_database.dart';
import '../tools.dart';
import '../tzdata/zicfile.dart' as tzdata;

const int _headerSize = 24;
const int _indexEntrySize = 52;
const int _indexNameSize = 40;

typedef _TzdataEntry = ({int start, int length});

/// Loads [Location]s lazily from Android's concatenated `tzdata` container.
///
/// Android packs compiled TZif files into a single binary archive. See
/// [discover] for where it is located.
final class AndroidTzdataLoader implements LocationLoader {
  final String? _filePath;
  final Uint8List? _inMemoryBytes;
  final Map<String, _TzdataEntry> _index;

  AndroidTzdataLoader._({
    required Map<String, _TzdataEntry> index,
    String? filePath,
    Uint8List? inMemoryBytes,
  }) : _index = index,
       _filePath = filePath,
       _inMemoryBytes = inMemoryBytes;

  /// Searches the standard Android `tzdata` locations, returning the first
  /// valid database found, or `null` if none are available.
  ///
  /// These are the locations bionic reads (see `libc/tzcode/bionic.cpp` in
  /// AOSP):
  ///
  /// - the time zone data module, on Android 10 and later;
  /// - an update installed under `/data`, on Android 6 to 13;
  /// - the runtime module, on Android 10 only;
  /// - the copy on the system image, on all versions.
  ///
  /// Android 10 to 13 prefer the copy under `/data` over the module. The
  /// module comes first here because Android 14 and later no longer read that
  /// copy.
  static AndroidTzdataLoader? discover([List<String>? searchPaths]) {
    final env = Platform.environment;
    final androidTzdataRoot = _envOr(
      env,
      'ANDROID_TZDATA_ROOT',
      '/apex/com.android.tzdata',
    );
    final androidData = _envOr(env, 'ANDROID_DATA', '/data');
    final androidRuntimeRoot = _envOr(
      env,
      'ANDROID_RUNTIME_ROOT',
      '/apex/com.android.runtime',
    );
    final androidRoot = _envOr(env, 'ANDROID_ROOT', '/system');

    final candidates =
        searchPaths ??
        [
          '$androidTzdataRoot/etc/tz/tzdata',
          '$androidData/misc/zoneinfo/current/tzdata',
          '$androidRuntimeRoot/etc/tz/tzdata',
          '$androidRoot/usr/share/zoneinfo/tzdata',
        ];

    for (final path in candidates) {
      final loader = open(path);
      if (loader != null) return loader;
    }
    return null;
  }

  static String _envOr(Map<String, String> env, String key, String fallback) {
    final value = env[key];
    return (value != null && value.isNotEmpty) ? value : fallback;
  }

  /// Opens an Android `tzdata` archive on disk and reads only its index block.
  ///
  /// Returns `null` if the file does not exist, cannot be read, or has an
  /// invalid header or index.
  static AndroidTzdataLoader? open(String path) {
    final file = File(path);
    if (!file.existsSync()) return null;

    RandomAccessFile? raf;
    try {
      raf = file.openSync();
      final fileLength = raf.lengthSync();
      if (fileLength < _headerSize) return null;

      final header = raf.readSync(_headerSize);
      final parsedHeader = _parseHeader(header, fileLength);
      if (parsedHeader == null) return null;

      final indexLength = parsedHeader.dataOffset - parsedHeader.indexOffset;
      raf.setPositionSync(parsedHeader.indexOffset);
      final indexBytes = raf.readSync(indexLength);
      if (indexBytes.length != indexLength) return null;

      final index = _parseIndex(
        indexBytes,
        dataOffset: parsedHeader.dataOffset,
        fileLength: fileLength,
      );
      if (index == null) return null;

      return AndroidTzdataLoader._(index: index, filePath: path);
    } on FileSystemException {
      return null;
    } finally {
      raf?.closeSync();
    }
  }

  /// Parses an Android `tzdata` archive already loaded into memory.
  ///
  /// Returns `null` if [bytes] does not contain a valid `tzdata` container.
  static AndroidTzdataLoader? fromBytes(Uint8List bytes) {
    if (bytes.length < _headerSize) return null;

    final parsedHeader = _parseHeader(
      Uint8List.sublistView(bytes, 0, _headerSize),
      bytes.length,
    );
    if (parsedHeader == null) return null;

    final indexBytes = Uint8List.sublistView(
      bytes,
      parsedHeader.indexOffset,
      parsedHeader.dataOffset,
    );
    final index = _parseIndex(
      indexBytes,
      dataOffset: parsedHeader.dataOffset,
      fileLength: bytes.length,
    );
    if (index == null) return null;

    return AndroidTzdataLoader._(index: index, inMemoryBytes: bytes);
  }

  @override
  Location? load(String name) {
    final entry = _index[name];
    if (entry == null) return null;

    final Uint8List bytes;
    if (_inMemoryBytes case final mem?) {
      bytes = Uint8List.sublistView(
        mem,
        entry.start,
        entry.start + entry.length,
      );
    } else {
      RandomAccessFile? raf;
      try {
        raf = File(_filePath!).openSync();
        raf.setPositionSync(entry.start);
        bytes = raf.readSync(entry.length);
        if (bytes.length != entry.length) return null;
      } on FileSystemException {
        return null;
      } finally {
        raf?.closeSync();
      }
    }

    try {
      final parsed = tzdata.Location.fromBytes(name, bytes);
      return tzfileLocationToNativeLocation(parsed);
    } on tzdata.InvalidZoneInfoDataException {
      return null;
    }
  }

  @override
  Iterable<String> availableNames() => _index.keys;

  static ({int indexOffset, int dataOffset})? _parseHeader(
    Uint8List header,
    int fileLength,
  ) {
    if (header.length < _headerSize) return null;
    // Check leading ASCII "tzdata".
    if (header[0] != 0x74 || // 't'
        header[1] != 0x7a || // 'z'
        header[2] != 0x64 || // 'd'
        header[3] != 0x61 || // 'a'
        header[4] != 0x74 || // 't'
        header[5] != 0x61 || // 'a'
        header[11] != 0) {
      return null;
    }

    final bdata = ByteData.sublistView(header);
    final indexOffset = bdata.getInt32(12);
    final dataOffset = bdata.getInt32(16);

    if (indexOffset < _headerSize ||
        dataOffset <= indexOffset ||
        dataOffset > fileLength) {
      return null;
    }
    if ((dataOffset - indexOffset) % _indexEntrySize != 0) {
      return null;
    }
    return (indexOffset: indexOffset, dataOffset: dataOffset);
  }

  static Map<String, _TzdataEntry>? _parseIndex(
    Uint8List indexBytes, {
    required int dataOffset,
    required int fileLength,
  }) {
    final count = indexBytes.length ~/ _indexEntrySize;
    final bdata = ByteData.sublistView(indexBytes);
    final index = <String, _TzdataEntry>{};

    for (var i = 0; i < count; i++) {
      final base = i * _indexEntrySize;
      var nameEnd = base;
      final maxNameEnd = base + _indexNameSize;
      while (nameEnd < maxNameEnd && indexBytes[nameEnd] != 0) {
        final byte = indexBytes[nameEnd];
        if (byte < 0x20 || byte >= 0x7f) return null;
        nameEnd++;
      }
      if (nameEnd == base) return null;
      final name = String.fromCharCodes(indexBytes, base, nameEnd);

      final relOffset = bdata.getInt32(base + 40);
      final length = bdata.getInt32(base + 44);
      if (relOffset < 0 || length <= 0) return null;

      final start = dataOffset + relOffset;
      if (start > fileLength - length) return null;

      // Like bionic, use the first entry if a name occurs more than once.
      index[name] ??= (start: start, length: length);
    }
    return index;
  }
}
