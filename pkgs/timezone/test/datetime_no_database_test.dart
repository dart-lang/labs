// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:test/test.dart';
import 'package:timezone/timezone.dart';

void main() {
  group('Without initializing timezone database', () {
    test('Can still construct TZDateTime.utc', () {
      final t = TZDateTime.utc(2019);
      expect(t.isUtc, isTrue);
      expect(t.isLocal, isTrue);
      expect(t.toLocal(), equals(t));
    });

    test('local defaults to UTC before initializing database', () {
      expect(identical(local, UTC), isTrue);
      final t = TZDateTime.local(2019, 6, 15, 12);
      expect(t.isUtc, isTrue);
      expect(t.isLocal, isTrue);
      expect(t.toString(), equals('2019-06-15 12:00:00.000Z'));

      final plusTwo = Location('Test/PlusTwo', [minTime], [0], const [
        TimeZone(Duration(hours: 2), isDst: false, abbreviation: '+02'),
      ]);
      final custom = TZDateTime(plusTwo, 2019, 6, 15, 14);
      expect(custom.isLocal, isFalse);
      expect(custom.toLocal(), equals(t));
    });

    test('getLocation throws $LocationNotFoundException with message about the '
        'database not being initialized', () {
      expect(
        () => getLocation('America/New_York'),
        throwsA(
          const TypeMatcher<LocationNotFoundException>().having(
            (e) => e.msg,
            'msg',
            contains('database'),
          ),
        ),
      );
    });
  });
}
