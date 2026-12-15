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

const Set<String> _ignoredTopLevelEntries = {
  'posix',
  'right',
  'posixrules',
  'localtime',
  'leapseconds',
  'leap-seconds.list',
  'tzdata.zi',
  'zone.tab',
  'zone1970.tab',
  'zonenow.tab',
  'iso3166.tab',
  'SECURITY',
  '+VERSION',
};

/// Loads [Location]s lazily from a POSIX `zoneinfo` directory tree.
final class PosixZoneinfoLoader implements LocationLoader {
  final String rootDir;

  PosixZoneinfoLoader(this.rootDir);

  /// Searches `$TZDIR` and standard POSIX `zoneinfo` directories, returning a
  /// loader for the first existing directory, or `null` if none are found.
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
      if (Directory(dir).existsSync()) {
        return PosixZoneinfoLoader(dir);
      }
    }
    return null;
  }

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

    if (!_hasTzifMagic(bytes)) return null;

    try {
      final parsed = tzdata.Location.fromBytes(name, bytes);
      return tzfileLocationToNativeLocation(parsed);
    } on tzdata.InvalidZoneInfoDataException {
      return null;
    }
  }

  @override
  Iterable<String> availableNames() {
    final names = <String>[];
    final root = Directory(rootDir);
    if (!root.existsSync()) return names;

    void walk(Directory dir, String prefix) {
      final List<FileSystemEntity> entries;
      try {
        entries = dir.listSync(followLinks: false);
      } on FileSystemException {
        return;
      }

      for (final entity in entries) {
        final base = p.basename(entity.path);
        if (base.isEmpty || base.startsWith('.')) continue;
        if (prefix.isEmpty && _ignoredTopLevelEntries.contains(base)) continue;
        if (base.endsWith('.tab') ||
            base.endsWith('.list') ||
            base.endsWith('.zi')) {
          continue;
        }

        final relName = prefix.isEmpty ? base : '$prefix/$base';
        final type = FileSystemEntity.typeSync(entity.path);
        if (type == FileSystemEntityType.directory) {
          walk(Directory(entity.path), relName);
        } else if (type == FileSystemEntityType.file) {
          if (_fileHasTzifMagic(entity.path)) {
            names.add(relName);
          }
        }
      }
    }

    walk(root, '');
    names.sort();
    return names;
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
      if (segment.isEmpty || segment == '.' || segment == '..') {
        return false;
      }
    }
    return true;
  }

  static bool _hasTzifMagic(List<int> bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0x54 && // 'T'
      bytes[1] == 0x5a && // 'Z'
      bytes[2] == 0x69 && // 'i'
      bytes[3] == 0x66; // 'f'

  static bool _fileHasTzifMagic(String path) {
    try {
      final raf = File(path).openSync();
      try {
        final header = raf.readSync(4);
        return _hasTzifMagic(header);
      } finally {
        raf.closeSync();
      }
    } on FileSystemException {
      return false;
    }
  }
}
