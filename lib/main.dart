import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';

import 'src/analysis.dart';
import 'src/explore.dart';
import 'src/map_view.dart';
import 'src/model.dart';
import 'src/report.dart';
import 'src/services.dart';
import 'src/storage.dart';
import 'src/style.dart';
import 'src/workbook.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar_SA');
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Tajawal',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'OpenStreetMap',
    ], await rootBundle.loadString('assets/osm/NOTICE.md'));
  });
  runApp(const Namaa());
}

class Namaa extends StatelessWidget {
  const Namaa({super.key, this.storage = const LocalStorage()});
  final LocalStorage storage;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'نماء',
    debugShowCheckedModeBanner: false,
    theme: theme(),
    locale: const Locale('ar', 'SA'),
    supportedLocales: const [Locale('ar', 'SA')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Workspace(storage: storage),
  );
}

class Workspace extends StatefulWidget {
  const Workspace({super.key, required this.storage});
  final LocalStorage storage;
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  LocalStorage get storage => widget.storage;
  final geo = GeoServices();
  Workbook book = const Workbook();
  List<Map<String, dynamic>> saved = [];
  Set<String> comparing = {};
  bool reading = true;
  int page = 0;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final localBook = await storage.workbook();
      final localSaved = await storage.saved();
      if (mounted) {
        setState(() {
          book = localBook;
          saved = localSaved;
        });
      }
    } catch (_) {
      _message('تعذر فتح بعض البيانات المحلية.');
    } finally {
      if (mounted) setState(() => reading = false);
    }
  }

  void _message(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _import() async {
    setState(() => reading = true);
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
      );
      final file = result.firstOrNull;
      if (file == null) return;
      final buffer = BytesBuilder(copy: false);
      await for (final chunk in file.readAsByteStream()) {
        if (buffer.length + chunk.length > 20 * 1024 * 1024) {
          throw const FormatException('الحد الأقصى لحجم الملف ٢٠ ميغابايت.');
        }
        buffer.add(chunk);
      }
      final next = await storage.import(buffer.takeBytes());
      if (mounted) setState(() => book = next);
      _message('استُورد الماستر وحُفظ على هذا الجهاز.');
    } on FormatException catch (e) {
      _message(e.message);
    } catch (_) {
      _message('تعذرت قراءة الملف. اختر نسخة Excel سليمة من الماستر.');
    } finally {
      if (mounted) setState(() => reading = false);
    }
  }

  Future<void> _save(Map<String, dynamic> study) async {
    final list = [study, ...saved.where((s) => s['id'] != study['id'])];
    await storage.save(list);
    if (mounted) setState(() => saved = list);
  }

  void _run(
    Scope scope,
    List<String> terms,
    Weights weights,
    bool live,
    bool travel,
    bool drive,
  ) {
    final navigator = Navigator.of(context);
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => _StudyRoute(
          scope: scope,
          engine: StudyEngine(geo),
          book: book,
          words: terms,
          weights: weights,
          live: live,
          travel: travel,
          drive: drive,
          save: _save,
          onPoint: (p) => _run(
            Scope(name: 'موقع عند الإحداثيات', point: p, radius: scope.radius),
            terms,
            weights,
            live,
            true,
            drive,
          ),
          onOpportunity: (o) {
            final d = o.district;
            if (d != null) {
              final area = Area(scope.area?.region ?? '', d.name, 'حي');
              _run(
                Scope(name: d.name, area: area, district: d),
                terms,
                weights,
                live,
                false,
                drive,
              );
            } else if (o.point != null) {
              _run(
                Scope(name: o.name, point: o.point, radius: 1500),
                terms,
                weights,
                live,
                true,
                drive,
              );
            }
          },
        ),
      ),
    );
  }

  void _quickMap() {
    final s = Study(
      scope: const Scope(name: 'اختر نقطة على الخريطة'),
      areas: [],
      places: [],
      scan: const Scan([], 0, 0, ''),
      terms: {},
      searched: false,
      notes: [],
      time: DateTime.now(),
      opportunities: [],
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('اختر موقعًا على الخريطة')),
          body: SafeArea(
            child: StudyMap(
              s,
              onPoint: (p) => _run(
                Scope(name: 'موقع على الخريطة', point: p),
                [],
                const Weights(),
                true,
                true,
                true,
              ),
              onOpportunity: (_) {},
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Row(
        children: [
          Container(
            width: 37,
            height: 37,
            decoration: BoxDecoration(
              color: forest,
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.insights_rounded,
              color: Color(0xffdeefe0),
              size: 24,
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            'نماء',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 26),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'مصادر البيانات',
          onPressed: () => setState(() => page = 3),
          icon: const Icon(Icons.layers_outlined),
        ),
        const SizedBox(width: 6),
      ],
    ),
    body: SafeArea(
      top: false,
      child: IndexedStack(
        index: page,
        children: [
          _home(),
          Explore(book: book, geo: geo, run: _run),
          _saved(),
          _data(),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: page,
      onDestinationSelected: (i) => setState(() => page = i),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.space_dashboard_outlined),
          selectedIcon: Icon(Icons.space_dashboard),
          label: 'الرئيسية',
        ),
        NavigationDestination(
          icon: Icon(Icons.explore_outlined),
          selectedIcon: Icon(Icons.explore),
          label: 'استكشف',
        ),
        NavigationDestination(
          icon: Icon(Icons.bookmarks_outlined),
          selectedIcon: Icon(Icons.bookmarks),
          label: 'الدراسات',
        ),
        NavigationDestination(
          icon: Icon(Icons.storage_outlined),
          selectedIcon: Icon(Icons.storage),
          label: 'البيانات',
        ),
      ],
    ),
  );

  Widget _home() => ListView(
    padding: const EdgeInsets.fromLTRB(17, 6, 17, 22),
    children: [
      BrandHero(onStart: () => setState(() => page = 1)),
      const SizedBox(height: 18),
      const Heading('طرق بدء الدراسة'),
      const SizedBox(height: 8),
      Panel(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            _entry(
              Icons.account_tree_outlined,
              'اختر منطقة أو حيًا',
              'من المنطقة والمحافظة إلى أصغر نطاق متاح',
              () => setState(() => page = 1),
            ),
            const Divider(indent: 13, endIndent: 13, height: 1, color: stroke),
            _entry(
              Icons.map_outlined,
              'حدد نقطة على الخريطة',
              'اضغط مطولًا لإجراء دراسة حول الموقع',
              _quickMap,
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      if (book.records == 0)
        Panel(
          color: const Color(0xfff2f8f0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Heading(
                'أضف بياناتك',
                subtitle: 'استورد ملف الماستر الوطني لعرض فروعك ومنافسيك والإحصاءات المتاحة.',
              ),
              const SizedBox(height: 7),
              TextButton.icon(
                onPressed: reading ? null : _import,
                icon: const Icon(Icons.upload_file_outlined),
                label: const Text('استيراد الماستر'),
              ),
            ],
          ),
        )
      else ...[
        const Heading('بياناتك جاهزة'),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Metric(
                'فروع النخبة على الخريطة',
                amount(
                  book.places.where((p) => p.kind == PlaceKind.branch).length,
                ),
                Icons.storefront_outlined,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Metric(
                'سجلات منافسين على الخريطة',
                amount(
                  book.places
                      .where((p) => p.kind == PlaceKind.competitor)
                      .length,
                ),
                Icons.hub_outlined,
              ),
            ),
          ],
        ),
      ],
      if (saved.isNotEmpty) ...[
        const SizedBox(height: 16),
        Heading('آخر دراسة · ${value(saved.first['name'])}'),
        TextButton(
          onPressed: () => setState(() => page = 2),
          child: const Text('الدراسات المحفوظة'),
        ),
      ],
    ],
  );

  Widget _entry(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) => ListTile(
    leading: CircleAvatar(
      backgroundColor: const Color(0xffe4f1e8),
      foregroundColor: forest,
      child: Icon(icon),
    ),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_left),
    onTap: onTap,
  );

  Widget _data() => ListView(
    padding: const EdgeInsets.fromLTRB(17, 8, 17, 24),
    children: [
      const Heading(
        'مصادر البيانات',
        subtitle: 'ملفك محفوظ محليًا. تتصل الدراسة بخدمات الخرائط المفتوحة عند الطلب.',
      ),
      const SizedBox(height: 11),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Heading(
              'الماستر الوطني للتجزئة',
              subtitle: book.records == 0
                  ? 'يمكن استخدام الخريطة والطبقات العامة قبل الاستيراد.'
                  : 'ملف Excel مستورد على هذا الجهاز',
            ),
            const SizedBox(height: 8),
            if (reading) const LinearProgressIndicator(),
            for (final e in book.report.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(child: Text(e.key)),
                    Text(
                      amount(count(e.value)),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 7,
              children: [
                FilledButton.icon(
                  onPressed: reading ? null : _import,
                  icon: const Icon(Icons.upload_file_outlined),
                  label: Text(
                    book.records == 0 ? 'اختر ملف الماستر' : 'استبدل الملف',
                  ),
                ),
                if (book.records > 0)
                  OutlinedButton(
                    onPressed: reading
                        ? null
                        : () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (_) => AlertDialog(
                                title: const Text(
                                  'إزالة نسخة الماستر من الجهاز؟',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: const Text('إلغاء'),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    child: const Text('إزالة'),
                                  ),
                                ],
                              ),
                            );
                            if (confirm != true || !mounted) return;
                            try {
                              await storage.removeWorkbook();
                              if (mounted) {
                                setState(() => book = const Workbook());
                              }
                            } catch (_) {
                              _message('تعذرت إزالة الملف');
                            }
                          },
                    child: const Text('إزالة الملف'),
                  ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      TextButton(
        onPressed: () =>
            showLicensePage(context: context, applicationName: 'نماء'),
        child: const Text('تراخيص الخطوط والبيانات والمكتبات'),
      ),
      Panel(
        padding: const EdgeInsets.all(7),
        child: Column(
          children: [
            _entry(
              Icons.account_balance_outlined,
              'الهيئة العامة للإحصاء',
              'دليل ومضلعات الأحياء وبيانات ٢٠٢٣',
              () => openReference('$arcgis/10'),
            ),
            _entry(
              Icons.public,
              'OpenStreetMap',
              'الخريطة والفئات التجارية والمعالم',
              () => openReference('https://www.openstreetmap.org/copyright'),
            ),
            _entry(
              Icons.route_outlined,
              'Valhalla',
              'مضلعات أزمنة السيارة والمشي',
              () => openReference(
                'https://valhalla.github.io/valhalla/api/isochrone/api-reference/',
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _saved() {
    final selected = saved.where((s) => comparing.contains(s['id'])).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(17, 8, 17, 24),
      children: [
        const Heading(
          'الدراسات المحفوظة',
          subtitle: 'حدد دراستين أو ثلاثًا لمقارنة المؤشرات.',
        ),
        const SizedBox(height: 12),
        if (saved.isEmpty)
          const Panel(child: Text('احفظ تقريرًا من شاشة الدراسة ليظهر هنا.')),
        if (selected.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: FilledButton.icon(
              onPressed: () => _compare(selected),
              icon: const Icon(Icons.compare_arrows),
              label: const Text('قارن الدراسات المحددة'),
            ),
          ),
        for (final s in saved)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Panel(
              padding: const EdgeInsets.all(7),
              child: CheckboxListTile(
                value: comparing.contains(s['id']),
                title: Text(
                  value(s['name']),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${simpleDate(DateTime.parse(value(s['date'])))} · ${value(s['coverage'])}',
                ),
                onChanged: (v) => setState(() {
                  final key = value(s['id']);
                  if (v == true && comparing.length < 3) {
                    comparing.add(key);
                  } else if (v == false) {
                    comparing.remove(key);
                  }
                }),
                secondary: IconButton(
                  tooltip: 'عرض التقرير المحفوظ',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => _compare([s]),
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _compare(List<Map<String, dynamic>> studies) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .85,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(17, 0, 17, 22),
            children: [
              Heading(
                studies.length == 1 ? 'ملخص الدراسة' : 'مقارنة الدراسات',
                subtitle:
                    'قارن نتائج النطاقات المتماثلة وحالة التغطية قبل المفاضلة.',
              ),
              const SizedBox(height: 12),
              for (final s in studies)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Heading(
                          value(s['name']),
                          subtitle: value(s['coverage']),
                        ),
                        if (s['point'] != null)
                          Text(
                            value(s['point']),
                            textDirection: TextDirection.ltr,
                          ),
                        Text(
                          'السكان ${amount(count(s['population']))} · المساكن ${amount(count(s['housing']))}',
                        ),
                        Text(
                          'المنافسون ${amount(count(s['competitors']))} · الفروع الحالية ${amount(count(s['branches']))}',
                        ),
                        Text(
                          'مولّدات الزيارة ${amount(count(s['generators']))} · المواقف ${amount(count(s['parking']))}',
                        ),
                        if (s['breakEven'] != null)
                          Text(
                            'مبيعات التعادل الشهرية · ${amount(count(s['breakEven']))} ر.س',
                          ),
                        if (s['field'] != null)
                          Text(
                            'المعاينة الميدانية · ${amount(count(s['field']))} من ١٠٠ (${amount(count(s['criteria']))} معايير)',
                          ),
                        if (value(s['fieldNote']).isNotEmpty)
                          Text(value(s['fieldNote'])),
                        for (final n in (s['notes'] as List? ?? []))
                          Text('• $n', style: const TextStyle(color: muted)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudyRoute extends StatefulWidget {
  const _StudyRoute({
    required this.scope,
    required this.engine,
    required this.book,
    required this.words,
    required this.weights,
    required this.live,
    required this.travel,
    required this.drive,
    required this.save,
    required this.onPoint,
    required this.onOpportunity,
  });
  final Scope scope;
  final StudyEngine engine;
  final Workbook book;
  final List<String> words;
  final Weights weights;
  final bool live, travel, drive;
  final Future<void> Function(Map<String, dynamic>) save;
  final void Function(LatLng) onPoint;
  final void Function(Opportunity) onOpportunity;
  @override
  State<_StudyRoute> createState() => _StudyRouteState();
}

class _StudyRouteState extends State<_StudyRoute> {
  String status = 'قراءة نطاق الدراسة…';
  late Future<Study> task;
  @override
  void initState() {
    super.initState();
    task = _start();
  }

  Future<Study> _start() => Future<Study>(
    () => widget.engine.run(
      widget.scope,
      widget.book,
      widget.words,
      widget.weights,
      live: widget.live,
      travel: widget.travel,
      drive: widget.drive,
      progress: (v) {
        if (mounted) setState(() => status = v);
      },
    ),
  );
  @override
  Widget build(BuildContext context) => FutureBuilder<Study>(
    future: task,
    builder: (context, snapshot) {
      final data = snapshot.data;
      if (data != null) {
        return ReportScreen(
          data,
          save: widget.save,
          point: widget.onPoint,
          opportunity: widget.onOpportunity,
        );
      }
      return Scaffold(
        appBar: AppBar(title: const Text('دراسة موقع')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(25),
            child: Panel(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Heading(
                    widget.scope.name,
                    subtitle: snapshot.hasError
                        ? 'تعذر إكمال الدراسة. يمكنك إعادة المحاولة.'
                        : status,
                  ),
                  const SizedBox(height: 14),
                  if (snapshot.hasError)
                    FilledButton(
                      onPressed: () => setState(() => task = _start()),
                      child: const Text('إعادة المحاولة'),
                    )
                  else
                    const LinearProgressIndicator(),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
