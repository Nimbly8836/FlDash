import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/browser_client.dart';
import 'package:web/web.dart' as web;

import 'api/mihomo.dart';
import 'api/visible_stream.dart';

class Controller {
  const Controller({
    required this.name,
    required this.address,
    required this.secret,
  });

  final String name;
  final String address;
  final String secret;

  factory Controller.fromJson(Json data) => Controller(
    name: data['name'] as String,
    address: data['address'] as String,
    secret: data['secret'] as String,
  );

  Json toJson() => {'name': name, 'address': address, 'secret': secret};
}

String? readSetting(String key) {
  try {
    return web.window.localStorage.getItem('fldash.$key');
  } catch (_) {
    return null; // Storage may be disabled by the browser.
  }
}

void writeSetting(String key, String value) {
  try {
    web.window.localStorage.setItem('fldash.$key', value);
  } catch (_) {
    // Settings are still available for the current tab.
  }
}

typedef Controllers = ({List<Controller> entries, int selected});
final controllersProvider = NotifierProvider<ControllerSettings, Controllers>(
  ControllerSettings.new,
);

class ControllerSettings extends Notifier<Controllers> {
  static String _normalizeAddress(String address) {
    final uri = Uri.tryParse(address.trim());
    if (uri == null) return address.trim();
    final path = uri.path == '/' ? '' : uri.path;
    return uri.replace(path: path).toString();
  }

  @override
  Controllers build() {
    List<Controller>? storedEntries;
    int? storedSelected;
    try {
      final data = jsonDecode(readSetting('controllers') ?? 'null') as Json?;
      if (data != null) {
        final entries = (data['entries'] as List)
            .cast<Json>()
            .map(Controller.fromJson)
            .toList();
        final selected = data['selected'] as int;
        if (entries.isNotEmpty && selected >= 0 && selected < entries.length) {
          storedEntries = entries;
          storedSelected = selected;
        }
      }
    } on FormatException {
      // Fall back to the automatic controller if the stored data is invalid.
    } on TypeError {
      // Stored data may be from an older dashboard version.
    }

    final page = Uri.base;
    final fromUrl = controllerFromUri(page);
    if (fromUrl != null) {
      final targetNorm = _normalizeAddress(fromUrl.address);
      final hostLabel =
          fromUrl.name ?? Uri.tryParse(fromUrl.address)?.host ?? 'Mihomo';
      final entries = storedEntries != null
          ? [...storedEntries]
          : <Controller>[];
      final existingIndex = entries.indexWhere(
        (e) => _normalizeAddress(e.address) == targetNorm,
      );
      final int selected;
      if (existingIndex >= 0) {
        final existing = entries[existingIndex];
        entries[existingIndex] = Controller(
          name: fromUrl.name ?? existing.name,
          address: fromUrl.address,
          secret: fromUrl.secret ?? existing.secret,
        );
        selected = existingIndex;
      } else {
        entries.add(
          Controller(
            name: hostLabel,
            address: fromUrl.address,
            secret: fromUrl.secret ?? '',
          ),
        );
        selected = entries.length - 1;
      }
      writeSetting(
        'controllers',
        jsonEncode({
          'entries': entries.map((e) => e.toJson()).toList(),
          'selected': selected,
        }),
      );
      final cleaned = stripControllerParams(page);
      if (cleaned.toString() != page.toString()) {
        try {
          final relative =
              '${cleaned.path}${cleaned.hasQuery ? '?${cleaned.query}' : ''}${cleaned.hasFragment ? '#${cleaned.fragment}' : ''}';
          web.window.history.replaceState(null, '', relative);
        } catch (_) {
          // Ignore history restrictions in sandboxed frames.
        }
      }
      return (entries: entries, selected: selected);
    }

    if (storedEntries != null && storedSelected != null) {
      return (entries: storedEntries, selected: storedSelected);
    }

    final sameOrigin = page.path == '/ui' || page.path.startsWith('/ui/');
    return (
      entries: [
        Controller(
          name: sameOrigin ? '当前 Mihomo' : '本机 Mihomo',
          address: sameOrigin ? page.origin : 'http://127.0.0.1:9090',
          secret: '',
        ),
      ],
      selected: 0,
    );
  }

  void _save(List<Controller> entries, int selected) {
    state = (entries: entries, selected: selected);
    writeSetting(
      'controllers',
      jsonEncode({
        'entries': entries.map((e) => e.toJson()).toList(),
        'selected': selected,
      }),
    );
  }

  void select(int index) => _save(state.entries, index);

  void save(Controller entry, int? index) {
    final entries = [...state.entries];
    if (index == null) {
      entries.add(entry);
    } else {
      entries[index] = entry;
    }
    _save(entries, index ?? entries.length - 1);
  }

  void remove(int index) {
    if (state.entries.length <= 1) return;
    final entries = [...state.entries]..removeAt(index);
    final selected = state.selected;
    _save(
      entries,
      selected == index
          ? 0
          : selected > index
          ? selected - 1
          : selected,
    );
  }
}

final activeControllerProvider = Provider((ref) {
  final settings = ref.watch(controllersProvider);
  return settings.entries[settings.selected];
});

final mihomoProvider = Provider((ref) {
  final controller = ref.watch(activeControllerProvider);
  final base = controllerUri(controller.address, Uri.base);
  final client = BrowserClient()..withCredentials = false;
  ref.onDispose(client.close);
  return Mihomo(base, controller.secret, client);
});

// Confirm authentication before opening sockets or requesting page data.
final versionProvider = FutureProvider<VersionInfo>(
  (ref) => ref.watch(mihomoProvider).versionInfo(),
);
final onlineClientProvider = Provider<Mihomo?>((ref) {
  final version = ref.watch(versionProvider);
  return version.hasValue && !version.hasError && !version.isLoading
      ? ref.watch(mihomoProvider)
      : null;
});

extension ForegroundUpdates on Mihomo {
  Stream<Json?> foregroundUpdates(
    String path, {
    Map<String, String> query = const {},
  }) => whileVisible(
    () => updates(path, query: query),
    const web.EventStreamProvider<web.Event>(
      'visibilitychange',
    ).forTarget(web.document).map((_) => !web.document.hidden),
    () => !web.document.hidden,
  );
}

// The dashboard needs counts, not every connection's metadata or speed history.
// Drop the full snapshot after counting, and sample less often than the live list.
typedef ConnectionSummary = ({
  int count,
  int tcp,
  int udp,
  num? memory,
  Traffic totals,
});
final summaryProvider = StreamProvider.autoDispose<ConnectionSummary?>((ref) {
  final api = ref.watch(onlineClientProvider);
  if (api == null) return const Stream.empty();
  return api.foregroundUpdates('connections', query: {'interval': '3000'}).map((
    data,
  ) {
    if (data == null) return null;
    final rows = data['connections'] as List? ?? const [];
    int tcp = 0, udp = 0;
    for (final row in rows.whereType<Json>()) {
      final network = (row['metadata'] as Json?)?['network'];
      if (network == 'tcp') tcp++;
      if (network == 'udp') udp++;
    }
    return (
      count: rows.length,
      tcp: tcp,
      udp: udp,
      memory: data['memory'] as num?,
      totals: (
        up: number(data['uploadTotal']),
        down: number(data['downloadTotal']),
      ),
    );
  }).distinct();
});

final trafficProvider = StreamProvider.autoDispose<TrafficHistory>((ref) {
  final api = ref.watch(onlineClientProvider);
  return api == null
      ? const Stream.empty()
      : trafficSamples(api.foregroundUpdates('traffic'));
});
final connectionProvider = StreamProvider.autoDispose<Connections>((ref) {
  final api = ref.watch(onlineClientProvider);
  return api == null
      ? const Stream.empty()
      : connectionSamples(
          api.foregroundUpdates('connections', query: {'interval': '1000'}),
        );
});
final memoryProvider = StreamProvider.autoDispose<num?>((ref) {
  final api = ref.watch(onlineClientProvider);
  return api == null
      ? const Stream.empty()
      : api.foregroundUpdates('memory').map((data) => data?['inuse'] as num?);
});

const testTimeouts = [2000, 5000, 10000];
final testTimeoutProvider = NotifierProvider<TestTimeout, int>(TestTimeout.new);

class TestTimeout extends Notifier<int> {
  @override
  int build() {
    final value = int.tryParse(readSetting('testTimeoutMs') ?? '');
    return value != null && testTimeouts.contains(value) ? value : 5000;
  }

  void save(int value) {
    state = value;
    writeSetting('testTimeoutMs', '$value');
  }
}

final testUrlProvider = NotifierProvider<TestUrl, String>(TestUrl.new);

class TestUrl extends Notifier<String> {
  @override
  String build() =>
      readSetting('testUrl') ?? 'https://www.gstatic.com/generate_204';
  void save(String url) {
    state = url;
    writeSetting('testUrl', url);
  }
}

// Keep the stream data local to its controller and bound chart memory.
typedef Traffic = ({num up, num down});
typedef TrafficHistory = ({
  List<Traffic> samples,
  int revision,
  bool live,
  Traffic? totals,
});
const trafficCapacity = 60;

Stream<TrafficHistory> trafficSamples(Stream<Json?> stream) async* {
  List<Traffic> samples = [];
  var revision = 0;
  Traffic? lastTotals;
  await for (final data in stream) {
    Traffic? totals;
    if (data == null) {
      samples = [];
    } else {
      final sample = (up: number(data['up']), down: number(data['down']));
      if (data['upTotal'] is num && data['downTotal'] is num) {
        totals = (up: data['upTotal'] as num, down: data['downTotal'] as num);
      }
      if (samples.length == trafficCapacity &&
          totals == lastTotals &&
          samples.every((s) => s == sample)) {
        continue;
      }
      samples = [
        ...samples.skip(samples.length == trafficCapacity ? 1 : 0),
        sample,
      ];
    }
    lastTotals = totals;
    yield (
      samples: samples,
      revision: ++revision,
      live: data != null,
      totals: totals,
    );
  }
}

num number(Object? value) => value is num ? value : 0;
List<Json> objects(Object? value) =>
    (value as List?)?.whereType<Json>().toList() ?? [];

class Connections {
  const Connections({
    this.rows = const [],
    this.speeds = const {},
    this.totals,
    this.memory,
    this.live = false,
  });
  final List<Json> rows;
  final Map<String, Traffic> speeds;
  final Traffic? totals;
  final num? memory;
  final bool live;
}

Stream<Connections> connectionSamples(
  Stream<Json?> stream, {
  int Function()? now,
}) async* {
  final clock = Stopwatch()..start();
  final millis = now ?? (() => clock.elapsedMilliseconds);
  final previous = <String, Traffic>{};
  int? lastTime;
  await for (final data in stream) {
    if (data == null) {
      previous.clear();
      lastTime = null;
      yield const Connections();
      continue;
    }
    final rows = objects(data['connections']);
    final current = <String, Traffic>{};
    final speeds = <String, Traffic>{};
    final time = millis();
    final elapsed = lastTime == null ? 0 : (time - lastTime) / 1000;
    for (final row in rows) {
      final id = '${row['id']}';
      final totals = (up: number(row['upload']), down: number(row['download']));
      current[id] = totals;
      if (elapsed > 0) {
        final before = previous[id];
        if (before != null) {
          speeds[id] = (
            up: (totals.up - before.up).clamp(0, double.infinity) / elapsed,
            down:
                (totals.down - before.down).clamp(0, double.infinity) / elapsed,
          );
        }
      }
    }
    previous
      ..clear()
      ..addAll(current);
    lastTime = time;
    yield Connections(
      rows: rows,
      speeds: speeds,
      live: true,
      totals: (
        up: number(data['uploadTotal']),
        down: number(data['downloadTotal']),
      ),
      memory: data['memory'] as num?,
    );
  }
}

final proxiesProvider = FutureProvider.autoDispose<Json>(
  (ref) async => await ref.watch(mihomoProvider).request(['proxies']),
);
final providersProvider = FutureProvider.autoDispose.family<Json, String>(
  (ref, kind) async =>
      await ref.watch(mihomoProvider).request(['providers', kind]),
);
final rulesProvider = FutureProvider.autoDispose<Json>(
  (ref) async => await ref.watch(mihomoProvider).request(['rules']),
);
final configProvider = FutureProvider.autoDispose<Json>(
  (ref) async => await ref.watch(mihomoProvider).request(['configs']),
);
