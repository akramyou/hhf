import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/testing.dart';
import 'package:namaa/competitors/maps.dart';
import 'package:namaa/competitors/scan.dart';
import 'package:namaa/competitors/sources.dart';
import 'package:namaa/competitors/venue.dart';
import 'package:namaa/src/model.dart';
import 'package:namaa/src/area_directory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('offline catalog ties a named branch and district to distinct census measures', () async {
    final directory = await AreaDirectory.load();
    final branch = directory.branches.singleWhere(
      (item) => item.key == 'BR_01_0001',
    );
    expect(directory.branches, hasLength(129));
    expect(branch.district, 'الضباب');
    expect(branch.point!.latitude, closeTo(26.4102, .0005));
    final dammam = directory.districtsByKey[branch.districtKey]!;
    expect(dammam.name, contains('الضباب'));
    expect(
      directory.filter(city: dammam.cityCode, query: 'الضباب'),
      contains(dammam),
    );
    final hittin = directory.districts.singleWhere(
      (item) => item.code == '33259',
    );
    expect(hittin.population, 35795);
    expect(hittin.housing, 11579);
    expect(hittin.areaKm2, closeTo(18.21, .02));
    expect(hittin.density, closeTo(1965.5, 1));
    expect(AreaMetric.buildings.read(hittin, {}), isNull);
    expect(AreaMetric.buildings.read(hittin, {hittin.key: 42}), 42);
  });

  test(
    'Google Maps links preserve exact coordinates or use a scoped search',
    () {
      expect(
        googleMapUri(point: const LatLng(26.410197, 50.057827)).queryParameters,
        {'api': '1', 'query': '26.410197,50.057827'},
      );
      expect(
        googleMapUri(query: 'الضباب، الدمام').queryParameters['query'],
        'الضباب، الدمام',
      );
    },
  );

  test('Dammam GeoParquet snapshot scans without the internet and keeps real coordinates', () async {
    final data = DataSource(
      client: MockClient((_) => throw StateError('Network unavailable')),
    );
    const origin = LatLng(26.410197, 50.057827);
    final job = ScanJob(
      ScanScope(
        title: 'الضباب',
        parts: [Shape.circle(origin, 500)],
        point: origin,
        radius: 500,
      ),
      [],
      Sector.all,
      {Provider.overture},
    );
    final result = await ScanEngine(data)
        .resume(job, progress: (_, _, _) {}, cancelled: () => false);
    expect(job.incomplete, isFalse);
    expect(result.venues.length, greaterThan(18));
    expect(
      result.venues.every((venue) => job.scope.contains(venue.point)),
      isTrue,
    );
    expect(result.venues.any((v) => v.name.contains('حارة رحال')), isTrue);
  });
}
