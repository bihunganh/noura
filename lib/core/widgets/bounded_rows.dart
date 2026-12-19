import 'package:flutter/material.dart';

/// Keep short lists in the page scroll. Longer lists get a lazy viewport
/// with independent scrolling and variable-height rows for large text.
Widget boundedRows<T>(
  BuildContext context,
  List<T> rows,
  Widget Function(T) build,
) {
  if (rows.length <= 5) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows.map(build).toList(),
    );
  }
  return SizedBox(
    height: (MediaQuery.sizeOf(context).height * .52).clamp(220.0, 440.0),
    child: Scrollbar(
      child: ListView.builder(
        primary: false,
        itemCount: rows.length,
        itemBuilder: (_, index) => build(rows[index]),
      ),
    ),
  );
}
