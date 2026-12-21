import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'theme_tokens.dart';

const _darkMediaQuery = '(prefers-color-scheme: dark)';
const _reducedMotionQuery = '(prefers-reduced-motion: reduce)';

bool readSystemDarkMode() {
  try {
    return web.window.matchMedia(_darkMediaQuery).matches;
  } catch (_) {
    return false;
  }
}

bool readPrefersReducedMotion() {
  try {
    return web.window.matchMedia(_reducedMotionQuery).matches;
  } catch (_) {
    return false;
  }
}

/// Listens to `matchMedia('(prefers-color-scheme: dark)')` change events so
/// ThemeMode.system stays in sync with OS light/dark changes in real time.
Stream<bool> watchSystemDarkMode() {
  final controller = StreamController<bool>.broadcast();
  web.MediaQueryList? mql;
  JSFunction? handler;

  controller.onListen = () {
    try {
      mql = web.window.matchMedia(_darkMediaQuery);
      handler = ((web.Event _) {
        if (!controller.isClosed) {
          controller.add(mql?.matches ?? false);
        }
      }).toJS;
      mql!.addEventListener('change', handler);
    } catch (_) {
      // Older or restricted environments without MediaQueryList events.
    }
  };

  controller.onCancel = () {
    try {
      if (mql != null && handler != null) {
        mql!.removeEventListener('change', handler);
      }
    } catch (_) {}
  };

  return controller.stream;
}

/// Reads optional global configuration from `window.FLDASH_CONFIG` or
/// `window.FLDASH_THEME` so deployments can override `theme.light`,
/// `theme.dark`, `logo`, and `background`.
ExternalThemeConfig readExternalThemeConfig() {
  try {
    final global = globalContext;
    final raw =
        global.getProperty('FLDASH_CONFIG'.toJS) ??
        global.getProperty('FLDASH_THEME'.toJS);
    if (raw == null || raw.isUndefinedOrNull) return ExternalThemeConfig.empty;
    final dartified = raw.dartify();
    if (dartified is Map) {
      return ExternalThemeConfig.fromJson(dartified);
    }
  } catch (_) {
    // Ignore malformed global config objects.
  }
  return ExternalThemeConfig.empty;
}

/// Synchronizes CSS variables, `data-theme`, and root background color on
/// `<html>` so HTML-level styling and Flutter tokens stay completely unified.
void syncDocumentTheme(AppThemeTokens tokens, {String? backgroundUrl}) {
  try {
    final root = web.document.documentElement;
    if (root == null) return;
    final mode = tokens.isDark ? 'dark' : 'light';
    root.setAttribute('data-theme', mode);
    if (root.isA<web.HTMLElement>()) {
      final style = (root as web.HTMLElement).style;
      style.colorScheme = mode;
      style.backgroundColor = toCssColor(tokens.background);
      for (final entry in tokens.toCssVariables().entries) {
        style.setProperty(entry.key, entry.value);
      }
      if (backgroundUrl != null && backgroundUrl.isNotEmpty) {
        style.setProperty(
          '--fd-bg-image',
          'url("${backgroundUrl.replaceAll('"', '\\"')}")',
        );
      } else {
        style.removeProperty('--fd-bg-image');
      }
    }
  } catch (_) {
    // Ignore DOM access errors in headless or restricted contexts.
  }
}
