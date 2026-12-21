import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

typedef Json = Map<String, dynamic>;
typedef VersionInfo = ({String version, bool meta});
typedef ControllerFromUrl = ({String? name, String address, String? secret});

const _controllerQueryKeys = {
  'host',
  'hostname',
  'port',
  'secret',
  'token',
  'http',
  'https',
  'protocol',
  'scheme',
  'url',
  'api',
  'controller',
  'label',
  'name',
};

Map<String, String> _mergedUrlParams(Uri page) {
  final params = <String, String>{...page.queryParameters};
  final frag = page.fragment;
  final q = frag.indexOf('?');
  if (q >= 0 && q + 1 < frag.length) {
    try {
      params.addAll(Uri.splitQueryString(frag.substring(q + 1)));
    } on FormatException {
      // Ignore malformed query text inside hash fragments.
    }
  }
  return params;
}

bool? _boolParam(String? raw) => switch (raw?.trim().toLowerCase()) {
  '1' || 'true' || 'yes' => true,
  '0' || 'false' || 'no' => false,
  _ => null,
};

String _resolveUrlScheme(Map<String, String> params, Uri page) {
  final proto = (params['protocol'] ?? params['scheme'])
      ?.trim()
      .toLowerCase()
      .replaceAll(':', '');
  if (proto == 'http' || proto == 'https') return proto!;
  final httpsFlag = _boolParam(params['https']);
  if (httpsFlag != null) return httpsFlag ? 'https' : 'http';
  final httpFlag = _boolParam(params['http']);
  if (httpFlag != null) return httpFlag ? 'http' : 'https';
  return page.scheme == 'https' ? 'https' : 'http';
}

int? _parsePort(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final n = int.tryParse(raw.trim());
  return n != null && n >= 1 && n <= 65535 ? n : null;
}

/// Parses Clash/Mihomo/Yacd/MetaCubeXD/Zashboard controller parameters from a
/// dashboard URL (query string or hash query), such as:
/// `?host=10.0.0.253`, `?hostname=10.0.0.253&port=9090&secret=xxx&http=true`,
/// or `#/setup?host=10.0.0.253&port=9090&secret=xxx`.
ControllerFromUrl? controllerFromUri(Uri page) {
  final params = _mergedUrlParams(page);
  final rawUrl = (params['url'] ?? params['api'] ?? params['controller'])
      ?.trim();
  final rawHost = (params['host'] ?? params['hostname'])?.trim();
  final rawPort = params['port']?.trim();
  final hasSecret = params.containsKey('secret') || params.containsKey('token');
  final secret = hasSecret ? (params['secret'] ?? params['token'] ?? '') : null;
  final label = (params['label'] ?? params['name'])?.trim();

  final hasUrl = rawUrl != null && rawUrl.isNotEmpty;
  final hasHost = rawHost != null && rawHost.isNotEmpty;
  final hasPort = rawPort != null && rawPort.isNotEmpty;
  if (!hasUrl && !hasHost && !hasPort && !hasSecret) return null;

  final sameOrigin = page.path == '/ui' || page.path.startsWith('/ui/');
  final scheme = _resolveUrlScheme(params, page);
  final explicitPort = _parsePort(rawPort);
  if (hasPort && explicitPort == null) return null;

  Uri? candidate;
  if (hasUrl) {
    final withScheme =
        rawUrl.startsWith('http://') || rawUrl.startsWith('https://')
        ? rawUrl
        : '$scheme://$rawUrl';
    candidate = Uri.tryParse(withScheme);
    if (candidate != null && explicitPort != null) {
      candidate = candidate.replace(port: explicitPort);
    }
  } else if (hasHost) {
    if (rawHost.startsWith('http://') || rawHost.startsWith('https://')) {
      candidate = Uri.tryParse(rawHost);
      if (candidate != null && explicitPort != null) {
        candidate = candidate.replace(port: explicitPort);
      }
    } else {
      final isBareIpv6 =
          rawHost.contains(':') &&
          !rawHost.startsWith('[') &&
          rawHost.indexOf(':') != rawHost.lastIndexOf(':');
      final hostPart = isBareIpv6 ? '[$rawHost]' : rawHost;
      candidate = Uri.tryParse('$scheme://$hostPart');
      if (candidate != null) {
        if (explicitPort != null) {
          candidate = candidate.replace(port: explicitPort);
        } else if (!candidate.hasPort &&
            page.hasPort &&
            (sameOrigin || candidate.host == page.host)) {
          candidate = candidate.replace(port: page.port);
        }
      }
    }
  } else if (hasPort) {
    if (page.host.isEmpty) return null;
    candidate = Uri(scheme: scheme, host: page.host, port: explicitPort);
  } else if (sameOrigin && page.host.isNotEmpty) {
    candidate = Uri.tryParse(page.origin);
  }

  if (candidate == null) return null;
  final cleaned = Uri(
    scheme: candidate.scheme,
    host: candidate.host,
    port: candidate.hasPort ? candidate.port : null,
    path: candidate.path,
  );
  try {
    final validated = controllerUri(cleaned.toString(), page);
    return (
      name: label != null && label.isNotEmpty ? label : null,
      address: validated.toString(),
      secret: secret,
    );
  } on FormatException {
    return null;
  }
}

/// Removes consumed controller connection parameters from [page] while
/// preserving unrelated query parameters and hash routes.
Uri stripControllerParams(Uri page) {
  final remainingQuery = <String, String>{
    for (final e in page.queryParameters.entries)
      if (!_controllerQueryKeys.contains(e.key)) e.key: e.value,
  };
  var fragment = page.fragment;
  final q = fragment.indexOf('?');
  if (q >= 0) {
    final routePart = fragment.substring(0, q);
    final queryPart = fragment.substring(q + 1);
    try {
      final fragParams = <String, String>{
        for (final e in Uri.splitQueryString(queryPart).entries)
          if (!_controllerQueryKeys.contains(e.key)) e.key: e.value,
      };
      fragment = fragParams.isEmpty
          ? routePart
          : '$routePart?${Uri(queryParameters: fragParams).query}';
    } on FormatException {
      fragment = routePart;
    }
  }
  return Uri(
    scheme: page.scheme,
    userInfo: page.userInfo,
    host: page.host,
    port: page.hasPort ? page.port : null,
    path: page.path,
    queryParameters: remainingQuery.isEmpty ? null : remainingQuery,
    fragment: fragment.isEmpty ? null : fragment,
  );
}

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
