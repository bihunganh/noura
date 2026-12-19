import 'package:intl/intl.dart';

final _wholeKilograms = NumberFormat.decimalPattern('vi');

/// Group only the integer part to preserve both digits of the exact decimal.
String workoutDisplayDecimal(String value) {
  final parts = value.split('.');
  return '${_wholeKilograms.format(int.parse(parts.first))},${parts.last}';
}
