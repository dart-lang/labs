// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:io';

import '../location_database.dart';
import 'android_tzdata.dart';
import 'posix_zoneinfo.dart';
import 'windows_icu.dart';

LocationLoader? createPlatformLocationLoader() {
  if (Platform.isAndroid) {
    return AndroidTzdataLoader.discover();
  }
  if (Platform.isWindows) {
    return WindowsIcuLoader.open();
  }
  if (Platform.isFuchsia) {
    return PosixZoneinfoLoader.discoverFuchsia();
  }
  // macOS and iOS keep the same zoneinfo directory as Linux.
  if (Platform.isLinux || Platform.isMacOS || Platform.isIOS) {
    return PosixZoneinfoLoader.discover();
  }
  return null;
}
