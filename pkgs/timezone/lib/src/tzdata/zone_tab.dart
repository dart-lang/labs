// Copyright (c) 2014, the timezone project authors. Please see the AUTHORS
// file for details. All rights reserved. Use of this source code is governed
// by a BSD-style license that can be found in the LICENSE file.

/// zone1970.tab file parser
library;

/// Latitude and longitude of the zone's principal location
/// in ISO 6709 sign-degrees-minutes-seconds format,
/// either +-DDMM+-DDDMM or +-DDMMSS+-DDDMMSS,
/// first latitude (+ is north), then longitude (+ is east).
final _geoLocationRe = RegExp(
  r'^([+\-])(\d{2})(\d{2})(\d{2})?([+\-])(\d{3})(\d{2})(\d{2})?$',
);

class LocationDescription {
  final String name;
  final List<String> countryCodes;
  final double latitude;
  final double longitude;
  final String comments;

  LocationDescription(
    this.name,
    this.countryCodes,
    this.latitude,
    this.longitude,
    this.comments,
  );

  factory LocationDescription.fromString(String line) {
    final parts = line.split('\t');
    if (parts.length < 3 || parts.length > 4 || parts[2].trim().isEmpty) {
      throw FormatException('Invalid zone.tab record', line);
    }
    final countryCodes = parts[0].split(',');
    if (countryCodes.any((code) => code.trim().isEmpty)) {
      throw FormatException('Invalid zone.tab country codes', line);
    }
    final name = parts[2];
    final comments = parts.length > 3 ? parts[3] : '';

    final match = _geoLocationRe.firstMatch(parts[1]);
    if (match == null) {
      throw FormatException('Invalid zone.tab coordinates', line);
    }
    final latSign = match.group(1) == '+' ? 1 : -1;
    final latDeg = int.parse(match.group(2)!);
    final latMinutes = int.parse(match.group(3)!);
    final latSecondsRaw = match.group(4);
    final latSeconds = latSecondsRaw != null ? int.parse(latSecondsRaw) : 0;

    final longSign = match.group(5) == '+' ? 1 : -1;
    final longDeg = int.parse(match.group(6)!);
    final longMinutes = int.parse(match.group(7)!);
    final longSecondsRaw = match.group(8);
    if ((latSecondsRaw == null) != (longSecondsRaw == null)) {
      throw FormatException('Invalid zone.tab coordinates', line);
    }
    final longSeconds = longSecondsRaw != null ? int.parse(longSecondsRaw) : 0;

    if (latDeg > 90 ||
        longDeg > 180 ||
        latMinutes >= 60 ||
        latSeconds >= 60 ||
        longMinutes >= 60 ||
        longSeconds >= 60 ||
        (latDeg == 90 && (latMinutes > 0 || latSeconds > 0)) ||
        (longDeg == 180 && (longMinutes > 0 || longSeconds > 0))) {
      throw FormatException('Out-of-range zone.tab coordinates', line);
    }

    final latitude = latSign * (latDeg + (latMinutes + (latSeconds / 60)) / 60);
    final longitude =
        longSign * (longDeg + (longMinutes + (longSeconds / 60)) / 60);

    return LocationDescription(
      name,
      countryCodes,
      latitude,
      longitude,
      comments,
    );
  }
}

class LocationDescriptionDatabase {
  final List<LocationDescription> locations;

  LocationDescriptionDatabase(this.locations);

  factory LocationDescriptionDatabase.fromString(String data) {
    final lines = data.replaceAll('\r\n', '\n').split('\n');
    final locations = <LocationDescription>[];
    for (final line in lines) {
      if (line.trim().isEmpty || line.trimLeft().startsWith('#')) {
        continue;
      }
      locations.add(LocationDescription.fromString(line));
    }

    return LocationDescriptionDatabase(locations);
  }
}
