import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../src/model.dart';
import 'tiles.dart';
import 'venue.dart';

const districtSource =
    'https://services7.arcgis.com/co15Y7Q02mBEZqnK/ArcGIS/rest/services/Map_WFL2/FeatureServer/10';
const osmEndpoints = [
  'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
  'https://overpass-api.de/api/interpreter',
];

const commercialAmenities = {
  'restaurant',
  'fast_food',
  'cafe',
  'pharmacy',
  'food_court',
  'ice_cream',
  'bank',
  'fuel',
  'dentist',
  'clinic',
  'car_wash',
  'veterinary',
};

class DataSource {
  DataSource({http.Client? client}) : client = client ?? http.Client();
  final http.Client client;
  late final OvertureTiles tiles = OvertureTiles(client);
  final catalog = <int, List<District>>{};
  final _boundaries = <String, List<Shape>>{};
  Future<Index>? _snapshot;
  Future<({int zoom, Set<String> names})?>? _overture;

  Future<Map<String, dynamic>> _json(Uri uri, {int timeout = 18}) async {
    final response = await client
        .get(
          uri,
          headers: const {
            'User-Agent':
                'Namaa-Android/2.0 (https://github.com/aalhitari-ops/akram)',
            'Accept': 'application/json,application/geo+json',
          },
        )
        .timeout(Duration(seconds: timeout));
    if (response.statusCode != 200) {
      throw SourceFailure('HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
      throw const SourceFailure('استجابة مصدر غير صالحة');
    }
    if (decoded['remark'] != null) {
      throw const SourceFailure('أعاد المصدر جزءًا من البيانات');
    }
    return decoded;
  }

  Future<Map<String, dynamic>> _areas(Map<String, String> params) => _json(
    Uri.parse('$districtSource/query').replace(
      queryParameters: {
        'where': '1=1',
        'outFields': _districtFields,
        'returnGeometry': 'false',
        'f': 'json',
        ...params,
      },
    ),
    timeout: 24,
  );
  static const _districtFields =
      'OBJECTID,HARA_ID,HARA_NAME,HARA_NAME_ENG,GOVERNORATE_ID,GOVERNORATE_NAME_AR,CENTER_ID,CENTER_NAME,PLACE_ID,PLACE_NAME';

  static List<Map<String, dynamic>> _features(Map<String, dynamic> data) =>
      (data['features'] as List<dynamic>).cast<Map<String, dynamic>>();

  Future<bool> checkServer() async {
    final ping = await _areas({
      'returnCountOnly': 'true',
      'where': 'OBJECTID=1',
    });
    return ping['count'] is int;
  }

  Future<List<District>> districts(int region) async {
    if (catalog.containsKey(region)) return catalog[region]!;
    final rows = <District>[];
    const batch = 1500;
    var offset = 0;
    while (true) {
      final response = await _areas({
        'where': 'REGION=$region',
        'orderByFields': 'OBJECTID',
        'resultOffset': '$offset',
        'resultRecordCount': '$batch',
      });
      final chunk = _features(response);
      rows.addAll(
        chunk
            .map(
              (f) => District((f['attributes'] as Map).cast<String, dynamic>()),
            )
            .where((d) => d.code.isNotEmpty && d.code != '0'),
      );
      if (response['exceededTransferLimit'] != true && chunk.length < batch) {
        break;
      }
      if (chunk.isEmpty) throw const SourceFailure('دليل الأحياء غير مكتمل');
      offset += chunk.length;
    }
    rows.sort((a, b) => a.name.compareTo(b.name));
    return catalog[region] = rows;
  }

  Future<List<District>> districtsAt(LatLng point) async {
    final data = await _areas({
      'geometry': '${point.longitude},${point.latitude}',
      'geometryType': 'esriGeometryPoint',
      'inSR': '4326',
      'spatialRel': 'esriSpatialRelIntersects',
    });
    return _features(data)
        .map((f) => District((f['attributes'] as Map).cast<String, dynamic>()))
        .where((d) => d.code.isNotEmpty && d.code != '0')
        .toList();
  }

  Future<List<Shape>> boundary(District district) async {
    final oid = int.tryParse(district.objectId);
    final hara = int.tryParse(district.code);
    if (oid == null && (hara == null || hara <= 0)) {
      throw const SourceFailure('لم يتوفر معرّف حدود الحي');
    }
    final filter = oid == null ? 'HARA_ID=$hara' : 'OBJECTID=$oid';
    if (_boundaries.containsKey(filter)) return _boundaries[filter]!;
    final d = await _areas({
      'where': filter,
      'outFields': 'OBJECTID',
      'returnGeometry': 'true',
      'outSR': '4326',
      'f': 'geojson',
    });
    final features = _features(d);
    if (features.length > 1) {
      throw const SourceFailure(
        'يتكرر رمز الحي في المصدر. حدّد النطاق بالرسم أو الإحداثيات.',
      );
    }
    final parts = features
        .map((f) => f['geometry'])
        .whereType<Map<String, dynamic>>()
        .expand(Shape.geoJson)
        .toList();
    if (parts.isEmpty) throw const SourceFailure('لا يوجد مضلع صالح لهذا الحي');
    return _boundaries[filter] = parts;
  }

  Future<Index> snapshot() async {
    try {
      return await (_snapshot ??= _load());
    } catch (_) {
      _snapshot = null;
      rethrow;
    }
  }

  Future<Index> _load() async {
    final bytes = await rootBundle.load('assets/osm/saudi-pois.json.gz');
    return compute(
      _decode,
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
  }

  static Index _decode(Uint8List bytes) {
    final j =
        jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>;
    final rows = (j['elements'] as List).cast<Map<String, dynamic>>();
    return Index(
      value(j['stamp']),
      rows
          .map((r) => osmListing(r, Provider.osmSnapshot))
          .whereType<Listing>()
          .toList(),
    );
  }

  Future<({int zoom, Set<String> names})?> _overtureIndex() async {
    try {
      final json = jsonDecode(
        await rootBundle.loadString('assets/overture/catalog.json'),
      ) as Map<String, dynamic>;
      if (json['release'] != overtureRelease) return null;
      return (
        zoom: json['zoom'] as int,
        names: (json['tiles'] as List).cast<String>().toSet(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<(int, int, int)>> overturePlan(Box bounds) async {
    final local = await (_overture ??= _overtureIndex());
    return OvertureTiles.tilesFor(bounds, local?.zoom ?? await tiles.zoom());
  }

  Future<List<Listing>> overtureTile(int z, int x, int y) async {
    final local = await (_overture ??= _overtureIndex());
    if (local == null || local.zoom != z) return tiles.read(z, x, y);
    final name = '$x-$y';
    if (!local.names.contains(name)) return [];
    final bytes = await rootBundle.load('assets/overture/$name.gz');
    return compute(
      _decodeOverture,
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
  }

  static List<Listing> _decodeOverture(Uint8List bytes) {
    final rows = (jsonDecode(utf8.decode(gzip.decode(bytes))) as List)
        .cast<List<dynamic>>();
    return rows
        .map(
          (row) => OvertureTiles.listingFromProperties({
            'id': row[0],
            'names': row[3],
            'basic_category': row[4],
            'taxonomy': row[5],
            'brand': row[6],
            'addresses': row[7],
            'confidence': row[8],
            'operating_status': row[9],
            'websites': row[10],
            'contributors': row[11],
          }, LatLng((row[1] as num).toDouble(), (row[2] as num).toDouble())),
        )
        .whereType<Listing>()
        .toList();
  }

  Future<TileResult> scanTile(Box tile, int server) async {
    final query =
        '[out:json][timeout:12];('
        'nwr["shop"](${tile.query});'
        'nwr["amenity"~"^(restaurant|fast_food|cafe|pharmacy|food_court|ice_cream|bank|fuel|dentist|clinic|car_wash|veterinary)\$"](${tile.query});'
        'nwr["office"~"^(accountant|company|estate_agent|insurance|lawyer|travel_agent)\$"](${tile.query});'
        'nwr["craft"](${tile.query});'
        'nwr["tourism"~"^(hotel|motel|guest_house)\$"](${tile.query});'
        ');out center 701;';
    final d = await _json(
      Uri.parse(osmEndpoints[server]).replace(queryParameters: {'data': query}),
    );
    final elements = (d['elements'] as List).cast<Map<String, dynamic>>();
    final stamp = value((d['osm3s'] as Map?)?['timestamp_osm_base']);
    return TileResult(
      elements
          .map((r) => osmListing(r, Provider.osmLive))
          .whereType<Listing>()
          .toList(),
      stamp,
      elements.length >= 701,
    );
  }

  Future<int> buildingCount(District district) async {
    final shapes = await boundary(district);
    final area = Box.fromPoints(shapes.expand((s) => s.shell));
    if (area.km2 > 80) throw const SourceFailure('نطاق عد المباني واسع جدًا.');
    final unique = <String>{};
    final pending = <(Box, int)>[(area, 0)];
    var current = 0;
    while (current < pending.length) {
      final (box, depth) = pending[current++];
      final query =
          '[out:json][timeout:18];'
          '(way["building"]["building"!="no"](${box.query});'
          'relation["building"]["building"!="no"](${box.query}););out center 3001;';
      final response = await _json(
        Uri.parse(osmEndpoints.last).replace(queryParameters: {'data': query}),
        timeout: 28,
      );
      final elements = (response['elements'] as List)
          .cast<Map<String, dynamic>>();
      if (elements.length >= 3001) {
        if (depth >= 4 || pending.length >= 64) {
          throw const SourceFailure('أعاد المصدر عددًا جزئيًا للمباني.');
        }
        pending.addAll(box.quadrants.map((part) => (part, depth + 1)));
      } else {
        for (final item in elements) {
          final point = item['center'] as Map?;
          final lat = number(point?['lat']), lon = number(point?['lon']);
          if (lat != null &&
              lon != null &&
              shapes.any((s) => s.contains(LatLng(lat, lon)))) {
            unique.add("${item['type']}/${item['id']}");
          }
        }
      }
      if (current < pending.length) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
    }
    return unique.length;
  }

  static Listing? osmListing(Map<String, dynamic> row, Provider provider) {
    final tags = (row['tags'] as Map?) ?? {};
    final center = (row['center'] as Map?) ?? row;
    final lat = number(center['lat']), lon = number(center['lon']);
    final type = value(row['type']), identifier = value(row['id']);
    if (lat == null ||
        lon == null ||
        !inSaudi(LatLng(lat, lon)) ||
        identifier.isEmpty ||
        type.isEmpty) {
      return null;
    }
    final rawShop = value(tags['shop']), rawAmenity = value(tags['amenity']);
    final inferredShop = value(tags['disused:shop']).isNotEmpty
        ? value(tags['disused:shop'])
        : value(tags['abandoned:shop']);
    final shop = rawShop.isNotEmpty ? rawShop : inferredShop;
    final other = ['office', 'craft', 'tourism']
        .where((key) => label(tags[key]) != null)
        .map((key) => '$key:${tags[key]}')
        .firstOrNull;
    if (shop.isEmpty &&
        (rawAmenity.isEmpty || !commercialAmenities.contains(rawAmenity)) &&
        other == null) {
      return null;
    }
    List<String> collect(Iterable<String> keys) => keys
        .map((key) => label(tags[key]))
        .whereType<String>()
        .toSet()
        .toList();
    final names = collect([
      'name:ar',
      'name',
      'name:en',
      'official_name',
      'short_name',
      'alt_name',
    ]);
    final brand = collect(['brand:ar', 'brand', 'brand:en', 'operator']);
    final address = collect([
      'addr:full',
      'addr:housenumber',
      'addr:street',
      'addr:suburb',
      'addr:city',
      'addr:postcode',
    ]).join('، ');
    final status =
        tags['opening_hours'] == 'closed' ||
            inferredShop.isNotEmpty && shop == inferredShop ||
            tags['disused'] == 'yes' ||
            tags['abandoned'] == 'yes'
        ? 'closed'
        : '';
    final mapped = <String, List<String>>{
      'brand': brand,
      'address': [if (address.isNotEmpty) address],
      'website': collect(['website', 'contact:website', 'url']),
      'email': collect(['email', 'contact:email']),
      'social': collect([
        'contact:instagram',
        'contact:facebook',
        'contact:twitter',
        'contact:tiktok',
      ]),
      'hours': collect(['opening_hours']),
      'description': collect([
        'description:ar',
        'description',
        'description:en',
      ]),
      'delivery': collect(['delivery']),
      'takeaway': collect(['takeaway']),
      'wheelchair': collect(['wheelchair']),
      'payment': tags.entries
          .where((e) => value(e.key).startsWith('payment:') && e.value == 'yes')
          .map((e) => value(e.key).substring(8))
          .toList(),
    };
    mapped.removeWhere((_, values) => values.isEmpty);
    return Listing(
      id: '$type/$identifier',
      provider: provider,
      point: LatLng(lat, lon),
      name: names.firstOrNull ?? brand.firstOrNull ?? '',
      aliases: [...names, ...brand],
      category: shop.isNotEmpty ? 'shop:$shop' : (other ?? rawAmenity),
      fields: mapped,
      status: status,
      source: 'OpenStreetMap contributors',
      ref: 'https://www.openstreetmap.org/$type/$identifier',
    );
  }
}

class Index {
  Index(this.stamp, this.rows);
  final String stamp;
  final List<Listing> rows;
}

class TileResult {
  const TileResult(this.rows, this.stamp, this.capped);
  final List<Listing> rows;
  final String stamp;
  final bool capped;
}

class SourceFailure implements Exception {
  const SourceFailure(this.message);
  final String message;
  @override
  String toString() => message;
}
