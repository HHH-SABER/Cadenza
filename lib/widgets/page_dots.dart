import 'package:flutter/material.dart';

class PageDots extends StatelessWidget {
  const PageDots({
    super.key,
    required this.count,
    required this.currentIndex,
    this.onDotTap,
  });

  final int count;
  final int currentIndex;
  final void Function(int index)? onDotTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(count, (i) {
        final active = i == currentIndex;
        return MouseRegion(
          cursor: onDotTap != null
              ? SystemMouseCursors.click
              : MouseCursor.defer,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDotTap == null ? null : () => onDotTap!(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 3),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: active ? 20 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: active ? cs.primary : Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
