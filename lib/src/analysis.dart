import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'model.dart';
import 'services.dart';
import 'workbook.dart';

class Weights {
  const Weights({
    this.demand = 40,
    this.generators = 30,
    this.parking = 10,
    this.overlap = 20,
  });
  final double demand, generators, parking, overlap;
}

class Opportunity {
  const Opportunity(
    this.name,
    this.score,
    this.point, {
    this.district,
    this.population,
    this.explanation = '',
  });
  final String name, explanation;
  final double score;
  final LatLng? point;
  final District? district;
  final int? population;
}

class Study {
  const Study({
    required this.scope,
    required this.areas,
    required this.places,
    required this.scan,
    required this.terms,
    required this.searched,
    required this.notes,
    required this.time,
    required this.opportunities,
    this.housing,
    this.district,
    this.isochrones = const {},
    this.drive = false,
    this.market,
    this.baselineStamp = '',
  });
  final Scope scope;
  final List<Shape> areas;
  final List<Place> places;
  final Scan scan;
  final Map<String, int> terms;
  final bool searched, drive;
  final String baselineStamp;
  final List<String> notes;
  final DateTime time;
  final List<Opportunity> opportunities;
  final int? housing;
  final District? district;
  final Map<int, List<Shape>> isochrones;
  final ({double food, double? growth, String month})? market;
  int get justCompetitors =>
      places.where((p) => p.kind == PlaceKind.competitor).length;
  int get branches => places.where((p) => p.kind == PlaceKind.branch).length;
  int get generators =>
      places.where((p) => p.kind == PlaceKind.generator).length;
  int get parking => places.where((p) => p.kind == PlaceKind.parking).length;
  int? get population => district?.population ?? scope.area?.population;
  int? get housingCount => housing ?? scope.area?.housing;
  String get coverage => !searched
      ? (baselineStamp.isEmpty
            ? 'مسح مباشر غير مطلوب'
            : 'لقطة OpenStreetMap محلية')
      : scan.completed == 0
      ? 'المسح المباشر غير متاح'
      : scan.failed > 0
      ? 'مسح مباشر جزئي'
      : 'اكتمل استعلام المصدر';
  int inRing(PlaceKind kind, double start, double end) {
    final point = scope.point;
    return point == null
        ? 0
        : places.where((p) {
            if (p.kind != kind) return false;
            final distance = metres(point, p.point);
            return (start == 0 || distance > start) && distance <= end;
          }).length;
  }
}

List<String> termsFrom(String input) {
  final result = <String, String>{};
  for (final term in input.split(RegExp(r'[\n,،;؛]+')).map((t) => t.trim())) {
    final key = norm(westernDigits(term));
    if (key.isNotEmpty) result.putIfAbsent(key, () => term);
  }
  return result.values.toList();
}

class StudyEngine {
  StudyEngine(this.geo);
  final GeoServices geo;

  Future<Study> run(
    Scope scope,
    Workbook book,
    List<String> terms,
    Weights weights, {
    required bool live,
    required bool travel,
    required bool drive,
    required void Function(String) progress,
  }) async {
    final notes = <String>[];
    final selections = scope.district == null
        ? scope.districts
        : [scope.district!];
    final shapes = <String, List<Shape>>{};
    Map<int, List<Shape>> isos = {};
    var area = <Shape>[];
    var district = scope.district;
    int? housing;
    final jobs = <Future<void>>[];
    var baseline = const Scan([], 0, 0, '');
    jobs.add(() async {
      try {
        baseline = await geo.baseline();
      } catch (_) {
        notes.add('تعذر فتح لقطة OpenStreetMap المحلية.');
      }
    }());
    if (scope.point != null) {
      final point = scope.point!;
      area = [Shape.circle(point, scope.radius)];
      jobs.add(() async {
        try {
          district = await geo.atPoint(point);
        } catch (_) {
          notes.add('تعذر تحديد الحي المحيط بالإحداثيات من المصدر.');
        }
      }());
      if (travel) {
        jobs.add(() async {
          try {
            isos = await geo.isochrones(point, drive);
          } catch (_) {
            notes.add(
              'تعذر حساب أزمنة الوصول. بقي المسح وفق نصف القطر الجوي المختار.',
            );
          }
        }());
      }
    } else if (scope.area?.level == 'منطقة') {
      final code = regionNames.entries
          .where((e) => e.value == scope.area!.region)
          .firstOrNull
          ?.key;
      if (code != null) {
        jobs.add(() async {
          try {
            area = await geo.regionShape(code);
          } catch (_) {
            notes.add('تعذر جلب مضلع المنطقة.');
          }
        }());
      }
    } else if (selections.length <= 350 && selections.isNotEmpty) {
      jobs.add(() async {
        try {
          shapes.addAll(await geo.districtShapes(selections, progress));
          area = shapes.values.expand((p) => p).toList();
          if (selections.length != shapes.length) {
            notes.add('بعض أحياء النطاق لا تتوفر لها حدود؛ الحصر جزئي.');
          }
        } catch (_) {
          notes.add('تعذر جلب حدود النطاق بالكامل.');
        }
      }());
    } else {
      notes.add(
        'النطاق واسع؛ استخدم مدينة أو مركزًا أصغر للحصول على مضلعات الحصر.',
      );
    }
    await Future.wait(jobs);
    if (district != null) {
      try {
        housing = await geo.housing(district!);
      } catch (_) {
        notes.add('تعذر جلب مساكن الحي من الطبقة المنشورة.');
      }
      if (housing == null) {
        housing = book.hara[district!.code]?.housing;
        if (housing != null) {
          notes.add(
            'مساكن الحي مأخوذة من جدول الربط في ملفك بعد تطابق HARA_ID.',
          );
        }
      }
    }
    progress('مطابقة سجلات الملف وفئات نقاط الاهتمام');
    bool within(LatLng point) => scope.point != null
        ? metres(scope.point!, point) <= scope.radius
        : area.any((shape) => shape.contains(point));
    final local = book.places.where((p) => within(p.point)).toList();
    var scan = const Scan([], 0, 0, '');
    if (live && area.isNotEmpty) {
      final box = Box.fromPoints(area.expand((p) => p.shell));
      scan = await geo.scan(box, progress);
      if (scan.completed == 0) {
        notes.add(
          scan.failed == 0 && scan.stamp.isNotEmpty ? scan.stamp : 'المصدر المفتوح تعذر أو لم يكمل المسح. اللقطة المحلية وبيانات الملف المتاحة تظهر في التقرير.',
        );
      } else if (scan.failed > 0) {
        notes.add(
          'تعذر مسح ${scan.failed} نطاق فرعي. أعداد المنافسين المكتشفة جزئية.',
        );
      }
    } else if (live) {
      notes.add('استعلام المنافسين يتطلب حدودًا صالحة أو إحداثيات.');
    }
    if (book.records == 0) {
      notes.add('استورد الماستر لرصد الفروع الحالية ومنافسيك المسجلين.');
    } else if (book.missingCoordinates > 0) {
      notes.add(
        'في الملف ${book.missingCoordinates} سجلًا دون نقطة صالحة. غابت هذه السجلات عن الحصر المكاني.',
      );
    }
    if (scope.point != null && district != null) {
      notes.add(
        'أرقام السكان والمساكن تخص الحي الذي يحتوي الدبوس. أعداد المنشآت تخص نطاق المسح حول الدبوس.',
      );
    }
    final normalized = terms.map((t) => norm(westernDigits(t))).toList();
    final combined = <String, Place>{
      for (final p in baseline.places)
        if (within(p.point)) p.key: p,
      for (final p in scan.places)
        if (within(p.point)) p.key: p,
    };
    final online = combined.values.expand((p) {
      if (p.kind == PlaceKind.competitor || p.kind == PlaceKind.parking) {
        return [p];
      }
      if (normalized.any(p.matches) &&
          p.detail == 'مطابقة اسمية تحتاج تصنيفًا') {
        return [
          Place(
            key: p.key,
            name: p.name,
            point: p.point,
            kind: PlaceKind.competitor,
            source: p.source,
            aliases: p.aliases,
            searchTags: p.searchTags,
            reference: p.reference,
            detail: p.detail,
          ),
        ];
      }
      return p.detail == 'مطابقة اسمية تحتاج تصنيفًا' ? <Place>[] : [p];
    });
    final places = mergePlaces(local, online);
    if (scope.point != null) {
      places.sort(
        (a, b) => metres(
          scope.point!,
          a.point,
        ).compareTo(metres(scope.point!, b.point)),
      );
    }
    final hits = {
      for (var i = 0; i < terms.length; i++)
        terms[i]: places
            .where(
              (p) => p.kind == PlaceKind.competitor && p.matches(normalized[i]),
            )
            .length,
    };
    final candidates = _opportunities(
      scope,
      selections,
      shapes,
      area,
      places,
      weights,
      baseline.places.isNotEmpty || (scan.completed > 0 && scan.failed == 0),
    );
    final market = book
        .market['${norm(scope.area?.region)}/${norm(district?.city ?? (scope.area?.level == 'مدينة / تجمع' ? scope.area?.name : ''))}'];
    return Study(
      scope: scope,
      areas: area,
      places: places,
      scan: scan,
      terms: hits,
      searched: live,
      notes: notes,
      time: DateTime.now(),
      opportunities: candidates,
      housing: housing,
      district: district,
      isochrones: isos,
      drive: drive,
      market: market,
      baselineStamp: baseline.stamp,
    );
  }

  static List<Place> mergePlaces(List<Place> local, Iterable<Place> remote) {
    final places = [...local];
    final known = <String, List<int>>{};
    const generic = [
      'supermarket',
      'convenience',
      'البقاله',
      'بقاله',
      'سوبرماركت',
      'مخبز',
      'ملحمه',
      'مواد غذاييه',
      'متجر عام',
      'موقف',
      'مطابقه اسميه تحتاج تصنيفا',
      'parking',
      'سوق',
    ];
    Iterable<String> identities(Place p) => p.normalizedIdentity
        .where(
          (s) =>
              s.length > 2 &&
              !generic.contains(s) &&
              double.tryParse(s) == null,
        )
        .toSet();
    void index(Place p, int i) {
      for (final key in identities(p)) {
        final matches = known.putIfAbsent(key, () => []);
        if (!matches.contains(i)) matches.add(i);
      }
    }

    for (var i = 0; i < places.length; i++) {
      index(places[i], i);
    }
    for (final p in remote) {
      final indexes = identities(p)
          .expand((key) => known[key] ?? <int>[])
          .toSet();
      final matches = indexes
          .where(
            (i) =>
                (places[i].kind == p.kind ||
                    places[i].kind == PlaceKind.branch &&
                        p.kind == PlaceKind.competitor) &&
                metres(places[i].point, p.point) <= 55,
          )
          .toList();
      if (matches.length == 1) {
        final i = matches.single, current = places[i];
        final merged = Place(
          key: current.key,
          name: current.name,
          point: current.point,
          kind: current.kind,
          source: current.source == p.source
              ? current.source
              : 'الماستر الوطني + OpenStreetMap',
          aliases: {...current.aliases, p.name, ...p.aliases}.toList(),
          searchTags: {...current.searchTags, ...p.searchTags}.toList(),
          reference: current.reference.isNotEmpty
              ? current.reference
              : p.reference,
          detail: current.detail,
        );
        places[i] = merged;
        index(merged, i);
      } else {
        index(p, places.length);
        places.add(p);
      }
    }
    return places;
  }

  List<Opportunity> _opportunities(
    Scope scope,
    List<District> districts,
    Map<String, List<Shape>> districtShapes,
    List<Shape> geometry,
    List<Place> places,
    Weights weights,
    bool live,
  ) {
    if (districts.length > 1) {
      final observed = districts
          .where((d) => d.population != null && d.population! > 0)
          .toList();
      if (observed.isEmpty) return [];
      final maxPop = observed.map((d) => d.population!).reduce(math.max);
      final sorted =
          observed.map((d) {
            final shapes = districtShapes[d.objectId] ?? const [];
            final people = d.population!;
            final score = 100 * math.log(1 + people) / math.log(1 + maxPop);
            return Opportunity(
              d.name,
              score,
              shapes.isEmpty
                  ? null
                  : Box.fromPoints(shapes.expand((s) => s.shell)).center,
              district: d,
              population: people,
              explanation:
                  'ترتيب أولي حسب حجم سكان 2023 ضمن الأحياء المنشورة في النطاق',
            );
          }).toList()..sort(
            (a, b) => (b.population ?? 0).compareTo(a.population ?? 0),
          );
      return sorted.take(35).toList();
    }
    if (!live || geometry.isEmpty) return [];
    final box = Box.fromPoints(geometry.expand((s) => s.shell));
    if (box.km2 > 55) return [];
    final references = places
        .where(
          (p) => p.kind == PlaceKind.generator || p.kind == PlaceKind.parking,
        )
        .toList();
    if (references.isEmpty) return [];
    final results = <Opportunity>[];
    final step = math.max(250.0, math.sqrt(box.km2 * 1000000 / 225));
    const geo = Distance();
    final height = metres(LatLng(box.s, box.w), LatLng(box.n, box.w));
    final width = metres(LatLng(box.s, box.w), LatLng(box.s, box.e));
    for (var y = step / 2; y < height; y += step) {
      final west = geo.offset(LatLng(box.s, box.w), y, 0);
      for (var x = step / 2; x < width; x += step) {
        final point = geo.offset(west, x, 90);
        if (!geometry.any((s) => s.contains(point))) continue;
        var attractors = 0, parking = 0;
        var nearestBranch = double.infinity;
        var nearestCompetitor = double.infinity;
        for (final p in places) {
          final d = metres(point, p.point);
          switch (p.kind) {
            case PlaceKind.generator:
              if (d <= 500) attractors++;
            case PlaceKind.parking:
              if (d <= 200) parking++;
            case PlaceKind.branch:
              nearestBranch = math.min(nearestBranch, d);
            case PlaceKind.competitor:
              nearestCompetitor = math.min(nearestCompetitor, d);
          }
        }
        if (attractors == 0 && parking == 0) continue;
        final overlap = (1 - nearestBranch / 850).clamp(0, 1);
        final competition = (1 - nearestCompetitor / 450).clamp(0, 1);
        final components =
            weights.generators + weights.parking + weights.overlap;
        if (components <= 0) continue;
        final rank =
            (100 *
                        (weights.generators * math.min(attractors / 5, 1) +
                            weights.parking * math.min(parking / 3, 1) -
                            weights.overlap * overlap) /
                        components -
                    15 * competition)
                .clamp(0.0, 100.0);
        if (rank > 0) {
          results.add(
            Opportunity(
              'نطاق مرشح',
              rank,
              point,
              explanation:
                  '$attractors مولّد زيارة خلال 500 م · $parking مواقف مرصودة خلال 200 م',
            ),
          );
        }
      }
    }
    results.sort((a, b) => b.score.compareTo(a.score));
    final distinct = <Opportunity>[];
    for (final c in results) {
      if (distinct.every((r) => metres(r.point!, c.point!) >= step * 1.7)) {
        distinct.add(c);
      }
      if (distinct.length >= 12) break;
    }
    return distinct;
  }
}
