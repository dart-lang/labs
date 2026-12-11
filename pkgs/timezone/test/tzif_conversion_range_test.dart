// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm')
library;

import 'package:test/test.dart';
import 'package:timezone/src/tools.dart';
import 'package:timezone/timezone.dart';
import 'package:timezone/tzdata.dart' as tzfile;

void main() {
  test('conversion preserves the active zones at the DateTime limits', () {
    final loc = tzfile.Location(
      'Test/Zone',
      [-(1 << 62), -(1 << 61), 0, maxTime ~/ 1000 + 1],
      [0, 1, 0, 1],
      ['OLD', 'NEW'],
      [
        const tzfile.TimeZone(0, isDst: false, abbreviationIndex: 0),
        const tzfile.TimeZone(3600, isDst: true, abbreviationIndex: 1),
      ],
      [],
      [],
      [],
      [],
    );
    final converted = tzfileLocationToNativeLocation(loc);
    expect(converted.transitionAt, [minTime, 0]);
    expect(converted.timeZone(minTime).abbreviation, 'NEW');
    expect(converted.timeZone(maxTime).abbreviation, 'OLD');
  });

  const standardA = tzfile.TimeZone(0, isDst: false, abbreviationIndex: 0);
  const standardB = tzfile.TimeZone(3600, isDst: false, abbreviationIndex: 1);

  tzfile.Location source(
    List<int> transitionAt,
    List<int> transitionZone, [
    List<tzfile.TimeZone> zones = const [standardA, standardB],
  ]) => tzfile.Location(
    'Test/Zone',
    transitionAt,
    transitionZone,
    ['A', 'B'],
    zones,
    [],
    [],
    [],
    [],
  );

  test('a discarded late transition keeps the original initial zone', () {
    // Zone 0 (DST) is used only by the late transition, so dropping it without
    // preserving the initial zone would trigger case 1 and pick zone 0 instead
    // of the first non-DST zone (zone 1).
    const dstA = tzfile.TimeZone(3600, isDst: true, abbreviationIndex: 0);
    final converted = tzfileLocationToNativeLocation(
      source([0, 1 << 62], [1, 0], [dstA, standardB]),
    );
    expect(converted.transitionAt, [minTime, 0]);
    expect(converted.transitionZone, [1, 1]);
    expect(converted.timeZone(minTime).abbreviation, 'B');
    expect(converted.timeZone(maxTime).abbreviation, 'B');
  });

  test('transitions exactly at the DateTime limits are kept', () {
    final converted = tzfileLocationToNativeLocation(
      source([minTime ~/ 1000, 0, maxTime ~/ 1000], [1, 0, 1]),
    );
    expect(converted.transitionAt, [minTime, 0, maxTime]);
    expect(converted.timeZone(minTime).abbreviation, 'B');
    expect(converted.timeZone(maxTime - 1).abbreviation, 'A');
    expect(converted.timeZone(maxTime).abbreviation, 'B');
  });

  test('a late transition without zones does not fail', () {
    final converted = tzfileLocationToNativeLocation(
      source([maxTime ~/ 1000 + 1], [0], []),
    );
    expect(converted.transitionAt, isEmpty);
    expect(converted.timeZone(0), TimeZone.UTC);
  });

  test('dropped late transition falls back to unreferenced non-DST zone', () {
    const dstA = tzfile.TimeZone(3600, isDst: true, abbreviationIndex: 0);
    final converted = tzfileLocationToNativeLocation(
      source([maxTime ~/ 1000 + 1], [0], [dstA, standardB]),
    );
    expect(converted.transitionAt, [minTime]);
    expect(converted.transitionZone, [1]);
    expect(converted.timeZone(0).abbreviation, 'B');
  });
}
