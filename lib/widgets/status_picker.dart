import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../models/sub_slice.dart';

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.status,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    this.borderRadius = 8,
  });

  final SubStatus status;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final color = statusColorFor(status, Theme.of(context).brightness);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Text(
        'detail.status_${status.name}'.tr(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

Color statusColorFor(SubStatus status, Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  return switch (status) {
    SubStatus.active =>
      isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D),
    SubStatus.freeTrial =>
      isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
    SubStatus.paused =>
      isDark ? const Color(0xFF9CA3AF) : const Color(0xFF4B5563),
    SubStatus.cancelled =>
      isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C),
  };
}

Color statusColor(SubStatus status) =>
    statusColorFor(status, Brightness.light);

void showStatusPicker(
  BuildContext context,
  SubStatus current,
  ValueChanged<SubStatus> onSelected,
) {
  showModalBottomSheet<void>(
    useRootNavigator: true,
    context: context,
    builder: (ctx) {
      final brightness = Theme.of(ctx).brightness;
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'detail.status'.tr(),
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ...SubStatus.values.map(
                (status) => ListTile(
                  title: Text('detail.status_${status.name}'.tr()),
                  leading: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: statusColorFor(status, brightness),
                      shape: BoxShape.circle,
                    ),
                  ),
                  trailing: status == current
                      ? Icon(
                          Icons.check,
                          color: Theme.of(ctx).colorScheme.primary,
                        )
                      : null,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    onSelected(status);
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}
