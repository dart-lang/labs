// Copyright (c) 2014, the timezone project authors. Please see the AUTHORS
// file for details. All rights reserved. Use of this source code is governed
// by a BSD-style license that can be found in the LICENSE file.

/// Locations database
library;

import 'exceptions.dart';
import 'location.dart';

/// Package-internal interface for lazily loading [Location]s from an external
/// source such as the host operating system or browser.
abstract interface class LocationLoader {
  /// Loads the [Location] for [name], or returns `null` if [name] does not
  /// exist.
  Location? load(String name);

  /// Returns all known time zone names exposed by this loader.
  Iterable<String> availableNames();
}

/// LocationDatabase provides interface to find [Location]s by their name.
///
///     List<int> data = load(); // load database
///
///     LocationDatabase db = LocationDatabase.fromBytes(data);
///     Location loc = db.get('US/Eastern');
///
class LocationDatabase {
  /// Mapping between [Location] name and [Location].
  final _locations = <String, Location>{};
  LocationLoader? _loader;
  LocationLoader? Function()? _loaderFactory;
  bool _loadedAll = false;

  LocationLoader? _resolveLoader() {
    final loader = _loader;
    if (loader != null) return loader;
    final factory = _loaderFactory;
    if (factory == null) return null;
    _loaderFactory = null;
    final created = factory();
    _loader = created;
    return created;
  }

  /// The locations of this database by name.
  ///
  /// If this database loads its locations on demand, the first access loads
  /// all locations that are listed as available, which can take a moment. A
  /// listed name that fails to load is left out. A location that can be
  /// loaded without being listed, for example an alias, is only in the map
  /// once [get] has loaded it.
  ///
  /// The map is the storage of this database, so changing it changes the
  /// database. Its keys are in insertion order: locations that [get] loaded
  /// before the first access come first.
  ///
  /// In a database that loads on demand, removing a location from the map or
  /// clearing the map only drops what was loaded: [get] loads a removed
  /// location again. To stop loading on demand, call [clear] on the database.
  Map<String, Location> get locations {
    final loader = _resolveLoader();
    if (loader != null && !_loadedAll) {
      for (final name in loader.availableNames()) {
        _loadIfPresent(name);
      }
      _loadedAll = true;
    }
    return _locations;
  }

  /// Adds [Location] to the database.
  void add(Location location) {
    _locations[location.name] = location;
  }

  Location? _loadIfPresent(String name) {
    final existing = _locations[name];
    if (existing != null) return existing;

    final loader = _resolveLoader();
    if (loader == null) return null;

    final loaded = loader.load(name);
    if (loaded != null) {
      _locations[name] = loaded;
    }
    return loaded;
  }

  /// Finds [Location] by its name.
  Location get(String name) {
    if (!isInitialized) {
      // Before you can get a location, you need to manually initialize the
      // timezone location database by calling initializeDatabase or similar.
      throw LocationNotFoundException(
        'Tried to get location before initializing timezone database',
      );
    }

    final loc = _loadIfPresent(name);
    if (loc == null) {
      throw LocationNotFoundException(
        'Location with the name "$name" doesn\'t exist',
      );
    }
    return loc;
  }

  /// Clears the database of all [Location] entries and stops it from loading
  /// locations on demand.
  void clear() {
    _locations.clear();
    _loader = null;
    _loaderFactory = null;
  }

  /// Returns whether the database is empty, or has [Location] entries.
  @Deprecated("Use 'isInitialized' instead")
  bool get isEmpty => isInitialized;

  /// Returns whether the database is empty, or has [Location] entries.
  bool get isInitialized => _locations.isNotEmpty || _resolveLoader() != null;
}

/// Package-internal helper to configure a lazy [LocationLoader] factory on
/// [database].
void setLocationLoaderFactory(
  LocationDatabase database,
  LocationLoader? Function()? loaderFactory,
) {
  database._loader = null;
  database._loaderFactory = loaderFactory;
  database._loadedAll = false;
}
