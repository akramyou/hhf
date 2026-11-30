import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../src/model.dart';
import 'matching.dart';
import 'sources.dart';
import 'tiles.dart';
import 'venue.dart';

part 'scan_job.dart';

class ScanScope {
  ScanScope({
    required this.title,
    required this.parts,
    this.point,
    this.radius,
    this.hara,
  });
  final String title;
  final List<Shape> parts;
  final LatLng? point;
  final double? radius;
  final String? hara;
  late final bounds = Box.fromPoints(parts.expand((s) => s.shell));
  bool contains(LatLng p) =>
      bounds.contains(p) &&
      (radius != null && point != null
          ? metres(point!, p) <= radius!
          : parts.any((s) => s.contains(p)));
  Map<String, dynamic> toJson() => {
    'title': title,
    'parts': parts
        .map(
          (s) => [s.shell, ...s.holes]
              .map((r) => r.map((p) => [p.longitude, p.latitude]).toList())
              .toList(),
        )
        .toList(),
    'point': point == null ? null : [point!.latitude, point!.longitude],
    'radius': radius,
    'hara': hara,
  };
  factory ScanScope.fromJson(Map<String, dynamic> j) => ScanScope(
    title: j['title'] as String,
    parts: Shape.geoJson({'type': 'MultiPolygon', 'coordinates': j['parts']}),
    point: j['point'] == null
        ? null
        : LatLng(
            (j['point'][0] as num).toDouble(),
            (j['point'][1] as num).toDouble(),
          ),
    radius: (j['radius'] as num?)?.toDouble(),
    hara: j['hara'] as String?,
  );
}

class Coverage {
  const Coverage({
    this.good = 0,
    this.rescued = 0,
    this.failed = 0,
    this.liveStamp = '',
    this.firstStamp = '',
    this.secondStamp = '',
    this.first = 0,
    this.second = 0,
    this.additional = 0,
    this.overtureGood = 0,
    this.overtureFailed = 0,
    this.notTried = 0,
    this.batches = const [],
    this.messages = const [],
    this.liveRequested = true,
  });
  final int good,
      rescued,
      failed,
      first,
      second,
      additional,
      overtureGood,
      overtureFailed,
      notTried;
  final String liveStamp, firstStamp, secondStamp;
  final List<String> messages;
  final List<BatchCoverage> batches;
  final bool liveRequested;
  Map<String, dynamic> toJson() => {
    'good': good,
    'rescued': rescued,
    'failed': failed,
    'liveStamp': liveStamp,
    'firstStamp': firstStamp,
    'secondStamp': secondStamp,
    'first': first,
    'second': second,
    'additional': additional,
    'overtureGood': overtureGood,
    'overtureFailed': overtureFailed,
    'notTried': notTried,
    'batches': batches.map((batch) => batch.toJson()).toList(),
    'messages': messages,
    'requested': liveRequested,
  };
  factory Coverage.fromJson(Map<String, dynamic> j) => Coverage(
    good: j['good'] as int,
    rescued: j['rescued'] as int,
    failed: j['failed'] as int,
    liveStamp: j['liveStamp'] as String,
    firstStamp: j['firstStamp'] as String,
    secondStamp: j['secondStamp'] as String,
    first: j['first'] as int,
    second: j['second'] as int,
    additional: j['additional'] as int,
    overtureGood: (j['overtureGood'] as int?) ?? 0,
    overtureFailed: (j['overtureFailed'] as int?) ?? 0,
    notTried: (j['notTried'] as int?) ?? 0,
    batches:
        (j['batches'] as List?)
            ?.cast<Map<String, dynamic>>()
            .map(BatchCoverage.fromJson)
            .toList() ??
        const [],
    messages: (j['messages'] as List).cast<String>(),
    liveRequested: j['requested'] as bool,
  );
}

class TermAudit {
  const TermAudit(this.term, this.exact, this.alias, this.typo);
  final String term;
  final int exact, alias, typo;
  int get total => exact + alias + typo;
}

class Result {
  Result({
    required this.scope,
    required this.time,
    required this.terms,
    required this.sectors,
    required this.venues,
    required this.coverage,
    required this.matches,
    this.fuzzy = true,
  });
  final ScanScope scope;
  final DateTime time;
  final List<SearchTerm> terms;
  final Set<Sector> sectors;
  final List<Venue> venues;
  final Coverage coverage;
  final bool fuzzy;
  final Map<String, Map<String, MatchLevel>> matches;
  Result without(Venue venue) => Result(
    scope: scope,
    time: time,
    terms: terms,
    sectors: sectors,
    venues: venues.where((item) => item.id != venue.id).toList(),
    coverage: coverage,
    fuzzy: fuzzy,
    matches: {...matches}..remove(venue.id),
  );

  List<TermAudit> get audit => terms.map((t) {
    final levels = matches.values
        .map((m) => m[t.key])
        .whereType<MatchLevel>()
        .toList();
    return TermAudit(
      t.original,
      levels.where((v) => v == MatchLevel.exact).length,
      levels.where((v) => v == MatchLevel.alias).length,
      levels.where((v) => v == MatchLevel.typo).length,
    );
  }).toList();
  Map<String, dynamic> toJson() => {
    'scope': scope.toJson(),
    'time': time.toIso8601String(),
    'terms': terms.map((t) => t.original).toList(),
    'sectors': sectors.map((s) => s.name).toList(),
    'coverage': coverage.toJson(),
    'fuzzy': fuzzy,
    'venues': venues
        .map((v) => v.evidence.map((e) => e.toJson()).toList())
        .toList(),
  };
  factory Result.fromJson(Map<String, dynamic> j) {
    final venues = (j['venues'] as List)
        .map(
          (v) => Venue(
            (v as List).map(
              (x) => Listing.fromJson((x as Map).cast<String, dynamic>()),
            ),
          ),
        )
        .toList();
    final terms = (j['terms'] as List)
        .cast<String>()
        .map(SearchTerm.new)
        .toList();
    return Result(
      scope: ScanScope.fromJson((j['scope'] as Map).cast<String, dynamic>()),
      time: DateTime.parse(j['time'] as String),
      terms: terms,
      sectors: (j['sectors'] as List)
          .cast<String>()
          .map(Sector.values.byName)
          .toSet(),
      venues: venues,
      coverage: Coverage.fromJson(
        (j['coverage'] as Map).cast<String, dynamic>(),
      ),
      fuzzy: j['fuzzy'] as bool? ?? true,
      matches: markMatches(venues, terms, fuzzy: j['fuzzy'] as bool? ?? true),
    );
  }
}

Map<String, Map<String, MatchLevel>> markMatches(
  List<Venue> venues,
  List<SearchTerm> terms, {
  bool fuzzy = true,
}) => {
  for (final v in venues)
    v.id: {for (final t in terms) t.key: ?t.find(v.labels, fuzzy: fuzzy)},
};

class ScanEngine {
  ScanEngine(this.data);
  final DataSource data;

  Future<Result> scan(
    ScanScope scope,
    List<SearchTerm> terms,
    Set<Sector> sectors, {
    required bool live,
    required void Function(String, int, int) progress,
    required bool Function() cancelled,
  }) => resume(
    ScanJob(scope, terms, sectors, {
      Provider.osmSnapshot,
      Provider.overture,
      if (live) Provider.osmLive,
    }),
    progress: progress,
    cancelled: cancelled,
  );

  Future<Result> resume(
    ScanJob job, {
    required void Function(String, int, int) progress,
    required bool Function() cancelled,
    Future<void> Function(ScanJob)? checkpoint,
  }) async {
    final scope = job.scope;
    final warnings = <String>[];
    if (job.batches.isEmpty) {
      if (job.providers.contains(Provider.osmSnapshot)) {
        job.batches.add(ScanBatch(Provider.osmSnapshot, 'local', []));
      }
      if (job.providers.contains(Provider.osmLive)) {
        final planned = plan(scope.bounds);
        if (planned.isEmpty) {
          warnings.add('نطاق Overpass يتجاوز المساحة المسموحة في مسح واحد.');
        }
        job.batches.addAll(planned.map((box) => _osm(box, 0)));
      }
    }
    await checkpoint?.call(job);
    if (job.providers.contains(Provider.overture) &&
        !job.overturePlanned &&
        !cancelled()) {
      progress('تحديد مربعات Overture', job.complete, job.planned);
      List<(int, int, int)>? tiles;
      try {
        tiles = await data.overturePlan(scope.bounds);
      } catch (_) {
        warnings.add('تعذر إعداد مربعات Overture. المحاولة محفوظة للاستئناف.');
      }
      if (tiles != null) {
        if (tiles.isEmpty) {
          warnings.add('نطاق Overture يتجاوز المساحة المسموحة في مسح واحد.');
        }
        job.batches.addAll(
          tiles.map(
            (t) => ScanBatch(Provider.overture, '${t.$1}/${t.$2}/${t.$3}', [
              t.$1,
              t.$2,
              t.$3,
            ]),
          ),
        );
        job.overturePlanned = true;
        await checkpoint?.call(job);
      }
    }
    if (job.providers.contains(Provider.osmLive) &&
        !job.batches.any((b) => b.provider == Provider.osmLive) &&
        warnings.every((w) => !w.contains('نطاق Overpass'))) {
      warnings.add('نطاق Overpass يتجاوز المساحة المسموحة في مسح واحد.');
    }

    final offline = <Provider>{};
    var osmErrors = 0, overtureErrors = 0;
    for (var i = 0; i < job.batches.length && !cancelled(); i++) {
      final batch = job.batches[i];
      if (batch.state == BatchState.complete ||
          batch.state == BatchState.split ||
          offline.contains(batch.provider)) {
        continue;
      }
      progress('مسح ${batch.provider.label}', job.complete, job.planned);
      try {
        switch (batch.provider) {
          case Provider.osmSnapshot:
            final index = await data.snapshot();
            _saveRows(batch, index.rows, scope, index.stamp);
          case Provider.overture:
            final [z, x, y] = batch.coordinates;
            final rows = await data.overtureTile(
              z.toInt(),
              x.toInt(),
              y.toInt(),
            );
            _saveRows(batch, rows, scope, overtureRelease);
            overtureErrors = 0;
          case Provider.osmLive:
            final first = await _live(batch);
            _saveRows(batch, first.rows, scope, first.stamp);
            osmErrors = 0;
            if (first.capped) {
              if (batch.depth < 4 && job.batches.length < 300) {
                batch.state = BatchState.split;
                job.batches.addAll(
                  batch.box.quadrants.map((box) => _osm(box, batch.depth + 1)),
                );
              } else {
                batch.state = BatchState.failed;
              }
            }
            if (!cancelled()) {
              await Future<void>.delayed(const Duration(milliseconds: 350));
            }
        }
      } catch (_) {
        batch.state = BatchState.failed;
        if ((batch.provider == Provider.osmLive && ++osmErrors >= 2) ||
            (batch.provider == Provider.overture && ++overtureErrors >= 2)) {
          offline.add(batch.provider);
        }
      }
      await checkpoint?.call(job);
    }
    if (job.incomplete) {
      warnings.add('الدراسة جزئية. يمكنك إعادة المربعات الناقصة من السجل.');
    }
    progress('دمج المصادر وتطبيق فلاتر النتائج', job.complete, job.planned);
    final first = <Listing>[], second = <Listing>[];
    var stamp1 = '', stamp2 = '', liveStamp = '';
    var good = 0, rescued = 0, failed = 0, overtureGood = 0, overtureFailed = 0;
    for (final b in job.batches) {
      switch (b.provider) {
        case Provider.osmSnapshot:
          first.addAll(b.rows);
          stamp1 = b.stamp;
        case Provider.osmLive:
          first.addAll(b.rows);
          if (b.stamp.isNotEmpty) liveStamp = b.stamp;
          if (b.state == BatchState.complete) {
            if (b.rescued) {
              rescued++;
            } else {
              good++;
            }
          } else if (b.state == BatchState.failed) {
            failed++;
          }
        case Provider.overture:
          second.addAll(b.rows);
          if (b.stamp.isNotEmpty) stamp2 = b.stamp;
          if (b.state == BatchState.complete) overtureGood++;
          if (b.state == BatchState.failed) overtureFailed++;
      }
    }
    final output = await compute(_consolidate, (
      first,
      second,
      job.terms,
      job.sectors,
      job.excluded,
      job.preferences,
    ));
    return Result(
      scope: scope,
      time: job.time,
      terms: job.terms,
      sectors: job.sectors,
      venues: output.$1,
      matches: output.$2,
      fuzzy: job.preferences.fuzzy,
      coverage: Coverage(
        good: good,
        rescued: rescued,
        failed: failed,
        liveStamp: liveStamp,
        firstStamp: stamp1,
        secondStamp: stamp2,
        first: output.$3,
        second: output.$4,
        additional: output.$5,
        overtureGood: overtureGood,
        overtureFailed: overtureFailed,
        notTried: job.notTried,
        batches: [
          for (final batch in job.batches)
            if (batch.state != BatchState.split)
              BatchCoverage(batch.provider, batch.state, batch.bounds),
        ],
        messages: warnings,
        liveRequested: job.providers.contains(Provider.osmLive),
      ),
    );
  }

  Future<TileResult> _live(ScanBatch batch) async {
    try {
      return await data.scanTile(batch.box, 0);
    } catch (_) {
      final tile = await data.scanTile(batch.box, 1);
      batch.rescued = true;
      return tile;
    }
  }

  static ScanBatch _osm(Box box, int depth) => ScanBatch(
    Provider.osmLive,
    box.query,
    [box.s, box.w, box.n, box.e],
    depth: depth,
  );

  static void _saveRows(
    ScanBatch batch,
    List<Listing> records,
    ScanScope scope,
    String stamp,
  ) {
    final retained = {for (final row in batch.rows) row.key: row};
    for (final row in records) {
      if (scope.contains(row.point)) retained[row.key] = row;
    }
    batch.rows = retained.values.toList();
    batch.state = BatchState.complete;
    batch.stamp = stamp;
  }

  static List<Box> plan(Box bounds) {
    // The public Overpass mirrors are used for neighborhood studies.
    if (bounds.km2 > 185) return [];
    final side = math.sqrt(bounds.km2 / 8).ceil().clamp(1, 5);
    final dy = (bounds.n - bounds.s) / side, dx = (bounds.e - bounds.w) / side;
    return [
      for (var y = 0; y < side; y++)
        for (var x = 0; x < side; x++)
          Box(
            bounds.s + y * dy,
            bounds.w + x * dx,
            y == side - 1 ? bounds.n : bounds.s + (y + 1) * dy,
            x == side - 1 ? bounds.e : bounds.w + (x + 1) * dx,
          ),
    ];
  }

  static (List<Venue>, Map<String, Map<String, MatchLevel>>, int, int, int)
  _consolidate(
    (
      List<Listing>,
      List<Listing>,
      List<SearchTerm>,
      Set<Sector>,
      Set<String>,
      ScanPreferences,
    )
    input,
  ) {
    final (first, second, terms, sectors, excluded, preferences) = input;
    final merged = mergeListings(
      [...first, ...second].where((row) => !excluded.contains(row.key)),
      acrossSources: preferences.merge,
    );
    final matches = markMatches(merged, terms, fuzzy: preferences.fuzzy);
    final venues = merged
        .where(
          (v) =>
              sectors.contains(v.sector) ||
              (matches[v.id]?.isNotEmpty ?? false) ||
              (preferences.reviewGeneral &&
                  sectors.intersection(Sector.foodRetail).isNotEmpty &&
                  v.evidence.any(
                    (row) => row.category.contains('food_and_beverage'),
                  )),
        )
        .toList();
    venues.sort((a, b) => a.name.compareTo(b.name));
    final onlySecond = venues
        .where(
          (v) =>
              v.providers.length == 1 &&
              v.providers.contains(Provider.overture),
        )
        .length;
    final actualFirst = venues
        .where((v) => v.providers.any((p) => p != Provider.overture))
        .length;
    final actualSecond = venues
        .where((v) => v.providers.contains(Provider.overture))
        .length;
    return (
      venues,
      {for (final v in venues) v.id: matches[v.id]!},
      actualFirst,
      actualSecond,
      onlySecond,
    );
  }
}

class ScanCancelled implements Exception {
  const ScanCancelled();
}
