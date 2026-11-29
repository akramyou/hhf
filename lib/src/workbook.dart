import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:latlong2/latlong.dart';
import 'package:xml/xml.dart';

import 'model.dart';

class Workbook {
  const Workbook({
    this.places = const [],
    this.areas = const [],
    this.hara = const {},
    this.market = const {},
    this.missingCoordinates = 0,
    this.records = 0,
    this.report = const {},
  });
  final List<Place> places;
  final List<Area> areas;
  final Map<String, ({int? population, int? housing})> hara;
  final Map<String, ({double food, double? growth, String month})> market;
  final int missingCoordinates, records;
  final Map<String, String> report;

  factory Workbook.read(Uint8List data) {
    if (data.isEmpty || data.length > 20 * 1024 * 1024) {
      throw const FormatException('حجم الملف المدعوم حتى 20 ميغابايت.');
    }
    final zip = ZipDecoder().decodeBytes(data);
    if (zip.files.fold<int>(0, (sum, f) => sum + f.size) > 140 * 1024 * 1024) {
      throw const FormatException('حجم محتوى المصنف يتجاوز الحد المسموح.');
    }
    XmlDocument? document(String path) {
      final file = zip.findFile(path);
      return file == null ? null : XmlDocument.parse(utf8.decode(file.content));
    }

    Iterable<XmlElement> tags(XmlNode? node, String name) =>
        node?.descendants.whereType<XmlElement>().where(
          (e) => e.name.local == name,
        ) ??
        const [];
    String? attr(XmlElement element, String name) {
      for (final a in element.attributes) {
        if (a.name.local == name) return a.value;
      }
      return null;
    }

    final strings = tags(
      document('xl/sharedStrings.xml'),
      'si',
    ).map((e) => tags(e, 't').map((t) => t.innerText).join()).toList();
    final sheets = <String, String>{};
    final relations = <String, String>{};
    for (final r in tags(
      document('xl/_rels/workbook.xml.rels'),
      'Relationship',
    )) {
      final target = attr(r, 'Target');
      final reference = attr(r, 'Id');
      if (target != null && reference != null) {
        relations[reference] = target.startsWith('/')
            ? target.substring(1)
            : 'xl/$target';
      }
    }
    for (final s in tags(document('xl/workbook.xml'), 'sheet')) {
      final name = attr(s, 'name');
      final path = relations[attr(s, 'id')];
      if (name != null && path != null) sheets[name] = path;
    }
    if (!sheets.containsKey('01_المناطق_والمحافظات')) {
      throw const FormatException('اختر ملف الماستر الوطني للتجزئة (.xlsx).');
    }
    Map<String, String> cells(XmlElement row) {
      final result = <String, String>{};
      for (final c in row.childElements.where((e) => e.name.local == 'c')) {
        final ref = attr(c, 'r')?.replaceAll(RegExp('[0-9]'), '');
        final data = tags(c, 'v').firstOrNull?.innerText;
        final type = attr(c, 't');
        final text = switch (type) {
          's' => strings.elementAtOrNull(
            int.tryParse(data ?? '') ?? strings.length,
          ),
          'inlineStr' => tags(c, 't').map((e) => e.innerText).join(),
          _ => data,
        };
        if (ref != null && text != null && text.trim().isNotEmpty) {
          result[ref] = text.trim();
        }
      }
      return result;
    }

    Iterable<Map<String, String>> recordsFor(String sheet, int header) sync* {
      final path = sheets[sheet];
      if (path == null) return;
      final rows = tags(document(path), 'row');
      var headers = <String, String>{};
      for (final r in rows) {
        final row = int.tryParse(attr(r, 'r') ?? '') ?? 0;
        if (row < header) continue;
        if (row == header) {
          headers = cells(r);
        } else {
          final values = cells(r);
          if (values.isEmpty) continue;
          yield {
            for (final col in headers.keys)
              if (values.containsKey(col)) headers[col]!: values[col]!,
          };
        }
      }
    }

    final population = <String, Map<String, String>>{};
    for (final row in recordsFor('07_السكان', 4)) {
      final key = row['geo_id'];
      final year = count(row['data_year']) ?? 0;
      if (key == null || count(row['population_total']) == null) continue;
      final prior = population[key];
      if (prior == null || year > (count(prior['data_year']) ?? 0)) {
        population[key] = row;
      }
    }
    final housing = <String, Map<String, String>>{};
    for (final row in recordsFor('09_المساكن', 4)) {
      final key = row['geo_id'];
      if (key == null || count(row['dwellings_all_source_types']) == null) {
        continue;
      }
      final prior = housing[key];
      if (prior == null ||
          (count(row['data_year']) ?? 0) > (count(prior['data_year']) ?? 0)) {
        housing[key] = row;
      }
    }
    final households = {
      for (final row in recordsFor('08_الأسر', 4))
        if (row['geo_id'] != null)
          row['geo_id']!: count(row['households_total']),
    };
    final areas = <Area>[];
    for (final row in recordsFor('01_المناطق_والمحافظات', 4)) {
      final name = label(row['name_ar']);
      final code = row['geo_id'];
      if (name == null ||
          code == null ||
          code == 'DS_KSA' ||
          name == 'المملكة العربية السعودية') {
        continue;
      }
      final region = regionNames[count(row['region_id'])];
      if (region == null) continue;
      final lat = number(row['centroid_lat']),
          lon = number(row['centroid_lon']);
      final pop = population[code];
      final home = housing[code];
      areas.add(
        Area(
          region,
          name,
          value(row['unit_type']),
          code: code,
          parent: value(row['parent_geo_id']),
          population: count(pop?['population_total']),
          year: count(pop?['data_year']),
          housing: count(home?['dwellings_all_source_types']),
          housingYear: count(home?['data_year']),
          households: households[code],
          point: lat != null && lon != null && inSaudi(LatLng(lat, lon))
              ? LatLng(lat, lon)
              : null,
          reference: 'الماستر الوطني · ${pop?['data_class'] ?? 'وحدة إدارية'}',
        ),
      );
    }
    final hara = <String, ({int? population, int? housing})>{};
    final conflicts = <String>{};
    for (final sheet in ['ربط إحصاءات الأحياء', 'استعادة ربط الأحياء']) {
      for (final row in recordsFor(sheet, 1)) {
        final key = id(row['HARA_ID']);
        if (key.isEmpty || conflicts.contains(key)) continue;
        final estimate = (
          population: count(row['السكان 2023']),
          housing: count(row['المساكن 2023']),
        );
        if (hara.containsKey(key) && hara[key] != estimate) {
          conflicts.add(key);
          hara.remove(key);
        } else {
          hara[key] = estimate;
        }
      }
    }
    final market = <String, ({double food, double? growth, String month})>{};
    for (final row in recordsFor('POS ملخص المدن', 3)) {
      final city = norm(row['المدينة']), region = norm(row['المنطقة']);
      final food = number(row['الغذاء (ألف ريال)']);
      if (food == null || city.isEmpty || region.isEmpty) continue;
      market['$region/$city'] = (
        food: food,
        growth: number(row['نمو الغذاء سنويًا (%)']),
        month: value(row['شهر بيانات الغذاء']),
      );
    }
    final surveyStatus = <String, String>{
      for (final row in recordsFor('تقييم موقع الفرع', 4))
        if (label(row['معرّف الفرع']) != null &&
            label(row['حالة مسح المنافسين']) != null)
          row['معرّف الفرع']!: row['حالة مسح المنافسين']!,
    };
    var missing = 0;
    var rows = 0;
    var records = 0;
    final places = <Place>[];
    final seen = <String>{};
    for (final sheet in sheets.keys.where((s) => s.startsWith('فروع '))) {
      final brand = sheet.substring(5);
      for (final row in recordsFor(sheet, 1)) {
        final key = row['branch_join_id'];
        if (key == null) continue;
        rows++;
        if (!seen.add(key)) continue;
        records++;
        final lat = number(row['خط العرض']), lon = number(row['خط الطول']);
        if (lat == null || lon == null || !inSaudi(LatLng(lat, lon))) {
          missing++;
          continue;
        }
        final branch = sheet == 'فروع أسواق النخبة';
        final name = label(row['الفرع']);
        places.add(
          Place(
            key: key,
            name: name == null || norm(name) == norm(brand)
                ? brand
                : '$brand · $name',
            aliases: [
              brand,
              ?name,
              if (label(row['الكود الرسمي']) != null) row['الكود الرسمي']!,
            ],
            kind: branch ? PlaceKind.branch : PlaceKind.competitor,
            point: LatLng(lat, lon),
            source: 'الماستر الوطني',
            reference: value(row['مصدر العنوان']),
            detail: [
              row['الكود الرسمي'],
              row['المدينة / التجمع'],
              row['الحي'],
              row['حالة التحقق'],
              row['العد في الدراسة'],
              surveyStatus[key],
            ].whereType<String>().join(' · '),
          ),
        );
      }
    }
    return Workbook(
      places: places,
      areas: areas,
      hara: hara,
      market: market,
      missingCoordinates: missing,
      records: records,
      report: {
        'الأوراق': '${sheets.length}',
        'صفوف الفروع والمنافسين': '$rows',
        'سجلات فريدة': '$records',
        'صفوف تكررت معرّفاتها': '${rows - records}',
        'سجلات قابلة للرسم': '${places.length}',
        'سجلات دون نقطة صالحة': '$missing',
        'السجلات الإدارية': '${areas.length}',
        'أحياء إحصائية مرتبطة في الملف': '${hara.length}',
        'أحياء ذات أرقام متعارضة': '${conflicts.length}',
        'المدن بمؤشر إنفاق غذائي': '${market.length}',
      },
    );
  }
}
