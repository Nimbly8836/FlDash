import 'package:fl_dash/ui/format.dart';
import 'package:fl_dash/views/filtering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('proxy terms are OR, unavailable is not the same as untested', () {
    final nodes = <ProxyNode>[
      for (final n in ['HK One', 'us west', 'JP', 'HK Two'])
        (name: n, provider: null, details: {'type': 'Http'}),
    ];
    final measured = <NodeKey, int>{
      (null, 'HK Two'): -1,
      (null, 'us west'): 50,
    };
    final terms = proxyTerms(' HK   US ');
    expect(
      visibleNodes(
        nodes,
        terms,
        NodeOrder.natural,
        true,
        measured,
      ).map((n) => n.name),
      ['HK One', 'us west'],
    );
    expect(
      visibleNodes(
        nodes,
        terms,
        NodeOrder.nameDesc,
        false,
        measured,
      ).map((n) => n.name),
      ['us west', 'HK Two', 'HK One'],
    );
    expect(
      visibleNodes(nodes, terms, NodeOrder.delayAsc, true, measured).first.name,
      'us west',
    );
  });
  test(
    'column filters: OR within column, AND across, ignore own column for options',
    () {
      final row = {
        'metadata': {
          'sourceIP': '10.0.0.1',
          'sourcePort': '123',
          'network': 'tcp',
        },
        'chains': ['my node', 'AI'],
        'rule': 'Domain',
        'rulePayload': 'site.test',
      };
      final filters = <String, Set<String>>{
        '代理链': {'other', 'AI'},
        '网络': {'TCP'},
      };
      expect(connectionMatches(row, '10.0.0.1:123', null, filters), isTrue);
      expect(connectionMatches(row, 'other', null, filters), isFalse);
      expect(
        connectionMatches(
          row,
          '',
          RegExp('site|DIRECT', caseSensitive: false),
          filters,
        ),
        isFalse,
      );
      filters['网络'] = {'UDP'};
      expect(connectionMatches(row, '', null, filters), isFalse);
      expect(connectionMatches(row, '', null, filters, skip: '网络'), isTrue);
      expect(connectionValues(row, '出站类型'), ['Proxy']);
    },
  );

  test('ruleMatches searches payload, proxy, and rule type', () {
    final rule = {
      'type': 'DOMAIN-SUFFIX',
      'payload': 'example.org',
      'proxy': 'REJECT',
    };
    expect(ruleMatches(rule, 'example'), isTrue);
    expect(ruleMatches(rule, 'reject'), isTrue);
    expect(ruleMatches(rule, 'suffix'), isTrue);
    expect(ruleMatches(rule, 'direct'), isFalse);
  });

  test('resolveProxyChain follows nested groups and stops on cycles', () {
    final entries = <String, dynamic>{
      'Proxy': {
        'type': 'Selector',
        'all': ['Auto', 'DIRECT'],
        'now': 'Auto',
      },
      'Auto': {
        'type': 'URLTest',
        'all': ['HK-01'],
        'now': 'HK-01',
      },
      'HK-01': {'type': 'Shadowsocks'},
      'LoopA': {
        'type': 'Selector',
        'all': ['LoopB'],
        'now': 'LoopB',
      },
      'LoopB': {
        'type': 'Selector',
        'all': ['LoopA'],
        'now': 'LoopA',
      },
    };
    expect(resolveProxyChain(entries, 'Proxy'), ['Auto', 'HK-01']);
    expect(resolveProxyChain(entries, 'LoopA'), ['LoopB']);
  });

  test('orderedProxyGroups filters hidden groups unless requested', () {
    final entries = <String, dynamic>{
      'GLOBAL': {
        'all': ['Visible', 'Secret', 'DIRECT'],
      },
      'Visible': {
        'all': ['DIRECT'],
        'hidden': false,
      },
      'Secret': {
        'all': ['DIRECT'],
        'hidden': true,
      },
    };
    expect(hasHiddenProxyGroups(entries), isTrue);
    expect(orderedProxyGroups(entries), ['Visible', 'GLOBAL']);
    expect(orderedProxyGroups(entries, includeHidden: true), [
      'Visible',
      'Secret',
      'GLOBAL',
    ]);
  });

  test('time and subscription formatters handle valid and empty inputs', () {
    final now = DateTime(2026, 12, 20, 12, 0, 0);
    expect(formatRelativeTime('0001-01-01T00:00:00Z', now: now), '');
    expect(
      formatRelativeTime(
        now.subtract(const Duration(minutes: 5)).toIso8601String(),
        now: now,
      ),
      '5 分钟前',
    );
    expect(
      formatDurationSince(
        now.subtract(const Duration(minutes: 2, seconds: 15)).toIso8601String(),
        now: now,
      ),
      '2m 15s',
    );
    final future = now.add(const Duration(days: 10, hours: 2));
    expect(
      formatExpireDate(future.millisecondsSinceEpoch ~/ 1000, now: now),
      contains('剩余 10 天'),
    );
    expect(formatExpireDate(0, now: now), '');
  });
}
