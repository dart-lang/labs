// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:timezone/src/os/android_tzdata.dart';

Uint8List _buildAndroidTzdata(Map<String, List<int>> zones) {
  final names = zones.keys.toList()..sort();
  const headerSize = 24;
  const entrySize = 52;
  const indexOffset = headerSize;
  final dataOffset = indexOffset + names.length * entrySize;

  final dataBuilder = BytesBuilder();
  final indexBuilder = BytesBuilder();

  for (final name in names) {
    final payload = zones[name]!;
    final relOffset = dataBuilder.length;
    dataBuilder.add(payload);

    final entry = Uint8List(entrySize);
    final nameBytes = name.codeUnits;
    entry.setRange(0, nameBytes.length, nameBytes);
    final bd = ByteData.sublistView(entry);
    bd.setInt32(40, relOffset);
    bd.setInt32(44, payload.length);
    bd.setInt32(48, 0);
    indexBuilder.add(entry);
  }

  final zonetabOffset = dataOffset + dataBuilder.length;
  final header = Uint8List(headerSize);
  header.setRange(0, 11, 'tzdata2026f'.codeUnits);
  final hbd = ByteData.sublistView(header);
  hbd.setInt32(12, indexOffset);
  hbd.setInt32(16, dataOffset);
  hbd.setInt32(20, zonetabOffset);

  return (BytesBuilder()
        ..add(header)
        ..add(indexBuilder.takeBytes())
        ..add(dataBuilder.takeBytes()))
      .takeBytes();
}

Uint8List _buildSlimBerlinTzif() {
  final abbr = [...'CET'.codeUnits, 0];

  Uint8List header() {
    final h = Uint8List(44);
    final bd = ByteData.sublistView(h);
    bd.setUint32(0, 0x545a6966);
    h[4] = 50;
    bd.setInt32(32, 1);
    bd.setInt32(36, 1);
    bd.setInt32(40, abbr.length);
    return h;
  }

  Uint8List body({required bool extended}) {
    final tLen = extended ? 8 : 4;
    final b = Uint8List(tLen + 1 + 6 + abbr.length);
    final bd = ByteData.sublistView(b);
    final ts = DateTime.utc(1996, 10, 27, 1).millisecondsSinceEpoch ~/ 1000;
    if (extended) {
      bd.setInt64(0, ts);
    } else {
      bd.setInt32(0, ts);
    }
    b[tLen] = 0;
    bd.setInt32(tLen + 1, 3600);
    b.setRange(tLen + 7, tLen + 7 + abbr.length, abbr);
    return b;
  }

  return (BytesBuilder()
        ..add(header())
        ..add(body(extended: false))
        ..add(header())
        ..add(body(extended: true))
        ..addByte(0x0a)
        ..add('CET-1CEST,M3.5.0,M10.5.0/3'.codeUnits)
        ..addByte(0x0a))
      .takeBytes();
}

void main() {
  late Uint8List easternBytes;
  late Uint8List archiveBytes;

  setUpAll(() {
    easternBytes = File('test/data/US/Eastern').readAsBytesSync();
    archiveBytes = _buildAndroidTzdata({
      'US/Eastern': easternBytes,
      'Europe/Berlin': _buildSlimBerlinTzif(),
    });
  });

  test('loads zones from in-memory Android tzdata archive', () {
    final loader = AndroidTzdataLoader.fromBytes(archiveBytes)!;
    expect(
      loader.availableNames().toSet(),
      equals({'US/Eastern', 'Europe/Berlin'}),
    );

    final eastern = loader.load('US/Eastern')!;
    expect(eastern.name, 'US/Eastern');
    expect(
      eastern
          .timeZone(DateTime.utc(2020, 7, 1).millisecondsSinceEpoch)
          .abbreviation,
      'EDT',
    );

    final berlin = loader.load('Europe/Berlin')!;
    expect(
      berlin.timeZone(DateTime.utc(2026, 7, 1).millisecondsSinceEpoch).offset,
      const Duration(hours: 2),
    );
    expect(
      berlin.timeZone(DateTime.utc(2026, 1, 15).millisecondsSinceEpoch).offset,
      const Duration(hours: 1),
    );

    expect(loader.load('Does/NotExist'), isNull);
  });

  test('opens and discovers Android tzdata archive from disk', () {
    final tempDir = Directory.systemTemp.createTempSync('android_tzdata_test_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final filePath = '${tempDir.path}/tzdata';
    File(filePath).writeAsBytesSync(archiveBytes);

    final loader = AndroidTzdataLoader.discover([
      '${tempDir.path}/missing',
      filePath,
    ])!;
    expect(loader.availableNames(), contains('Europe/Berlin'));
    final berlin = loader.load('Europe/Berlin')!;
    expect(
      berlin.timeZone(DateTime.utc(2045, 7, 1).millisecondsSinceEpoch).offset,
      const Duration(hours: 2),
    );
  });

  test('rejects invalid or truncated archives', () {
    expect(AndroidTzdataLoader.fromBytes(Uint8List(10)), isNull);

    final badMagic = Uint8List.fromList(archiveBytes);
    badMagic[0] = 0x58;
    expect(AndroidTzdataLoader.fromBytes(badMagic), isNull);

    final truncated = Uint8List.sublistView(archiveBytes, 0, 50);
    expect(AndroidTzdataLoader.fromBytes(truncated), isNull);
  });
}
