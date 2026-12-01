import 'dart:async';

/// Owns one source while the page is visible. Consumer backpressure (e.g.
/// `await for` between samples) must not tear down and reopen the socket.
Stream<T?> whileVisible<T>(
  Stream<T?> Function() open,
  Stream<bool> changes,
  bool Function() isVisible,
) {
  late final StreamController<T?> output;
  StreamSubscription<T?>? source;
  StreamSubscription<bool>? visibility;
  void stop() {
    final old = source;
    source = null;
    unawaited(old?.cancel());
  }

  void sync() {
    if (!isVisible()) {
      if (source != null) {
        stop();
        output.add(null);
      }
    } else {
      source ??= open().listen((data) {
        if (!output.isPaused) output.add(data);
      }, onError: output.addError);
    }
  }

  output = StreamController<T?>(
    onListen: () {
      visibility = changes.listen((_) => sync());
      sync();
    },
    onCancel: () {
      stop();
      return visibility?.cancel();
    },
  );
  return output.stream;
}
