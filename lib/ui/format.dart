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

final _dateTimeFormat = DateFormat('yyyy-MM-dd HH:mm');
final _dateFormat = DateFormat('yyyy-MM-dd');
final _timeFormat = DateFormat('HH:mm:ss');

DateTime? parseMihomoTime(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  final parsed = DateTime.tryParse(raw);
  if (parsed == null || parsed.year <= 1) return null;
  return parsed.toLocal();
}

String formatRelativeTime(Object? raw, {DateTime? now}) {
  final time = parseMihomoTime(raw);
  if (time == null) return '';
  final diff = (now ?? DateTime.now()).difference(time);
  if (diff.isNegative) return _dateTimeFormat.format(time);
  if (diff.inSeconds < 60) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24) return '${diff.inHours} 小时前';
  if (diff.inDays < 7) return '${diff.inDays} 天前';
  return _dateTimeFormat.format(time);
}

String formatDurationSince(Object? raw, {DateTime? now}) {
  final start = parseMihomoTime(raw);
  if (start == null) return '';
  final diff = (now ?? DateTime.now()).difference(start);
  if (diff.isNegative) return '0s';
  final days = diff.inDays;
  final hours = diff.inHours % 24;
  final minutes = diff.inMinutes % 60;
  final seconds = diff.inSeconds % 60;
  if (days > 0) return '${days}d ${hours}h';
  if (hours > 0) return '${hours}h ${minutes}m';
  if (minutes > 0) return '${minutes}m ${seconds}s';
  return '${seconds}s';
}

String formatExpireDate(Object? unixSeconds, {DateTime? now}) {
  if (unixSeconds is! num || unixSeconds <= 0) return '';
  final expire = DateTime.fromMillisecondsSinceEpoch(
    (unixSeconds * 1000).round(),
  ).toLocal();
  final current = now ?? DateTime.now();
  final dateText = _dateFormat.format(expire);
  if (expire.isBefore(current)) return '已过期 ($dateText)';
  final days = expire.difference(current).inDays;
  if (days == 0) return '$dateText · 今日到期';
  return '$dateText · 剩余 $days 天';
}

String formatClockTime(DateTime time) => _timeFormat.format(time);
