// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:timezone/src/os/posix_zoneinfo.dart';

Uint8List _minimalTzifV2(String footer) {
  Uint8List header(int version) {
    final bytes = Uint8List(44);
    final data = ByteData.sublistView(bytes);
    bytes.setRange(0, 4, [0x54, 0x5a, 0x69, 0x66]); // TZif
    bytes[4] = version;
    data.setInt32(36, 1); // tzh_typecnt = 1
    data.setInt32(40, 4); // tzh_charcnt = 4
    return bytes;
  }

  Uint8List body() {
    final bytes = Uint8List(10);
    bytes.setRange(6, 10, [0x55, 0x54, 0x43, 0x00]); // UTC\0
    return bytes;
  }

  final builder = BytesBuilder()
    ..add(header(50))
    ..add(body())
    ..add(header(50))
    ..add(body())
    ..add([10, ...footer.codeUnits, 10]);
  return builder.takeBytes();
}

void _writeBytes(String path, List<int> bytes) =>
    File(path).writeAsBytesSync(bytes);

void main() {
  test('discover skips missing and empty directories', () {
    final tempDir = Directory.systemTemp.createTempSync('posix_zoneinfo_test_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final emptyDir = Directory(p.join(tempDir.path, 'empty'))..createSync();
    final nonTzifDir = Directory(p.join(tempDir.path, 'non_tzif'))
      ..createSync();
    File(p.join(nonTzifDir.path, 'README')).writeAsStringSync('not tzif');

    final validDir = Directory(p.join(tempDir.path, 'valid'))..createSync();
    final regionDir = Directory(p.join(validDir.path, 'Etc'))..createSync();
    _writeBytes(p.join(regionDir.path, 'UTC'), _minimalTzifV2('UTC0'));

    expect(
      PosixZoneinfoLoader.discover([
        p.join(tempDir.path, 'missing'),
        emptyDir.path,
        nonTzifDir.path,
      ]),
      isNull,
    );

    final loader = PosixZoneinfoLoader.discover([
      emptyDir.path,
      nonTzifDir.path,
      validDir.path,
    ])!;
    expect(loader.rootDir, validDir.path);
    expect(loader.availableNames(), ['Etc/UTC']);
    expect(loader.load('Etc/UTC')?.name, 'Etc/UTC');
  });

  test('ignores metadata entries, corrupt TZif and traversal', () {
    final tempDir = Directory.systemTemp.createTempSync('posix_zoneinfo_test_');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final tzif = _minimalTzifV2('UTC0');

    final root = Directory(p.join(tempDir.path, 'zoneinfo'))..createSync();
    final etcDir = Directory(p.join(root.path, 'Etc'))..createSync();
    _writeBytes(p.join(etcDir.path, 'UTC'), tzif);
    _writeBytes(p.join(etcDir.path, 'Corrupt'), [0x54, 0x5a, 0x69, 0x66, 0]);
    // Entries that are not time zones.
    _writeBytes(p.join(etcDir.path, '.hidden'), tzif);
    _writeBytes(p.join(root.path, 'localtime'), tzif);
    _writeBytes(p.join(root.path, 'zone.tab'), 'not TZif'.codeUnits);
    final posixDir = Directory(p.join(root.path, 'posix'))..createSync();
    _writeBytes(p.join(posixDir.path, 'UTC'), tzif);
    // A TZif file next to the zoneinfo directory.
    final outside = Directory(p.join(tempDir.path, 'outside'))..createSync();
    _writeBytes(p.join(outside.path, 'UTC'), tzif);

    final loader = PosixZoneinfoLoader(root.path);
    // `Etc/Corrupt` is listed because it starts with the TZif magic.
    expect(loader.availableNames(), ['Etc/Corrupt', 'Etc/UTC']);
    expect(loader.load('Etc/UTC')?.name, 'Etc/UTC');
    expect(loader.load('Etc/Corrupt'), isNull);

    // Except for the empty name, each of these names leads to a TZif file.
    for (final bad in [
      '',
      '/Etc/UTC',
      'Etc/UTC/',
      'Etc//UTC',
      'Etc/../Etc/UTC',
      '../outside/UTC',
      'Etc/.hidden',
      if (Platform.isWindows) r'Etc\UTC',
      'Etc/UTC\x00',
      'posix/UTC',
      'localtime',
    ]) {
      expect(loader.load(bad), isNull, reason: 'should reject "$bad"');
    }
  });

  test('follows directory symlinks without looping', () {
    final tempDir = Directory.systemTemp.createTempSync('posix_zoneinfo_test_');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final tzif = _minimalTzifV2('UTC0');

    // A directory with a link back to its parent.
    final loop = Directory(p.join(tempDir.path, 'loop'))..createSync();
    final loopEtc = Directory(p.join(loop.path, 'Etc'))..createSync();
    _writeBytes(p.join(loopEtc.path, 'UTC'), tzif);
    Link(p.join(loopEtc.path, 'back')).createSync(loop.path);
    expect(PosixZoneinfoLoader(loop.path).availableNames(), ['Etc/UTC']);

    // A directory that is reachable under two names.
    final alias = Directory(p.join(tempDir.path, 'alias'))..createSync();
    final aliasEtc = Directory(p.join(alias.path, 'Etc'))..createSync();
    _writeBytes(p.join(aliasEtc.path, 'UTC'), tzif);
    Link(p.join(alias.path, 'Alias')).createSync(aliasEtc.path);
    final loader = PosixZoneinfoLoader(alias.path);
    expect(loader.availableNames(), ['Alias/UTC', 'Etc/UTC']);
    expect(loader.load('Alias/UTC')?.name, 'Alias/UTC');
  }, testOn: '!windows');
}
