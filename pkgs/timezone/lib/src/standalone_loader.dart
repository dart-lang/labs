// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:io' hide BytesBuilder;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Loads the database at [path], relative to [script] when the script was
/// loaded over HTTP and to the `timezone` package otherwise.
///
/// [createClient] exists for tests; the client is closed on every path.
Future<List<int>> loadTimeZoneBytes(
  String path,
  Uri script, {
  HttpClient Function() createClient = HttpClient.new,
}) async {
  if (path.isEmpty) {
    throw ArgumentError.value(path, 'path', 'Must not be empty');
  }
  // A platform path such as `data\latest.tzf` would be percent-encoded.
  final uriPath = p.posix.joinAll(p.split(path));
  final scheme = script.scheme;

  if (scheme == 'http' || scheme == 'https') {
    final client = createClient();
    try {
      final uri = script.resolveUri(Uri(path: uriPath));
      final request = await client.getUrl(uri);
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Timezone database request returned HTTP ${response.statusCode}',
          uri: uri,
        );
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } finally {
      client.close(force: true);
    }
  }

  if (p.isAbsolute(path) || p.posix.isAbsolute(uriPath)) {
    throw ArgumentError.value(path, 'path', 'Must be a relative path');
  }
  final normalizedPath = p.posix.normalize(uriPath);
  if (normalizedPath == '.' ||
      normalizedPath == '..' ||
      normalizedPath.startsWith('../')) {
    throw ArgumentError.value(
      path,
      'path',
      'Must stay within the timezone package',
    );
  }

  final uri = await Isolate.resolvePackageUri(
    Uri(scheme: 'package', path: 'timezone/$normalizedPath'),
  );
  if (uri == null) {
    throw FileSystemException('Cannot resolve timezone package data URI', path);
  }
  return File(p.fromUri(uri)).readAsBytes();
}
