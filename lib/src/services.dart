import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'model.dart';

const arcgis =
    'https://services7.arcgis.com/co15Y7Q02mBEZqnK/ArcGIS/rest/services/Map_WFL2/FeatureServer';
const valhalla = 'https://valhalla1.openstreetmap.de/isochrone';
const overpass = 'https://overpass.kumi.systems/api/interpreter';

class GeoServices {
  GeoServices({http.Client? client}) : client = client ?? http.Client();
  final http.Client client;
  Future<Scan>? _baseline;

  Future<Scan> baseline() => _baseline ??= _loadBaseline();

  Future<Scan> _loadBaseline() async {
    final file = await rootBundle.load('assets/osm/saudi-pois.json.gz');
    return compute(
      decodeBaseline,
      file.buffer.asUint8List(file.offsetInBytes, file.lengthInBytes),
    );
  }

  static Scan decodeBaseline(Uint8List bytes) {
    final data =
        jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>;
    final places = (data['elements'] as List)
        .cast<Map<String, dynamic>>()
        .map(_osm)
        .whereType<Place>()
        .toList();
    return Scan(places, 0, 0, value(data['stamp']));
  }

  Future<Map<String, dynamic>> _json(Uri uri) async {
    final response = await client
        .get(
          uri,
          headers: const {
            'User-Agent': 'Namaa-Android/1.0 (aalhitari-ops/akram)',
          },
        )
        .timeout(const Duration(seconds: 32));
    if (response.statusCode != 200) {
      throw StateError('HTTP ${response.statusCode}');
    }
    final result =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (result['error'] != null || result['remark'] != null) {
      throw StateError('مصدر البيانات أعاد استجابة غير مكتملة');
    }
    return result;
  }

  Future<Map<String, dynamic>> _arc(
    int layer,
    String where,
    String fields, {
    bool geometry = false,
    int? offset,
    int? limit,
    Map<String, String> extra = const {},
  }) => _json(
    Uri.parse('$arcgis/$layer/query').replace(
      queryParameters: {
        'where': where,
        'outFields': fields,
        'returnGeometry': '$geometry',
        'f': geometry ? 'geojson' : 'json',
        if (geometry) 'outSR': '4326',
        if (offset != null) 'resultOffset': '$offset',
        if (limit != null) 'resultRecordCount': '$limit',
        ...extra,
      },
    ),
  );

  Iterable<Map<String, dynamic>> _records(
    Map<String, dynamic> result,
    String field,
  ) => (result['features'] as List? ?? [])
      .cast<Map<String, dynamic>>()
      .map((f) => (f[field] as Map?)?.cast<String, dynamic>())
      .whereType<Map<String, dynamic>>();

  static const districtFields =
      'OBJECTID,HARA_ID,HARA_NAME,HARA_NAME_ENG,GOVERNORATE_ID,GOVERNORATE_NAME_AR,CENTER_ID,CENTER_NAME,PLACE_ID,PLACE_NAME,POPULATION';

  Future<List<District>> districts(
    int region,
    void Function(String)? progress,
  ) async {
    final table = <District>[];
    const batch = 1500;
    var offset = 0;
    while (true) {
      final result = await _arc(
        10,
        'REGION=$region',
        districtFields,
        offset: offset,
        limit: batch,
        extra: const {'orderByFields': 'OBJECTID'},
      );
      final records = _records(result, 'attributes').toList();
      table.addAll(
        records
            .map(District.new)
            .where((d) => d.code.isNotEmpty && d.code != '0'),
      );
      progress?.call('تم قراءة ${table.length} سجل حي');
      if (result['exceededTransferLimit'] != true && records.length < batch) {
        break;
      }
      if (records.isEmpty) throw StateError('تعذر إكمال دليل الأحياء');
      offset += records.length;
    }
    table.sort((a, b) => a.name.compareTo(b.name));
    return table;
  }

  Future<List<Shape>> regionShape(int region) async {
    final result = await _arc(
      13,
      'PROV_ID=$region',
      'PROV_ID',
      geometry: true,
      extra: const {'maxAllowableOffset': '0.002'},
    );
    return _records(result, 'geometry').expand(Shape.geoJson).toList();
  }

  Future<Map<String, List<Shape>>> districtShapes(
    List<District> districts,
    void Function(String)? progress,
  ) async {
    final result = <String, List<Shape>>{};
    for (var i = 0; i < districts.length; i += 60) {
      final codes = districts
          .skip(i)
          .take(60)
          .map((d) => int.tryParse(d.objectId))
          .whereType<int>()
          .toList();
      if (codes.isEmpty) continue;
      final response = await _arc(
        10,
        'OBJECTID IN (${codes.join(',')})',
        'OBJECTID',
        geometry: true,
        extra: {
          'maxAllowableOffset': districts.length == 1 ? '0.000015' : '0.00006',
        },
      );
      for (final f
          in (response['features'] as List? ?? [])
              .cast<Map<String, dynamic>>()) {
        final geom = f['geometry'] as Map<String, dynamic>?;
        final props = f['properties'] as Map<String, dynamic>?;
        final code = id(props?['OBJECTID'] ?? f['id']);
        if (geom != null && code.isNotEmpty) result[code] = Shape.geoJson(geom);
      }
      progress?.call('حدود ${result.length} من ${districts.length} حي');
    }
    return result;
  }

  Future<District?> atPoint(LatLng point) async {
    final result = await _arc(
      10,
      '1=1',
      districtFields,
      extra: {
        'geometry': '${point.longitude},${point.latitude}',
        'geometryType': 'esriGeometryPoint',
        'inSR': '4326',
        'spatialRel': 'esriSpatialRelIntersects',
      },
    );
    final matches = _records(result, 'attributes')
        .map(District.new)
        .where((d) => d.code.isNotEmpty && d.code != '0')
        .toList();
    return matches.length == 1 ? matches.single : null;
  }

  Future<int?> housing(District district) async {
    final code = int.tryParse(district.code);
    if (code == null) return null;
    final result = await _arc(9, 'HARA_ID=$code', 'HARA_ID,NO_OF_HOUSINGS_2');
    final values = _records(
      result,
      'attributes',
    ).map((f) => count(f['NO_OF_HOUSINGS_2'])).whereType<int>().toSet();
    return values.length == 1 ? values.single : null;
  }

  Future<Map<int, List<Shape>>> isochrones(LatLng point, bool drive) async {
    final request = {
      'locations': [
        {'lat': point.latitude, 'lon': point.longitude},
      ],
      'costing': drive ? 'auto' : 'pedestrian',
      'contours': [
        for (final time in [5, 10, 15]) {'time': time},
      ],
      'polygons': true,
    };
    final result = await _json(
      Uri.parse(valhalla)
          .replace(queryParameters: {'json': jsonEncode(request)}),
    );
    final shapes = <int, List<Shape>>{};
    for (final f
        in (result['features'] as List? ?? []).cast<Map<String, dynamic>>()) {
      final time = count((f['properties'] as Map?)?['contour']);
      final geometry = f['geometry'] as Map<String, dynamic>?;
      if (time != null && geometry != null) {
        shapes.putIfAbsent(time, () => []).addAll(Shape.geoJson(geometry));
      }
    }
    if (shapes.isEmpty) throw StateError('لا تتوفر نطاقات زمنية لهذا الموقع.');
    return shapes;
  }

  Future<Scan> scan(Box bounds, void Function(String)? progress) async {
    if (bounds.km2 > 90) {
      return const Scan(
        [],
        0,
        0,
        'النطاق أكبر من مسح المصدر العام. اختر حيًا أو نقطة لمسح مباشر.',
      );
    }
    final results = <String, Place>{};
    final queue = [(box: bounds, depth: 0)];
    var completed = 0, failed = 0;
    String stamp = '';
    while (queue.isNotEmpty) {
      final part = queue.removeAt(0);
      String scoped(String filter) => 'nwr$filter(${part.box.query});';
      final query =
          '[out:json][timeout:20];('
          '${scoped('["shop"]')}'
          '${scoped('["amenity"]')}'
          '${scoped('["office"="government"]')}'
          '${scoped('["public_transport"="station"]')}'
          '${scoped('["leisure"~"fitness_centre|sports_centre"]')}'
          ');out center qt;';
      try {
        progress?.call('تم مسح $completed نطاق · المتبقي ${queue.length + 1}');
        final data = await _json(
          Uri.parse(overpass).replace(queryParameters: {'data': query}),
        );
        stamp = value((data['osm3s'] as Map?)?['timestamp_osm_base']);
        final elements = (data['elements'] as List)
            .cast<Map<String, dynamic>>();
        for (final row in elements) {
          final place = _osm(row);
          if (place != null) results[place.key] = place;
        }
        completed++;
      } catch (_) {
        // A timeout or capped response may improve after one spatial subdivision.
        if (part.depth == 0 && part.box.km2 > 9) {
          queue.addAll(part.box.quadrants.map((b) => (box: b, depth: 1)));
        } else {
          failed++;
        }
      }
      if (queue.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 650));
      }
    }
    return Scan(results.values.toList(), completed, failed, stamp);
  }

  static Place? _osm(Map<String, dynamic> row) {
    final tags = (row['tags'] as Map?) ?? {};
    final center = (row['center'] as Map?) ?? row;
    final lat = number(center['lat']), lon = number(center['lon']);
    if (lat == null || lon == null || !inSaudi(LatLng(lat, lon))) return null;
    final shop = value(tags['shop']), amenity = value(tags['amenity']);
    if (['yes', 'true', '1'].contains(tags['disused']) ||
        ['yes', 'true', '1'].contains(tags['abandoned']) ||
        tags['opening_hours'] == 'closed') {
      return null;
    }
    const retail = {
      'supermarket': 'سوبرماركت',
      'convenience': 'بقالة',
      'grocery': 'بقالة',
      'general': 'متجر عام',
      'wholesale': 'بيع جملة',
      'greengrocer': 'خضار وفواكه',
      'bakery': 'مخبز',
      'butcher': 'ملحمة',
      'dairy': 'ألبان',
      'frozen_food': 'أغذية مجمدة',
      'food': 'مواد غذائية',
      'deli': 'أغذية متخصصة',
      'confectionery': 'حلويات',
      'department_store': 'متجر متعدد الأقسام',
    };
    const visit = {
      'school': 'مدرسة',
      'college': 'كلية',
      'university': 'جامعة',
      'hospital': 'مستشفى',
      'clinic': 'عيادة',
      'bank': 'مصرف',
      'place_of_worship': 'دار عبادة',
      'fuel': 'محطة وقود',
      'marketplace': 'سوق',
      'bus_station': 'محطة حافلات',
      'community_centre': 'مركز مجتمعي',
      'pharmacy': 'صيدلية',
    };
    final names = [
      'name:ar',
      'name',
      'name:en',
      'brand',
      'brand:ar',
      'brand:en',
      'alt_name',
      'operator',
    ].map((key) => label(tags[key])).whereType<String>().toSet().toList();
    final attraction = tags['office'] == 'government'
        ? 'مرفق حكومي'
        : tags['public_transport'] == 'station'
        ? 'محطة نقل عام'
        : ['fitness_centre', 'sports_centre'].contains(tags['leisure'])
        ? 'مركز رياضي'
        : null;
    final category =
        retail[shop] ??
        attraction ??
        visit[amenity] ??
        (amenity == 'parking' ? 'موقف' : null);
    if (category == null && names.isEmpty) return null;
    final type = value(row['type']), osmId = value(row['id']);
    return Place(
      key: 'osm:$type/$osmId',
      name: names.firstOrNull ?? category!,
      aliases: names,
      searchTags: [?category, shop, amenity],
      point: LatLng(lat, lon),
      kind: retail.containsKey(shop)
          ? PlaceKind.competitor
          : amenity == 'parking'
          ? PlaceKind.parking
          : PlaceKind.generator,
      source: 'OpenStreetMap',
      reference: 'https://www.openstreetmap.org/$type/$osmId',
      detail: category ?? 'مطابقة اسمية تحتاج تصنيفًا',
    );
  }
}

class Scan {
  const Scan(this.places, this.completed, this.failed, this.stamp);
  final List<Place> places;
  final int completed, failed;
  final String stamp;
}
