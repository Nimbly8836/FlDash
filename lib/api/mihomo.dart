import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

typedef Json = Map<String, dynamic>;
typedef VersionInfo = ({String version, bool meta});

Uri controllerUri(String input, Uri page) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      !const ['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException('请输入完整的 HTTP(S) Controller 地址，不含账号、查询参数或片段。');
  }
  if (page.scheme == 'https' && uri.scheme == 'http') {
    throw const FormatException(
      'HTTPS 页面不能连接 HTTP Controller。请使用 HTTPS Controller，或通过 Mihomo 的 /ui/ 访问。',
    );
  }
  return uri;
}

class MihomoException implements Exception {
  const MihomoException(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

class Mihomo {
  Mihomo(this.base, this.secret, this._http);

  final Uri base;
  final String secret;
  final http.Client _http;

  Uri endpoint(List<String> path, [Map<String, String>? query]) => base.replace(
    pathSegments: [...base.pathSegments.where((s) => s.isNotEmpty), ...path],
    queryParameters: query,
  );

  Uri socketUri(String path, [Map<String, String> query = const {}]) =>
      endpoint(
        [path],
        {...query, if (secret.isNotEmpty) 'token': secret},
      ).replace(scheme: base.scheme == 'https' ? 'wss' : 'ws');

  Future<Json> request(
    List<String> path, {
    String method = 'GET',
    Json? body,
    Map<String, String>? query,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final request = http.Request(method, endpoint(path, query))
      ..followRedirects = false;
    if (secret.isNotEmpty) request.headers['Authorization'] = 'Bearer $secret';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await _http
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } on TimeoutException {
      throw const MihomoException('请求超时，请检查 Controller 是否在线。');
    } on http.ClientException {
      throw const MihomoException('无法访问 Controller，请检查地址、TLS 证书或跨域设置。');
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw MihomoException(
        '认证失败，请检查 Secret 和 Controller 权限。',
        response.statusCode,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? message;
      try {
        message =
            (jsonDecode(utf8.decode(response.bodyBytes)) as Json)['message']
                as String?;
      } on FormatException {
        // Some controllers return plain text for unsupported endpoints.
      } on TypeError {
        // An error response need not be a JSON object.
      }
      throw MihomoException(
        'HTTP ${response.statusCode}${message == null ? '' : ' · $message'}',
        response.statusCode,
      );
    }
    if (response.bodyBytes.isEmpty) return {};
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is Json) return data;
    } on FormatException {
      // A static host may return its HTML page instead of a Controller response.
    }
    throw const MihomoException('响应不是 Mihomo API JSON，请检查 Controller 地址。');
  }

  Future<void> updateUi() async {
    await request(
      ['upgrade', 'ui'],
      method: 'POST',
      timeout: const Duration(minutes: 5),
    );
  }

  Future<void> upgradeCore() async {
    await request(
      ['upgrade'],
      method: 'POST',
      timeout: const Duration(minutes: 5),
    );
  }

  Future<void> reloadConfig({bool force = true}) async {
    await request(
      ['configs'],
      method: 'PUT',
      query: {'force': '$force'},
      body: const {'path': '', 'payload': ''},
    );
  }

  Future<void> patchConfig(Json patch) async {
    await request(['configs'], method: 'PATCH', body: patch);
  }

  Future<void> restartCore() async {
    await request(['restart'], method: 'POST');
  }

  Future<void> updateGeo() async {
    await request(
      ['configs', 'geo'],
      method: 'POST',
      timeout: const Duration(minutes: 3),
    );
  }

  Future<void> flushFakeIpCache() async {
    await request(['cache', 'fakeip', 'flush'], method: 'POST');
  }

  Future<void> flushDnsCache() async {
    await request(['cache', 'dns', 'flush'], method: 'POST');
  }

  Future<Json> dnsQuery(String name, {String type = 'A'}) =>
      request(['dns', 'query'], query: {'name': name, 'type': type});

  Future<VersionInfo> versionInfo() async {
    final data = await request(['version']);
    final version = data['version'];
    if (version is String && version.isNotEmpty) {
      return (version: version, meta: data['meta'] == true);
    }
    throw const MihomoException('响应缺少内核版本，请检查 Controller 地址。');
  }

  Future<String> version() async => (await versionInfo()).version;

  Future<Json> proxyDelay(
    String name,
    String url, {
    String? provider,
    required int timeoutMs,
  }) => request(
    provider == null
        ? ['proxies', name, 'delay']
        : ['providers', 'proxies', provider, name, 'healthcheck'],
    query: _delayQuery(url, timeoutMs),
  );

  Future<void> providerHealthcheck(
    String provider,
    String url, {
    required int timeoutMs,
  }) async {
    await request(
      ['providers', 'proxies', provider, 'healthcheck'],
      query: _delayQuery(url, timeoutMs),
      timeout: const Duration(seconds: 30),
    );
  }

  Future<Json> groupDelay(String name, String url, {required int timeoutMs}) =>
      request(['group', name, 'delay'], query: _delayQuery(url, timeoutMs));

  static Map<String, String> _delayQuery(String url, int timeoutMs) => {
    'url': url,
    'timeout': '$timeoutMs',
  };

  /// A null sample marks disconnection. Canceling the subscription also stops retries.
  Stream<Json?> updates(String path, {Map<String, String> query = const {}}) {
    Timer? retry;
    WebSocketChannel? socket;
    StreamSubscription<dynamic>? listener;
    var backoff = 1;
    var stopped = false;
    late final StreamController<Json?> stream;

    void connect() {
      if (stopped) return;
      final channel = WebSocketChannel.connect(socketUri(path, query));
      socket = channel;
      // The channel stream reports handshake errors as well; consume ready's error.
      unawaited(channel.ready.then<void>((_) {}, onError: (Object _) {}));
      listener = channel.stream.listen(
        (dynamic message) {
          if (message is! String) return;
          try {
            final data = jsonDecode(message);
            if (data is Json) {
              backoff = 1;
              stream.add(data);
            }
          } on FormatException {
            // Skip malformed frames, preserving the live subscription.
          }
        },
        onError: (Object _) {},
        onDone: () {
          if (stopped) return;
          stream.add(null);
          retry = Timer(Duration(seconds: backoff), connect);
          backoff = (backoff * 2).clamp(1, 15);
        },
      );
    }

    stream = StreamController(
      onListen: connect,
      onCancel: () async {
        stopped = true;
        retry?.cancel();
        await listener?.cancel();
        unawaited(
          socket?.sink.close().then<void>((_) {}, onError: (Object _) {}),
        );
      },
    );
    return stream.stream;
  }
}
