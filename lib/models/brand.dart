import 'package:freezed_annotation/freezed_annotation.dart';

part 'brand.freezed.dart';
part 'brand.g.dart';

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
}

String _foldQuery(String value) => value
    .replaceAll('İ', 'i')
    .replaceAll('I', 'i')
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('i̇', 'i');
