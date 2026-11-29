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

class DataSource {
  DataSource({http.Client? client}) : client = client ?? http.Client();
  final http.Client client;
  late final OvertureTiles tiles = OvertureTiles(client);
  final catalog = <int, List<District>>{};
  final _boundaries = <String, List<Shape>>{};
  Future<Index>? _snapshot;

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
    if (_boundaries.containsKey(district.objectId)) {
      return _boundaries[district.objectId]!;
    }
    final oid = int.tryParse(district.objectId);
    if (oid == null) throw const SourceFailure('لم يتوفر معرّف حدود الحي');
    final d = await _areas({
      'where': 'OBJECTID=$oid',
      'outFields': 'OBJECTID',
      'returnGeometry': 'true',
      'outSR': '4326',
      'f': 'geojson',
    });
    final parts = _features(d)
        .map((f) => f['geometry'])
        .whereType<Map<String, dynamic>>()
        .expand(Shape.geoJson)
        .toList();
    if (parts.isEmpty) throw const SourceFailure('لا يوجد مضلع صالح لهذا الحي');
    return _boundaries[district.objectId] = parts;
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

  Future<Secondary> complete(
    Box bounds,
    void Function(int, int) progress,
    bool Function() cancelled,
  ) async {
    final z = await tiles.zoom();
    final planned = OvertureTiles.tilesFor(bounds, z);
    if (planned.isEmpty) return const Secondary([], '', 0, 0, tooWide: true);
    final records = <Listing>[];
    var success = 0, missed = 0;
    for (var i = 0; i < planned.length && !cancelled(); i++) {
      progress(i, planned.length);
      final (z, x, y) = planned[i];
      try {
        records.addAll(await tiles.read(z, x, y));
        success++;
      } catch (_) {
        missed++;
        if (missed == 2 && success == 0) {
          missed += planned.length - i - 1;
          break;
        }
      }
    }
    return Secondary(
      records,
      success > 0 ? overtureRelease : '',
      success,
      missed,
    );
  }

  Future<TileResult> scanTile(Box tile, int server) async {
    final query =
        '[out:json][timeout:12];('
        'nwr["shop"](${tile.query});'
        'nwr["amenity"~"^(restaurant|fast_food|cafe|pharmacy|food_court|ice_cream)\$"](${tile.query});'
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
    if (shop.isEmpty &&
        !{
          'restaurant',
          'fast_food',
          'cafe',
          'pharmacy',
          'food_court',
          'ice_cream',
        }.contains(rawAmenity)) {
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
      'phone': collect(['contact:phone', 'phone', 'contact:mobile', 'mobile']),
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
      category: shop.isNotEmpty ? 'shop:$shop' : rawAmenity,
      fields: mapped,
      status: status,
      source: 'OpenStreetMap contributors',
      ref: 'https://www.openstreetmap.org/$type/$identifier',
    );
  }
}

class Secondary {
  const Secondary(
    this.rows,
    this.stamp,
    this.good,
    this.failed, {
    this.tooWide = false,
  });
  final List<Listing> rows;
  final String stamp;
  final int good, failed;
  final bool tooWide;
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
