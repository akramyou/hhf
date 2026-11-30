part of 'scan.dart';

enum BatchState { pending, failed, split, complete }

class ScanBatch {
  ScanBatch(this.provider, this.key, this.coordinates, {this.depth = 0});

  final Provider provider;
  final String key;
  final List<num> coordinates;
  final int depth;
  BatchState state = BatchState.pending;
  bool rescued = false;
  String stamp = '';
  List<Listing> rows = [];

  Box get box => Box(
    coordinates[0].toDouble(),
    coordinates[1].toDouble(),
    coordinates[2].toDouble(),
    coordinates[3].toDouble(),
  );

  Box? get bounds {
    if (provider == Provider.osmSnapshot) return null;
    if (provider == Provider.osmLive) return box;
    final [z, x, y] = coordinates;
    final n = 1 << z.toInt();
    double lon(num value) => value / n * 360 - 180;
    double lat(num value) {
      final rad = math.pi * (1 - 2 * value / n);
      return math.atan((math.exp(rad) - math.exp(-rad)) / 2) * 180 / math.pi;
    }

    return Box(lat(y + 1), lon(x), lat(y), lon(x + 1));
  }

  Map<String, dynamic> toJson() => {
    'p': provider.name,
    'k': key,
    'c': coordinates,
    'd': depth,
    's': state.name,
    'r': rescued,
    't': stamp,
    'rows': rows.map((row) => row.toJson()).toList(),
  };

  factory ScanBatch.fromJson(Map<String, dynamic> json) =>
      ScanBatch(
          Provider.values.byName(json['p'] as String),
          json['k'] as String,
          (json['c'] as List).cast<num>(),
          depth: json['d'] as int,
        )
        ..state = BatchState.values.byName(json['s'] as String)
        ..rescued = json['r'] as bool
        ..stamp = json['t'] as String
        ..rows = (json['rows'] as List)
            .cast<Map<String, dynamic>>()
            .map(Listing.fromJson)
            .toList();
}

class ScanPreferences {
  const ScanPreferences({
    this.fuzzy = true,
    this.merge = true,
    this.reviewGeneral = true,
  });

  final bool fuzzy, merge, reviewGeneral;
  Map<String, bool> toJson() => {
    'fuzzy': fuzzy,
    'merge': merge,
    'review': reviewGeneral,
  };

  factory ScanPreferences.fromJson(Map<String, dynamic>? data) =>
      ScanPreferences(
        fuzzy: data?['fuzzy'] as bool? ?? true,
        merge: data?['merge'] as bool? ?? true,
        reviewGeneral: data?['review'] as bool? ?? true,
      );
}

class ScanJob {
  ScanJob(
    this.scope,
    this.terms,
    this.sectors,
    this.providers, {
    DateTime? time,
    this.preferences = const ScanPreferences(),
  }) : time = time ?? DateTime.now();

  final ScanScope scope;
  final List<SearchTerm> terms;
  final Set<Sector> sectors;
  final Set<Provider> providers;
  final ScanPreferences preferences;
  final DateTime time;
  final batches = <ScanBatch>[];
  final excluded = <String>{};
  bool overturePlanned = false;

  bool get incomplete =>
      (providers.contains(Provider.overture) && !overturePlanned) ||
      batches.any(
        (b) => b.state == BatchState.pending || b.state == BatchState.failed,
      );

  int get planned => batches.where((b) => b.state != BatchState.split).length;
  int get complete =>
      batches.where((b) => b.state == BatchState.complete).length;
  int get failed => batches.where((b) => b.state == BatchState.failed).length;
  int get notTried =>
      batches.where((b) => b.state == BatchState.pending).length;

  Map<String, dynamic> toJson() => {
    'scope': scope.toJson(),
    'time': time.toIso8601String(),
    'terms': terms.map((term) => term.original).toList(),
    'sectors': sectors.map((sector) => sector.name).toList(),
    'providers': providers.map((provider) => provider.name).toList(),
    'batches': batches.map((batch) => batch.toJson()).toList(),
    'excluded': excluded.toList(),
    'overturePlanned': overturePlanned,
    'preferences': preferences.toJson(),
  };

  factory ScanJob.fromJson(Map<String, dynamic> json) {
    final job = ScanJob(
      ScanScope.fromJson(json['scope'] as Map<String, dynamic>),
      (json['terms'] as List).cast<String>().map(SearchTerm.new).toList(),
      (json['sectors'] as List)
          .cast<String>()
          .map(Sector.values.byName)
          .toSet(),
      (json['providers'] as List)
          .cast<String>()
          .map(Provider.values.byName)
          .toSet(),
      time: DateTime.parse(json['time'] as String),
      preferences: ScanPreferences.fromJson(
        json['preferences'] as Map<String, dynamic>?,
      ),
    );
    job.batches.addAll(
      (json['batches'] as List).cast<Map<String, dynamic>>().map(
        ScanBatch.fromJson,
      ),
    );
    job.excluded.addAll((json['excluded'] as List?)?.cast<String>() ?? []);
    job.overturePlanned = json['overturePlanned'] == true;
    return job;
  }
}

class BatchCoverage {
  const BatchCoverage(this.provider, this.state, this.box);
  final Provider provider;
  final BatchState state;
  final Box? box;

  Map<String, dynamic> toJson() => {
    'p': provider.name,
    's': state.name,
    'b': box == null ? null : [box!.s, box!.w, box!.n, box!.e],
  };

  factory BatchCoverage.fromJson(Map<String, dynamic> json) {
    final values = (json['b'] as List?)?.cast<num>();
    return BatchCoverage(
      Provider.values.byName(json['p'] as String),
      BatchState.values.byName(json['s'] as String),
      values == null
          ? null
          : Box(
              values[0].toDouble(),
              values[1].toDouble(),
              values[2].toDouble(),
              values[3].toDouble(),
            ),
    );
  }
}
