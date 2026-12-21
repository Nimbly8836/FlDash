import 'package:fl_dash/ui/theme_blinds_transition.dart';
import 'package:fl_dash/ui/theme_tokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Material light and dark default tokens match palette specification',
    () {
      final light = AppThemeTokens.resolve(brightness: Brightness.light);
      expect(light.primary, const Color(0xff0288d1));
      expect(light.secondary, const Color(0xff00b0ff));
      expect(light.background, const Color(0xfff5f5f5));
      expect(light.surface, const Color(0xffffffff));
      expect(light.textPrimary, const Color(0xff000000));
      expect(light.textSecondary, const Color.fromRGBO(0, 0, 0, 0.60));
      expect(light.divider, const Color.fromRGBO(0, 0, 0, 0.12));
      expect(light.subtleFill, const Color.fromRGBO(0, 0, 0, 0.03));
      expect(light.kbdBackground, const Color(0xffeeeeee));
      expect(light.kbdForeground, const Color(0xff000000));
      expect(light.codeTextShadow, isNull);
      expect(light.primaryLight2, isNot(light.primaryLight1));
      expect(light.primaryDark2, isNot(light.primaryDark1));

      final dark = AppThemeTokens.resolve(brightness: Brightness.dark);
      expect(dark.primary, const Color(0xff0288d1));
      expect(dark.secondary, const Color(0xff00b0ff));
      expect(dark.background, const Color(0xff0f0f0f));
      expect(dark.surface, const Color(0xff212121));
      expect(dark.textPrimary, const Color(0xffffffff));
      expect(dark.divider, const Color.fromRGBO(255, 255, 255, 0.12));
      expect(dark.subtleFill, const Color.fromRGBO(255, 255, 255, 0.03));
      expect(dark.kbdBackground, const Color(0xff333333));
      expect(dark.kbdForeground, const Color(0xffffffff));
      expect(dark.codeText, const Color(0xffffffff));
      expect(dark.codeTextShadow, isNotNull);
    },
  );

  test('external config overrides theme colors and theme-aware assets', () {
    final config = ExternalThemeConfig.fromJson({
      'theme': {
        'light': {
          'primary': '#123456',
          'background': '#fafafa',
          'divider': 'rgba(0, 0, 0, 0.2)',
        },
        'dark': {
          'primary': '#026da7',
          'secondary': '#008dcc',
          'surface': '#1e1e1e',
        },
      },
      'logo': 'https://example.com/logo.png',
      'background': {
        'light': 'https://example.com/day.jpg',
        'dark': 'https://example.com/night.jpg',
      },
    });

    final light = AppThemeTokens.resolve(
      brightness: Brightness.light,
      external: config,
    );
    expect(light.primary, const Color(0xff123456));
    expect(light.background, const Color(0xfffafafa));
    expect(light.divider, const Color.fromRGBO(0, 0, 0, 0.2));

    final dark = AppThemeTokens.resolve(
      brightness: Brightness.dark,
      external: config,
    );
    expect(dark.primary, const Color(0xff026da7));
    expect(dark.secondary, const Color(0xff008dcc));
    expect(dark.surface, const Color(0xff1e1e1e));

    expect(
      config.logo?.resolve(Brightness.light),
      'https://example.com/logo.png',
    );
    expect(
      config.logo?.resolve(Brightness.dark),
      'https://example.com/logo.png',
    );
    expect(
      config.background?.resolve(Brightness.light),
      'https://example.com/day.jpg',
    );
    expect(
      config.background?.resolve(Brightness.dark),
      'https://example.com/night.jpg',
    );
  });

  test('parseCssColor handles hex and rgba formats', () {
    expect(parseCssColor('#0f0'), const Color(0xff00ff00));
    expect(parseCssColor('#0288d1'), const Color(0xff0288d1));
    expect(parseCssColor('rgb(33, 33, 33)'), const Color(0xff212121));
    expect(
      parseCssColor('rgba(255, 255, 255, 0.12)'),
      const Color.fromRGBO(255, 255, 255, 0.12),
    );
    expect(parseCssColor('invalid'), isNull);
  });

  test(
    'BlindsGeometry follows 30-degree bands, stagger, and fallback rules',
    () {
      const size = Size(1280, 800);
      final geom = BlindsGeometry.compute(size, origin: const Offset(640, 400));
      expect(geom.bands, greaterThanOrEqualTo(6));
      expect(geom.acrossSpan, closeTo(1280 * 0.5 + 800 * 0.8660254, 1e-3));
      expect(geom.alongStart, closeTo(-402.0, 1e-6));
      expect(geom.alongEnd, closeTo(1280 * 0.8660254 + 2.0, 1e-3));

      // Origin band starts immediately and finishes at t = 0.5.
      expect(geom.localProgress(geom.originBand, 0.0), 0.0);
      expect(geom.localProgress(geom.originBand, 0.25), closeTo(0.5, 1e-9));
      expect(geom.localProgress(geom.originBand, 0.5), 1.0);

      // Farthest band begins at t = 0.5 and completes at t = 1.0.
      final farthest = geom.originBand >= geom.bands - 1 - geom.originBand
          ? 0
          : geom.bands - 1;
      expect(geom.localProgress(farthest, 0.5), closeTo(0.0, 1e-9));
      expect(geom.localProgress(farthest, 0.75), closeTo(0.5, 1e-9));
      expect(geom.localProgress(farthest, 1.0), closeTo(1.0, 1e-9));

      expect(geom.polygonsAt(0.0), isEmpty);
      expect(geom.polygonsAt(1.0).length, geom.bands);
      expect(BlindsGeometry.easeOutCubic(0.0), 0.0);
      expect(BlindsGeometry.easeOutCubic(1.0), 1.0);

      // Null origin falls back to top-right (W, 0).
      final fallback = BlindsGeometry.compute(size);
      final explicitTopRight = BlindsGeometry.compute(
        size,
        origin: const Offset(1280, 0),
      );
      expect(fallback.originBand, explicitTopRight.originBand);

      // Very small viewport enforces minimum of 6 bands.
      final tiny = BlindsGeometry.compute(const Size(200, 200));
      expect(tiny.bands, 6);
    },
  );

  testWidgets(
    'ThemeBlindsTransition animates on repeated toggles, not only first',
    (tester) async {
      final blindsKey = GlobalKey<ThemeBlindsTransitionState>();
      var dark = false;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => ThemeBlindsTransition(
              key: blindsKey,
              child: ColoredBox(
                color: dark ? const Color(0xff0f0f0f) : const Color(0xfff5f5f5),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );

      for (var round = 0; round < 3; round++) {
        await tester.runAsync(() async {
          await blindsKey.currentState!.toggleTheme(
            originRect: const Rect.fromLTWH(100, 20, 40, 40),
            onApply: () => dark = !dark,
          );
        });
        await tester.pump();
        expect(
          find.byType(RawImage),
          findsOneWidget,
          reason: 'snapshot should be visible at start of toggle #$round',
        );
        await tester.pump(const Duration(milliseconds: 410));
        expect(
          find.byType(RawImage),
          findsOneWidget,
          reason: 'snapshot should still animate mid-way on toggle #$round',
        );
        await tester.pump(const Duration(milliseconds: 450));
        expect(
          find.byType(RawImage),
          findsNothing,
          reason:
              'snapshot should be disposed after completion of toggle #$round',
        );
      }
    },
  );
}
