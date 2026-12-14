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
}
