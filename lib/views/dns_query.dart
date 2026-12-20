import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../api/mihomo.dart';
import '../state.dart';
import '../ui/icons/app_glyphs.dart';
import 'common.dart';

const _dnsTypes = ['A', 'AAAA', 'CNAME', 'MX', 'TXT', 'NS', 'HTTPS'];

Future<void> showDnsQuerySheet(BuildContext context) {
  return prism.showModalSideSheet<void>(
    context: context,
    builder: (context) => const _DnsQuerySheet(),
  );
}

class _DnsQuerySheet extends ConsumerStatefulWidget {
  const _DnsQuerySheet();

  @override
  ConsumerState<_DnsQuerySheet> createState() => _DnsQuerySheetState();
}

class _DnsQuerySheetState extends ConsumerState<_DnsQuerySheet> {
  final _controller = TextEditingController();
  String _type = 'A';
  bool _loading = false;
  Json? _result;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _query() async {
    final name = _controller.text.trim();
    if (name.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = ref.read(mihomoProvider);
    try {
      final data = await api.dnsQuery(name, type: _type);
      if (mounted) {
        setState(() {
          _result = data;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _result = null;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final answers = objects(_result?['Answer']);
    final status = _result?['Status'];
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
            child: Row(
              children: [
                const prism.GlyphIcon(AppGlyphs.dns, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'DNS 查询',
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
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    onSubmitted: (_) => _query(),
                    decoration: const InputDecoration(
                      hintText: '输入域名，如 www.google.com',
                      isDense: true,
                    ),
                  ),
                ),
                prism.FilledButton(
                  onPressed: _loading ? null : _query,
                  child: _loading
                      ? const prism.ActivityIndicator(size: 16)
                      : const Text('查询'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in _dnsTypes)
                  prism.Chip(
                    label: t,
                    selected: _type == t,
                    onPressed: () => setState(() => _type = t),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: prism.ActivityIndicator.page())
                : _error != null
                ? PageMessage(_error!, glyph: AppGlyphs.warning)
                : _result == null
                ? const PageMessage(
                    '输入域名并选择记录类型，通过当前 Mihomo 内核 DNS 进行解析诊断。',
                    glyph: AppGlyphs.dns,
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            prism.TonalChip(
                              label: 'Status: ${status ?? '—'}',
                              color: status == 0
                                  ? scheme.successContainer
                                  : scheme.warningContainer,
                              foregroundColor: status == 0
                                  ? scheme.onSuccessContainer
                                  : scheme.onWarningContainer,
                            ),
                            prism.TonalChip(
                              label: '${answers.length} 条记录',
                              color: prism.SurfaceLevel.block.colorOf(scheme),
                              foregroundColor: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                      if (answers.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 24),
                          child: PageMessage('无解析记录', glyph: AppGlyphs.dns),
                        )
                      else
                        PrismCardSection(
                          padding: EdgeInsets.zero,
                          children: [
                            for (final record in answers)
                              prism.Card(
                                fill: Colors.transparent,
                                radius: 0,
                                onPressed: () {
                                  final value = '${record['data'] ?? ''}';
                                  if (value.isEmpty) return;
                                  Clipboard.setData(ClipboardData(text: value));
                                  showFeedback(
                                    context,
                                    '已复制 $value',
                                    level: prism.BannerLevel.success,
                                  );
                                },
                                child: prism.ListRow(
                                  title: Text('${record['data'] ?? '—'}'),
                                  subtitle: Text(
                                    '${record['name'] ?? ''} · TTL ${record['TTL'] ?? '—'}s',
                                  ),
                                  trailing: const prism.GlyphIcon(
                                    AppGlyphs.copy,
                                    size: 16,
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
