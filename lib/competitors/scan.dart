import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../src/model.dart';
import 'matching.dart';
import 'sources.dart';
import 'venue.dart';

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
      overtureFailed;
  final String liveStamp, firstStamp, secondStamp;
  final List<String> messages;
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
  });
  final ScanScope scope;
  final DateTime time;
  final List<SearchTerm> terms;
  final Set<Sector> sectors;
  final List<Venue> venues;
  final Coverage coverage;
  final Map<String, Map<String, MatchLevel>> matches;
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
      matches: markMatches(venues, terms),
    );
  }
}

Map<String, Map<String, MatchLevel>> markMatches(
  List<Venue> venues,
  List<SearchTerm> terms,
) => {
  for (final v in venues)
    v.id: {for (final t in terms) t.key: ?t.find(v.labels)},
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
  }) async {
    final warnings = <String>[];
    final first = <Listing>[];
    final second = <Listing>[];
    var stamp1 = '', stamp2 = '', liveStamp = '';
    var good = 0, rescued = 0, failed = 0, overtureGood = 0, overtureFailed = 0;
    final gaps = <Box>[];
    progress('المرحلة الأولى · قراءة اللقطة وفئات الأنشطة', 0, 0);
    try {
      final index = await data.snapshot();
      stamp1 = index.stamp;
      first.addAll(index.rows.where((v) => scope.contains(v.point)));
    } catch (_) {
      warnings.add('تعذر فتح لقطة OpenStreetMap.');
    }
    if (live) {
      final tiles = plan(scope.bounds);
      if (tiles.isEmpty) {
        warnings.add(
          'النطاق كبير على الاستعلام المباشر. يبقى فهرس OpenStreetMap المحلي متاحًا.',
        );
      }
      for (var i = 0; i < tiles.length && !cancelled(); i++) {
        progress(
          'المرحلة الأولى · الاتصال بمصدر المسح المباشر',
          i,
          tiles.length,
        );
        try {
          final tile = await data.scanTile(tiles[i], 0);
          first.addAll(tile.rows.where((v) => scope.contains(v.point)));
          if (tile.stamp.isNotEmpty) liveStamp = tile.stamp;
          if (tile.capped) {
            gaps.addAll(tiles[i].quadrants);
          } else {
            good++;
          }
        } catch (e) {
          gaps.add(tiles[i]);
          if (gaps.length == 2 && good == 0) {
            gaps.addAll(tiles.skip(i + 1));
            warnings.add(
              'لم يُجب المصدر المباشر في أول محاولتين. انتقل المسح إلى طبقة الاستكمال.',
            );
            break;
          }
        }
        if (i < tiles.length - 1 && !cancelled()) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
      }
    }
    if (cancelled()) throw const ScanCancelled();
    progress('المرحلة الثانية · البحث في Overture عن منشآت لم تظهر', 0, 0);
    try {
      final index = await data.complete(
        scope.bounds,
        (i, total) =>
            progress('المرحلة الثانية · تنزيل أجزاء Overture', i, total),
        cancelled,
      );
      stamp2 = index.stamp;
      overtureGood = index.good;
      overtureFailed = index.failed;
      second.addAll(index.rows.where((v) => scope.contains(v.point)));
      if (index.tooWide) {
        warnings.add(
          'نطاق Overture واسع على المسح الواحد. اختر نطاقًا أصغر لإكمال هذا المصدر.',
        );
      }
      if (index.failed > 0) {
        warnings.add(
          'لم تُجب ${index.failed} من مربعات Overture. أُبقيت النتائج التي وصلت.',
        );
      }
    } catch (_) {
      warnings.add(
        'تعذر الوصول إلى Overture. بقيت سجلات OpenStreetMap المتاحة.',
      );
    }
    const maxRetries = 12;
    for (var i = 0; i < gaps.length && i < maxRetries && !cancelled(); i++) {
      progress(
        'المرحلة الثانية · إعادة تغطية المناطق المتعثرة',
        i,
        math.min(gaps.length, maxRetries),
      );
      try {
        final tile = await data.scanTile(gaps[i], 1);
        first.addAll(tile.rows.where((v) => scope.contains(v.point)));
        if (tile.stamp.isNotEmpty) liveStamp = tile.stamp;
        if (tile.capped) {
          failed++;
        } else {
          rescued++;
        }
      } catch (_) {
        failed++;
        if (failed == 2 && rescued == 0) {
          failed += math.min(gaps.length, maxRetries) - i - 1;
          break;
        }
      }
      if (i < gaps.length - 1 && !cancelled()) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
    failed += math.max(0, gaps.length - maxRetries);
    if (failed > 0) {
      warnings.add(
        'بعض مساحات المسح الحي بقيت جزئية أو من دون استجابة. استُخدمت السجلات المتوفرة من المصدرين.',
      );
    }
    if (cancelled()) throw const ScanCancelled();
    progress('دمج السجلات · تطبيق البحث الإملائي والتصنيف', 0, 0);
    final output = await compute(_consolidate, (first, second, terms, sectors));
    return Result(
      scope: scope,
      time: DateTime.now(),
      terms: terms,
      sectors: sectors,
      venues: output.$1,
      matches: output.$2,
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
        messages: warnings,
        liveRequested: live,
      ),
    );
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
    (List<Listing>, List<Listing>, List<SearchTerm>, Set<Sector>) input,
  ) {
    final (first, second, terms, sectors) = input;
    final merged = mergeListings([...first, ...second]);
    final matches = markMatches(merged, terms);
    final venues = merged
        .where(
          (v) =>
              sectors.contains(v.sector) ||
              (matches[v.id]?.isNotEmpty ?? false),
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
