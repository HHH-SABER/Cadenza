import 'package:freezed_annotation/freezed_annotation.dart';

part 'brand.freezed.dart';
part 'brand.g.dart';

/// A reference plan price of a brand ("Plus", "$20/month").
@freezed
abstract class BrandTier with _$BrandTier {
  const factory BrandTier({
    required String label,
    required double amount,
    String? currency,
    String? frequency,
  }) = _BrandTier;

  factory BrandTier.fromJson(Map<String, dynamic> json) =>
      _$BrandTierFromJson(json);
}

@freezed
abstract class Brand with _$Brand {
  const factory Brand({
    required String text,
    String? logo,
    String? icon,
    String? category,
    String? name,
    String? country,
    String? desc,
    bool? isNative,
    String? defaultCurrency,
    String? defaultFrequency,
    String? accentColor,
    List<String>? aliases,
    String? manageUrl,

    /// Reference plan prices, cheapest first; null when unknown.
    List<BrandTier>? tiers,
  }) = _Brand;

  const Brand._();

  factory Brand.fromJson(Map<String, dynamic> json) => _$BrandFromJson(json);

  bool get isDomestic => country?.toUpperCase() == 'CN';

  /// Matches against brand display name, aliases, category, description, and country.
  bool matchesQuery(String rawQuery) {
    final q = _foldQuery(rawQuery.trim());
    if (q.isEmpty) return true;
    final candidates = <String?>[
      text,
      name,
      category,
      desc,
      country,
      ...?aliases,
    ];
    return candidates.any((c) => c != null && _foldQuery(c).contains(q));
  }

  /// Whether [billText] (a pasted bank SMS, payment notification or receipt)
  /// mentions this brand by display name, name or alias.
  bool appearsIn(String billText) {
    final haystack = billText.trim().toLowerCase();
    if (haystack.isEmpty) return false;
    return [
      text,
      name,
      ...?aliases,
    ].whereType<String>().any((candidate) {
      final needle = candidate.trim().toLowerCase();
      return needle.isNotEmpty && haystack.contains(needle);
    });
  }
}

String _foldQuery(String value) => value
    .replaceAll('İ', 'i')
    .replaceAll('I', 'i')
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('i̇', 'i');
