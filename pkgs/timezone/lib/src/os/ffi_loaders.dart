// Copyright (c) 2026, the Dart project authors. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import '../location_database.dart';
import 'darwin_cftimezone.dart';
import 'windows_icu.dart';

LocationLoader? createDarwinLoader() => DarwinCFTimeZoneLoader.open();

LocationLoader? createWindowsLoader() => WindowsIcuLoader.open();
