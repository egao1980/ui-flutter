// What `loadAsset` asks a server for, and what it takes from it.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';

void main() {
  late HttpServer server;
  late HttpServer other;
  final asked = <HttpRequest>[];
  final elsewhere = <HttpRequest>[];

  Uri at(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

  setUp(() async {
    asked.clear();
    elsewhere.clear();
    other = await HttpServer.bind('127.0.0.1', 0);
    other.listen((request) {
      elsewhere.add(request);
      request.response
        ..add([9])
        ..close();
    });
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((request) async {
      asked.add(request);
      final response = request.response;
      switch (request.uri.path) {
        case '/logo':
          response.headers.add('Set-Cookie', 'session=secret');
          response.add([1, 2, 3]);
        case '/moved':
          response.statusCode = 302;
          response.headers.set(
            'Location',
            'http://127.0.0.1:${other.port}/logo',
          );
        case '/moved-here':
          response.statusCode = 302;
          response.headers.set('Location', '/logo');
        case '/large':
          response.contentLength = 100;
          response.add(List.filled(100, 0));
        case '/large-unsaid':
          response.add(List.filled(60, 0));
          await response.flush();
          response.add(List.filled(60, 0));
        case '/slow':
          return;
        case '/login':
          response.statusCode = 401;
          response.headers.set('WWW-Authenticate', 'Basic realm="x"');
        default:
          response.statusCode = 404;
      }
      unawaited(response.close().catchError((Object _) {}));
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await other.close(force: true);
  });

  test(
    'the bytes of an asset, asked for with nothing that names anybody',
    () async {
      expect(await loadAsset(at('/logo')), [1, 2, 3]);
      expect(await loadAsset(at('/logo')), [1, 2, 3]);
      expect(asked, hasLength(2));
      for (final request in asked) {
        expect(request.method, 'GET');
        final names = <String>{};
        request.headers.forEach((name, _) => names.add(name.toLowerCase()));
        // No cookie of the first answer, no user agent, no referrer.
        expect(
          names,
          everyElement(
            isIn({'host', 'accept-encoding', 'content-length', 'connection'}),
          ),
        );
      }
    },
  );

  test('no redirect is followed', () async {
    expect(await loadAsset(at('/moved')), isNull);
    expect(await loadAsset(at('/moved-here')), isNull);
    expect(elsewhere, isEmpty);
    expect([for (final r in asked) r.uri.path], ['/moved', '/moved-here']);
  });

  test('an answer that is no asset', () async {
    expect(await loadAsset(at('/none')), isNull);
    expect(await loadAsset(at('/login')), isNull);
    // Asked once: a refusal is not answered with a credential.
    expect(asked, hasLength(2));
    expect(await loadAsset(at('/large'), maxBytes: 99), isNull);
    expect(await loadAsset(at('/large'), maxBytes: 100), hasLength(100));
    expect(await loadAsset(at('/large-unsaid'), maxBytes: 100), isNull);
  });

  test('a server that does not answer has a limit', () async {
    final watch = Stopwatch()..start();
    expect(
      await loadAsset(at('/slow'), timeout: const Duration(milliseconds: 300)),
      isNull,
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('nobody there, and an address that is none of an asset', () async {
    final port = other.port;
    await other.close(force: true);
    expect(await loadAsset(Uri.parse('http://127.0.0.1:$port/logo')), isNull);
    for (final uri in [
      Uri.parse('http://ada:secret@127.0.0.1:${server.port}/logo'),
      at('/logo?key=secret'),
      Uri.file('/etc/hosts', windows: false),
    ]) {
      expect(await loadAsset(uri), isNull, reason: '$uri');
    }
    expect(asked, isEmpty);
  });
}
