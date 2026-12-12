// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'brand.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$BrandTier {

 String get label; double get amount; String? get currency; String? get frequency;
/// Create a copy of BrandTier
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BrandTierCopyWith<BrandTier> get copyWith => _$BrandTierCopyWithImpl<BrandTier>(this as BrandTier, _$identity);

  /// Serializes this BrandTier to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as BrandTier;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BrandTier&&(identical(other.label, _this.label) || other.label == _this.label)&&(identical(other.amount, _this.amount) || other.amount == _this.amount)&&(identical(other.currency, _this.currency) || other.currency == _this.currency)&&(identical(other.frequency, _this.frequency) || other.frequency == _this.frequency));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as BrandTier;
  return Object.hash(runtimeType,_this.label,_this.amount,_this.currency,_this.frequency);
}

@override
String toString() {
  final _this = this as BrandTier;
  return 'BrandTier(label: ${_this.label}, amount: ${_this.amount}, currency: ${_this.currency}, frequency: ${_this.frequency})';
}


}

/// @nodoc
abstract mixin class $BrandTierCopyWith<$Res>  {
  factory $BrandTierCopyWith(BrandTier value, $Res Function(BrandTier) _then) = _$BrandTierCopyWithImpl;
@useResult
$Res call({
 String label, double amount, String? currency, String? frequency
});




}
/// @nodoc
class _$BrandTierCopyWithImpl<$Res>
    implements $BrandTierCopyWith<$Res> {
  _$BrandTierCopyWithImpl(this._self, this._then);

  final BrandTier _self;
  final $Res Function(BrandTier) _then;

/// Create a copy of BrandTier
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? label = null,Object? amount = null,Object? currency = freezed,Object? frequency = freezed,}) {
  return _then(BrandTier(
label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,amount: null == amount ? _self.amount : amount // ignore: cast_nullable_to_non_nullable
as double,currency: freezed == currency ? _self.currency : currency // ignore: cast_nullable_to_non_nullable
as String?,frequency: freezed == frequency ? _self.frequency : frequency // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [BrandTier].
extension BrandTierPatterns on BrandTier {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _BrandTier value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _BrandTier() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BrandTier value)  $default,){
final _that = this;
switch (_that) {
case _BrandTier():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BrandTier value)?  $default,){
final _that = this;
switch (_that) {
case _BrandTier() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String label,  double amount,  String? currency,  String? frequency)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _BrandTier() when $default != null:
return $default(_that.label,_that.amount,_that.currency,_that.frequency);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String label,  double amount,  String? currency,  String? frequency)  $default,) {final _that = this;
switch (_that) {
case _BrandTier():
return $default(_that.label,_that.amount,_that.currency,_that.frequency);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String label,  double amount,  String? currency,  String? frequency)?  $default,) {final _that = this;
switch (_that) {
case _BrandTier() when $default != null:
return $default(_that.label,_that.amount,_that.currency,_that.frequency);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _BrandTier implements BrandTier {
  const _BrandTier({required this.label, required this.amount, this.currency, this.frequency});
  factory _BrandTier.fromJson(Map<String, dynamic> json) => _$BrandTierFromJson(json);

@override final  String label;
@override final  double amount;
@override final  String? currency;
@override final  String? frequency;

/// Create a copy of BrandTier
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$BrandTierCopyWith<_BrandTier> get copyWith => __$BrandTierCopyWithImpl<_BrandTier>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$BrandTierToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _BrandTier&&(identical(other.label, label) || other.label == label)&&(identical(other.amount, amount) || other.amount == amount)&&(identical(other.currency, currency) || other.currency == currency)&&(identical(other.frequency, frequency) || other.frequency == frequency));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,label,amount,currency,frequency);
}

@override
String toString() {
    return 'BrandTier(label: $label, amount: $amount, currency: $currency, frequency: $frequency)';
}


}

/// @nodoc
abstract mixin class _$BrandTierCopyWith<$Res> implements $BrandTierCopyWith<$Res> {
  factory _$BrandTierCopyWith(_BrandTier value, $Res Function(_BrandTier) _then) = __$BrandTierCopyWithImpl;
@override @useResult
$Res call({
 String label, double amount, String? currency, String? frequency
});




}
/// @nodoc
class __$BrandTierCopyWithImpl<$Res>
    implements _$BrandTierCopyWith<$Res> {
  __$BrandTierCopyWithImpl(this._self, this._then);

  final _BrandTier _self;
  final $Res Function(_BrandTier) _then;

/// Create a copy of BrandTier
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? label = null,Object? amount = null,Object? currency = freezed,Object? frequency = freezed,}) {
  return _then(_BrandTier(
label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,amount: null == amount ? _self.amount : amount // ignore: cast_nullable_to_non_nullable
as double,currency: freezed == currency ? _self.currency : currency // ignore: cast_nullable_to_non_nullable
as String?,frequency: freezed == frequency ? _self.frequency : frequency // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}


/// @nodoc
mixin _$Brand {

 String get text; String? get logo; String? get icon; String? get category; String? get name; String? get country; String? get desc; bool? get isNative; String? get defaultCurrency; String? get defaultFrequency; String? get accentColor; List<String>? get aliases; String? get manageUrl;/// Reference plan prices, cheapest first; null when unknown.
 List<BrandTier>? get tiers;
/// Create a copy of Brand
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BrandCopyWith<Brand> get copyWith => _$BrandCopyWithImpl<Brand>(this as Brand, _$identity);

  /// Serializes this Brand to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as Brand;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Brand&&(identical(other.text, _this.text) || other.text == _this.text)&&(identical(other.logo, _this.logo) || other.logo == _this.logo)&&(identical(other.icon, _this.icon) || other.icon == _this.icon)&&(identical(other.category, _this.category) || other.category == _this.category)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.country, _this.country) || other.country == _this.country)&&(identical(other.desc, _this.desc) || other.desc == _this.desc)&&(identical(other.isNative, _this.isNative) || other.isNative == _this.isNative)&&(identical(other.defaultCurrency, _this.defaultCurrency) || other.defaultCurrency == _this.defaultCurrency)&&(identical(other.defaultFrequency, _this.defaultFrequency) || other.defaultFrequency == _this.defaultFrequency)&&(identical(other.accentColor, _this.accentColor) || other.accentColor == _this.accentColor)&&const DeepCollectionEquality().equals(other.aliases, _this.aliases)&&(identical(other.manageUrl, _this.manageUrl) || other.manageUrl == _this.manageUrl)&&const DeepCollectionEquality().equals(other.tiers, _this.tiers));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as Brand;
  return Object.hash(runtimeType,_this.text,_this.logo,_this.icon,_this.category,_this.name,_this.country,_this.desc,_this.isNative,_this.defaultCurrency,_this.defaultFrequency,_this.accentColor,const DeepCollectionEquality().hash(_this.aliases),_this.manageUrl,const DeepCollectionEquality().hash(_this.tiers));
}

@override
String toString() {
  final _this = this as Brand;
  return 'Brand(text: ${_this.text}, logo: ${_this.logo}, icon: ${_this.icon}, category: ${_this.category}, name: ${_this.name}, country: ${_this.country}, desc: ${_this.desc}, isNative: ${_this.isNative}, defaultCurrency: ${_this.defaultCurrency}, defaultFrequency: ${_this.defaultFrequency}, accentColor: ${_this.accentColor}, aliases: ${_this.aliases}, manageUrl: ${_this.manageUrl}, tiers: ${_this.tiers})';
}


}

/// @nodoc
abstract mixin class $BrandCopyWith<$Res>  {
  factory $BrandCopyWith(Brand value, $Res Function(Brand) _then) = _$BrandCopyWithImpl;
@useResult
$Res call({
 String text, String? logo, String? icon, String? category, String? name, String? country, String? desc, bool? isNative, String? defaultCurrency, String? defaultFrequency, String? accentColor, List<String>? aliases, String? manageUrl, List<BrandTier>? tiers
});




}
/// @nodoc
class _$BrandCopyWithImpl<$Res>
    implements $BrandCopyWith<$Res> {
  _$BrandCopyWithImpl(this._self, this._then);

  final Brand _self;
  final $Res Function(Brand) _then;

/// Create a copy of Brand
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? text = null,Object? logo = freezed,Object? icon = freezed,Object? category = freezed,Object? name = freezed,Object? country = freezed,Object? desc = freezed,Object? isNative = freezed,Object? defaultCurrency = freezed,Object? defaultFrequency = freezed,Object? accentColor = freezed,Object? aliases = freezed,Object? manageUrl = freezed,Object? tiers = freezed,}) {
  return _then(Brand(
text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,logo: freezed == logo ? _self.logo : logo // ignore: cast_nullable_to_non_nullable
as String?,icon: freezed == icon ? _self.icon : icon // ignore: cast_nullable_to_non_nullable
as String?,category: freezed == category ? _self.category : category // ignore: cast_nullable_to_non_nullable
as String?,name: freezed == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String?,country: freezed == country ? _self.country : country // ignore: cast_nullable_to_non_nullable
as String?,desc: freezed == desc ? _self.desc : desc // ignore: cast_nullable_to_non_nullable
as String?,isNative: freezed == isNative ? _self.isNative : isNative // ignore: cast_nullable_to_non_nullable
as bool?,defaultCurrency: freezed == defaultCurrency ? _self.defaultCurrency : defaultCurrency // ignore: cast_nullable_to_non_nullable
as String?,defaultFrequency: freezed == defaultFrequency ? _self.defaultFrequency : defaultFrequency // ignore: cast_nullable_to_non_nullable
as String?,accentColor: freezed == accentColor ? _self.accentColor : accentColor // ignore: cast_nullable_to_non_nullable
as String?,aliases: freezed == aliases ? _self.aliases : aliases // ignore: cast_nullable_to_non_nullable
as List<String>?,manageUrl: freezed == manageUrl ? _self.manageUrl : manageUrl // ignore: cast_nullable_to_non_nullable
as String?,tiers: freezed == tiers ? _self.tiers : tiers // ignore: cast_nullable_to_non_nullable
as List<BrandTier>?,
  ));
}

}


/// Adds pattern-matching-related methods to [Brand].
extension BrandPatterns on Brand {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Brand value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Brand() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Brand value)  $default,){
final _that = this;
switch (_that) {
case _Brand():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Brand value)?  $default,){
final _that = this;
switch (_that) {
case _Brand() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String text,  String? logo,  String? icon,  String? category,  String? name,  String? country,  String? desc,  bool? isNative,  String? defaultCurrency,  String? defaultFrequency,  String? accentColor,  List<String>? aliases,  String? manageUrl,  List<BrandTier>? tiers)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Brand() when $default != null:
return $default(_that.text,_that.logo,_that.icon,_that.category,_that.name,_that.country,_that.desc,_that.isNative,_that.defaultCurrency,_that.defaultFrequency,_that.accentColor,_that.aliases,_that.manageUrl,_that.tiers);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String text,  String? logo,  String? icon,  String? category,  String? name,  String? country,  String? desc,  bool? isNative,  String? defaultCurrency,  String? defaultFrequency,  String? accentColor,  List<String>? aliases,  String? manageUrl,  List<BrandTier>? tiers)  $default,) {final _that = this;
switch (_that) {
case _Brand():
return $default(_that.text,_that.logo,_that.icon,_that.category,_that.name,_that.country,_that.desc,_that.isNative,_that.defaultCurrency,_that.defaultFrequency,_that.accentColor,_that.aliases,_that.manageUrl,_that.tiers);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String text,  String? logo,  String? icon,  String? category,  String? name,  String? country,  String? desc,  bool? isNative,  String? defaultCurrency,  String? defaultFrequency,  String? accentColor,  List<String>? aliases,  String? manageUrl,  List<BrandTier>? tiers)?  $default,) {final _that = this;
switch (_that) {
case _Brand() when $default != null:
return $default(_that.text,_that.logo,_that.icon,_that.category,_that.name,_that.country,_that.desc,_that.isNative,_that.defaultCurrency,_that.defaultFrequency,_that.accentColor,_that.aliases,_that.manageUrl,_that.tiers);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _Brand extends Brand {
  const _Brand({required this.text, this.logo, this.icon, this.category, this.name, this.country, this.desc, this.isNative, this.defaultCurrency, this.defaultFrequency, this.accentColor,  List<String>? aliases, this.manageUrl,  List<BrandTier>? tiers}): _aliases = aliases,_tiers = tiers,super._();
  factory _Brand.fromJson(Map<String, dynamic> json) => _$BrandFromJson(json);

@override final  String text;
@override final  String? logo;
@override final  String? icon;
@override final  String? category;
@override final  String? name;
@override final  String? country;
@override final  String? desc;
@override final  bool? isNative;
@override final  String? defaultCurrency;
@override final  String? defaultFrequency;
@override final  String? accentColor;
 final  List<String>? _aliases;
@override List<String>? get aliases {
  final value = _aliases;
  if (value == null) return null;
  if (_aliases is EqualUnmodifiableListView) return _aliases;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(value);
}

@override final  String? manageUrl;
/// Reference plan prices, cheapest first; null when unknown.
 final  List<BrandTier>? _tiers;
/// Reference plan prices, cheapest first; null when unknown.
@override List<BrandTier>? get tiers {
  final value = _tiers;
  if (value == null) return null;
  if (_tiers is EqualUnmodifiableListView) return _tiers;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(value);
}


/// Create a copy of Brand
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$BrandCopyWith<_Brand> get copyWith => __$BrandCopyWithImpl<_Brand>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$BrandToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Brand&&(identical(other.text, text) || other.text == text)&&(identical(other.logo, logo) || other.logo == logo)&&(identical(other.icon, icon) || other.icon == icon)&&(identical(other.category, category) || other.category == category)&&(identical(other.name, name) || other.name == name)&&(identical(other.country, country) || other.country == country)&&(identical(other.desc, desc) || other.desc == desc)&&(identical(other.isNative, isNative) || other.isNative == isNative)&&(identical(other.defaultCurrency, defaultCurrency) || other.defaultCurrency == defaultCurrency)&&(identical(other.defaultFrequency, defaultFrequency) || other.defaultFrequency == defaultFrequency)&&(identical(other.accentColor, accentColor) || other.accentColor == accentColor)&&const DeepCollectionEquality().equals(other.aliases, _aliases)&&(identical(other.manageUrl, manageUrl) || other.manageUrl == manageUrl)&&const DeepCollectionEquality().equals(other.tiers, _tiers));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,text,logo,icon,category,name,country,desc,isNative,defaultCurrency,defaultFrequency,accentColor,const DeepCollectionEquality().hash(_aliases),manageUrl,const DeepCollectionEquality().hash(_tiers));
}

@override
String toString() {
    return 'Brand(text: $text, logo: $logo, icon: $icon, category: $category, name: $name, country: $country, desc: $desc, isNative: $isNative, defaultCurrency: $defaultCurrency, defaultFrequency: $defaultFrequency, accentColor: $accentColor, aliases: $aliases, manageUrl: $manageUrl, tiers: $tiers)';
}


}

/// @nodoc
abstract mixin class _$BrandCopyWith<$Res> implements $BrandCopyWith<$Res> {
  factory _$BrandCopyWith(_Brand value, $Res Function(_Brand) _then) = __$BrandCopyWithImpl;
@override @useResult
$Res call({
 String text, String? logo, String? icon, String? category, String? name, String? country, String? desc, bool? isNative, String? defaultCurrency, String? defaultFrequency, String? accentColor, List<String>? aliases, String? manageUrl, List<BrandTier>? tiers
});




}
/// @nodoc
class __$BrandCopyWithImpl<$Res>
    implements _$BrandCopyWith<$Res> {
  __$BrandCopyWithImpl(this._self, this._then);

  final _Brand _self;
  final $Res Function(_Brand) _then;

/// Create a copy of Brand
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? text = null,Object? logo = freezed,Object? icon = freezed,Object? category = freezed,Object? name = freezed,Object? country = freezed,Object? desc = freezed,Object? isNative = freezed,Object? defaultCurrency = freezed,Object? defaultFrequency = freezed,Object? accentColor = freezed,Object? aliases = freezed,Object? manageUrl = freezed,Object? tiers = freezed,}) {
  return _then(_Brand(
text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,logo: freezed == logo ? _self.logo : logo // ignore: cast_nullable_to_non_nullable
as String?,icon: freezed == icon ? _self.icon : icon // ignore: cast_nullable_to_non_nullable
as String?,category: freezed == category ? _self.category : category // ignore: cast_nullable_to_non_nullable
as String?,name: freezed == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String?,country: freezed == country ? _self.country : country // ignore: cast_nullable_to_non_nullable
as String?,desc: freezed == desc ? _self.desc : desc // ignore: cast_nullable_to_non_nullable
as String?,isNative: freezed == isNative ? _self.isNative : isNative // ignore: cast_nullable_to_non_nullable
as bool?,defaultCurrency: freezed == defaultCurrency ? _self.defaultCurrency : defaultCurrency // ignore: cast_nullable_to_non_nullable
as String?,defaultFrequency: freezed == defaultFrequency ? _self.defaultFrequency : defaultFrequency // ignore: cast_nullable_to_non_nullable
as String?,accentColor: freezed == accentColor ? _self.accentColor : accentColor // ignore: cast_nullable_to_non_nullable
as String?,aliases: freezed == aliases ? _self._aliases : aliases // ignore: cast_nullable_to_non_nullable
as List<String>?,manageUrl: freezed == manageUrl ? _self.manageUrl : manageUrl // ignore: cast_nullable_to_non_nullable
as String?,tiers: freezed == tiers ? _self._tiers : tiers // ignore: cast_nullable_to_non_nullable
as List<BrandTier>?,
  ));
}


}

// dart format on
