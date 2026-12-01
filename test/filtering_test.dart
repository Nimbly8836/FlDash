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
}
