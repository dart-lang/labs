// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:test/test.dart';
import 'package:timezone/tzdata.dart' as tzdata;

void main() {
  test('zone.tab ignores blank and indented comment lines', () {
    final db = tzdata.LocationDescriptionDatabase.fromString(
      '  # comment\n   \nIL\t+3146+03514\tAsia/Jerusalem\n',
    );
    expect(db.locations, hasLength(1));
    expect(db.locations.single.name, 'Asia/Jerusalem');
  });

  for (final (coordinates, latitude, longitude) in [
    ('+9000+18000', 90.0, 180.0),
    ('-900000-1800000', -90.0, -180.0),
  ]) {
    test('zone.tab accepts boundary coordinates: $coordinates', () {
      final location = tzdata.LocationDescription.fromString(
        'AQ\t$coordinates\tAntarctica/Test',
      );
      expect(location.latitude, latitude);
      expect(location.longitude, longitude);
    });
  }

  for (final line in [
    'IL\tbroken\tAsia/Jerusalem',
    'AQ\t+9001+00000\tAntarctica/Test',
    'AQ\t+900001+0000000\tAntarctica/Test',
    'AQ\t+0000+18001\tAntarctica/Test',
    'AQ\t+000000-1800001\tAntarctica/Test',
    'IL\t+3146+0351401\tAsia/Jerusalem',
    'IL\t+03146+03514\tAsia/Jerusalem',
    'IL\t+3146+3514\tAsia/Jerusalem',
    'IL\t+314601+03514\tAsia/Jerusalem',
    'IL\t+9100+03500\tAsia/Jerusalem',
    'IL\t+3160+03500\tAsia/Jerusalem',
    'IL\t+3159+18100\tAsia/Jerusalem',
    'IL\t+315960+0350000\tAsia/Jerusalem',
    'IL\t+3146+03500',
    'IL',
  ]) {
    test('zone.tab rejects malformed coordinates: $line', () {
      expect(
        () => tzdata.LocationDescription.fromString(line),
        throwsFormatException,
      );
    });
  }

  for (final line in [
    '	+3146+03514	Asia/Jerusalem',
    ' 	+3146+03514	Asia/Jerusalem',
    'IL	+3146+03514	',
    'IL	+3146+03514	  ',
    'US,	+3146+03514	Asia/Jerusalem',
    ',US	+3146+03514	Asia/Jerusalem',
    'US,,IL	+3146+03514	Asia/Jerusalem',
    'US, 	+3146+03514	Asia/Jerusalem',
    'IL	+3146+03514	Asia/Jerusalem	comment	extra',
  ]) {
    test('zone.tab rejects malformed records: $line', () {
      expect(
        () => tzdata.LocationDescription.fromString(line),
        throwsFormatException,
      );
    });
  }
}
