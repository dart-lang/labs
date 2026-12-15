// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm')
library;

import 'package:test/test.dart';
import 'package:timezone/src/os/windows_icu.dart';

void main() {
  group('WindowsIcuLoader.resolveAbbreviation', () {
    String resolve(String icuAbbr, Duration offset) =>
        WindowsIcuLoader.resolveAbbreviation(icuAbbr, offset, 'Zone/Name');

    test('keeps names which are not GMT offsets', () {
      expect(resolve('EST', const Duration(hours: -5)), 'EST');
      // New York local mean time before 1883: ICU has no name for it.
      expect(
        resolve('EST', -const Duration(hours: 4, minutes: 56, seconds: 2)),
        'EST',
      );
      expect(resolve('UTC', Duration.zero), 'UTC');
    });

    test('keeps GMT offsets which match the offset', () {
      expect(resolve('GMT', Duration.zero), 'GMT');
      expect(resolve('GMT+1', const Duration(hours: 1)), 'GMT+1');
      expect(resolve('GMT-10', const Duration(hours: -10)), 'GMT-10');
      expect(
        resolve('GMT+5:30', const Duration(hours: 5, minutes: 30)),
        'GMT+5:30',
      );
    });

    test('rewrites GMT offsets which do not match the offset', () {
      expect(resolve('GMT', const Duration(hours: 1)), 'GMT+1');
      expect(resolve('GMT+1', Duration.zero), 'GMT');
      expect(resolve('GMT+1', const Duration(hours: 2)), 'GMT+2');
      expect(resolve('GMT-3', const Duration(hours: -2)), 'GMT-2');
      expect(
        resolve('GMT+5:30', const Duration(hours: 6, minutes: 30)),
        'GMT+6:30',
      );
      expect(
        resolve('GMT+1', const Duration(minutes: 53, seconds: 28)),
        'GMT+0:53:28',
      );
      expect(
        resolve('GMT', -const Duration(minutes: 1, seconds: 15)),
        'GMT-0:01:15',
      );
      expect(
        resolve('GMT-10', -const Duration(hours: 9, minutes: 30)),
        'GMT-9:30',
      );
      expect(
        resolve('GMT+9', const Duration(hours: 9, minutes: 18, seconds: 59)),
        'GMT+9:18:59',
      );
    });

    test('falls back to the zone name without an ICU name', () {
      expect(resolve('', const Duration(hours: 1)), 'Zone/Name');
    });
  });
}
