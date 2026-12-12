import '../models/categories.dart';
import '../models/currency.dart';
import '../models/sub_slice.dart';

/// Search text plus status and ecosystem filter for the home list.
class SubFilter {
  const SubFilter({
    this.query = '',
    this.statuses = const {},
    this.ecosystems = const {},
  });

  final String query;
  final Set<SubStatus> statuses;
  final Set<SubEcosystem> ecosystems;

  bool get isActive =>
      query.trim().isNotEmpty || statuses.isNotEmpty || ecosystems.isNotEmpty;

  SubFilter copyWith({
    String? query,
    Set<SubStatus>? statuses,
    Set<SubEcosystem>? ecosystems,
  }) => SubFilter(
    query: query ?? this.query,
    statuses: statuses ?? this.statuses,
    ecosystems: ecosystems ?? this.ecosystems,
  );

  List<SubSlice> apply(
    List<SubSlice> subs, {
    Currency? defaultCurrency,
  }) {
    final q = _fold(query.trim());
    return [
      for (final s in subs)
        if ((statuses.isEmpty || statuses.contains(s.status)) &&
            (ecosystems.isEmpty ||
                ecosystems.contains(
                  classifySubEcosystem(
                    country: s.brand?.country,
                    category: s.category ?? s.brand?.category,
                    billingCurrency: s.currency ?? defaultCurrency,
                  ),
                )) &&
            (q.isEmpty ||
                (s.brand?.matchesQuery(query) ?? false) ||
                [
                  s.name,
                  s.category,
                  s.brand?.category,
                  s.note,
                ].any((f) => f != null && _fold(f).contains(q))))
          s,
    ];
  }
}

/// Lower-cases and maps Turkish İ/ı/I to i, so "İCLOUD" finds "iCloud".
String _fold(String s) => s
    .replaceAll('İ', 'i')
    .replaceAll('I', 'i')
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('i̇', 'i');
