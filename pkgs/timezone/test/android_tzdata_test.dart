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

  test('rejects empty index, misaligned index, and out-of-bounds entries', () {
    const indexOffset = 24;
    const entrySize = 52;
    final dataOffset = ByteData.sublistView(archiveBytes).getInt32(16);

    // Empty index (dataOffset == indexOffset == 24).
    final emptyIndex = Uint8List(24);
    emptyIndex.setRange(0, 11, 'tzdata2026f'.codeUnits);
    ByteData.sublistView(emptyIndex)
      ..setInt32(12, 24)
      ..setInt32(16, 24)
      ..setInt32(20, 24);
    expect(AndroidTzdataLoader.fromBytes(emptyIndex), isNull);

    // Non-NUL byte at header[11].
    final badTerminator = Uint8List.fromList(archiveBytes);
    badTerminator[11] = 0x20;
    expect(AndroidTzdataLoader.fromBytes(badTerminator), isNull);

    // Misaligned index length (not a multiple of 52 bytes): 10 extra bytes
    // between the index and the data, which the entries still point into.
    final misaligned = Uint8List.fromList([
      ...archiveBytes.take(dataOffset),
      ...Uint8List(10),
      ...archiveBytes.skip(dataOffset),
    ]);
    ByteData.sublistView(misaligned).setInt32(16, dataOffset + 10);
    expect(AndroidTzdataLoader.fromBytes(misaligned), isNull);

    // Index offset before the end of the header.
    final badIndexOffset = Uint8List.fromList(archiveBytes);
    ByteData.sublistView(badIndexOffset)
      ..setInt32(12, indexOffset - entrySize)
      ..setInt32(16, indexOffset);
    expect(AndroidTzdataLoader.fromBytes(badIndexOffset), isNull);

    // Entry length extends beyond end of file.
    final badLength = Uint8List.fromList(archiveBytes);
    final tooLong = archiveBytes.length + 1;
    ByteData.sublistView(badLength).setInt32(indexOffset + 44, tooLong);
    expect(AndroidTzdataLoader.fromBytes(badLength), isNull);

    // Empty entry.
    final zeroLength = Uint8List.fromList(archiveBytes);
    ByteData.sublistView(zeroLength).setInt32(indexOffset + 44, 0);
    expect(AndroidTzdataLoader.fromBytes(zeroLength), isNull);

    // Negative relative offset.
    final negOffset = Uint8List.fromList(archiveBytes);
    ByteData.sublistView(negOffset).setInt32(indexOffset + 40, -1);
    expect(AndroidTzdataLoader.fromBytes(negOffset), isNull);

    // Empty name, and a name with a control character.
    final emptyName = Uint8List.fromList(archiveBytes);
    emptyName[indexOffset] = 0;
    expect(AndroidTzdataLoader.fromBytes(emptyName), isNull);
    final badName = Uint8List.fromList(archiveBytes);
    badName[indexOffset] = 0x0a;
    expect(AndroidTzdataLoader.fromBytes(badName), isNull);
  });

  test('uses the first entry for a name that occurs twice', () {
    const indexOffset = 24;
    const entrySize = 52;

    // The index is sorted, so the entries are Europe/Berlin and US/Eastern.
    // Give the second entry the name of the first.
    final duplicate = Uint8List.fromList(archiveBytes);
    duplicate.setRange(
      indexOffset + entrySize,
      indexOffset + entrySize + 40,
      archiveBytes,
      indexOffset,
    );

    final loader = AndroidTzdataLoader.fromBytes(duplicate)!;
    expect(loader.availableNames(), ['Europe/Berlin']);
    expect(
      loader
          .load('Europe/Berlin')!
          .timeZone(DateTime.utc(2026, 7, 1).millisecondsSinceEpoch)
          .offset,
      const Duration(hours: 2),
    );
  });

  test('discover skips empty or corrupt archive to open fallback', () {
    final tempDir = Directory.systemTemp.createTempSync('android_tzdata_test_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final emptyPath = '${tempDir.path}/empty_tzdata';
    final emptyIndex = Uint8List(24);
    emptyIndex.setRange(0, 11, 'tzdata2026f'.codeUnits);
    ByteData.sublistView(emptyIndex)
      ..setInt32(12, 24)
      ..setInt32(16, 24)
      ..setInt32(20, 24);
    File(emptyPath).writeAsBytesSync(emptyIndex);

    final validPath = '${tempDir.path}/valid_tzdata';
    File(validPath).writeAsBytesSync(archiveBytes);

    final loader = AndroidTzdataLoader.discover([emptyPath, validPath])!;
    expect(loader.availableNames(), contains('Europe/Berlin'));
  });
}
