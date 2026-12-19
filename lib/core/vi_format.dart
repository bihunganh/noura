import 'package:intl/intl.dart';

String viDay(String iso) {
  final parts = iso.split('-');
  return parts.length == 3 ? parts.reversed.join('/') : iso;
}

/// Format an already rounded, canonical decimal, preserving every digit.
String viNumber(String value) {
  final parts = value.split('.');
  final integer = parts.first.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]}.',
  );
  return parts.length == 1 ? integer : '$integer,${parts[1]}';
}

String viInteger(int value) =>
    NumberFormat.decimalPattern('vi_VN').format(value);
