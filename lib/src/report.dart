import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';

import 'analysis.dart';
import 'map_view.dart';
import 'model.dart';
import 'style.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen(
    this.study, {
    super.key,
    required this.save,
    required this.point,
    required this.opportunity,
  });
  final Study study;
  final Future<void> Function(Map<String, dynamic>) save;
  final void Function(LatLng) point;
  final void Function(Opportunity) opportunity;
  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  int tab = 0;
  bool saving = false;
  String filter = '';
  PlaceKind kind = PlaceKind.competitor;
  Survey survey = const Survey();
  Study get s => widget.study;

  Map<String, dynamic> get snapshot => {
    'id': '${s.time.microsecondsSinceEpoch}',
    'name': s.scope.name,
    'date': s.time.toIso8601String(),
    'population': s.population,
    'housing': s.housingCount,
    'competitors': s.areas.isEmpty ? null : s.justCompetitors,
    'branches': s.areas.isEmpty ? null : s.branches,
    'generators': s.generators,
    'parking': s.parking,
    'coverage': s.coverage,
    'notes': s.notes,
    'point': s.scope.point == null ? null : coordinate(s.scope.point!),
    'field': survey.fieldScore,
    'breakEven': survey.breakEven,
    'fieldNote': survey.note,
    'criteria': survey.documented,
    'search': s.terms,
  };

  Future<void> _save() async {
    setState(() => saving = true);
    try {
      await widget.save(snapshot);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('حُفظ التقرير على الجهاز')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تعذر حفظ التقرير')));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  String _csvCell(Object? input) {
    var cell = value(input);
    if (cell.startsWith(RegExp(r'[=+\-@\t\r]'))) cell = "'$cell";
    return '"${cell.replaceAll('"', '""')}"';
  }

  Future<void> _share() async {
    final rows = <List<Object?>>[
      ['التقرير', s.scope.name],
      ['تاريخ الدراسة', s.time.toIso8601String()],
      ['حالة تغطية المصدر', s.coverage],
      ['السكان', s.population, 'المساكن', s.housingCount],
      ['منافسون مرصودون', s.justCompetitors, 'فروع حالية', s.branches],
      ['نقطة التعادل الشهرية (ر.س)', survey.breakEven],
      for (final note in s.notes) ['ملاحظة', note],
      [],
      ['العبارة', 'المطابقات'],
      for (final entry in s.terms.entries) [entry.key, entry.value],
      [],
      [
        'المكان',
        'الفئة',
        'المصدر',
        'العرض',
        'الطول',
        'المسافة الجوية م',
        'المرجع',
      ],
      for (final p in s.places)
        [
          p.name,
          p.kind.label,
          p.source,
          p.point.latitude,
          p.point.longitude,
          s.scope.point == null
              ? null
              : metres(s.scope.point!, p.point).round(),
          p.reference,
        ],
    ];
    final data = Uint8List.fromList(
      utf8.encode(
        '\uFEFF${rows.map((row) => row.map(_csvCell).join(',')).join('\r\n')}',
      ),
    );
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(data, mimeType: 'text/csv', name: 'namaa-study.csv'),
          ],
          fileNameOverrides: ['namaa-study.csv'],
          subject: 'دراسة توسع · ${s.scope.name}',
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تعذرت مشاركة الملف')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('تقرير الموقع'),
      actions: [
        IconButton(
          tooltip: 'مشاركة CSV',
          onPressed: _share,
          icon: const Icon(Icons.ios_share_rounded),
        ),
        IconButton(
          tooltip: 'حفظ الدراسة',
          onPressed: saving ? null : _save,
          icon: const Icon(Icons.bookmark_add_outlined),
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 3, 14, 10),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                selected: {tab},
                onSelectionChanged: (v) => setState(() => tab = v.single),
                segments: const [
                  ButtonSegment(
                    value: 0,
                    label: Text('التقرير'),
                    icon: Icon(Icons.analytics_outlined),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text('الخريطة'),
                    icon: Icon(Icons.map_outlined),
                  ),
                  ButtonSegment(
                    value: 2,
                    label: Text('المنشآت'),
                    icon: Icon(Icons.list_alt_rounded),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: switch (tab) {
              1 => StudyMap(
                s,
                onPoint: widget.point,
                onOpportunity: widget.opportunity,
              ),
              2 => _places(),
              _ => _summary(),
            },
          ),
        ],
      ),
    ),
  );

  Widget _summary() {
    final point = s.scope.point;
    final areas = s.scope.area;
    final selectedDistrict = s.district;
    final haveScope = s.areas.isNotEmpty;
    final housingYear = s.housing != null ? 2023 : areas?.housingYear;
    final popYear = selectedDistrict?.population != null ? 2023 : areas?.year;
    final rings = [
      500,
      1000,
      1500,
      s.scope.radius.round(),
    ].where((r) => r <= s.scope.radius).toSet().toList()..sort();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(19),
          decoration: BoxDecoration(
            color: forest,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                areas?.level ?? 'دراسة موقع',
                style: const TextStyle(
                  color: amber,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                s.scope.name,
                style: Theme.of(context).textTheme.headlineSmall!
                    .copyWith(color: Colors.white),
              ),
              const SizedBox(height: 4),
              Text(
                [
                  if (areas != null) areas.region,
                  if (selectedDistrict != null &&
                      selectedDistrict.name != s.scope.name)
                    selectedDistrict.name,
                  if (point != null)
                    '${amount(s.scope.radius.round())} م جويًا',
                  simpleDate(s.time),
                ].join(' · '),
                style: const TextStyle(color: Color(0xffc8e3d9)),
              ),
              if (point != null)
                Text(
                  coordinate(point),
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Color(0xffc8e3d9)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Metric(
                'السكان',
                amount(s.population),
                Icons.groups_outlined,
                detail: popYear == null
                    ? null
                    : '${amount(popYear)} · ${selectedDistrict != null ? 'الحي' : 'النطاق الإداري'}',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Metric(
                'المساكن',
                amount(s.housingCount),
                Icons.apartment_outlined,
                detail: housingYear == null
                    ? null
                    : '${amount(housingYear)} · ${s.housing != null ? 'الحي' : 'كل الأنواع في المصدر'}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Metric(
                'منافسون مرصودون',
                haveScope ? amount(s.justCompetitors) : 'غير متاح',
                Icons.shopping_basket_outlined,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Metric(
                'فروع النخبة',
                haveScope ? amount(s.branches) : 'غير متاح',
                Icons.storefront_outlined,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading('جودة البيانات', subtitle: s.coverage),
              const SizedBox(height: 7),
              if (s.baselineStamp.isNotEmpty)
                Text(
                  'لقطة OpenStreetMap المرفقة · ${s.baselineStamp.split('T').first}',
                ),
              if (s.scan.completed > 0)
                Text(
                  'استعلامات مكتملة ${amount(s.scan.completed)} · متعذرة ${amount(s.scan.failed)}',
                ),
              if (s.scan.completed > 0 && s.scan.stamp.isNotEmpty)
                Text(
                  'لقطة المصدر · ${s.scan.stamp}',
                  textDirection: TextDirection.ltr,
                ),
              if (!haveScope)
                const Text('لا يوجد مضلع أو نطاق جوي صالح لحصر المنشآت.'),
              const Text(
                'الأعداد للمنشآت المكتشفة. غياب المطابقة قد يعني نقص بيانات المصدر.',
                style: TextStyle(color: muted),
              ),
              for (final note in s.notes)
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Text('• $note'),
                ),
              if (areas?.households != null)
                Text('الأسر · ${amount(areas!.households)} في تعداد ٢٠٢٢'),
              if (areas?.reference.isNotEmpty == true)
                Text(areas!.reference, style: const TextStyle(color: muted)),
              if (selectedDistrict != null)
                Text('معرّف الحي HARA_ID: ${selectedDistrict.code}'),
            ],
          ),
        ),
        if (s.terms.isNotEmpty) ...[
          const SizedBox(height: 12),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Heading(
                  'تدقيق عبارات البحث',
                  subtitle: 'كل عبارة طُبّقت على الأسماء والفئات المحصورة في هذه الدراسة.',
                ),
                for (final pair in s.terms.entries)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    title: Text(pair.key),
                    trailing: Text(
                      pair.value == 0 ? 'لا مطابقة' : amount(pair.value),
                      style: TextStyle(
                        color: pair.value == 0 ? muted : moss,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: pair.value == 0
                        ? null
                        : () => setState(() {
                            kind = PlaceKind.competitor;
                            filter = pair.key;
                            tab = 2;
                          }),
                  ),
              ],
            ),
          ),
        ],
        if (point != null) ...[
          const SizedBox(height: 12),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Heading(
                  'المحيط والوصول',
                  subtitle:
                      'الحلقات مستقلة. أزمنة الطريق تقدير من الشبكة المتاحة.',
                ),
                for (var i = 0; i < rings.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Text(
                      '${amount(i == 0 ? 0 : rings[i - 1])} – ${amount(rings[i])} م · ${amount(s.inRing(PlaceKind.competitor, i == 0 ? 0 : rings[i - 1].toDouble(), rings[i].toDouble()))} منافس مرصود',
                    ),
                  ),
                Text(
                  '${amount(s.generators)} مولّد زيارة · ${amount(s.parking)} موقف مرصود',
                ),
                if (s.isochrones.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'داخل ${s.drive ? 'حدود السيارة' : 'حدود المشي'} · نقاط مرصودة داخل مضلعات الوصول ومن نطاق الحصر الجوي',
                  ),
                  for (final time in s.isochrones.keys.toList()..sort())
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(
                        '${amount(time)} دقيقة · ${amount(s.places.where((p) => p.kind == PlaceKind.competitor && s.isochrones[time]!.any((a) => a.contains(p.point))).length)} منافس مرصود',
                      ),
                    ),
                ],
                TextButton.icon(
                  onPressed: () => setState(() => tab = 1),
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('اعرض الطبقات على الخريطة'),
                ),
              ],
            ),
          ),
        ],
        if (s.market != null) ...[
          const SizedBox(height: 12),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Heading('مؤشر الإنفاق في المدينة', subtitle: s.market!.month),
                Text('${amount(s.market!.food)} ألف ريال · إنفاق الغذاء'),
                if (s.market!.growth != null)
                  Text('${amount(s.market!.growth)}٪ تغير سنوي'),
                const Text(
                  'المصدر: ملخص نقاط البيع في الملف. القيمة تخص المدينة كاملة.',
                  style: TextStyle(color: muted),
                ),
              ],
            ),
          ),
        ],
        if (s.opportunities.isNotEmpty) ...[
          const SizedBox(height: 16),
          Heading(
            'أولويات الاستكشاف',
            subtitle: s.opportunities.first.district != null
                ? 'فرز الأحياء المنشورة حسب حجم السكان.'
                : 'نقاط مرشحة للمراجعة الميدانية داخل النطاق.',
          ),
          const SizedBox(height: 7),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Column(
              children: [
                for (final o in s.opportunities.take(16))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xffe4f0e7),
                      child: Text(
                        o.district != null
                            ? '${s.opportunities.indexOf(o) + 1}'
                            : amount(o.score.round()),
                        style: const TextStyle(color: forest, fontSize: 13),
                      ),
                    ),
                    title: Text(o.name),
                    subtitle: Text(
                      o.population == null
                          ? o.explanation
                          : '${amount(o.population)} نسمة · HARA ${o.district!.code}',
                    ),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => widget.opportunity(o),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading(
                'المعاينة والتكاليف',
                subtitle:
                    '${amount(survey.documented)} من ٤ معايير ميدانية موثقة',
              ),
              if (survey.fieldScore != null)
                Text(
                  'درجة المعاينة · ${amount(survey.fieldScore!.round())} من ١٠٠',
                ),
              if (survey.breakEven != null)
                Text(
                  'مبيعات التعادل الشهرية · ${amount(survey.breakEven!.round())} ر.س',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              if (survey.note.isNotEmpty) Text(survey.note),
              TextButton.icon(
                onPressed: () async {
                  final result = await showModalBottomSheet<Survey>(
                    context: context,
                    showDragHandle: true,
                    isScrollControlled: true,
                    builder: (_) => _SurveySheet(survey),
                  );
                  if (result != null && mounted) {
                    setState(() => survey = result);
                  }
                },
                icon: const Icon(Icons.edit_note),
                label: const Text('إضافة معاينة أو تكاليف'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _places() {
    final term = norm(westernDigits(filter));
    final matches = s.places
        .where(
          (p) =>
              p.kind == kind &&
              (term.isEmpty || p.normalizedNames.any((n) => n.contains(term))),
        )
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: TextFormField(
            initialValue: filter,
            onChanged: (v) => setState(() => filter = v),
            decoration: const InputDecoration(
              hintText: 'ابحث في النتائج',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (final k in PlaceKind.values)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(k.label),
                    selected: kind == k,
                    onSelected: (yes) {
                      if (yes) setState(() => kind = k);
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: matches.isEmpty
              ? const Center(
                  child: Text('لا توجد منشآت مطابقة في النتائج الحالية.'),
                )
              : ListView.builder(
                  itemCount: matches.length,
                  itemBuilder: (context, i) {
                    final p = matches[i];
                    final distance = s.scope.point == null
                        ? ''
                        : ' · ${amount(metres(s.scope.point!, p.point).round())} م';
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: placeColor(p.kind)
                            .withValues(alpha: .11),
                        foregroundColor: placeColor(p.kind),
                        child: Icon(placeIcon(p.kind)),
                      ),
                      title: Text(p.name),
                      subtitle: Text('${p.source}$distance'),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => showPlace(context, p, s.scope.point),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _SurveySheet extends StatefulWidget {
  const _SurveySheet(this.previous);
  final Survey previous;
  @override
  State<_SurveySheet> createState() => _SurveySheetState();
}

class _SurveySheetState extends State<_SurveySheet> {
  final key = GlobalKey<FormState>();
  late final grades = [
    widget.previous.access,
    widget.previous.parking,
    widget.previous.visibility,
    widget.previous.evening,
  ];
  late final rent = TextEditingController(text: value(widget.previous.rent));
  late final fixed = TextEditingController(text: value(widget.previous.fixed));
  late final margin = TextEditingController(
    text: value(widget.previous.margin),
  );
  late final note = TextEditingController(text: widget.previous.note);
  @override
  void dispose() {
    for (final c in [rent, fixed, margin, note]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _number(
    TextEditingController c,
    String title, {
    bool percent = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextFormField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: title),
      validator: (v) {
        if (value(v).isEmpty) return null;
        final n = number(v);
        if (n == null ||
            !n.isFinite ||
            n < 0 ||
            percent && (n <= 0 || n > 100)) {
          return percent
              ? 'أدخل نسبة بين ٠ و١٠٠ (أكبر من صفر)'
              : 'أدخل مبلغًا صحيحًا';
        }
        return null;
      },
    ),
  );
  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        18,
        0,
        18,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: key,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Heading(
              'معاينة الموقع',
              subtitle: 'سجّل المعايير التي تحققت منها في الزيارة.',
            ),
            const SizedBox(height: 8),
            for (final (i, title) in [
              'سهولة الدخول والالتفاف',
              'المواقف',
              'وضوح الواجهة',
              'جهة العودة المسائية',
            ].indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: DropdownButtonFormField<int>(
                  initialValue: grades[i] ?? 0,
                  decoration: InputDecoration(labelText: title),
                  items: [
                    const DropdownMenuItem(value: 0, child: Text('غير موثق')),
                    for (var v = 1; v <= 5; v++)
                      DropdownMenuItem(
                        value: v,
                        child: Text('${amount(v)} من ٥'),
                      ),
                  ],
                  onChanged: (v) =>
                      setState(() => grades[i] = v == 0 ? null : v),
                ),
              ),
            _number(rent, 'الإيجار الشهري · ر.س'),
            _number(fixed, 'التكاليف الثابتة الأخرى شهريًا · ر.س'),
            _number(
              margin,
              'هامش المساهمة بعد التكاليف المتغيرة ٪',
              percent: true,
            ),
            TextField(
              controller: note,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'ملاحظات المعاينة'),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  if (key.currentState!.validate()) {
                    Navigator.pop(
                      context,
                      Survey(
                        access: grades[0],
                        parking: grades[1],
                        visibility: grades[2],
                        evening: grades[3],
                        rent: number(rent.text),
                        fixed: number(fixed.text),
                        margin: number(margin.text),
                        note: note.text.trim(),
                      ),
                    );
                  }
                },
                child: const Text('اعتماد المعاينة'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
