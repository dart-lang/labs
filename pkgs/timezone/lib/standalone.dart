// Copyright (c) 2014, the timezone project authors. Please see the AUTHORS
// file for details. All rights reserved. Use of this source code is governed
// by a BSD-style license that can be found in the LICENSE file.

/// TimeZone initialization for standalone environments.
///
/// ```dart
/// import 'package:timezone/standalone.dart';
///
/// initializeTimeZone().then((_) {
///  final detroit = getLocation('America/Detroit');
///  final now = TZDateTime.now(detroit);
/// });
/// ```
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'src/standalone_loader.dart';
import 'timezone.dart';

export 'package:timezone/timezone.dart'
    show
        Location,
        TZDateTime,
        TimeZone,
        getLocation,
        setLocalLocation,
        timeZoneDatabase;

final String tzDataDefaultPath = p.join('data', tzDataDefaultFilename);

/// Initialize Time Zone database.
///
/// Throws [TimeZoneInitException] when something is wrong.
///
/// ```dart
/// import 'package:timezone/standalone.dart';
///
/// initializeTimeZone().then(() {
///   final detroit = getLocation('America/Detroit');
///   final detroitNow = TZDateTime.now(detroit);
/// });
/// ```
Future<void> initializeTimeZone([String? path]) {
  path ??= tzDataDefaultPath;
  return loadTimeZoneBytes(
    path,
    Platform.script,
  ).then(initializeDatabase).catchError((dynamic e) {
    throw TimeZoneInitException(e.toString());
  });
}
