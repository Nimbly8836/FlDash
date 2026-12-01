{{flutter_js}}
{{flutter_build_config}}

const fromBase = (path) => new URL(path, document.baseURI).href;
_flutter.loader.load({
  config: {
    canvasKitBaseUrl: fromBase('canvaskit/'),
    canvasKitVariant: 'full',
    fontFallbackBaseUrl: fromBase('fonts/'),
  },
});
