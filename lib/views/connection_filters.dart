import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../api/mihomo.dart';
import '../ui/icons/app_glyphs.dart';
import 'common.dart';
import 'filtering.dart';

typedef ConnSelection = ({ColumnFilters columns, bool hide, String pattern});

Future<ConnSelection?> showConnectionFilterSheet(
  BuildContext context, {
  required List<Json> rows,
  required String query,
  required ConnSelection initial,
}) {
  return prism.showModalSideSheet<ConnSelection>(
    context: context,
    builder: (_) =>
        ConnectionFilterDialog(rows: rows, query: query, initial: initial),
  );
}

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
    final scheme = prism.Theme.of(context).colorScheme;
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
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
            child: Row(
              children: [
                const prism.GlyphIcon(AppGlyphs.filter, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '连接筛选',
                    style: prism.AppTextStyle.title3.of(
                      context,
                      emphasized: true,
                    ),
                  ),
                ),
                prism.IconButton(
                  tooltip: '关闭',
                  icon: const prism.GlyphIcon(AppGlyphs.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in connFields)
                  prism.Chip(
                    label:
                        '$f${(columns[f]?.isNotEmpty ?? false) ? ' (${columns[f]!.length})' : ''}',
                    selected: field == f,
                    onPressed: () => setState(() {
                      field = f;
                      search = '';
                    }),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: prism.SearchField(
              key: ValueKey(field),
              hintText: '查找 $field 候选值',
              fill: prism.SurfaceLevel.block.colorOf(scheme),
              onChanged: (v) => setState(() => search = v.toLowerCase()),
            ),
          ),
          Expanded(
            child: options.isEmpty
                ? const PageMessage('没有匹配的候选值', glyph: AppGlyphs.filter)
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: options.length,
                    itemBuilder: (_, i) {
                      final v = options[i];
                      final checked = selected.contains(v);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: prism.Card(
                          radius: prism.AppCorner.lg,
                          fill: checked
                              ? scheme.primaryContainer.withValues(alpha: .45)
                              : prism.SurfaceLevel.card.colorOf(scheme),
                          onPressed: () => setState(() {
                            final items = columns.putIfAbsent(field, () => {});
                            if (checked) {
                              items.remove(v);
                            } else {
                              items.add(v);
                            }
                          }),
                          child: prism.ListRow(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            leading: prism.Checkbox(
                              value: checked,
                              onChanged: (on) => setState(() {
                                final items = columns.putIfAbsent(
                                  field,
                                  () => {},
                                );
                                if (on == true) {
                                  items.add(v);
                                } else {
                                  items.remove(v);
                                }
                              }),
                            ),
                            title: Text(
                              v,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: prism.TonalChip(
                              label: '${counts[v]}',
                              color: prism.SurfaceLevel.block.colorOf(scheme),
                              foregroundColor: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: PrismCardSection(
              padding: EdgeInsets.zero,
              children: [
                prism.Card(
                  fill: Colors.transparent,
                  radius: 0,
                  onPressed: () => setState(() => hide = !hide),
                  child: prism.ListRow(
                    title: const Text('隐藏匹配的规则或代理链'),
                    trailing: prism.Switch(
                      value: hide,
                      onChanged: (v) => setState(() => hide = v),
                    ),
                  ),
                ),
                if (hide)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: TextFormField(
                      initialValue: pattern,
                      decoration: InputDecoration(
                        labelText: '隐藏正则',
                        errorText: error,
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => pattern = v),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Row(
              spacing: 8,
              children: [
                prism.TextButton(
                  onPressed: () => Navigator.pop(context, (
                    columns: <String, Set<String>>{},
                    hide: false,
                    pattern: 'DIRECT|dns-out',
                  )),
                  child: const Text('清除筛选'),
                ),
                const Spacer(),
                prism.TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                prism.FilledButton(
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
            ),
          ),
        ],
      ),
    );
  }
}
