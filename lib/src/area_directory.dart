import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import 'model.dart';

enum AreaMetric {
  name('الاسم', 'أبجديًا'),
  population('عدد السكان', 'نسمة'),
  density('الكثافة السكانية', 'نسمة/كم²'),
  area('مساحة الحي', 'كم²'),
  housing('الوحدات السكنية', 'وحدة'),
  buildings('المباني المرسومة', 'مبنى');

  const AreaMetric(this.label, this.unit);
  final String label, unit;

  num? read(District district, Map<String, int> buildings) => switch (this) {
    name => null,
    population => district.population,
    density => district.density,
    area => district.areaKm2,
    housing => district.housing,
    AreaMetric.buildings => buildings[district.key],
  };
}

class DirectoryPlace {
  DirectoryPlace(List<dynamic> row)
    : key = value(row[0]),
      name = value(row[1]),
      region = value(row[2]),
      governorate = value(row[3]),
      regionKey = value(row[4]),
      governorateKey = value(row[5]),
      centerKey = value(row[6]);
  final String key,
      name,
      region,
      governorate,
      regionKey,
      governorateKey,
      centerKey;
  String get mapQuery => [
    name,
    governorate,
    region,
    'السعودية',
  ].where((s) => s.isNotEmpty).toSet().join('، ');
}

class PrimeBranch {
  PrimeBranch(List<dynamic> row)
    : key = value(row[0]),
      name = value(row[1]),
      region = label(row[2]),
      governorate = label(row[3]),
      city = label(row[4]),
      district = label(row[5]),
      street = label(row[6]),
      address = label(row[7]),
      point = _point(row[8], row[9]),
      verification = label(row[10]),
      districtKey = label(row[11]);
  final String key, name;
  final String? region,
      governorate,
      city,
      district,
      street,
      address,
      verification,
      districtKey;
  final LatLng? point;

  static LatLng? _point(Object? latitude, Object? longitude) {
    final lat = number(latitude), lon = number(longitude);
    if (lat == null || lon == null) return null;
    final point = LatLng(lat, lon);
    return inSaudi(point) ? point : null;
  }

  String get title => {?district, name}.join(' · ');
  String get context => [city, region].nonNulls.toSet().join(' · ');
  String get mapQuery => [
    'أسواق النخبة',
    name,
    district,
    street,
    city,
    region,
  ].nonNulls.toSet().join('، ');
  String get searchKey =>
      norm([title, context, address, street, governorate].nonNulls.join(' '));
}

class AreaDirectory {
  AreaDirectory._(this.districts, this.branches, this.places, this.centers);

  final List<District> districts;
  final List<PrimeBranch> branches;
  final List<DirectoryPlace> places, centers;
  late final districtsByKey = {
    for (final district in districts) district.key: district,
  };
  late final regions = {
    for (final district in districts)
      if (district.regionKey.isNotEmpty && district.regionName != null)
        district.regionKey: district.regionName!,
  };
  late final names = {
    for (final district in districts)
      district.key: norm(
        [
          district.name,
          district.city,
          district.governorate,
          district.regionName,
          district.code,
        ].nonNulls.join(' '),
      ),
  };

  static Future<AreaDirectory> load() async {
    final bytes = await rootBundle.load('assets/areas/catalog.json.gz');
    return compute(
      _decode,
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
  }

  static AreaDirectory _decode(Uint8List bytes) {
    final map =
        jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>;
    List<List<dynamic>> rows(String key) =>
        (map[key] as List).cast<List<dynamic>>();
    return AreaDirectory._(
      rows('districts').map(District.fromDirectory).toList(),
      rows('branches').map(PrimeBranch.new).toList(),
      rows('places').map(DirectoryPlace.new).toList(),
      rows('centers').map(DirectoryPlace.new).toList(),
    );
  }

  List<District> filter({
    String? region,
    String? governorate,
    String? city,
    String? center,
    String query = '',
  }) {
    final words = norm(westernDigits(query))
        .split(' ')
        .where((s) => s.isNotEmpty);
    return districts
        .where(
          (d) =>
              (region == null || d.regionKey == region) &&
              (governorate == null || d.governorateCode == governorate) &&
              (city == null || d.cityCode == city) &&
              (center == null || d.centerCode == center) &&
              words.every(names[d.key]!.contains),
        )
        .toList();
  }
}
