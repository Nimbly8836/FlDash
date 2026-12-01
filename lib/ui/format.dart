import 'package:intl/intl.dart';

typedef TrafficShow = ({String value, String unit});

extension TrafficFormat on num {
  String get compact => NumberFormat.compact(locale: 'en').format(this);

  TrafficShow get traffic {
    const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB'];
    var value = toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return (
      value: value.toStringAsFixed(unit == 0 || value >= 100 ? 0 : 1),
      unit: units[unit],
    );
  }
}
