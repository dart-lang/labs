// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:timezone/src/standalone_loader.dart';

void main() {
  late HttpServer server;
  late List<String> requestedPaths;
  late int statusCode;
  late List<HttpClient> clients;

  HttpClient createClient() {
    final client = HttpClient();
    clients.add(client);
    return client;
  }

  Uri scriptUri([int? port]) => Uri(
    scheme: 'http',
    host: 'localhost',
    port: port ?? server.port,
    path: 'main',
  );

  void expectClientsClosed() {
    expect(clients, hasLength(1));
    // A closed HttpClient refuses new requests.
    expect(
      () => clients.single.getUrl(Uri.parse('http://localhost/')),
      throwsA(isA<StateError>()),
    );
  }

  setUp(() async {
    requestedPaths = [];
    statusCode = HttpStatus.ok;
    clients = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      requestedPaths.add(request.uri.path);
      request.response.statusCode = statusCode;
      request.response.add([1, 2, 3]);
      request.response.close();
    });
  });

  tearDown(() => server.close(force: true));

  test('downloads the database next to an HTTP script', () async {
    final bytes = await loadTimeZoneBytes(
      p.join('data', 'latest.tzf'),
      scriptUri(),
      createClient: createClient,
    );
    expect(bytes, [1, 2, 3]);
    expect(requestedPaths, ['/data/latest.tzf']);
    expectClientsClosed();
  });

  test('reports an unsuccessful download', () async {
    statusCode = HttpStatus.notFound;
    await expectLater(
      loadTimeZoneBytes(
        'data/missing.tzf',
        scriptUri(),
        createClient: createClient,
      ),
      throwsA(
        isA<HttpException>()
            .having((e) => e.message, 'message', contains('HTTP 404'))
            .having((e) => e.uri?.path, 'uri.path', '/data/missing.tzf'),
      ),
    );
    expectClientsClosed();
  });

  test('closes the client when the connection fails', () async {
    final port = server.port;
    await server.close(force: true);
    await expectLater(
      loadTimeZoneBytes(
        'data/latest.tzf',
        scriptUri(port),
        createClient: createClient,
      ),
      throwsA(isA<SocketException>()),
    );
    expectClientsClosed();
  });

  test('reads package data for a file script', () async {
    final bytes = await loadTimeZoneBytes(
      p.join('data', 'latest.tzf'),
      Uri.file('main.dart'),
      createClient: createClient,
    );
    expect(bytes, isNotEmpty);
    expect(clients, isEmpty);
  });

  test('resolves path relative to an HTTP script in a subdirectory', () async {
    final script = Uri(
      scheme: 'http',
      host: 'localhost',
      port: server.port,
      path: '/app/main.dart',
    );
    final bytes = await loadTimeZoneBytes(
      p.join('data', 'latest.tzf'),
      script,
      createClient: createClient,
    );
    expect(bytes, [1, 2, 3]);
    expect(requestedPaths, ['/app/data/latest.tzf']);
    expectClientsClosed();
  });

  for (final badPath in [
    '',
    '/data/latest.tzf',
    '../timezone/data/latest.tzf',
  ]) {
    test('rejects invalid package path "$badPath"', () async {
      await expectLater(
        loadTimeZoneBytes(
          badPath,
          Uri.file('main.dart'),
          createClient: createClient,
        ),
        throwsArgumentError,
      );
    });
  }
}
