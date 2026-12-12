import 'package:easy_localization/easy_localization.dart';

import 'currency.dart';

/// Categories offered for subscriptions without a brand. Users can add
/// their own (`SettingsViewModel.customCategories`).
const builtInCategories = [
  'AI',
  'Agent',
  'VPS & Server',
  'Telecom',
  'Streaming',
  'Music',
  'Cloud',
  'Productivity',
  'Fitness',
  'Gaming',
  'Education',
  'Security',
  'Health',
  'Transport',
  'Food',
  'Shopping',
  'Dating',
  'Career',
  'Social',
  'Reading',
  'News',
  'Books',
  'Developer',
  'Design',
  'Marketing',
  'E-commerce',
  'Website',
  'Lifestyle',
  'Pet',
  'Beauty',
  'Fashion',
  'Sports',
  'Bundle',
  'Other',
];

/// High-level ecosystem bucket used to unify domestic services, overseas AI/VPS,
/// and other global subscriptions in filters and analytics.
enum SubEcosystem { domestic, overseasAiVps, overseasOther }

const _aiAndVpsCategories = <String>{
  'AI',
  'Agent',
  'VPS & Server',
  'Developer',
  'Cloud',
};

const _categorySlugMap = <String, String>{
  'AI': 'ai',
  'Agent': 'agent',
  'VPS & Server': 'vps_server',
  'Telecom': 'telecom',
  'Streaming': 'streaming',
  'Music': 'music',
  'Cloud': 'cloud',
  'Productivity': 'productivity',
  'Fitness': 'fitness',
  'Gaming': 'gaming',
  'Education': 'education',
  'Security': 'security',
  'Health': 'health',
  'Transport': 'transport',
  'Food': 'food',
  'Shopping': 'shopping',
  'Dating': 'dating',
  'Career': 'career',
  'Social': 'social',
  'Reading': 'reading',
  'News': 'news',
  'Books': 'books',
  'Developer': 'developer',
  'Design': 'design',
  'Marketing': 'marketing',
  'E-commerce': 'e_commerce',
  'Website': 'website',
  'Lifestyle': 'lifestyle',
  'Pet': 'pet',
  'Beauty': 'beauty',
  'Fashion': 'fashion',
  'Sports': 'sports',
  'Bundle': 'bundle',
  'Other': 'other',
};

/// Returns the i18n key (`categories.<slug>`) for a built-in category, or null
/// for user-created custom categories.
String? categoryTranslationKey(String category) {
  final slug = _categorySlugMap[category];
  return slug == null ? null : 'categories.$slug';
}

/// Localized display label for [category]; falls back to the raw string when
/// it is a custom category or when no translation is loaded.
String localizedCategoryLabel(String category) {
  final key = categoryTranslationKey(category);
  if (key == null) return category;
  final translated = key.tr();
  return translated == key ? category : translated;
}

/// Classifies a subscription into domestic, overseas AI/VPS, or other overseas.
SubEcosystem classifySubEcosystem({
  String? country,
  String? category,
  Currency? billingCurrency,
}) {
  if (country?.toUpperCase() == 'CN' ||
      billingCurrency == Currency.cny ||
      category == 'Telecom') {
    return SubEcosystem.domestic;
  }
  if (category != null && _aiAndVpsCategories.contains(category)) {
    return SubEcosystem.overseasAiVps;
  }
  return SubEcosystem.overseasOther;
}
