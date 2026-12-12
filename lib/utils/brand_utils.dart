import 'package:flutter/material.dart';
import 'package:simple_icons/simple_icons.dart';
import '../models/brand.dart';

/// Extension on [Brand] to derive icon data and accent colors.
///
/// Uses the built-in [SimpleIcons.values] and [SimpleIconColors.values]
/// lookup maps, with graceful fallbacks to [Brand.accentColor] and category icons.
extension BrandIconData on Brand {
  /// Returns the [IconData] for this brand from Simple Icons, or null.
  IconData? get iconData => icon != null ? SimpleIcons.values[icon!] : null;

  /// Returns the brand color from Simple Icons, or null.
  Color? get iconColor => icon != null ? SimpleIconColors.values[icon!] : null;

  /// Resolves the brand's primary accent color from [accentColor], Simple Icons,
  /// or its category palette.
  Color? get brandAccentColor =>
      _parseHexColor(accentColor) ?? iconColor ?? _categoryAccentColor(category);

  /// Fallback Material icon when Simple Icons has no glyph for the brand.
  IconData? get fallbackCategoryIcon => switch (category) {
    'AI' => Icons.auto_awesome_rounded,
    'Agent' => Icons.hub_outlined,
    'VPS & Server' => Icons.dns_rounded,
    'Telecom' => Icons.sim_card_outlined,
    'Music' => Icons.music_note_rounded,
    'Cloud' => Icons.cloud_outlined,
    'Streaming' => Icons.play_circle_outline_rounded,
    'Productivity' => Icons.work_outline_rounded,
    'Developer' => Icons.code_rounded,
    'Reading' => Icons.menu_book_rounded,
    'Shopping' => Icons.shopping_bag_outlined,
    _ => null,
  };
}

Color? _parseHexColor(String? hex) {
  if (hex == null) return null;
  var normalized = hex.trim();
  if (normalized.isEmpty) return null;
  if (normalized.startsWith('#')) normalized = normalized.substring(1);
  if (normalized.length == 6) normalized = 'FF$normalized';
  if (normalized.length != 8) return null;
  final value = int.tryParse(normalized, radix: 16);
  return value == null ? null : Color(value);
}

Color? _categoryAccentColor(String? category) => switch (category) {
  'AI' => const Color(0xFF4D6BFE),
  'Agent' => const Color(0xFF0052D9),
  'VPS & Server' => const Color(0xFF334155),
  'Telecom' => const Color(0xFF0284C7),
  'Music' => const Color(0xFF1DB954),
  'Cloud' => const Color(0xFF06A7FF),
  'Streaming' => const Color(0xFFE50914),
  'Shopping' => const Color(0xFFFF5000),
  _ => null,
};
