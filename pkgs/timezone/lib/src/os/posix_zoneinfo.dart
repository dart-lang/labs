// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../location.dart';
import '../location_database.dart';
import '../tools.dart';
import '../tzdata/zicfile.dart' as tzdata;

const List<String> _defaultZoneinfoDirs = [
  '/usr/share/zoneinfo',
  '/usr/share/lib/zoneinfo',
  '/usr/lib/locale/TZ',
];

// Fuchsia TZif2 directories (see cctz `time_zone_info.cc`).
const List<String> _fuchsiaZoneinfoDirs = [
  '/config/tzdata/zoneinfo/tzif2',
  '/config/data/tzdata/zoneinfo/tzif2',
  '/pkg/data/tzdata/zoneinfo/tzif2',
  '/data/tzdata/zoneinfo/tzif2',
];

// Top-level entries that hold TZif data but are not time zone names. Other
// entries that are not time zones, such as `zone.tab` or `tzdata.zi`, need no
// entry here: they do not start with the TZif magic.
const Set<String> _ignoredTopLevelEntries = {
  'posix',
  'right',
  'posixrules',
  'localtime',
};

/// Loads [Location]s lazily from a POSIX `zoneinfo` directory tree.
final class PosixZoneinfoLoader implements LocationLoader {
  final String rootDir;

  PosixZoneinfoLoader(this.rootDir);

  /// Searches `$TZDIR` and standard POSIX `zoneinfo` directories, returning a
  /// loader for the first existing directory containing TZif files, or `null`
  /// if none are found.
  static PosixZoneinfoLoader? discover([List<String>? searchDirs]) {
    final candidates =
        searchDirs ??
        [
          if (Platform.environment['TZDIR'] case final tzDir?
              when tzDir.isNotEmpty)
            tzDir,
          ..._defaultZoneinfoDirs,
        ];
    for (final dir in candidates) {
      if (_tzifNames(Directory(dir), '', {}).isNotEmpty) {
        return PosixZoneinfoLoader(dir);
      }
    }
    return null;
  }

  /// Searches `$TZDIR`, Fuchsia TZif2 directories, and standard POSIX
  /// `zoneinfo` directories.
  static PosixZoneinfoLoader? discoverFuchsia() => discover([
    if (Platform.environment['TZDIR'] case final tzDir? when tzDir.isNotEmpty)
      tzDir,
    ..._fuchsiaZoneinfoDirs,
    ..._defaultZoneinfoDirs,
  ]);

  @override
  Location? load(String name) {
    if (!_isValidZoneName(name)) return null;

    final filePath = p.joinAll([rootDir, ...name.split('/')]);
    if (!FileSystemEntity.isFileSync(filePath)) return null;

    final Uint8List bytes;
    try {
      bytes = File(filePath).readAsBytesSync();
    } on FileSystemException {
      return null;
    }

    try {
      final parsed = tzdata.Location.fromBytes(name, bytes);
      return tzfileLocationToNativeLocation(parsed);
    } on tzdata.InvalidZoneInfoDataException {
      return null;
    }
  }

  @override
  Iterable<String> availableNames() =>
      _tzifNames(Directory(rootDir), '', {}).toList()..sort();

  /// The names of the TZif files below [dir], each starting with [prefix].
  ///
  /// [ancestors] holds the resolved paths of the directories that are being
  /// listed, to stop at a symlink that points back to one of them.
  static Iterable<String> _tzifNames(
    Directory dir,
    String prefix,
    Set<String> ancestors,
  ) sync* {
    final String resolved;
    final List<FileSystemEntity> entries;
    try {
      resolved = dir.resolveSymbolicLinksSync();
      if (ancestors.contains(resolved)) return;
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }

    ancestors.add(resolved);
    for (final entity in entries) {
      final base = p.basename(entity.path);
      if (base.startsWith('.')) continue;
      if (prefix.isEmpty && _ignoredTopLevelEntries.contains(base)) continue;

      final name = '$prefix$base';
      final type = FileSystemEntity.typeSync(entity.path);
      if (type == FileSystemEntityType.directory) {
        yield* _tzifNames(Directory(entity.path), '$name/', ancestors);
      } else if (type == FileSystemEntityType.file &&
          _fileHasTzifMagic(entity.path)) {
        yield name;
      }
    }
    ancestors.remove(resolved);
  }

  static bool _isValidZoneName(String name) {
    if (name.isEmpty ||
        name.startsWith('/') ||
        name.endsWith('/') ||
        name.contains('\\') ||
        name.contains('\x00')) {
      return false;
    }
    final segments = name.split('/');
    if (_ignoredTopLevelEntries.contains(segments.first)) return false;
    for (final segment in segments) {
      if (segment.isEmpty || segment.startsWith('.')) {
        return false;
      }
    }
    return true;
  }

  static bool _fileHasTzifMagic(String path) {
    try {
      final raf = File(path).openSync();
      try {
        final header = raf.readSync(4);
        return header.length == 4 &&
            header[0] == 0x54 && // 'T'
            header[1] == 0x5a && // 'Z'
            header[2] == 0x69 && // 'i'
            header[3] == 0x66; // 'f'
      } finally {
        raf.closeSync();
      }
    } on FileSystemException {
      return false;
    }
  }
}
