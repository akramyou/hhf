import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../src/model.dart';
import '../src/style.dart';
import 'google.dart';
import 'maps.dart';
import 'matching.dart';
import 'scan.dart';
import 'venue.dart';

enum VenueSort { name, closest, provenance }

class Results extends StatefulWidget {
  const Results(
    this.result, {
    super.key,
    required this.savingState,
    this.showGoogle = false,
    this.onResume,
    this.onRemove,
  });
  final Result result;
  final String savingState;
  final bool showGoogle;
  final VoidCallback? onResume;
  final Future<void> Function(Result, Venue)? onRemove;
  @override
  State<Results> createState() => _ResultsState();
}

class _ResultsState extends State<Results> {
  int tab = 0;
  Sector? sector;
  Provider? provider;
  bool showClosed = false, reviewOnly = false;
  bool deleting = false;
  late Result _result = widget.result;
  VenueSort order = VenueSort.name;
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Result get result => _result;
  List<Venue> get visible {
    final term = SearchTerm(search.text);
    final matches = result.venues
        .where(
          (v) =>
              (showClosed || !v.closed) &&
              (sector == null || sector == v.sector) &&
              (provider == null || v.providers.contains(provider)) &&
              (!reviewOnly || _needsReview(v)) &&
              (term.key.isEmpty || term.find(v.labels) != null),
        )
        .toList();
    if (order == VenueSort.closest) {
      final origin = result.scope.point ?? result.scope.bounds.center;
      matches.sort(
        (a, b) => metres(origin, a.point).compareTo(metres(origin, b.point)),
      );
    } else if (order == VenueSort.provenance) {
      matches.sort((a, b) => b.providers.length.compareTo(a.providers.length));
    }
    return matches;
  }

  bool _needsReview(Venue venue) =>
      (venue.sector == Sector.retail || venue.sector == Sector.other) ||
      (result.matches[venue.id]?.containsValue(MatchLevel.typo) ?? false) ||
      venue.possibleClosure;

  Future<void> _delete(Venue venue) async {
    if (deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('حذف نتيجة'),
        content: Text('حذف «${venue.name}» من هذه الدراسة؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => deleting = true);
    try {
      await widget.onRemove?.call(result, venue);
      if (mounted) setState(() => _result = result.without(venue));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تعذّر حفظ حذف النتيجة.')));
      }
    } finally {
      if (mounted) setState(() => deleting = false);
    }
  }

  Future<void> _export(bool jsonLines) async {
    final selected = visible;
    String cell(Object? input) {
      var v = value(input);
      if (v.startsWith(RegExp(r'[=+\-@\t\r]'))) v = "'$v";
      return '"${v.replaceAll('"', '""')}"';
    }

    final metrics = [
      'brand',
      'address',
      'website',
      'email',
      'social',
      'hours',
      'description',
      'delivery',
      'takeaway',
      'wheelchair',
      'payment',
      'rating',
      'reviews',
      'confidence',
    ];
    final content = jsonLines
        ? selected
              .map(
                (v) => jsonEncode({
                  'name': v.name,
                  'sector': v.sector.label,
                  'closed': v.closed,
                  'records': v.evidence.map((x) => x.toJson()).toList(),
                  'matchedTerms': {
                    for (final t in result.terms)
                      if (result.matches[v.id]?[t.key] case final match?)
                        t.original: match.name,
                  },
                }),
              )
              .join('\n')
        : '\uFEFF${[
            ['الاسم', 'الفئة', 'خط العرض', 'خط الطول', 'حالة الإغلاق', 'المصادر', 'العبارات', 'المراجع', ...metrics.map((f) => fields[f])],
            ...selected.map((v) => [v.name, v.sector.label, v.point.latitude, v.point.longitude, v.closed
                ? 'مغلق بحسب المصدر'
                : v.possibleClosure
                ? 'مصادر متباينة'
                : 'غير مؤكد', v.providers.map((p) => p.label).join(' | '), result.terms.where((t) => result.matches[v.id]?.containsKey(t.key) ?? false).map((t) => t.original).join(' | '), v.evidence.map((e) => e.ref).where((r) => r.isNotEmpty).join(' | '), ...metrics.map((m) => v.values(m).join(' | '))]),
          ].map((r) => r.map(cell).join(',')).join('\r\n')}';
    final name = jsonLines
        ? 'namaa-competitors.jsonl'
        : 'namaa-competitors.csv';
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(content)),
              mimeType: jsonLines ? 'application/x-ndjson' : 'text/csv',
              name: name,
            ),
          ],
          fileNameOverrides: [name],
          subject: 'مسح المنافسين · ${result.scope.title}',
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تعذرت مشاركة النتائج')));
      }
    }
  }

  void _show(Venue venue) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => VenueDetails(venue, result)),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(result.scope.title),
      actions: [
        if (widget.onResume != null)
          IconButton(
            tooltip: 'استئناف المربعات الناقصة',
            icon: const Icon(Icons.refresh),
            onPressed: deleting ? null : widget.onResume,
          ),
        IconButton(
          tooltip: 'عرض موقع الدراسة في Google Maps',
          icon: const Icon(Icons.open_in_new),
          onPressed: () => showInGoogleMaps(
            context,
            query: '${result.scope.title}، السعودية',
            point: result.scope.hara == null
                ? (result.scope.point ?? result.scope.bounds.center)
                : null,
          ),
        ),
        if (widget.showGoogle)
          IconButton(
            tooltip: 'بحث Google Maps',
            icon: const Icon(Icons.travel_explore),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    GoogleSearches(result.scope, result.terms, result.sectors),
              ),
            ),
          ),

        PopupMenuButton<bool>(
          tooltip: 'تصدير النتائج المعروضة',
          icon: const Icon(Icons.ios_share_outlined),
          onSelected: _export,
          itemBuilder: (_) => const [
            PopupMenuItem(value: false, child: Text('تصدير إلى CSV')),
            PopupMenuItem(value: true, child: Text('تصدير إلى JSONL')),
          ],
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('السجل')),
                  ButtonSegment(value: 1, label: Text('الخريطة')),
                  ButtonSegment(value: 2, label: Text('التغطية')),
                ],
                selected: {tab},
                onSelectionChanged: (v) => setState(() => tab = v.single),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: switch (tab) {
              1 => Column(
                children: [
                  if (visible.length > 500)
                    const Padding(
                      padding: EdgeInsets.all(6),
                      child: Text(
                        'تظهر ٥٠٠ نقطة من النتائج. استخدم فلاتر السجل لتضييق الخريطة.',
                      ),
                    ),
                  Expanded(
                    child: AreaMap(
                      scope: result.scope,
                      venues: visible,
                      onVenue: _show,
                    ),
                  ),
                ],
              ),
              2 => _coverage(),
              _ => _directory(),
            },
          ),
        ],
      ),
    ),
  );

  Widget _directory() {
    final rows = visible;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'ابحث في السجل',
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                FilterChip(
                  label: const Text('تحتاج مراجعة'),
                  avatar: const Icon(Icons.fact_check_outlined, size: 16),
                  selected: reviewOnly,
                  onSelected: (v) => setState(() => reviewOnly = v),
                ),
                const SizedBox(width: 6),
                FilterChip(
                  label: const Text('عرض المغلقة'),
                  avatar: const Icon(Icons.lock_outline, size: 16),
                  selected: showClosed,
                  onSelected: (v) => setState(() => showClosed = v),
                ),
                const SizedBox(width: 6),
                PopupMenuButton<Sector>(
                  onSelected: (v) => setState(() => sector = v),
                  tooltip: 'التصنيف',
                  itemBuilder: (_) => [
                    for (final s in Sector.values)
                      PopupMenuItem(value: s, child: Text(s.label)),
                  ],
                  child: Chip(
                    avatar: const Icon(Icons.category_outlined, size: 16),
                    label: Text(sector?.label ?? 'التصنيف'),
                  ),
                ),
                if (sector != null)
                  IconButton(
                    onPressed: () => setState(() => sector = null),
                    icon: const Icon(Icons.clear, size: 18),
                    tooltip: 'إزالة التصنيف',
                  ),
                PopupMenuButton<Provider>(
                  onSelected: (v) => setState(() => provider = v),
                  tooltip: 'المصدر',
                  itemBuilder: (_) => [
                    for (final p in Provider.values)
                      PopupMenuItem(value: p, child: Text(p.label)),
                  ],
                  child: Chip(
                    avatar: const Icon(Icons.layers_outlined, size: 16),
                    label: Text(provider?.label ?? 'المصدر'),
                  ),
                ),
                if (provider != null)
                  IconButton(
                    onPressed: () => setState(() => provider = null),
                    icon: const Icon(Icons.clear, size: 18),
                    tooltip: 'إزالة فلتر المصدر',
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${amount(rows.length)} نتيجة معروضة · ${amount(result.venues.length)} في الدراسة',
                ),
              ),
              PopupMenuButton<VenueSort>(
                tooltip: 'فرز السجل',
                icon: const Icon(Icons.sort),
                onSelected: (v) => setState(() => order = v),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: VenueSort.name,
                    child: Text('حسب الاسم'),
                  ),
                  PopupMenuItem(
                    value: VenueSort.closest,
                    child: Text('أقرب إلى مركز النطاق'),
                  ),
                  PopupMenuItem(
                    value: VenueSort.provenance,
                    child: Text('أكثر المصادر'),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('لم تظهر نتائج بهذه الفلاتر.'))
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Divider(
                    color: stroke,
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                  ),
                  itemBuilder: (context, i) {
                    final v = rows[i],
                        levels = result.matches[rows[i].id]?.values ?? [];
                    final hint =
                        levels.isNotEmpty &&
                            levels.every((x) => x == MatchLevel.typo)
                        ? ' · مطابقة إملائية محتملة'
                        : _needsReview(v)
                        ? ' · تحتاج مراجعة'
                        : '';
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: const Color(0xffe4f1e8),
                        foregroundColor: forest,
                        child: Icon(sectorIcon(v.sector), size: 20),
                      ),
                      title: Text(
                        v.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${v.sector.label} · ${amount(v.providers.length)} طريقة$hint',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: widget.onRemove == null
                          ? const Icon(Icons.chevron_left)
                          : PopupMenuButton<int>(
                              tooltip: 'إجراءات النتيجة',
                              onSelected: (action) {
                                if (action == 0) {
                                  showInGoogleMaps(context, point: v.point);
                                } else {
                                  _delete(v);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 0,
                                  child: Text('عرض في Google Maps'),
                                ),
                                PopupMenuItem(
                                  value: 1,
                                  child: Text('حذف من الدراسة'),
                                ),
                              ],
                            ),
                      onTap: () => _show(v),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _coverageMap(Provider initial) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => _CoverageMap(result, initial)),
  );

  Widget _coverage() {
    final c = result.coverage;
    return ListView(
      padding: const EdgeInsets.fromLTRB(15, 4, 15, 20),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading(
                'تغطية المسح',
                subtitle: '${simpleDate(result.time)} · ${widget.savingState}',
              ),
              if (result.scope.hara != null)
                Text(
                  'رمز الحي ${result.scope.hara} · جرى فرز النتائج داخل المضلع',
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.layers_outlined, color: moss),
                title: Text('OpenStreetMap · ${amount(c.first)} منشأة'),
                subtitle: Text(
                  c.firstStamp.isEmpty
                      ? 'اللقطة غير متاحة'
                      : 'لقطة ${c.firstStamp.split('T').first}',
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.add_location_alt_outlined,
                  color: moss,
                ),
                title: Text('Overture · ${amount(c.second)} منشأة'),
                subtitle: Text(
                  c.secondStamp.isEmpty
                      ? 'لم تصل بيانات من المصدر'
                      : 'إصدار ${c.secondStamp} · ${amount(c.additional)} منشأة إضافية'
                            '${c.overtureGood + c.overtureFailed == 0 ? '' : ' • ${amount(c.overtureGood)} مربعًا مستجيبًا و${amount(c.overtureFailed)} متعثرًا'}',
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  c.good + c.rescued > 0
                      ? Icons.cloud_done_outlined
                      : Icons.cloud_off_outlined,
                  color: moss,
                ),
                title: Text(
                  !c.liveRequested
                      ? 'المسح الحي مغلق'
                      : c.good + c.rescued == 0
                      ? 'المسح الحي لم يكتمل'
                      : c.failed > 0
                      ? 'اكتمل جزء من المسح الحي'
                      : 'استجابت مناطق المسح الحي',
                ),
                subtitle: Text(
                  '${amount(c.good)} مكتملة أولًا · ${amount(c.rescued)} مستعادة · ${amount(c.failed)} متعثرة'
                  '${c.liveStamp.isEmpty ? '' : '\nتاريخ المصدر الحي ${c.liveStamp.split('T').first}'}',
                ),
              ),
              if (c.notTried > 0)
                Text('${amount(c.notTried)} دفعة لم تُجرّب بعد.'),
              for (final source in Provider.values)
                if (c.batches.any((b) => b.provider == source))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(source.label),
                    subtitle: Text(
                      '${amount(c.batches.where((b) => b.provider == source && b.state == BatchState.complete).length)} مكتملة · '
                      '${amount(c.batches.where((b) => b.provider == source && b.state == BatchState.failed).length)} متعثرة · '
                      '${amount(c.batches.where((b) => b.provider == source && b.state == BatchState.pending).length)} لم تُجرّب',
                    ),
                    trailing: source == Provider.osmSnapshot
                        ? null
                        : const Icon(Icons.map_outlined),
                    onTap: source == Provider.osmSnapshot
                        ? null
                        : () => _coverageMap(source),
                  ),
              for (final m in c.messages) Text('• $m'),
              const SizedBox(height: 5),
              const Text(
                'تصف هذه الأرقام السجلات التي وصلت من المصادر. تغيب المنشآت الناقصة من المصدر عن الحصر.',
                style: TextStyle(color: muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Heading(
                'تدقيق العبارات',
                subtitle: 'تُراجع المطابقات الإملائية المحتملة قبل الاعتماد.',
              ),
              if (result.audit.isEmpty)
                const Text('درست الفئات دون عبارات إضافية.'),
              for (final a in result.audit)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.manage_search_outlined,
                    color: moss,
                  ),
                  title: Text(a.term),
                  subtitle: Text(
                    '${amount(a.exact)} مطابق · ${amount(a.alias)} مرادف · ${amount(a.typo)} إملائي',
                  ),
                  onTap: a.total == 0
                      ? null
                      : () => setState(() {
                          search.text = a.term;
                          sector = null;
                          provider = null;
                          reviewOnly = false;
                          showClosed = true;
                          tab = 0;
                        }),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class VenueDetails extends StatelessWidget {
  const VenueDetails(this.venue, this.result, {super.key});
  final Venue venue;
  final Result result;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('بطاقة المنشأة'),
      actions: [
        IconButton(
          tooltip: 'عرض المنشأة في Google Maps',
          icon: const Icon(Icons.open_in_new),
          onPressed: () => showInGoogleMaps(context, point: venue.point),
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 5, 16, 22),
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(sectorIcon(venue.sector), color: moss, size: 28),
                const SizedBox(height: 8),
                Heading(venue.name, subtitle: venue.sector.label),
                Text(coordinate(venue.point), textDirection: TextDirection.ltr),
                if (venue.closed) const Text('مغلقة بحسب المصادر المتوفرة'),
                if (venue.possibleClosure)
                  const Text(
                    'توجد إشارة إغلاق في أحد المصادر. تحقّق من الحالة.',
                  ),
                if (venue.evidence.any((e) => e.inferredSector))
                  const Text('استُنتج تصنيف أحد السجلات من الاسم.'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final t in result.terms)
                      if (result.matches[venue.id]?[t.key] case final level?)
                        Chip(label: Text('${t.original} · ${level.label}')),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Heading('بيانات النشاط'),
                for (final e in fields.entries)
                  if (e.key != 'phone' &&
                      (venue.values(e.key).isNotEmpty ||
                          const {
                            'address',
                            'website',
                            'hours',
                            'rating',
                            'reviews',
                          }.contains(e.key)))
                    _field(e.key, e.value),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Heading('المصادر الأصلية'),
                for (final item in venue.evidence)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.link, color: moss),
                    title: Text(item.provider.label),
                    subtitle: Text(
                      [
                        item.source,
                        item.category,
                        item.id,
                      ].where((s) => s.isNotEmpty).join(' · '),
                    ),
                    trailing: item.ref.isEmpty
                        ? null
                        : const Icon(Icons.open_in_new, size: 18),
                    onTap: item.ref.startsWith('https://')
                        ? () => openLink(item.ref)
                        : null,
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _field(String key, String title) {
    final vals = venue.values(key);
    final icon = switch (key) {
      'phone' => Icons.phone_outlined,
      'website' => Icons.language,
      'email' => Icons.email_outlined,
      'hours' => Icons.schedule_rounded,
      'address' => Icons.location_on_outlined,
      'rating' || 'reviews' => Icons.star_border_rounded,
      _ => Icons.info_outline,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: moss),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (vals.isEmpty)
                  const Text(
                    'غير متاح من المصادر',
                    style: TextStyle(color: muted),
                  ),
                for (final v in vals)
                  if (const {'website', 'email'}.contains(key) && v.isNotEmpty)
                    InkWell(
                      onTap: () {
                        final link = switch (key) {
                          'phone' =>
                            'tel:${v.replaceAll(RegExp(r'[^+0-9]'), '')}',
                          'email' => 'mailto:$v',
                          _ => v,
                        };
                        openLink(link);
                      },
                      child: Text(
                        v,
                        style: const TextStyle(color: moss),
                        textDirection: TextDirection.ltr,
                      ),
                    )
                  else
                    Text(v),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CoverageMap extends StatefulWidget {
  const _CoverageMap(this.result, this.initial);
  final Result result;
  final Provider initial;

  @override
  State<_CoverageMap> createState() => _CoverageMapState();
}

class _CoverageMapState extends State<_CoverageMap> {
  late Provider provider = widget.initial;
  static const colors = {
    BatchState.complete: moss,
    BatchState.failed: Color(0xffb43c36),
    BatchState.pending: Color(0xff80663a),
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('خريطة تغطية المسح')),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                DropdownButtonFormField<Provider>(
                  initialValue: provider,
                  decoration: const InputDecoration(labelText: 'طريقة المسح'),
                  items: [
                    for (final item in {
                      for (final batch in widget.result.coverage.batches)
                        if (batch.box != null) batch.provider,
                    })
                      DropdownMenuItem(value: item, child: Text(item.label)),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => provider = value);
                  },
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  children: [
                    for (final (state, label) in [
                      (BatchState.complete, 'مكتمل'),
                      (BatchState.failed, 'متعثر'),
                      (BatchState.pending, 'لم يُجرّب'),
                    ])
                      Text(label, style: TextStyle(color: colors[state])),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: AreaMap(
              scope: widget.result.scope,
              coverage: [
                for (final batch in widget.result.coverage.batches)
                  if (batch.provider == provider &&
                      batch.box != null &&
                      colors.containsKey(batch.state))
                    (box: batch.box!, color: colors[batch.state]!),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
