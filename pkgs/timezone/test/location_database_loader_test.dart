// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:test/test.dart';
import 'package:timezone/data/latest.dart' as embedded;
import 'package:timezone/src/env.dart' show resetToPlatformDatabase;
import 'package:timezone/src/location_database.dart';
import 'package:timezone/timezone.dart';

final class _FakeLocationLoader implements LocationLoader {
  final Map<String, Location> _entries;
  int loadCalls = 0;
  int availableNamesCalls = 0;

  _FakeLocationLoader(this._entries);

  @override
  Location? load(String name) {
    loadCalls++;
    return _entries[name];
  }

  @override
  Iterable<String> availableNames() {
    availableNamesCalls++;
    return _entries.keys;
  }
}

Location _location(String name, Duration offset) => Location(
  name,
  [minTime],
  [0],
  [TimeZone(offset, isDst: false, abbreviation: name)],
);

void main() {
  test('global local defaults to UTC without initialization', () {
    expect(identical(local, UTC), isTrue);
  });

  test('new LocationDatabase starts empty and uninitialized', () {
    final db = LocationDatabase();
    expect(db.isInitialized, isFalse);
    expect(db.locations, isEmpty);
    expect(() => db.get('Etc/UTC'), throwsA(isA<LocationNotFoundException>()));
  });

  test('defers factory creation and caches loaded locations', () {
    var factoryCalls = 0;
    final ny = _location('America/New_York', const Duration(hours: -5));
    final loader = _FakeLocationLoader({'America/New_York': ny});
    final db = LocationDatabase();

    setLocationLoaderFactory(db, () {
      factoryCalls++;
      return loader;
    });
    expect(factoryCalls, 0);

    expect(db.isInitialized, isTrue);
    expect(factoryCalls, 1);

    final first = db.get('America/New_York');
    final second = db.get('America/New_York');
    expect(identical(first, ny), isTrue);
    expect(identical(second, ny), isTrue);
    expect(loader.loadCalls, 1);

    expect(
      () => db.get('America/Does_Not_Exist'),
      throwsA(isA<LocationNotFoundException>()),
    );
  });

  test('exposes lazy locations map without eagerly loading entries', () {
    final ny = _location('America/New_York', const Duration(hours: -5));
    final tokyo = _location('Asia/Tokyo', const Duration(hours: 9));
    final loader = _FakeLocationLoader({
      'America/New_York': ny,
      'Asia/Tokyo': tokyo,
    });
    final db = LocationDatabase();
    setLocationLoaderFactory(db, () => loader);

    final map = db.locations;
    expect(loader.loadCalls, 0);
    expect(map.containsKey('America/New_York'), isTrue);
    expect(map.containsKey('Unknown/Zone'), isFalse);
    expect(map.keys, containsAll(['America/New_York', 'Asia/Tokyo']));
    expect(loader.availableNamesCalls, 1);
    expect(loader.loadCalls, 0);

    expect(identical(map['Asia/Tokyo'], tokyo), isTrue);
    expect(loader.loadCalls, 1);
  });

  test('clear removes loaded entries and loader factory', () {
    var factoryCalls = 0;
    final db = LocationDatabase();
    setLocationLoaderFactory(db, () {
      factoryCalls++;
      return _FakeLocationLoader({'Etc/UTC': UTC});
    });

    db.clear();
    expect(db.isInitialized, isFalse);
    expect(factoryCalls, 0);
  });

  test('initializeDatabase overrides pending factory without invoking it', () {
    addTearDown(resetToPlatformDatabase);
    var factoryCalls = 0;
    setLocationLoaderFactory(timeZoneDatabase, () {
      factoryCalls++;
      return _FakeLocationLoader({
        'America/Fake': _location('America/Fake', Duration.zero),
      });
    });

    embedded.initializeTimeZones();
    expect(factoryCalls, 0);
    expect(getLocation('Etc/UTC').name, 'Etc/UTC');
    expect(
      () => getLocation('America/Fake'),
      throwsA(isA<LocationNotFoundException>()),
    );
  });
}
