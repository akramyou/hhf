import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:namaa/competitors/matching.dart';
import 'package:namaa/competitors/scan.dart';
import 'package:namaa/competitors/sources.dart';
import 'package:namaa/competitors/venue.dart';
import 'package:namaa/src/model.dart';

const origin = LatLng(24.75, 46.58);

Listing place(
  String id,
  Provider source,
  String name,
  LatLng p, {
  String phone = '',
}) => Listing(
  id: id,
  provider: source,
  name: name,
  point: p,
  category: 'supermarket',
  fields: {
    if (phone.isNotEmpty) 'phone': [phone],
  },
);

class SampleSources extends DataSource {
  SampleSources()
    : super(client: MockClient((_) async => http.Response('unused', 500)));
  final hosts = <int>[];
  @override
  Future<Index> snapshot() async => Index('primary', [
    place('node/1', Provider.osmSnapshot, 'العثيم', origin),
  ]);

  @override
  Future<List<(int, int, int)>> overturePlan(Box bounds) async => [(14, 1, 1)];

  @override
  Future<List<Listing>> overtureTile(int z, int x, int y) async => [
    place(
      'o2',
      Provider.overture,
      'التميمي',
      const LatLng(24.751, 46.58),
      phone: '0110000000',
    ),
  ];

  @override
  Future<TileResult> scanTile(Box tile, int server) async {
    hosts.add(server);
    if (server == 0) throw const SourceFailure('timeout');
    return TileResult(
      [
        place('node/3', Provider.osmLive, 'بنده', const LatLng(24.751, 46.579)),
        place(
          'node/4',
          Provider.osmLive,
          'خارج الحدود',
          const LatLng(24.8, 46.58),
        ),
      ],
      'live',
      false,
    );
  }
}

class RetrySources extends SampleSources {
  final calls = <int>[];
  bool online = false;

  @override
  Future<List<(int, int, int)>> overturePlan(Box bounds) async => [
    for (var index = 1; index <= 4; index++) (14, index, 1),
  ];

  @override
  Future<List<Listing>> overtureTile(int z, int x, int y) async {
    calls.add(x);
    if (!online && x > 1) throw const SourceFailure('network interrupted');
    return [
      place(
        'o$x',
        Provider.overture,
        'نشاط $x',
        LatLng(origin.latitude + x * .0001, origin.longitude),
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('separator and Unicode canonicalization keeps distinct terms', () {
    expect(
      SearchTerm.parse('سوبر ماركت، سوبر-ماركت | الْعُثَيْم؛ بنده\nعروض ١٢')
          .map((t) => t.key),
      ['سوبرماركت', 'العثيم', 'بنده', 'عروض12'],
    );
    expect(SearchTerm('سوبر ماركت').find(['سوبرماركت']), MatchLevel.exact);
    expect(SearchTerm('عروض ١٢').find(['عروض12']), MatchLevel.exact);
  });

  test('brand aliases and bounded Arabic and Latin typo matching', () {
    expect(SearchTerm('بنده').find(['Panda Market']), MatchLevel.alias);
    expect(SearchTerm('العثي').find(['أسواق العثيم الرياض']), MatchLevel.typo);
    expect(SearchTerm('markte').find(['MARKET']), MatchLevel.typo);
    expect(SearchTerm('العذن').find(['العثيم']), isNull);
    expect(SearchTerm('كا').find(['كارفور']), isNull);
  });

  test('polygon applies holes and serializes cleanly', () {
    final shapes = Shape.geoJson({
      'type': 'Polygon',
      'coordinates': [
        [
          [46.4, 24.5],
          [46.8, 24.5],
          [46.8, 24.9],
          [46.4, 24.9],
          [46.4, 24.5],
        ],
        [
          [46.56, 24.71],
          [46.60, 24.71],
          [46.60, 24.79],
          [46.56, 24.79],
          [46.56, 24.71],
        ],
      ],
    });
    final scope = ScanScope.fromJson(
      ScanScope(title: 'حي', parts: shapes, hara: '44').toJson(),
    );
    expect(scope.contains(origin), isFalse);
    expect(scope.contains(const LatLng(24.8, 46.62)), isTrue);
    expect(scope.contains(const LatLng(25, 46.62)), isFalse);
  });

  test(
    'deduplication keeps adjacent branches and merges unique source evidence',
    () {
      final rows = mergeListings([
        place('node/1', Provider.osmSnapshot, 'أسواق العثيم', origin),
        place('node/1', Provider.osmLive, 'أسواق العثيم', origin),
        place(
          'node/2',
          Provider.osmLive,
          'أسواق العثيم',
          const LatLng(24.751, 46.58),
        ),
        place(
          'o1',
          Provider.overture,
          'أسواق العثيم',
          const LatLng(24.75004, 46.58),
          phone: '0110000000',
        ),
      ]);
      expect(rows, hasLength(2));
      expect(rows.singleWhere((v) => v.providers.length == 3).values('phone'), [
        '0110000000',
      ]);
      expect(rows.expand((v) => v.providers), contains(Provider.osmSnapshot));
    },
  );

  test('secondary discovery and mirror retry add real results, retaining keyword audit on reload', () async {
    final data = SampleSources();
    final result = await ScanEngine(data).scan(
      ScanScope(
        title: 'نطاق',
        parts: [Shape.circle(origin, 500)],
        point: origin,
        radius: 500,
      ),
      SearchTerm.parse('العثي، بنده، التميمي، السدحان'),
      Sector.foodRetail,
      live: true,
      progress: (_, _, _) {},
      cancelled: () => false,
    );
    expect(data.hosts, [0, 1]);
    expect(result.coverage.rescued, 1);
    expect(result.coverage.additional, 1);
    expect(result.venues, hasLength(3));
    final decoded = Result.fromJson(result.toJson());
    expect(decoded.audit.map((a) => a.total), [1, 1, 1, 0]);
    expect(decoded.audit.first.typo, 1);
  });

  test(
    'resume preserves finished data and retries only failed or pending batches',
    () async {
      final data = RetrySources();
      final job = ScanJob(
        ScanScope(
          title: 'نطاق',
          parts: [Shape.circle(origin, 500)],
          point: origin,
          radius: 500,
        ),
        [],
        Sector.all,
        {Provider.overture},
      );
      Map<String, dynamic>? saved;
      final first = await ScanEngine(data).resume(
        job,
        cancelled: () => false,
        progress: (_, _, _) {},
        checkpoint: (job) async => saved = job.toJson(),
      );
      expect(first.venues, hasLength(1));
      expect(first.coverage.overtureFailed, 2);
      expect(first.coverage.notTried, 1);
      final restored = ScanJob.fromJson(saved!);
      data.online = true;
      data.calls.clear();
      final second = await ScanEngine(data)
          .resume(restored, cancelled: () => false, progress: (_, _, _) {});
      expect(data.calls, [2, 3, 4]);
      expect(second.venues, hasLength(4));
      expect(second.time, first.time);
      expect(restored.incomplete, isFalse);
      expect(data.hosts, isEmpty);
    },
  );
}
