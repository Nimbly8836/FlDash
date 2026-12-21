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

  test(
    'supports Mihomo core ops, versionInfo meta flag, healthcheck, and DNS query',
    () async {
      final calls = <(String, String, String, Object?)>[];
      final api = Mihomo(
        Uri.parse('http://127.0.0.1:9090'),
        'tok',
        MockClient((request) async {
          calls.add((
            request.method,
            request.url.path,
            request.url.query,
            request.body.isEmpty ? null : jsonDecode(request.body),
          ));
          if (request.url.path == '/version') {
            return http.Response(
              jsonEncode({'version': 'v1.19.34', 'meta': true}),
              200,
            );
          }
          if (request.url.path == '/dns/query') {
            return http.Response(
              jsonEncode({
                'Status': 0,
                'Answer': [
                  {'name': 'example.com.', 'TTL': 60, 'data': '93.184.216.34'},
                ],
              }),
              200,
            );
          }
          return http.Response('', 204);
        }),
      );

      final info = await api.versionInfo();
      expect(info.version, 'v1.19.34');
      expect(info.meta, isTrue);

      await api.reloadConfig();
      await api.restartCore();
      await api.updateGeo();
      await api.flushFakeIpCache();
      await api.flushDnsCache();
      await api.upgradeCore();
      await api.providerHealthcheck(
        'sub-a',
        'https://www.gstatic.com/generate_204',
        timeoutMs: 3000,
      );
      final dns = await api.dnsQuery('example.com', type: 'AAAA');
      expect(dns['Status'], 0);

      expect(calls[1].$1, 'PUT');
      expect(calls[1].$2, '/configs');
      expect(calls[1].$3, 'force=true');
      expect(calls[1].$4, {'path': '', 'payload': ''});
      expect(calls[2], ('POST', '/restart', '', null));
      expect(calls[3], ('POST', '/configs/geo', '', null));
      expect(calls[4], ('POST', '/cache/fakeip/flush', '', null));
      expect(calls[5], ('POST', '/cache/dns/flush', '', null));
      expect(calls[6], ('POST', '/upgrade', '', null));
      expect(calls[7].$1, 'GET');
      expect(calls[7].$2, '/providers/proxies/sub-a/healthcheck');
      expect(calls[7].$3, contains('timeout=3000'));
      expect(calls[8], (
        'GET',
        '/dns/query',
        'name=example.com&type=AAAA',
        null,
      ));
    },
  );

  test('parses and strips controller URL parameters from query and hash', () {
    final hostOnly = Uri.parse('http://10.0.0.253:9090/ui/?host=10.0.0.253');
    expect(controllerFromUri(hostOnly), (
      name: null,
      address: 'http://10.0.0.253:9090',
      secret: null,
    ));
    expect(
      stripControllerParams(hostOnly).toString(),
      'http://10.0.0.253:9090/ui/',
    );

    final fullYacd = Uri.parse(
      'http://10.0.0.253:9090/ui/?hostname=10.0.0.254&port=9091&secret=my%2Bsec&http=true&label=Router',
    );
    expect(controllerFromUri(fullYacd), (
      name: 'Router',
      address: 'http://10.0.0.254:9091',
      secret: 'my+sec',
    ));
    expect(
      stripControllerParams(fullYacd).toString(),
      'http://10.0.0.253:9090/ui/',
    );

    final hashSetup = Uri.parse(
      'https://dash.example.com/ui/#/proxies?hostname=core.example.com&port=9443&secret=abc&https=true',
    );
    expect(controllerFromUri(hashSetup), (
      name: null,
      address: 'https://core.example.com:9443',
      secret: 'abc',
    ));
    expect(
      stripControllerParams(hashSetup).toString(),
      'https://dash.example.com/ui/#/proxies',
    );

    final secretOnly = Uri.parse('http://10.0.0.253:9090/ui/?secret=onlysec');
    expect(controllerFromUri(secretOnly), (
      name: null,
      address: 'http://10.0.0.253:9090',
      secret: 'onlysec',
    ));

    final ipv6 = Uri.parse('http://127.0.0.1:9090/ui/?host=::1&port=9090');
    expect(controllerFromUri(ipv6)?.address, 'http://[::1]:9090');

    // HTTPS page rejects insecure HTTP controller params.
    final mixed = Uri.parse(
      'https://dash.example.com/?host=10.0.0.253&port=9090&http=true',
    );
    expect(controllerFromUri(mixed), isNull);

    // Plain /ui/ with no controller params returns null.
    expect(controllerFromUri(Uri.parse('http://10.0.0.253:9090/ui/')), isNull);
  });
}
