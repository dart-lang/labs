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
  final List<String> _extraNames;
  int loadCalls = 0;
  int availableNamesCalls = 0;

  _FakeLocationLoader(this._entries, {List<String> extraNames = const []})
    : _extraNames = extraNames;

  @override
  Location? load(String name) {
    loadCalls++;
    return _entries[name];
  }

  @override
  Iterable<String> availableNames() {
    availableNamesCalls++;
    return [..._entries.keys, ..._extraNames];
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

  test('locations loads what the loader lists on the first access', () {
    final ny = _location('America/New_York', const Duration(hours: -5));
    final tokyo = _location('Asia/Tokyo', const Duration(hours: 9));
    final loader = _FakeLocationLoader(
      {'America/New_York': ny, 'Asia/Tokyo': tokyo},
      extraNames: const ['Corrupt/Zone'],
    );
    final db = LocationDatabase();
    setLocationLoaderFactory(db, () => loader);

    // Getting a location does not load the others.
    expect(identical(db.get('Asia/Tokyo'), tokyo), isTrue);
    expect(loader.loadCalls, 1);
    expect(loader.availableNamesCalls, 0);

    // What was loaded before comes first, and a name that does not load is
    // left out.
    final map = db.locations;
    expect(map.keys, ['Asia/Tokyo', 'America/New_York']);
    expect(identical(map['America/New_York'], ny), isTrue);
    expect(loader.availableNamesCalls, 1);
    expect(loader.loadCalls, 3);

    // Later accesses return the same map without asking the loader again.
    expect(identical(db.locations, map), isTrue);
    expect(loader.availableNamesCalls, 1);
    expect(loader.loadCalls, 3);
  });

  test('added locations take precedence over the loader', () {
    final ny = _location('America/New_York', const Duration(hours: -5));
    final loader = _FakeLocationLoader({'America/New_York': ny});
    final db = LocationDatabase();
    setLocationLoaderFactory(db, () => loader);

    final added = _location('America/New_York', Duration.zero);
    db.add(added);
    expect(identical(db.get('America/New_York'), added), isTrue);
    expect(identical(db.locations['America/New_York'], added), isTrue);
    expect(loader.loadCalls, 0);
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

  test('removing from locations only drops what was loaded', () {
    final ny = _location('America/New_York', const Duration(hours: -5));
    final tokyo = _location('Asia/Tokyo', const Duration(hours: 9));
    final loader = _FakeLocationLoader({
      'America/New_York': ny,
      'Asia/Tokyo': tokyo,
    });
    final db = LocationDatabase();
    setLocationLoaderFactory(db, () => loader);

    final map = db.locations;
    expect(identical(map.remove('America/New_York'), ny), isTrue);
    expect(db.locations.keys, ['Asia/Tokyo']);
    expect(identical(db.get('America/New_York'), ny), isTrue);
    expect(map.keys, ['Asia/Tokyo', 'America/New_York']);

    map.clear();
    expect(db.locations, isEmpty);
    expect(db.isInitialized, isTrue);
    expect(identical(db.get('Asia/Tokyo'), tokyo), isTrue);
    expect(map.keys, ['Asia/Tokyo']);
  });

  test('clear empties locations and stops loading', () {
    final ny = _location('America/New_York', const Duration(hours: -5));
    final db = LocationDatabase();
    setLocationLoaderFactory(
      db,
      () => _FakeLocationLoader({'America/New_York': ny}),
    );

    final map = db.locations;
    expect(map.keys, ['America/New_York']);

    db.clear();
    expect(map, isEmpty);
    expect(identical(db.locations, map), isTrue);
    expect(db.isInitialized, isFalse);
    expect(
      () => db.get('America/New_York'),
      throwsA(isA<LocationNotFoundException>()),
    );

    // The locations of a loader that is set afterwards are loaded again.
    final tokyo = _location('Asia/Tokyo', const Duration(hours: 9));
    setLocationLoaderFactory(
      db,
      () => _FakeLocationLoader({'Asia/Tokyo': tokyo}),
    );
    expect(db.locations.keys, ['Asia/Tokyo']);
    expect(identical(db.locations, map), isTrue);
  });

  test('factory returning null leaves database uninitialized', () {
    var factoryCalls = 0;
    final db = LocationDatabase();
    setLocationLoaderFactory(db, () {
      factoryCalls++;
      return null;
    });
    expect(db.isInitialized, isFalse);
    expect(db.locations, isEmpty);
    expect(factoryCalls, 1);
  });

  test('failed initializeDatabase preserves pending loader factory', () {
    addTearDown(resetToPlatformDatabase);
    final fake = _location('America/Fake', Duration.zero);
    setLocationLoaderFactory(
      timeZoneDatabase,
      () => _FakeLocationLoader({'America/Fake': fake}),
    );

    expect(() => initializeDatabase([1, 2, 3]), throwsFormatException);
    expect(identical(getLocation('America/Fake'), fake), isTrue);
  });
}
