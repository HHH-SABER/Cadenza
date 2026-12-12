// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'brand.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_BrandTier _$BrandTierFromJson(Map<String, dynamic> json) => _BrandTier(
  label: json['label'] as String,
  amount: (json['amount'] as num).toDouble(),
  currency: json['currency'] as String?,
  frequency: json['frequency'] as String?,
);

Map<String, dynamic> _$BrandTierToJson(_BrandTier instance) =>
    <String, dynamic>{
      'label': instance.label,
      'amount': instance.amount,
      'currency': instance.currency,
      'frequency': instance.frequency,
    };

_Brand _$BrandFromJson(Map<String, dynamic> json) => _Brand(
  text: json['text'] as String,
  logo: json['logo'] as String?,
  icon: json['icon'] as String?,
  category: json['category'] as String?,
  name: json['name'] as String?,
  country: json['country'] as String?,
  desc: json['desc'] as String?,
  isNative: json['isNative'] as bool?,
  defaultCurrency: json['defaultCurrency'] as String?,
  defaultFrequency: json['defaultFrequency'] as String?,
  accentColor: json['accentColor'] as String?,
  aliases: (json['aliases'] as List<dynamic>?)
      ?.map((e) => e as String)
      .toList(),
  manageUrl: json['manageUrl'] as String?,
  tiers: (json['tiers'] as List<dynamic>?)
      ?.map((e) => BrandTier.fromJson(e as Map<String, dynamic>))
      .toList(),
);

Map<String, dynamic> _$BrandToJson(_Brand instance) => <String, dynamic>{
  'text': instance.text,
  'logo': instance.logo,
  'icon': instance.icon,
  'category': instance.category,
  'name': instance.name,
  'country': instance.country,
  'desc': instance.desc,
  'isNative': instance.isNative,
  'defaultCurrency': instance.defaultCurrency,
  'defaultFrequency': instance.defaultFrequency,
  'accentColor': instance.accentColor,
  'aliases': instance.aliases,
  'manageUrl': instance.manageUrl,
  'tiers': instance.tiers,
};
