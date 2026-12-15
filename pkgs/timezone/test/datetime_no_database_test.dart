// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:test/test.dart';
import 'package:timezone/src/env.dart' show resetToPlatformDatabase;
import 'package:timezone/timezone.dart';

void main() {
  group('Without explicit initializeTimeZones call', () {
    test('Can construct TZDateTime.utc', () {
      TZDateTime.utc(2019);
    });

    test('getLocation resolves from the host platform by default', () {
      expect(getLocation('America/New_York').name, 'America/New_York');
    }, testOn: 'vm && (linux || mac-os)');

    test('getLocation throws $LocationNotFoundException after clearing the '
        'database', () {
      addTearDown(resetToPlatformDatabase);
      timeZoneDatabase.clear();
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
    }, testOn: 'vm && (linux || mac-os)');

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
    }, testOn: '!(vm && (linux || mac-os))');
  });
}
