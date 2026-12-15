// Copyright (c) 2014, the timezone project authors. Please see the AUTHORS
// file for details. All rights reserved. Use of this source code is governed
// by a BSD-style license that can be found in the LICENSE file.

/// Locations database
library;

import 'dart:collection';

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
  Map<String, Location>? _lazyLocations;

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

  Map<String, Location> get locations {
    final loader = _resolveLoader();
    return loader == null
        ? _locations
        : (_lazyLocations ??= _LazyLocationMap(this));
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

  /// Clears the database of all [Location] entries.
  void clear() {
    _locations.clear();
    _loader = null;
    _loaderFactory = null;
    _lazyLocations = null;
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
  database._lazyLocations = null;
}

final class _LazyLocationMap extends MapBase<String, Location> {
  final LocationDatabase _database;
  Set<String>? _knownNames;

  _LazyLocationMap(this._database);

  Set<String> _availableNames() {
    final cached = _knownNames;
    if (cached != null) return cached;
    final loader = _database._resolveLoader();
    final names = loader == null
        ? <String>{}
        : LinkedHashSet<String>.from(loader.availableNames());
    _knownNames = names;
    return names;
  }

  @override
  Location? operator [](Object? key) {
    if (key is! String) return null;
    return _database._loadIfPresent(key);
  }

  @override
  bool containsKey(Object? key) {
    if (key is! String) return false;
    return _database._locations.containsKey(key) ||
        _availableNames().contains(key);
  }

  @override
  void operator []=(String key, Location value) {
    _database._locations[key] = value;
  }

  @override
  void clear() {
    _knownNames = null;
    _database.clear();
  }

  @override
  Iterable<String> get keys {
    final available = _availableNames();
    if (_database._locations.isEmpty) return available;
    return {..._database._locations.keys, ...available};
  }

  @override
  Location? remove(Object? key) {
    if (key is String) {
      _knownNames?.remove(key);
    }
    return _database._locations.remove(key);
  }
}
