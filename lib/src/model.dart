import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

String value(Object? input) => input?.toString().trim() ?? '';
String norm(Object? input) =>
    value(input)
        .toLowerCase()
        .replaceAll(RegExp(r'[\u0640\u064b-\u065f\u0670]'), '')
        .replaceAll(RegExp('[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll(RegExp(r'[^a-z0-9\u0621-\u064a]+'), ' ')
        .trim();
String westernDigits(String input) {
  for (var i = 0; i < 10; i++) {
    input = input.replaceAll('٠١٢٣٤٥٦٧٨٩'[i], '$i');
    input = input.replaceAll('۰۱۲۳۴۵۶۷۸۹'[i], '$i');
  }
  return input.replaceAll('٫', '.');
}

double? number(Object? input) =>
    double.tryParse(westernDigits(value(input)).replaceAll(',', ''));
int? count(Object? input) {
  final n = number(input);
  return n != null && n.isFinite && n >= 0 ? n.round() : null;
}

String id(Object? input) => count(input)?.toString() ?? value(input);
String? label(Object? input) {
  final name = value(input);
  return name.isEmpty || name == '-' || name == '—' ? null : name;
}

bool inSaudi(LatLng p) =>
    p.latitude >= 16 &&
    p.latitude <= 33 &&
    p.longitude >= 34 &&
    p.longitude <= 57;
double metres(LatLng a, LatLng b) =>
    const Distance(roundResult: false).as(LengthUnit.Meter, a, b);
String coordinate(LatLng p) =>
    '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}';

class Area {
  const Area(
    this.region,
    this.name,
    this.level, {
    this.code = '',
    this.parent = '',
    this.population,
    this.housing,
    this.households,
    this.year,
    this.housingYear,
    this.housingLabel = 'المساكن',
    this.point,
    this.reference = '',
  });
  final String region, name, level, code, parent, housingLabel, reference;
  final int? population, housing, households, year, housingYear;
  final LatLng? point;
}

class District {
  District(Map<String, dynamic> row)
    : code = id(row['HARA_ID']),
      name =
          label(row['HARA_NAME']) ??
          label(row['HARA_NAME_ENG']) ??
          'حي بلا اسم',
      governorate = label(row['GOVERNORATE_NAME_AR']) ?? 'غير مسند',
      governorateCode = id(row['GOVERNORATE_ID']),
      center = label(row['CENTER_NAME']),
      centerCode = id(row['CENTER_ID']),
      city = label(row['PLACE_NAME']),
      cityCode = id(row['PLACE_ID']),
      population = count(row['POPULATION']),
      objectId = id(row['OBJECTID']);
  final String code,
      name,
      governorate,
      governorateCode,
      centerCode,
      cityCode,
      objectId;
  final String? center, city;
  final int? population;
}

enum PlaceKind {
  competitor('منافس'),
  branch('فرع النخبة'),
  generator('مولّد زيارات'),
  parking('موقف');

  const PlaceKind(this.label);
  final String label;
}

class Place {
  const Place({
    required this.key,
    required this.name,
    required this.point,
    required this.kind,
    required this.source,
    this.aliases = const [],
    this.searchTags = const [],
    this.reference = '',
    this.detail = '',
  });
  final String key, name, source, reference, detail;
  final LatLng point;
  final PlaceKind kind;
  final List<String> aliases, searchTags;
  Iterable<String> get normalizedIdentity => [
    name,
    ...aliases,
  ].map((n) => norm(westernDigits(n))).where((v) => v.isNotEmpty);

  Iterable<String> get normalizedNames sync* {
    final names = {
      ...normalizedIdentity,
      ...searchTags.map(norm).where((v) => v.isNotEmpty),
    };
    yield* names;
    for (final group in _retailAliases) {
      if (group.any((v) => names.any((n) => ' $n '.contains(' $v ')))) {
        yield* group;
      }
    }
  }

  static final _retailAliases = [
    ['بنده', 'بندا', 'panda', 'hyperpanda'],
    ['العثيم', 'othaim', 'al othaim', 'alothaim'],
    ['التميمي', 'tamimi', 'tamimi markets'],
    ['كارفور', 'carrefour'],
    ['الدانوب', 'danube'],
    ['بن داود', 'bindawood', 'bin dawood'],
    ['لولو', 'lulu', 'lulu hypermarket'],
    ['الدكان', 'dukan', 'dukkan'],
    ['سوبر ماركت', 'سوبرماركت', 'supermarket'],
  ].map((g) => g.map(norm).toList()).toList();
  bool matches(String term) =>
      normalizedNames.any((n) => ' $n '.contains(' $term '));
}

class Box {
  const Box(this.s, this.w, this.n, this.e);
  final double s, w, n, e;
  String get query => [s, w, n, e].map((v) => v.toStringAsFixed(6)).join(',');
  LatLng get center => LatLng((s + n) / 2, (w + e) / 2);
  double get km2 =>
      metres(LatLng(s, w), LatLng(s, e)) *
      metres(LatLng(s, w), LatLng(n, w)) /
      1000000;
  bool contains(LatLng p) =>
      p.latitude >= s &&
      p.latitude <= n &&
      p.longitude >= w &&
      p.longitude <= e;
  Iterable<Box> get quadrants sync* {
    final c = center;
    yield Box(s, w, c.latitude, c.longitude);
    yield Box(s, c.longitude, c.latitude, e);
    yield Box(c.latitude, w, n, c.longitude);
    yield Box(c.latitude, c.longitude, n, e);
  }

  static Box fromPoints(Iterable<LatLng> points) {
    final lats = points.map((p) => p.latitude);
    final lons = points.map((p) => p.longitude);
    return Box(
      lats.reduce(math.min),
      lons.reduce(math.min),
      lats.reduce(math.max),
      lons.reduce(math.max),
    );
  }
}

class Shape {
  Shape(this.shell, this.holes);
  final List<LatLng> shell;
  final List<List<LatLng>> holes;
  late final Box bounds = Box.fromPoints(shell);
  bool contains(LatLng p) =>
      bounds.contains(p) &&
      _inside(shell, p) &&
      !holes.any((ring) => _inside(ring, p));

  static bool _inside(List<LatLng> ring, LatLng p) {
    var inside = false;
    for (int i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final a = ring[i], b = ring[j];
      final cross =
          (p.latitude - a.latitude) * (b.longitude - a.longitude) -
          (p.longitude - a.longitude) * (b.latitude - a.latitude);
      if (cross.abs() < 1e-12 &&
          (a != b) &&
          Box.fromPoints([a, b]).contains(p)) {
        return true;
      }
      if ((a.latitude > p.latitude) != (b.latitude > p.latitude) &&
          p.longitude <
              (b.longitude - a.longitude) *
                      (p.latitude - a.latitude) /
                      (b.latitude - a.latitude) +
                  a.longitude) {
        inside = !inside;
      }
    }
    return inside;
  }

  static List<Shape> geoJson(Map<String, dynamic> geometry) {
    final coords = geometry['coordinates'] as List<dynamic>?;
    if (coords == null) return [];
    final polygons = switch (geometry['type']) {
      'Polygon' => [coords],
      'MultiPolygon' => coords.cast<List<dynamic>>(),
      _ => <List<dynamic>>[],
    };
    return polygons
        .map((polygon) {
          final rings = polygon
              .cast<List<dynamic>>()
              .map(
                (ring) => ring
                    .cast<List<dynamic>>()
                    .map(
                      (c) => LatLng(
                        (c[1] as num).toDouble(),
                        (c[0] as num).toDouble(),
                      ),
                    )
                    .toList(),
              )
              .where((r) => r.length >= 3)
              .toList();
          return rings.isEmpty
              ? null
              : Shape(rings.first, rings.skip(1).toList());
        })
        .whereType<Shape>()
        .toList();
  }

  static Shape circle(LatLng point, double radius) => Shape(
    List.generate(
      96,
      (i) => const Distance().offset(point, radius, i * 360 / 96),
    ),
    [],
  );
}

class Scope {
  const Scope({
    required this.name,
    this.area,
    this.district,
    this.districts = const [],
    this.point,
    this.radius = 1500,
  });
  final String name;
  final Area? area;
  final District? district;
  final List<District> districts;
  final LatLng? point;
  final double radius;
}

const regionNames = <int, String>{
  1: 'الرياض',
  2: 'مكة المكرمة',
  3: 'المدينة المنورة',
  4: 'القصيم',
  5: 'المنطقة الشرقية',
  6: 'عسير',
  7: 'تبوك',
  8: 'حائل',
  9: 'الحدود الشمالية',
  10: 'جازان',
  11: 'نجران',
  12: 'الباحة',
  13: 'الجوف',
};

class Survey {
  const Survey({
    this.access,
    this.parking,
    this.visibility,
    this.evening,
    this.rent,
    this.margin,
    this.fixed,
    this.note = '',
  });
  final int? access, parking, visibility, evening;
  final double? rent, margin, fixed;
  final String note;
  double? get fieldScore {
    final grades = [
      access,
      parking,
      visibility,
      evening,
    ].whereType<int>().toList();
    return grades.isEmpty
        ? null
        : grades.reduce((a, b) => a + b) / grades.length * 20;
  }

  double? get breakEven =>
      rent != null && fixed != null && margin != null && margin! > 0
      ? (rent! + fixed!) / (margin! / 100)
      : null;
  int get documented =>
      [access, parking, visibility, evening].whereType<int>().length;
}
