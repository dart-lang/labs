// Copyright (c) 2015, the timezone project authors. Please see the AUTHORS
// file for details. All rights reserved. Use of this source code is governed
// by a BSD-style license that can be found in the LICENSE file.

import 'location.dart';
import 'location_database.dart';
import 'os/os_stub.dart'
    if (dart.library.io) 'os/os_io.dart'
    if (dart.library.js_interop) 'os/os_web.dart';
import 'tzdb.dart';

/// File name of the Time Zone default database.
const String tzDataDefaultFilename = 'latest.tzf';

final _utc = Location('Etc/UTC', [minTime], [0], [TimeZone.UTC]);

final _database = _createDefaultDatabase();
Location _local = _utc;

LocationDatabase _createDefaultDatabase() {
  final db = LocationDatabase();
  setLocationLoaderFactory(db, createPlatformLocationLoader);
  return db;
}

/// Global TimeZone database
LocationDatabase get timeZoneDatabase => _database;

/// UTC Location
// ignore: non_constant_identifier_names
Location get UTC => _utc;

/// Local Location
///
/// By default it is instantiated with UTC [Location]
Location get local => _local;

/// Find [Location] by its name.
///
/// ```dart
/// final detroit = getLocation('America/Detroit');
/// ```
Location getLocation(String locationName) {
  return _database.get(locationName);
}

/// Set local [Location]
///
/// ```dart
/// final detroit = getLocation('America/Detroit')
/// setLocalLocation(detroit);
/// ```
void setLocalLocation(Location location) {
  _local = location;
}

/// Initialize Time zone database.
void initializeDatabase(List<int> rawData) {
  // Decode and validate every chunk before replacing the live database.
  // A truncated or corrupt file must not leave the application with a
  // partially initialized set of locations (or reset its local zone).
  final locations = tzdbDeserialize(rawData).toList(growable: false);
  _database.clear();
  for (final location in locations) {
    _database.add(location);
  }

  setLocalLocation(_utc);
}

/// Package-internal helper for tests to restore the default host-platform
/// database loader.
void resetToPlatformDatabase() {
  _database.clear();
  setLocationLoaderFactory(_database, createPlatformLocationLoader);
  setLocalLocation(_utc);
}
