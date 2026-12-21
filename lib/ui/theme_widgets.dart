import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'theme_tokens.dart';

/// Semantic `<kbd>` keycap badge following the light/dark Material theme spec:
/// Light: `#eeeeee` fill + `#000000` text; Dark: `#333333` fill + `#ffffff` text.
class ThemeKbd extends StatelessWidget {
  const ThemeKbd(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = AppThemeTokens.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tokens.kbdBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: tokens.divider),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          label,
          style: prism.AppTextStyle.caption2
              .of(context, emphasized: true)
              .copyWith(color: tokens.kbdForeground, fontFamily: 'monospace'),
        ),
      ),
    );
  }
}

/// Semantic code/monospace surface with light/dark subtle fill (`rgba(...,0.03)`)
/// and subtle dark-mode text shadow (`0 1px #000`) for crisp readability.
class ThemeCodeBlock extends StatelessWidget {
  const ThemeCodeBlock({
    super.key,
    required this.text,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    this.selectable = true,
  });
  final String text;
  final EdgeInsetsGeometry padding;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final tokens = AppThemeTokens.of(context);
    final style = prism.AppTextStyle.footnote
        .of(context)
        .copyWith(
          color: tokens.codeText,
          shadows: tokens.codeTextShadow == null
              ? null
              : [tokens.codeTextShadow!],
        );
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tokens.subtleFill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: tokens.divider),
        ),
      ),
      child: Padding(
        padding: padding,
        child: selectable
            ? SelectableText(text, style: style)
            : Text(text, style: style),
      ),
    );
  }
}

/// Automatically inverts monochrome transparent-background graphics or formulas
/// in dark mode (equivalent to CSS `filter: invert(1)`).
class DarkInvert extends StatelessWidget {
  const DarkInvert({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  static const _invertMatrix = <double>[
    -1,
    0,
    0,
    0,
    255,
    0,
    -1,
    0,
    0,
    255,
    0,
    0,
    -1,
    0,
    255,
    0,
    0,
    0,
    1,
    0,
  ];

  @override
  Widget build(BuildContext context) {
    final dark = AppThemeTokens.of(context).isDark;
    if (!enabled || !dark) return child;
    return ColorFiltered(
      colorFilter: const ColorFilter.matrix(_invertMatrix),
      child: child,
    );
  }
}

/// Full-screen centered fixed (`cover` + `center` + `fixed`) background image
/// supporting single or `{light, dark}` theme-aware assets.
class ThemeBackgroundLayer extends StatelessWidget {
  const ThemeBackgroundLayer({
    super.key,
    required this.asset,
    required this.child,
  });
  final ThemeAsset? asset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = AppThemeTokens.of(context);
    final url = asset?.resolve(tokens.brightness);
    if (url == null || url.isEmpty) return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: Image.network(
              url,
              fit: BoxFit.cover,
              alignment: Alignment.center,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(
              color: tokens.background.withValues(
                alpha: tokens.isDark ? 0.72 : 0.78,
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}
