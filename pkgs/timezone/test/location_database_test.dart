// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:test/test.dart';
import 'package:timezone/timezone.dart';

void main() {
  test('locations reflects the database and cannot be modified', () {
    final db = LocationDatabase()..add(UTC);
    final locations = db.locations;
    expect(locations.keys, ['Etc/UTC']);
    expect(locations.clear, throwsUnsupportedError);
    expect(() => locations['Etc/UTC'] = UTC, throwsUnsupportedError);
    expect(() => locations.remove('Etc/UTC'), throwsUnsupportedError);

    db.clear();
    expect(locations, isEmpty);
  });
}
