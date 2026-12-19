import 'package:flutter/material.dart';

/// Pages only the visible controls. The validated review remains intact for
/// totals, export and selection across pages.
class ReviewPages<T> extends StatefulWidget {
  const ReviewPages({
    super.key,
    required this.items,
    required this.buildPage,
    this.pageSize = 6,
  }) : assert(pageSize > 0);

  final Iterable<T> items;
  final Widget Function(Iterable<T>) buildPage;
  final int pageSize;

  @override
  State<ReviewPages<T>> createState() => _ReviewPagesState<T>();
}

class _ReviewPagesState<T> extends State<ReviewPages<T>> {
  int page = 0;

  @override
  void didUpdateWidget(ReviewPages<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pageSize != oldWidget.pageSize ||
        page * widget.pageSize >= widget.items.length) {
      page = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.items.length;
    final size = widget.pageSize;
    if (count <= size) return widget.buildPage(widget.items);
    final pages = (count / size).ceil();
    final current = page;
    final first = current * size;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: 'Trang trước',
              icon: const Icon(Icons.chevron_left),
              onPressed: current == 0
                  ? null
                  : () => setState(() => page = current - 1),
            ),
            Semantics(
              liveRegion: true,
              child: Text('Trang ${current + 1}/$pages'),
            ),
            IconButton(
              tooltip: 'Trang sau',
              icon: const Icon(Icons.chevron_right),
              onPressed: current + 1 >= pages
                  ? null
                  : () => setState(() => page = current + 1),
            ),
          ],
        ),
        widget.buildPage(widget.items.skip(first).take(size)),
      ],
    );
  }
}
