import 'package:latlong2/latlong.dart';

import '../src/model.dart';
import 'matching.dart';

enum Sector {
  grocery('البقالات والتموينات', [
    'بقالة',
    'تموينات',
    'grocery',
    'convenience store',
  ]),
  supermarket('السوبر والهايبرماركت', [
    'سوبرماركت',
    'هايبرماركت',
    'supermarket',
    'hypermarket',
  ]),
  bakery('المخابز والحلويات', ['مخبز', 'حلويات', 'bakery', 'confectionery']),
  specialty('الأغذية المتخصصة', [
    'ملحمة',
    'خضار وفواكه',
    'مكسرات',
    'specialty food',
  ]),
  restaurant('المطاعم', ['مطعم', 'مطاعم', 'restaurant', 'fast food']),
  cafe('المقاهي', ['مقهى', 'كافيه', 'coffee shop', 'cafe']),
  pharmacy('الصيدليات', ['صيدلية', 'pharmacy']),
  retail('متاجر أخرى', ['متجر', 'shop', 'retail']),
  services('خدمات وأعمال', ['خدمات', 'business service', 'services']),
  other('نشاط يحتاج تصنيفًا', []);

  const Sector(this.label, this.aliases);
  final String label;
  final List<String> aliases;

  static const foodRetail = {grocery, supermarket, bakery, specialty};
  static Set<Sector> get all => values.toSet();

  static Sector classify(String value) {
    final text = normalize(value.replaceAll('_', ' '));
    if (RegExp(r'\b(pharmacy|chemist|drugstore|drug store)\b').hasMatch(text)) {
      return pharmacy;
    }
    if (RegExp(r'\b(coffee shop|cafe|tea house|coffee roaster)\b')
        .hasMatch(text)) {
      return cafe;
    }
    if (RegExp(
      r'\b(restaurant|fast food|food court|diner|cafeteria|food truck)\b',
    ).hasMatch(text)) {
      return restaurant;
    }
    if (RegExp(
      r'\b(bakery|pastry|dessert shop|confectionery|doughnut|donut|sweets|cake shop|chocolate shop|ice cream)\b',
    ).hasMatch(text)) {
      return bakery;
    }
    if (RegExp(
      r'\b(supermarket|super market|hypermarket|hyper market|warehouse club)\b',
    ).hasMatch(text)) {
      return supermarket;
    }
    if (RegExp(r'\b(grocery|convenience|bodega|general store|corner store)\b')
        .hasMatch(text)) {
      return grocery;
    }
    if (RegExp(
      r'\b(butcher|greengrocer|fishmonger|fish market|wholesale food|specialty food|food products|health food|deli|dairy|frozen food|seafood market|produce|nut shop|spice shop)\b',
    ).hasMatch(text)) {
      return specialty;
    }
    if (RegExp(
      r'\b(office|craft|clinic|dentist|hospital|car wash|car repair|fuel|gas station|hotel|bank|insurance|construction|salon|travel service|automotive|services?|gym|wellness)\b',
    ).hasMatch(text)) {
      return services;
    }
    return other;
  }

  static Sector fromName(String name) {
    final words = ' ${normalize(name)} ';
    if ([' صيدليه ', ' صيدليات '].any(words.contains)) return pharmacy;
    if ([' مقهي ', ' كافيه ', ' كوفي '].any(words.contains)) return cafe;
    if (words.contains(' مطعم ')) return restaurant;
    if ([' مخبز ', ' مخابز ', ' حلويات '].any(words.contains)) return bakery;
    if ([
      ' سوبرماركت ',
      ' سوبر ماركت ',
      ' هايبر ماركت ',
      ' هايبرماركت ',
    ].any(words.contains)) {
      return supermarket;
    }
    if ([' بقاله ', ' تموينات '].any(words.contains)) return grocery;
    if ([' ملحمه ', ' خضار ', ' دواجن ', ' مكسرات '].any(words.contains)) {
      return specialty;
    }
    return classify(name);
  }
}

enum Provider {
  osmLive('OpenStreetMap المباشر'),
  osmSnapshot('لقطة OpenStreetMap'),
  overture('Overture Places');

  const Provider(this.label);
  final String label;
}

class Listing {
  const Listing({
    required this.id,
    required this.provider,
    required this.point,
    required this.name,
    required this.category,
    this.aliases = const [],
    this.fields = const {},
    this.source = '',
    this.ref = '',
    this.status = '',
  });
  final String id, name, category, source, ref, status;
  final Provider provider;
  final LatLng point;
  final List<String> aliases;
  final Map<String, List<String>> fields;
  String get key => provider == Provider.overture ? 'ov:$id' : 'osm:$id';
  Sector get sector {
    final byCategory = Sector.classify(
      category.replaceFirst(RegExp(r'^(shop|retail):'), ''),
    );
    if (byCategory != Sector.other) return byCategory;
    final byName = Sector.fromName(name);
    if (byName != Sector.other) return byName;
    for (final category in fields['basic_category'] ?? const <String>[]) {
      final basic = Sector.classify(category);
      if (basic != Sector.other) return basic;
    }
    return category.startsWith('shop:') || category.startsWith('retail:')
        ? Sector.retail
        : Sector.other;
  }

  bool get inferredSector =>
      Sector.classify(category) == Sector.other &&
      Sector.fromName(name) != Sector.other;

  Map<String, dynamic> toJson() => {
    'id': id,
    'p': provider.name,
    'pt': [point.latitude, point.longitude],
    'n': name,
    'c': category,
    'a': aliases,
    'f': fields,
    's': source,
    'r': ref,
    't': status,
  };
  factory Listing.fromJson(Map<String, dynamic> j) => Listing(
    id: j['id'] as String,
    provider: Provider.values.byName(j['p'] as String),
    point: LatLng(
      (j['pt'][0] as num).toDouble(),
      (j['pt'][1] as num).toDouble(),
    ),
    name: j['n'] as String,
    category: j['c'] as String,
    aliases: (j['a'] as List).cast<String>(),
    fields: (j['f'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, (v as List).cast<String>()),
    ),
    source: j['s'] as String,
    ref: j['r'] as String,
    status: j['t'] as String,
  );
}

class Venue {
  Venue(Iterable<Listing> sources) : evidence = List.unmodifiable(sources);
  final List<Listing> evidence;
  Listing get primary => evidence.first;
  LatLng get point => primary.point;
  String get id => primary.key;
  String get name => primary.name.isNotEmpty
      ? primary.name
      : evidence
            .map((x) => x.name)
            .firstWhere((n) => n.isNotEmpty, orElse: () => sector.label);
  Sector get sector => evidence
      .map((v) => v.sector)
      .firstWhere(
        (s) => s != Sector.other && s != Sector.retail,
        orElse: () => evidence.any((v) => v.sector == Sector.retail)
            ? Sector.retail
            : Sector.other,
      );
  Set<Provider> get providers => evidence.map((s) => s.provider).toSet();
  bool get closed => evidence.every(
    (s) => ['closed', 'permanently_closed'].contains(s.status),
  );
  bool get possibleClosure =>
      evidence.any((s) => s.status.contains('closed')) && !closed;
  Iterable<String> get labels => [
    ...evidence.expand(
      (v) => [
        v.name,
        ...v.aliases,
        v.category.replaceFirst(RegExp(r'^(shop|retail):'), ''),
        ...?v.fields['brand'],
        ...?v.fields['description'],
        ...?v.fields['basic_category'],
      ],
    ),
    sector.label,
    ...sector.aliases,
  ];
  Set<String> values(String key) =>
      evidence.expand((v) => v.fields[key] ?? const <String>[]).toSet();
}

const fields = <String, String>{
  'brand': 'العلامة التجارية',
  'address': 'العنوان',
  'phone': 'الهاتف',
  'website': 'الموقع الإلكتروني',
  'email': 'البريد التجاري',
  'social': 'الحسابات الاجتماعية',
  'hours': 'ساعات العمل',
  'description': 'الوصف',
  'delivery': 'التوصيل',
  'takeaway': 'الاستلام',
  'wheelchair': 'وصول الكراسي المتحركة',
  'payment': 'طرق الدفع',
  'rating': 'التقييم',
  'reviews': 'عدد المراجعات',
  'confidence': 'ثقة المصدر',
  'basic_category': 'التصنيف العام في Overture',
};

String phoneKey(String phone) {
  final digits = compact(phone).replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length < 8) return '';
  return digits.length > 9 ? digits.substring(digits.length - 9) : digits;
}

List<Venue> mergeListings(
  Iterable<Listing> listings, {
  bool acrossSources = true,
}) {
  // Keep the live OSM record as primary and attach the local appearance.
  final bySourceId = <String, Listing>{};
  final osmCopies = <String, Listing>{};
  for (final item in listings) {
    if (item.provider == Provider.osmSnapshot) osmCopies[item.key] = item;
    if (bySourceId[item.key]?.provider == Provider.osmLive &&
        item.provider != Provider.osmLive) {
      continue;
    }
    bySourceId[item.key] = item;
  }
  final items = bySourceId.values.toList()
    ..sort((a, b) {
      int completeness(Listing x) =>
          (x.name.isEmpty ? 0 : 10) + x.fields.length;
      final order = completeness(b).compareTo(completeness(a));
      return order == 0 ? a.key.compareTo(b.key) : order;
    });
  final groups = <List<Listing>>[];
  final cells = <(int, int), List<int>>{};
  bool samePlace(Listing a, Listing b) {
    if (a.sector != b.sector &&
        a.sector != Sector.other &&
        b.sector != Sector.other &&
        a.sector != Sector.retail &&
        b.sector != Sector.retail) {
      return false;
    }
    final distance = metres(a.point, b.point);
    if (distance > 50) return false;
    final aPhones = (a.fields['phone'] ?? [])
        .map(phoneKey)
        .where((x) => x.isNotEmpty)
        .toSet();
    final bPhones = (b.fields['phone'] ?? [])
        .map(phoneKey)
        .where((x) => x.isNotEmpty)
        .toSet();
    if (aPhones.isNotEmpty &&
        bPhones.isNotEmpty &&
        aPhones.intersection(bPhones).isEmpty) {
      return false;
    }
    final left = [
      a.name,
      ...a.aliases,
    ].map(compact).where((x) => x.length >= 4).toSet();
    final right = [
      b.name,
      ...b.aliases,
    ].map(compact).where((x) => x.length >= 4).toSet();
    final aAddresses = (a.fields['address'] ?? const [])
        .map(compact)
        .where((v) => v.length >= 8)
        .toSet();
    final bAddresses = (b.fields['address'] ?? const [])
        .map(compact)
        .where((v) => v.length >= 8)
        .toSet();
    final sameAddress = aAddresses.intersection(bAddresses).isNotEmpty;
    if (left.intersection(right).isNotEmpty &&
        (distance <= 35 || sameAddress)) {
      return true;
    }
    return distance <= 25 &&
        (sameAddress || aPhones.intersection(bPhones).isNotEmpty) &&
        left.any((x) => right.any((y) => edits(x, y, 1) <= 1));
  }

  for (final item in items) {
    final lat = (item.point.latitude * 1000).floor(),
        lon = (item.point.longitude * 1000).floor();
    final candidates = <int>{};
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        candidates.addAll(cells[(lat + dy, lon + dx)] ?? []);
      }
    }
    final matches = candidates
        .where(
          (i) =>
              // Distinct IDs within the same source can be nearby branches.
              groups[i].every((g) => g.provider != item.provider) &&
              groups[i].any((g) => samePlace(g, item)),
        )
        .toList();
    if (acrossSources && matches.length == 1) {
      groups[matches.single].add(item);
    } else {
      (cells[(lat, lon)] ??= []).add(groups.length);
      groups.add([item]);
    }
  }
  return groups
      .map(
        (group) => Venue([
          ...group,
          for (final record in group)
            if (record.provider == Provider.osmLive &&
                osmCopies.containsKey(record.key))
              osmCopies[record.key]!,
        ]),
      )
      .toList();
}
