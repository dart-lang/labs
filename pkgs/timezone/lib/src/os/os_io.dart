// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:io';

import '../location_database.dart';
import 'android_tzdata.dart';
import 'posix_zoneinfo.dart';

LocationLoader? createPlatformLocationLoader() {
  if (Platform.isAndroid) {
    return AndroidTzdataLoader.discover();
  }
  if (Platform.isFuchsia) {
    return PosixZoneinfoLoader.discoverFuchsia();
  }
  if (Platform.isLinux) {
    return PosixZoneinfoLoader.discover();
  }
  return null;
}
