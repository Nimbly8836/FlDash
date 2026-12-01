import 'dart:async';

import 'package:fl_dash/api/visible_stream.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'hide closes the source, resume opens once, and backpressure does not reconnect',
    () async {
      final visibility = StreamController<bool>.broadcast(sync: true);
      var visible = true, opened = 0, closed = 0;
      late StreamController<int> input;
      final result = <int?>[];
      final sub = whileVisible<int>(
        () {
          opened++;
          input = StreamController<int>(
            sync: true,
            onCancel: () {
              closed++;
            },
          );
          return input.stream;
        },
        visibility.stream,
        () => visible,
      ).listen(result.add);
      sub.pause();
      input.add(8);
      sub.resume();
      input.add(9);
      visible = false;
      visibility.add(false);
      expect(closed, 1);
      visible = true;
      visibility.add(true);
      visibility.add(true);
      expect(opened, 2);
      input.add(10);
      await Future<void>.delayed(Duration.zero);
      expect(result, [9, null, 10]);
      await sub.cancel();
      expect(closed, 2);
      await visibility.close();
    },
  );
}
