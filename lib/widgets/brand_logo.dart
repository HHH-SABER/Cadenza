import 'package:flutter/material.dart';

import '../models/brand.dart';
import '../utils/brand_utils.dart';

class SubLeadingIcon extends StatelessWidget {
  const SubLeadingIcon({
    super.key,
    required this.name,
    required this.color,
    this.brand,
    required this.size,
  });

  final String name;
  final Color color;
  final Brand? brand;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (brand != null) return BrandLogo(brand: brand, size: size);
    final trimmed = name.trim();
    final initial = trimmed.isEmpty
        ? '?'
        : String.fromCharCode(trimmed.runes.first).toUpperCase();
    final foregroundColor =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size * 0.15),
      ),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            color: foregroundColor,
            fontSize: size * 0.5,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, required this.brand, this.size = 32});

  final Brand? brand;
  final double size;

  @override
  Widget build(BuildContext context) {
    final iconData = brand?.iconData;
    final accent = brand?.brandAccentColor;

    if (iconData != null) {
      final color = accent ?? Theme.of(context).colorScheme.onSurface;
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(size * 0.25),
        ),
        child: Center(
          child: Icon(iconData, size: size * 0.65, color: color),
        ),
      );
    }

    if (brand != null) {
      final color = accent ?? Theme.of(context).colorScheme.primary;
      final label = _monogramFor(brand!.text);
      final useCategoryIcon =
          brand!.category == 'Telecom' || brand!.text.startsWith('个人 VPS');
      final fallbackIcon = brand!.fallbackCategoryIcon;

      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(size * 0.25),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Center(
          child: (useCategoryIcon || label == null) && fallbackIcon != null
              ? Icon(fallbackIcon, size: size * 0.58, color: color)
              : Text(
                  label ?? 'S',
                  style: TextStyle(
                    color: color,
                    fontSize: label != null && _isCjk(label)
                        ? size * 0.44
                        : size * 0.48,
                    fontWeight: FontWeight.w800,
                    height: 1,
                  ),
                ),
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(size * 0.25),
      ),
      child: Center(
        child: Icon(
          Icons.subscriptions_outlined,
          size: size * 0.55,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

String? _monogramFor(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  final first = String.fromCharCode(trimmed.runes.first);
  return _isCjk(first) ? first : first.toUpperCase();
}

bool _isCjk(String ch) {
  final code = ch.runes.first;
  return (code >= 0x4E00 && code <= 0x9FFF) ||
      (code >= 0x3400 && code <= 0x4DBF);
}
