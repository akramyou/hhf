import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:namaa/src/analysis.dart';
import 'package:namaa/src/model.dart';
import 'package:namaa/src/services.dart';
import 'package:namaa/src/workbook.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'all distinct phrases retained with common Arabic spelling normalized',
    () {
      expect(termsFrom(' بَنْدَه، Panda; البقالة\nالبقاله, العثيم '), [
        'بَنْدَه',
        'Panda',
        'البقالة',
        'العثيم',
      ]);
    },
  );

  test('official polygon excludes holes and repeated closing vertex works', () {
    final shape = Shape.geoJson({
      'type': 'Polygon',
      'coordinates': [
        [
          [0, 0],
          [3, 0],
          [3, 3],
          [0, 3],
          [0, 0],
        ],
        [
          [1, 1],
          [2, 1],
          [2, 2],
          [1, 2],
          [1, 1],
        ],
      ],
    }).single;
    expect(shape.contains(const LatLng(.5, .5)), isTrue);
    expect(shape.contains(const LatLng(1.5, 1.5)), isFalse);
    expect(shape.contains(const LatLng(5, 5)), isFalse);
  });

  test('source merging preserves separate branches and links one mapped competitor', () {
    Place place(
      String key,
      String brand,
      LatLng point, [
      PlaceKind kind = PlaceKind.competitor,
    ]) => Place(
      key: key,
      name: brand,
      point: point,
      kind: kind,
      source: key.startsWith('osm') ? 'OpenStreetMap' : 'الماستر الوطني',
    );
    const a = LatLng(24.75, 46.58);
    final output = StudyEngine.mergePlaces(
      [
        place('b1', 'بنده', a),
        place('b2', 'بنده', const LatLng(24.751, 46.58)),
      ],
      [place('osm:node/1', 'بنده', a)],
    );
    expect(output, hasLength(2));
    expect(output.first.source, contains('OpenStreetMap'));
    expect(output.last.key, 'b2');
  });

  test('coordinate report matches every keyword and excludes points outside radius', () async {
    final geo = GeoServices(
      client: MockClient((request) async {
        if (request.url.path.contains('/10/query')) {
          return http.Response(jsonEncode({'features': []}), 200);
        }
        return http.Response('denied', 503);
      }),
    );
    const point = LatLng(24.75, 46.58);
    final book = Workbook(
      places: const [
        Place(
          key: 'b1',
          name: 'أسواق بنده',
          point: point,
          source: 'الماستر',
          kind: PlaceKind.competitor,
        ),
        Place(
          key: 'b2',
          name: 'مخبز الحطب',
          point: LatLng(24.751, 46.58),
          source: 'الماستر',
          kind: PlaceKind.competitor,
        ),
        Place(
          key: 'b3',
          name: 'العثيم',
          point: LatLng(25, 46.58),
          source: 'الماستر',
          kind: PlaceKind.competitor,
        ),
      ],
      records: 3,
    );
    final study = await StudyEngine(geo).run(
      const Scope(name: 'test', point: point, radius: 500),
      book,
      ['أسواق بنده', 'مخبز الحطب', 'العثيم'],
      const Weights(),
      live: false,
      travel: false,
      drive: false,
      progress: (_) {},
    );
    expect(study.terms['أسواق بنده'], greaterThanOrEqualTo(1));
    expect(study.terms['مخبز الحطب'], greaterThanOrEqualTo(1));
    expect(study.places.any((p) => p.key == 'b3'), isFalse);
    expect(study.terms.keys, hasLength(3));
    expect(study.inRing(PlaceKind.competitor, 0, 500), greaterThanOrEqualTo(2));
  });

  test(
    'bundled OSM database contains dated Saudi retail and anchor points',
    () async {
      final data = await rootBundle.load('assets/osm/saudi-pois.json.gz');
      final result = GeoServices.decodeBaseline(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      expect(result.stamp, isNotEmpty);
      expect(
        result.places.where((p) => p.kind == PlaceKind.competitor).length,
        greaterThan(1000),
      );
      expect(
        result.places.where((p) => p.kind == PlaceKind.generator).length,
        greaterThan(1000),
      );
    },
  );

  final workbook = Platform.environment['NAMAA_TEST_WORKBOOK'];
  test('private attachment parses by header and separates HARA IDs and store coordinates', () {
    final result = Workbook.read(File(workbook!).readAsBytesSync());
    final rawRows = count(result.report['صفوف الفروع والمنافسين'])!;
    final duplicates = count(result.report['صفوف تكررت معرّفاتها'])!;
    expect(rawRows - duplicates, result.records);
    expect(result.records - result.missingCoordinates, result.places.length);
    expect(result.records, greaterThan(0));
    expect(
      result.areas.where((a) => a.code.startsWith('DS_REG_')),
      hasLength(13),
    );
    expect(
      result.hara.values.any(
        (entry) => entry.population != null && entry.housing != null,
      ),
      isTrue,
    );
    expect(result.places.any((p) => p.kind == PlaceKind.branch), isTrue);
    expect(result.market, isNotEmpty);
    // ignore: avoid_print
    print('Verified attachment: ${result.report}');
  }, skip: workbook == null ? 'Optional local workbook fixture' : false);
}
