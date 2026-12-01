import 'dart:convert';

import 'package:fl_dash/api/mihomo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'accepts an HTTP origin or reverse-proxy prefix, not credentials in URLs',
    () {
      final page = Uri.parse('http://controller.local/ui/');
      expect(controllerUri('http://[::1]:9090', page).host, '::1');
      expect(
        controllerUri('https://core.example/mihomo/', page).path,
        '/mihomo/',
      );
      for (final invalid in [
        'core.example',
        'ws://core.example',
        'http://user@core.example',
        'https://core.example?token=abc',
        'https://core.example/#token',
      ]) {
        expect(
          () => controllerUri(invalid, page),
          throwsFormatException,
          reason: invalid,
        );
      }
      expect(
        () => controllerUri(
          'http://core.example',
          Uri.parse('https://ui.example/'),
        ),
        throwsFormatException,
      );
    },
  );

  test('encodes path segments and the WebSocket token independently', () {
    final api = Mihomo(
      Uri.parse('https://core.example/mihomo/'),
      'key +?&',
      MockClient((_) async => http.Response('unused', 500)),
    );
    final delay = api.endpoint(
      ['proxies', '节点 / A+B?', 'delay'],
      {'url': 'http://test/204?a=b&c=d'},
    );
    expect(delay.toString(), contains('%2F'));
    expect(delay.pathSegments, ['mihomo', 'proxies', '节点 / A+B?', 'delay']);
    expect(delay.queryParameters['url'], 'http://test/204?a=b&c=d');
    final socket = api.socketUri('logs', {'level': 'debug'});
    expect(socket.scheme, 'wss');
    expect(socket.path, '/mihomo/logs');
    expect(socket.queryParameters, {'level': 'debug', 'token': 'key +?&'});
  });

  test(
    'REST uses Bearer auth, sends the patch as JSON and handles 204',
    () async {
      final api = Mihomo(
        Uri.parse('http://127.0.0.1:9090'),
        'secret',
        MockClient((request) async {
          expect(request.url.path, '/configs');
          expect(request.url.hasQuery, false);
          expect(request.method, 'PATCH');
          expect(request.headers['Authorization'], 'Bearer secret');
          expect(
            request.headers['Content-Type'],
            startsWith('application/json'),
          );
          expect(request.followRedirects, false);
          expect(jsonDecode(request.body), {'mode': 'direct'});
          return http.Response('', 204);
        }),
      );
      expect(
        await api.request(
          ['configs'],
          method: 'PATCH',
          body: {'mode': 'direct'},
        ),
        isEmpty,
      );
    },
  );

  test(
    'reports an authentication failure and rejects unrelated version responses',
    () async {
      final api = Mihomo(
        Uri.parse('http://127.0.0.1:9090'),
        '',
        MockClient((request) async {
          expect(request.headers['Authorization'], isNull);
          return http.Response('', 401);
        }),
      );
      await expectLater(
        api.version(),
        throwsA(
          isA<MihomoException>().having((error) => error.status, 'status', 401),
        ),
      );
      final staticSite = Mihomo(
        api.base,
        '',
        MockClient((_) async => http.Response('<!doctype html>', 200)),
      );
      await expectLater(staticSite.version(), throwsA(isA<MihomoException>()));
    },
  );
}
