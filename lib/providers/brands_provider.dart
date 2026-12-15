import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:riverpod_annotation/experimental/json_persist.dart';
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:riverpod_sqflite/riverpod_sqflite.dart';
import 'package:sqflite/sqflite.dart';
import '../models/brand.dart';

part 'brands_provider.g.dart';

const _brandsStorageOptions = StorageOptions(
  cacheTime: StorageCacheTime.unsafe_forever,
  destroyKey: 'v3',
);

@Riverpod(keepAlive: true)
Future<JsonSqFliteStorage> brandsStorage(Ref ref) async {
  final storage = await JsonSqFliteStorage.open(
    join(await getDatabasesPath(), 'brands.db'),
  );
  ref.onDispose(storage.close);
  return storage;
}

/// Merges bundled [bundled] brands with [cached] user brands.
/// Bundled items are placed in canonical asset order with refreshed metadata,
/// while any extra custom/legacy brands only present in [cached] are preserved.
List<Brand> mergeBrands(List<Brand> cached, List<Brand> bundled) {
  if (cached.isEmpty) return bundled;
  final bundledKeys = {
    for (final b in bundled) b.text.trim().toLowerCase(),
  };
  final extras = [
    for (final c in cached)
      if (!bundledKeys.contains(c.text.trim().toLowerCase())) c,
  ];
  return [...bundled, ...extras];
}

@Riverpod(keepAlive: true)
@JsonPersist()
class Brands extends _$Brands {
  @override
  FutureOr<List<Brand>> build() async {
    final storage = await ref.watch(brandsStorageProvider.future);
    List<Brand>? cachedFromDisk;
    final stored = await storage.read(key);
    if (stored != null &&
        stored.destroyKey == _brandsStorageOptions.destroyKey) {
      try {
        final raw = jsonDecode(stored.data) as List<dynamic>;
        cachedFromDisk = raw
            .map((e) => Brand.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        // Ignore corrupt cached brands and fall back to bundled list.
      }
    }

    await persist(storage, options: _brandsStorageOptions).future;
    final jsonString = await rootBundle.loadString('assets/brands.json');
    final jsonData = jsonDecode(jsonString) as List<dynamic>;
    final bundled = jsonData
        .map((e) => Brand.fromJson(e as Map<String, dynamic>))
        .toList();
    final cached = cachedFromDisk ?? (ref.isFirstBuild ? state.value : null);
    if (cached != null && cached.isNotEmpty) {
      return mergeBrands(cached, bundled);
    }
    return bundled;
  }
}
