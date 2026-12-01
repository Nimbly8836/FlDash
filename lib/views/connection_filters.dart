import 'package:material_ui/material_ui.dart';

import '../api/mihomo.dart';
import 'filtering.dart';

typedef ConnSelection = ({ColumnFilters columns, bool hide, String pattern});

/// Edit a snapshot of the options so live updates cannot move a checkbox under
/// the pointer. Keep selected values even when the last matching client left.
class ConnectionFilterDialog extends StatefulWidget {
  const ConnectionFilterDialog({
    super.key,
    required this.rows,
    required this.query,
    required this.initial,
  });
  final List<Json> rows;
  final String query;
  final ConnSelection initial;
  @override
  State<ConnectionFilterDialog> createState() => _ConnectionFilterDialogState();
}

class _ConnectionFilterDialogState extends State<ConnectionFilterDialog> {
  late final ColumnFilters columns = {
    for (final e in widget.initial.columns.entries) e.key: {...e.value},
  };
  late bool hide = widget.initial.hide;
  late String pattern = widget.initial.pattern;
  String field = connFields.first;
  String search = '';
  @override
  Widget build(BuildContext context) {
    RegExp? regex;
    String? error;
    if (hide && pattern.trim().isNotEmpty) {
      try {
        regex = RegExp(pattern.trim(), caseSensitive: false);
      } on FormatException {
        error = '无效的正则表达式';
      }
    }
    final selected = columns[field] ?? <String>{};
    final counts = {for (final s in selected) s: 0};
    for (final row in widget.rows) {
      if (!connectionMatches(row, widget.query, regex, columns, skip: field)) {
        continue;
      }
      for (final s in connectionValues(row, field).toSet()) {
        counts[s] = (counts[s] ?? 0) + 1;
      }
    }
    final options =
        counts.keys.where((s) => s.toLowerCase().contains(search)).toList()
          ..sort();
    return AlertDialog(
      title: const Text('连接筛选'),
      content: SizedBox(
        width: 440,
        height: MediaQuery.sizeOf(context).height * .55,
        child: Column(
          children: [
            DropdownButton<String>(
              isExpanded: true,
              value: field,
              items: [
                for (final f in connFields)
                  DropdownMenuItem(
                    value: f,
                    child: Text(
                      '$f${(columns[f]?.isNotEmpty ?? false) ? ' (${columns[f]!.length})' : ''}',
                    ),
                  ),
              ],
              onChanged: (v) => setState(() {
                field = v!;
                search = '';
              }),
            ),
            TextField(
              key: ValueKey(field),
              decoration: const InputDecoration(
                hintText: '查找候选值',
                isDense: true,
              ),
              onChanged: (v) => setState(() => search = v.toLowerCase()),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: options.length,
                itemBuilder: (_, i) {
                  final v = options[i];
                  return CheckboxListTile(
                    dense: true,
                    value: selected.contains(v),
                    title: Text(v),
                    secondary: Text('${counts[v]}'),
                    onChanged: (on) => setState(() {
                      final items = columns.putIfAbsent(field, () => {});
                      if (on == true) {
                        items.add(v);
                      } else {
                        items.remove(v);
                      }
                    }),
                  );
                },
              ),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('隐藏匹配的规则或代理链'),
              value: hide,
              onChanged: (v) => setState(() => hide = v),
            ),
            if (hide)
              TextFormField(
                initialValue: pattern,
                decoration: InputDecoration(
                  labelText: '隐藏正则',
                  errorText: error,
                  isDense: true,
                ),
                onChanged: (v) => setState(() => pattern = v),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, (
            columns: <String, Set<String>>{},
            hide: false,
            pattern: 'DIRECT|dns-out',
          )),
          child: const Text('清除筛选'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: error != null
              ? null
              : () => Navigator.pop(context, (
                  columns: columns,
                  hide: hide,
                  pattern: pattern.trim(),
                )),
          child: const Text('应用'),
        ),
      ],
    );
  }
}
