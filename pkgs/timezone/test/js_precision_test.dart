// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:test/test.dart';
import 'package:timezone/timezone.dart';

void main() {
  test('TZDateTime preserves exact milliseconds for far-future years', () {
    // On dart2js, multiplying milliseconds by 1000 exceeds 53-bit double
    // precision beyond year ~4253 and can round down by 1 ms.
    final sentinel = TZDateTime.utc(9999, 12, 31, 23, 59, 59, 997);
    expect(sentinel.millisecond, equals(997));
    expect(
      sentinel.millisecondsSinceEpoch,
      equals(
        DateTime.utc(9999, 12, 31, 23, 59, 59, 997).millisecondsSinceEpoch,
      ),
    );

    final farYear = TZDateTime.utc(4254, 1, 1, 0, 0, 0, 1);
    expect(farYear.millisecond, equals(1));

    final nearMax = TZDateTime.utc(275760, 9, 12, 23, 59, 59, 999);
    expect(nearMax.millisecond, equals(999));
  });

  test(
    'TZDateTime preserves milliseconds and microseconds with non-zero offsets',
    () {
      final plusTwo = Location('Test/PlusTwo', [minTime], [0], const [
        TimeZone(Duration(hours: 2), isDst: false, abbreviation: '+02'),
      ]);
      final minusFive = Location('Test/MinusFive', [minTime], [0], const [
        TimeZone(Duration(hours: -5), isDst: false, abbreviation: '-05'),
      ]);

      final futureUtc = TZDateTime.utc(9999, 12, 31, 23, 59, 59, 997, 456);
      expect(futureUtc.millisecond, equals(997));
      expect(futureUtc.microsecond, equals(456));
      expect(
        futureUtc.millisecondsSinceEpoch,
        equals(
          DateTime.utc(9999, 12, 31, 23, 59, 59, 997).millisecondsSinceEpoch,
        ),
      );

      final futureOffset = TZDateTime(
        plusTwo,
        9999,
        12,
        31,
        23,
        59,
        59,
        997,
        456,
      );
      expect(futureOffset.millisecond, equals(997));
      expect(futureOffset.microsecond, equals(456));
      expect(
        futureOffset.millisecondsSinceEpoch,
        equals(
          DateTime.utc(9999, 12, 31, 21, 59, 59, 997).millisecondsSinceEpoch,
        ),
      );

      final pastOffset = TZDateTime(minusFive, -9999, 1, 1, 0, 0, 0, 1, 234);
      expect(pastOffset.millisecond, equals(1));
      expect(pastOffset.microsecond, equals(234));
      expect(
        pastOffset.millisecondsSinceEpoch,
        equals(DateTime.utc(-9999, 1, 1, 5, 0, 0, 1).millisecondsSinceEpoch),
      );
    },
  );
}
