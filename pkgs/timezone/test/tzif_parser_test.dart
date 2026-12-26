// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:timezone/tzdata.dart' as tzdata;

Uint8List _header(int version, {int leapCount = 2}) {
  final bytes = Uint8List(44);
  final data = ByteData.sublistView(bytes);
  data.setUint32(0, 0x545a6966); // TZif
  bytes[4] = version;
  data.setInt32(20, 1); // tzh_ttisgmtcnt
  data.setInt32(24, 1); // tzh_ttisstdcnt
  data.setInt32(28, leapCount);
  data.setInt32(32, 1); // tzh_timecnt
  data.setInt32(36, 1); // tzh_typecnt
  data.setInt32(40, 4); // tzh_charcnt
  return bytes;
}

Uint8List _body({required bool extended}) {
  final timeBytes = extended ? 8 : 4;
  final leapBytes = extended ? 12 : 8;
  final bytes = Uint8List(timeBytes + 1 + 6 + 4 + leapBytes * 2 + 2);
  final data = ByteData.sublistView(bytes);
  if (extended) {
    data.setInt64(0, 0);
  } else {
    data.setInt32(0, 0);
  }
  bytes[timeBytes] = 0; // transition zone index
  final typeOffset = timeBytes + 1;
  data.setInt32(typeOffset, 3600);
  bytes[typeOffset + 4] = 0; // not DST
  bytes[typeOffset + 5] = 0; // abbreviation offset
  bytes.setRange(typeOffset + 6, typeOffset + 10, [84, 83, 84, 0]);
  final leapOffset = typeOffset + 10;
  for (var i = 0; i < 2; i++) {
    if (extended) {
      data.setInt64(leapOffset + i * leapBytes, (i + 1) * 1000);
    } else {
      data.setInt32(leapOffset + i * leapBytes, (i + 1) * 1000);
    }
    data.setInt32(leapOffset + i * leapBytes + timeBytes, i + 1);
  }
  bytes[bytes.length - 2] = 1;
  bytes[bytes.length - 1] = 1;
  return bytes;
}

Uint8List _tzif(int version) {
  final builder = BytesBuilder()
    ..add(_header(version))
    ..add(_body(extended: false));
  if (version != 0) {
    builder
      ..add(_header(version))
      ..add(_body(extended: true))
      ..add([10, 85, 84, 67, 48, 10]); // POSIX TZ footer
  }
  return builder.takeBytes();
}

void main() {
  for (final version in [0, 50, 51, 52]) {
    test('parses two independent leap records in TZif version $version', () {
      final zone = tzdata.Location.fromBytes('Test/Zone', _tzif(version));
      expect(zone.transitionAt, [0]);
      expect(zone.transitionZone, [0]);
      expect(zone.abbreviations, ['TST']);
      expect(zone.leapAt, [1000, 2000]);
      expect(zone.leapDiff, [1, 2]);
      expect(zone.isStd, [1]);
      expect(zone.isUtc, [1]);
      expect(zone.footer, version == 0 ? isNull : 'UTC0');
    });
  }

  test('truncated files throw a domain-specific exception', () {
    expect(
      () => tzdata.Location.fromBytes('Test/Zone', [0, 1, 2]),
      throwsA(isA<tzdata.InvalidZoneInfoDataException>()),
    );
  });

  for (final version in [0, 50]) {
    final layout = _Layout(version);

    group('TZif version $version', () {
      test('truncated data block is rejected', () {
        final bytes = _tzif(version).sublist(0, layout.dataStart + 10);
        expect(() => _parse(bytes), _throwsInvalid());
      });

      test('invalid transition zone index is rejected', () {
        final bytes = _tzif(version);
        bytes[layout.zoneIndex] = 255;
        expect(() => _parse(bytes), _throwsInvalid());
      });

      test('invalid DST flag is rejected', () {
        final bytes = _tzif(version);
        bytes[layout.type + 4] = 2;
        expect(() => _parse(bytes), _throwsInvalid());
      });

      test('invalid abbreviation offset is rejected', () {
        final bytes = _tzif(version);
        bytes[layout.type + 5] = 255;
        expect(() => _parse(bytes), _throwsInvalid());
      });

      test('unterminated abbreviation is rejected', () {
        final bytes = _tzif(version);
        bytes[layout.type + 6 + 3] = 65;
        expect(() => _parse(bytes), _throwsInvalid());
      });

      test('non-ASCII abbreviation is rejected', () {
        final bytes = _tzif(version);
        bytes[layout.type + 6] = 0xe9;
        expect(() => _parse(bytes), _throwsInvalid());
      });

      for (final (field, offset, value) in [
        ('tzh_typecnt == 0', 16, 0),
        ('negative tzh_timecnt', 12, -1),
        ('negative tzh_leapcnt', 8, -1),
        ('tzh_charcnt == 0', 20, 0),
        ('mismatched tzh_ttisstdcnt', 4, 2),
        ('mismatched tzh_ttisgmtcnt', 0, 2),
      ]) {
        test('$field is rejected', () {
          final bytes = _tzif(version);
          ByteData.sublistView(bytes).setInt32(layout.counts + offset, value);
          expect(
            () => _parse(bytes),
            _throwsInvalid('Invalid TZif section counts'),
          );
        });
      }
    });
  }

  test('truncated second header is rejected', () {
    final bytes = _tzif(50).sublist(0, _Layout.v1Length + 30);
    expect(() => _parse(bytes), _throwsInvalid());
  });

  test('flag sections may be omitted', () {
    final bytes = _tzif(0);
    final data = ByteData.sublistView(bytes);
    data.setInt32(20, 0); // tzh_ttisgmtcnt
    data.setInt32(24, 0); // tzh_ttisstdcnt
    final zone = _parse(bytes.sublist(0, bytes.length - 2));
    expect(zone.isStd, isEmpty);
    expect(zone.isUtc, isEmpty);
  });

  test('TZif v2 reads the footer up to its closing newline', () {
    final validV2 = _tzif(50);
    // Strip trailing "\nUTC0\n" (6 bytes).
    final withoutFooter = validV2.sublist(0, validV2.length - 6);
    String? footer(List<int> tail) =>
        _parse([...withoutFooter, ...tail]).footer;

    // tzfile(5): "Future changes to the format may append more data."
    expect(footer([10, 85, 84, 67, 48, 10, 1, 2, 10]), 'UTC0');

    // A file without a well-formed footer still parses.
    expect(footer([]), isNull);
    expect(footer([10]), isNull);
    expect(footer([10, 10]), isNull);
    expect(footer([10, 85, 84, 67]), isNull); // No closing newline.
    expect(footer([85, 84, 67, 48, 10]), isNull); // No opening newline.
  });
}

tzdata.Location _parse(List<int> bytes) =>
    tzdata.Location.fromBytes('Test/Zone', bytes);

Matcher _throwsInvalid([String? message]) {
  var matcher = isA<tzdata.InvalidZoneInfoDataException>();
  if (message != null) {
    matcher = matcher.having((e) => e.msg, 'msg', message);
  }
  return throwsA(matcher);
}

/// Offsets inside the section that [_tzif] makes the parser read.
class _Layout {
  static const v1Length = 44 + 4 + 1 + 6 + 4 + 8 * 2 + 2;

  final int dataStart;
  final int timeSize;

  _Layout(int version)
    : dataStart = version == 0 ? 44 : v1Length + 44,
      timeSize = version == 0 ? 4 : 8;

  int get counts => dataStart - 24;
  int get zoneIndex => dataStart + timeSize;
  int get type => zoneIndex + 1;
}
