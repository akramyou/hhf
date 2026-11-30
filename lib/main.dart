import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'competitors/google.dart';
import 'competitors/local.dart';
import 'competitors/maps.dart';
import 'competitors/matching.dart';
import 'competitors/network_status.dart';
import 'competitors/results.dart';
import 'competitors/scan.dart';
import 'competitors/sources.dart';
import 'competitors/venue.dart';
import 'src/area_directory.dart';
import 'src/area_explorer.dart';
import 'src/model.dart';
import 'src/style.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar_SA');
  LicenseRegistry.addLicense(() async* {
    for (final (name, path) in [
      ('Tajawal', 'assets/fonts/OFL.txt'),
      ('OpenStreetMap', 'assets/osm/NOTICE.md'),
      ('Overture Maps', 'assets/places/NOTICE.md'),
      ('دليل الأحياء', 'assets/areas/NOTICE.md'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        name,
      ], await rootBundle.loadString(path));
    }
  });
  runApp(const Namaa());
}

class Namaa extends StatelessWidget {
  const Namaa({super.key, this.network, this.data, this.history});
  final Stream<NetworkStatus>? network;
  final DataSource? data;
  final History? history;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'نماء',
    debugShowCheckedModeBanner: false,
    theme: theme(),
    locale: const Locale('ar', 'SA'),
    supportedLocales: const [Locale('ar', 'SA')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: _Workspace(network: network, data: data, history: history),
  );
}

class _Workspace extends StatefulWidget {
  const _Workspace({this.network, this.data, this.history});
  final Stream<NetworkStatus>? network;
  final DataSource? data;
  final History? history;
  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  late final data = widget.data ?? DataSource();
  late final history = widget.history ?? History();
  late final directory = AreaDirectory.load();
  final form = GlobalKey<_ScanFormState>();
  final buildings = <String, int>{};
  late Future<
    List<({DateTime time, String name, int complete, int failed, int pending})>
  >
  pending;

  Future<void> _loadBuildings() async {
    try {
      final counts = await history.loadBuildings();
      if (mounted) setState(() => buildings.addAll(counts));
    } catch (_) {
      // The scan can still run when a local cache cannot be read.
    }
  }

  void _useDistrict(District district) {
    form.currentState?.useDistrict(district);
    setState(() => page = 0);
  }

  Future<void> _countBuildings(District district) async {
    final count = await data.buildingCount(district);
    if (!mounted) return;
    final updated = {...buildings, district.key: count};
    await history.storeBuildings(updated);
    if (mounted) setState(() => buildings[district.key] = count);
  }

  StreamSubscription<NetworkStatus>? subscription;
  NetworkStatus? status;
  bool? service;
  bool probing = false;
  int page = 0;
  bool explorerOpened = false;

  void _selectPage(int index) => setState(() {
    page = index;
    if (index == 3) explorerOpened = true;
  });
  late Future<List<({String path, String name, DateTime date, int count})>>
  saved;

  @override
  void initState() {
    super.initState();
    saved = history.entries();
    pending = history.unfinished();
    unawaited(_loadBuildings());
    subscription = (widget.network ?? NetworkStatus.watch()).listen(
      (value) {
        if (mounted) {
          setState(() {
            status = value;
            service = null;
          });
        }
      },
      onError: (Object _) {
        if (mounted) setState(() => status = null);
      },
    );
  }

  @override
  void dispose() {
    subscription?.cancel();
    if (widget.data == null) data.client.close();
    super.dispose();
  }

  Future<void> _probe() async {
    setState(() => probing = true);
    bool result;
    try {
      result = await data.checkServer();
    } catch (_) {
      result = false;
    }
    if (mounted) {
      setState(() {
        service = result;
        probing = false;
      });
    }
  }

  Future<void> _start(
    ScanScope scope,
    List<SearchTerm> terms,
    Set<Sector> sectors,
    Set<Provider> providers,
    bool showGoogle,
    ScanPreferences preferences,
  ) async {
    if (providers.isEmpty) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => GoogleSearches(scope, terms, sectors),
        ),
      );
      return;
    }
    await _openRun(
      ScanJob(scope, terms, sectors, providers, preferences: preferences),
      showGoogle,
    );
  }

  Future<void> _openRun(ScanJob job, [bool showGoogle = false]) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _Run(
          data: data,
          history: history,
          job: job,
          showGoogle: showGoogle,
        ),
      ),
    );
    _refreshHistory();
  }

  void _refreshHistory() {
    if (mounted) {
      setState(() {
        saved = history.entries();
        pending = history.unfinished();
      });
    }
  }

  Future<void> _resume(DateTime time) async {
    try {
      final job = await history.loadJob(time);
      if (mounted) await _openRun(job, true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّر استئناف الدراسة المحفوظة.')),
        );
      }
    }
  }

  Future<void> _removeVenue(Result result, Venue venue) async {
    try {
      final job = await history.loadJob(result.time);
      job.excluded.addAll(venue.evidence.map((entry) => entry.key));
      await history.storeJob(job);
    } on FileSystemException {
      // Completed studies have no pending batch file.
    }
    await history.store(result.without(venue));
  }

  Future<void> _open(String path) async {
    try {
      final result = await history.load(path);
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => Results(
              result,
              savingState: 'محفوظ على الجهاز',
              onRemove: (updated, venue) => _removeVenue(updated, venue),
            ),
          ),
        );
        _refreshHistory();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّر فتح الدراسة المحفوظة')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: forest,
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.radar_rounded,
              color: Colors.white,
              size: 23,
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            'نماء',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 27),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'حالة الاتصال',
          icon: Icon(
            status?.icon ?? Icons.network_check,
            color: status?.validated == true ? moss : muted,
          ),
          onPressed: () => _selectPage(2),
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: IndexedStack(
        index: page,
        children: [
          ScanForm(
            key: form,
            data: data,
            directory: directory,
            status: status,
            onRun: _start,
          ),
          _history(),
          _sources(),
          if (explorerOpened)
            AreaExplorer(
              directory: directory,
              onDistrict: _useDistrict,
              buildings: buildings,
              onCountBuildings: _countBuildings,
            )
          else
            const SizedBox.shrink(),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: page,
      onDestinationSelected: _selectPage,
      destinations: const [
        NavigationDestination(icon: Icon(Icons.radar), label: 'مسح المنافسين'),
        NavigationDestination(icon: Icon(Icons.history), label: 'السجل'),
        NavigationDestination(
          icon: Icon(Icons.wifi_tethering),
          label: 'الاتصال',
        ),
        NavigationDestination(
          icon: Icon(Icons.explore_outlined),
          label: 'الأحياء',
        ),
      ],
    ),
  );

  Widget _history() => FutureBuilder(
    future: saved,
    builder: (context, snapshot) {
      final records = snapshot.data ?? [];
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Heading(
            'الدراسات المحفوظة',
            subtitle: 'أعد فتح السجلات والخرائط وأعد تصديرها من الجهاز.',
          ),
          const SizedBox(height: 10),
          FutureBuilder(
            future: pending,
            builder: (context, snapshot) {
              final jobs = snapshot.data ?? [];
              return Column(
                children: [
                  for (final job in jobs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Panel(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: const Icon(
                            Icons.pending_actions,
                            color: moss,
                          ),
                          title: Text(job.name),
                          subtitle: Text(
                            '${amount(job.complete)} مكتمل · ${amount(job.failed)} متعثر · ${amount(job.pending)} لم يُجرّب',
                          ),
                          trailing: const Icon(Icons.play_arrow),
                          onTap: () => _resume(job.time),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          if (snapshot.connectionState == ConnectionState.waiting)
            const LinearProgressIndicator(),
          if (snapshot.hasError)
            const Panel(child: Text('تعذّر قراءة سجل الدراسات.')),
          if (snapshot.hasData && records.isEmpty)
            const Panel(child: Text('تُحفظ نتيجة كل مسح هنا تلقائيًا.')),
          for (final record in records)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Panel(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.folder_open_outlined, color: moss),
                  title: Text(record.name),
                  subtitle: Text(
                    '${simpleDate(record.date)} · ${amount(record.count)} منشأة',
                  ),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => _open(record.path),
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _sources() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const Heading('الاتصال ومصادر البحث'),
      const SizedBox(height: 12),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(status?.icon ?? Icons.network_check, color: moss),
              title: Text(status?.label ?? 'حالة الشبكة قيد التحقق'),
              subtitle: Text(
                status == null
                    ? 'انتظار حالة أندرويد'
                    : status!.validated
                    ? 'الإنترنت متصل بحسب أندرويد'
                    : status!.available
                    ? 'الشبكة متاحة. لم يتحقق أندرويد من الإنترنت.'
                    : 'استخدم الإحداثيات مع مصادر البيانات المرفقة بالهاتف.',
              ),
            ),
            const Divider(color: stroke),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                service == true
                    ? Icons.cloud_done_outlined
                    : service == false
                    ? Icons.cloud_off_outlined
                    : Icons.cloud_outlined,
                color: moss,
              ),
              title: const Text('خادم حدود الأحياء'),
              subtitle: Text(
                probing
                    ? 'جارٍ الاتصال…'
                    : service == true
                    ? 'متصل · أعاد استجابة صحيحة'
                    : service == false
                    ? 'تعذّر الاتصال بالمصدر'
                    : 'لم يُختبر بعد',
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: probing ? null : _probe,
              icon: const Icon(Icons.refresh),
              label: const Text('فحص اتصال المصدر'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Panel(
        child: Column(
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.cloud_sync_outlined, color: moss),
              title: Text('المسح الحي'),
              subtitle: Text(
                'يظهر اتصال كل محاولة في تقرير التغطية بعد الاستعلام.',
              ),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.storage_outlined, color: moss),
              title: Text('المرحلة الأولى · لقطة OpenStreetMap'),
              subtitle: Text(
                'مرفقة على الجهاز، وتُدمج مع الاستجابة الحية عند توفرها.',
              ),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.layers_outlined, color: moss),
              title: Text('المرحلة الثانية · Overture Places'),
              subtitle: Text('لقطة GeoParquet مرفقة، تُقرأ بحسب حدود الدراسة.'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.science_outlined, color: moss),
              title: const Text('معاينة أوضاع Google Maps'),
              subtitle: const Text(
                'اختبار عرض الأسماء والعناوين والتفاصيل ببيانات محلية',
              ),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const GoogleTrial()),
              ),
            ),
            TextButton(
              onPressed: () =>
                  showLicensePage(context: context, applicationName: 'نماء'),
              child: const Text('تراخيص البيانات والخطوط'),
            ),
          ],
        ),
      ),
    ],
  );
}

enum ScopeInput { district, branch, point, draw }

class ScanForm extends StatefulWidget {
  const ScanForm({
    super.key,
    required this.data,
    required this.status,
    required this.directory,
    required this.onRun,
  });
  final DataSource data;
  final NetworkStatus? status;
  final Future<AreaDirectory> directory;
  final void Function(
    ScanScope,
    List<SearchTerm>,
    Set<Sector>,
    Set<Provider>,
    bool,
    ScanPreferences,
  )
  onRun;
  @override
  State<ScanForm> createState() => _ScanFormState();
}

class _ScanFormState extends State<ScanForm> {
  ScopeInput mode = ScopeInput.district;
  final providers = Provider.values.toSet();
  bool showGoogle = false;
  bool fuzzy = true, merge = true, reviewGeneral = true;
  ScanScope? drawn;
  District? district;
  PrimeBranch? branch;
  final radiusField = TextEditingController(text: '1000');

  void useDistrict(District selected) {
    setState(() {
      district = selected;
      mode = ScopeInput.district;
      note = null;
    });
  }

  final words = TextEditingController(),
      latitude = TextEditingController(),
      longitude = TextEditingController();
  final sectors = {...Sector.foodRetail};
  String? note;
  bool fullDistrict = false, busy = false;

  @override
  void dispose() {
    words.dispose();
    latitude.dispose();
    longitude.dispose();
    radiusField.dispose();
    super.dispose();
  }

  Future<T?> _pick<T>(String title, Map<T, String> options) =>
      showModalBottomSheet<T>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => Choices<T>(title, options),
      );

  Future<void> _selectDistrict() async {
    final result = await Navigator.of(context).push<District>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('دليل الأحياء')),
          body: AreaExplorer(
            directory: widget.directory,
            buildings: const {},
            rank: false,
            onDistrict: (value) => Navigator.pop(context, value),
          ),
        ),
      ),
    );
    if (result != null && mounted) useDistrict(result);
  }

  Future<void> _selectBranch() async {
    final result = await Navigator.of(context).push<PrimeBranch>(
      MaterialPageRoute(builder: (_) => BranchPicker(widget.directory)),
    );
    if (result == null || !mounted) return;
    setState(() {
      branch = result;
      latitude.text = result.point?.latitude.toString() ?? '';
      longitude.text = result.point?.longitude.toString() ?? '';
    });
  }

  LatLng? _inputPoint() {
    final lat = number(latitude.text), lon = number(longitude.text);
    if (lat == null || lon == null) return null;
    final point = LatLng(lat, lon);
    return inSaudi(point) ? point : null;
  }

  Future<void> _map() async {
    final point = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('اضغط مطولًا لتحديد الموقع')),
          body: AreaMap(onLongPress: (p) => Navigator.pop(context, p)),
        ),
      ),
    );
    if (point == null || !mounted) return;
    setState(() {
      if (mode != ScopeInput.branch) mode = ScopeInput.point;
      latitude.text = point.latitude.toStringAsFixed(6);
      longitude.text = point.longitude.toStringAsFixed(6);
    });
  }

  Future<void> _launch() async {
    FocusScope.of(context).unfocus();
    final ts = SearchTerm.parse(words.text);
    final selected = Set<Sector>.of(sectors);
    if (ts.length > 60 || ts.any((t) => t.key.length > 75)) {
      setState(
        () => note = 'الحد ٦٠ عبارة، ولكل عبارة ٧٥ حرفًا بعد إزالة الفواصل.',
      );
      return;
    }
    if (ts.isEmpty && selected.isEmpty) selected.addAll(Sector.all);
    if (providers.isEmpty && !showGoogle) {
      setState(() => note = 'اختر طريقة مسح واحدة على الأقل.');
      return;
    }
    final selectedProviders = Set<Provider>.of(providers);
    final preferences = ScanPreferences(
      fuzzy: fuzzy,
      merge: merge,
      reviewGeneral: reviewGeneral,
    );
    setState(() {
      busy = true;
      note = null;
    });
    try {
      if (mode == ScopeInput.draw) {
        final selectedArea = drawn;
        if (selectedArea == null) {
          throw const SourceFailure('ارسم النطاق أولًا.');
        }
        widget.onRun(
          selectedArea,
          ts,
          selected,
          selectedProviders,
          showGoogle,
          preferences,
        );
        return;
      }
      var chosen = district;
      LatLng? point;
      if (mode == ScopeInput.point || mode == ScopeInput.branch) {
        if (mode == ScopeInput.branch && branch == null) {
          throw const SourceFailure('اختر فرعًا لبدء المسح.');
        }
        point = _inputPoint();
        if (point == null) {
          throw const SourceFailure(
            'اكتب خط العرض والطول بالصيغة العشرية داخل نطاق السعودية.',
          );
        }
        if (fullDistrict) {
          final matches = await widget.data.districtsAt(point);
          if (!mounted) return;
          if (matches.isEmpty) {
            throw const SourceFailure(
              'لم يُعثر على حي منشور لهذه الإحداثيات. جرّب نصف القطر.',
            );
          }
          chosen = matches.length == 1
              ? matches.single
              : await _pick('الأحياء المتقاطعة مع النقطة', {
                  for (final d in matches) d: '${d.name} · ${d.code}',
                });
          if (chosen == null) return;
        } else {
          final radius = number(radiusField.text);
          if (radius == null ||
              !radius.isFinite ||
              radius < 50 ||
              radius > 10000) {
            throw const SourceFailure('اختر نصف قطر من ٥٠ إلى ١٠٬٠٠٠ متر.');
          }
          if (mounted) {
            widget.onRun(
              ScanScope(
                title: mode == ScopeInput.branch
                    ? 'النخبة · ${branch!.title}'
                    : 'محيط ${coordinate(point)}',
                parts: [Shape.circle(point, radius)],
                point: point,
                radius: radius,
              ),
              ts,
              selected,
              selectedProviders,
              showGoogle,
              preferences,
            );
          }
          return;
        }
      }
      if (chosen == null) {
        throw const SourceFailure('اختر الحي الذي تريد مسحه.');
      }
      final shapes = await widget.data.boundary(chosen);
      if (mounted) {
        widget.onRun(
          ScanScope(
            title: '${chosen.name} · ${chosen.city ?? chosen.governorate}',
            parts: shapes,
            point: point,
            hara: chosen.code,
          ),
          ts,
          selected,
          selectedProviders,
          showGoogle,
          preferences,
        );
      }
    } on SourceFailure catch (e) {
      if (mounted) setState(() => note = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => note = 'تعذر جلب حدود الحي. يمكنك إعادة المحاولة أو استخدام نصف قطر حول الإحداثيات.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _button(
    IconData icon,
    String title,
    String? choice,
    VoidCallback? action,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Panel(
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(icon, color: moss),
        title: Text(choice ?? title),
        subtitle: choice == null ? null : Text(title),
        trailing: const Icon(Icons.expand_more),
        onTap: action,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 5, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(19),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xff103d34), Color(0xff216250)],
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.travel_explore_rounded, color: amber, size: 30),
              const SizedBox(height: 8),
              Text(
                'مسح المنافسين',
                style: Theme.of(context).textTheme.headlineSmall!
                    .copyWith(color: Colors.white),
              ),
              const Text(
                'اختر نطاقًا للبحث ثم راجع المنشآت وتصنيفها ومصادرها.',
                style: TextStyle(color: Color(0xffdbede4)),
              ),
              const SizedBox(height: 7),
              Wrap(
                spacing: 7,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(
                    widget.status?.icon ?? Icons.network_check,
                    color: amber,
                    size: 17,
                  ),
                  Text(
                    widget.status == null
                        ? 'التحقق من الشبكة'
                        : widget.status!.validated
                        ? 'متصل · ${widget.status!.label}'
                        : widget.status!.available
                        ? 'شبكة متاحة · الإنترنت غير مؤكد'
                        : 'غير متصل · بيانات محلية',
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          padding: EdgeInsets.zero,
          child: ExpansionTile(
            leading: const Icon(Icons.layers_outlined, color: moss),
            title: const Text('طرق المسح'),
            subtitle: Text(
              '${amount(providers.length)} محددة${showGoogle ? ' · تحقق Google Maps' : ''}',
            ),
            children: [
              for (final (provider, icon, title, subtitle) in [
                (
                  Provider.overture,
                  Icons.layers_outlined,
                  'Overture',
                  'بيانات GeoParquet مرفقة حسب نطاق الخريطة',
                ),
                (
                  Provider.osmSnapshot,
                  Icons.storage_outlined,
                  'OpenStreetMap المحلي',
                  'بيانات مرفقة تعمل دون شبكة',
                ),
                (
                  Provider.osmLive,
                  Icons.cloud_sync_outlined,
                  'Overpass',
                  'استعلام OpenStreetMap عبر الإنترنت',
                ),
              ])
                CheckboxListTile(
                  secondary: Icon(icon, color: moss),
                  title: Text(title),
                  subtitle: Text(subtitle),
                  value: providers.contains(provider),
                  onChanged: busy
                      ? null
                      : (enabled) => setState(() {
                          if (enabled == true) {
                            providers.add(provider);
                          } else {
                            providers.remove(provider);
                          }
                        }),
                ),
              SwitchListTile(
                secondary: const Icon(Icons.open_in_new, color: moss),
                title: const Text('التحقق في Google Maps'),
                subtitle: const Text('فتح الخرائط للمراجعة المباشرة'),
                value: showGoogle,
                onChanged: busy
                    ? null
                    : (value) => setState(() => showGoogle = value),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'اختيار موقع المسح',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final option in [
              (ScopeInput.district, Icons.map_outlined, 'حي كامل'),
              (ScopeInput.point, Icons.my_location, 'إحداثيات'),
              (ScopeInput.branch, Icons.storefront_outlined, 'فرع النخبة'),
              (ScopeInput.draw, Icons.draw_outlined, 'ارسم نطاقًا'),
            ])
              ChoiceChip(
                avatar: Icon(option.$2, size: 17),
                label: Text(option.$3),
                selected: mode == option.$1,
                onSelected: busy
                    ? null
                    : (_) => setState(() {
                        if (mode == ScopeInput.branch ||
                            option.$1 == ScopeInput.branch) {
                          final point = option.$1 == ScopeInput.branch
                              ? branch?.point
                              : null;
                          latitude.text = point?.latitude.toString() ?? '';
                          longitude.text = point?.longitude.toString() ?? '';
                        }
                        mode = option.$1;
                        note = null;
                      }),
              ),
          ],
        ),
        const SizedBox(height: 9),
        if (mode == ScopeInput.district) ...[
          _button(
            Icons.location_on_outlined,
            'اختر حيًا من الدليل',
            district == null
                ? null
                : '${district!.name} · ${district!.context}',
            busy ? null : _selectDistrict,
          ),
          if (district != null)
            TextButton.icon(
              onPressed: () =>
                  showInGoogleMaps(context, query: district!.mapQuery),
              icon: const Icon(Icons.open_in_new),
              label: const Text('عرض الحي في Google Maps'),
            ),
        ] else if (mode == ScopeInput.draw) ...[
          _button(
            Icons.draw_outlined,
            'ارسم مضلعًا على الخريطة',
            drawn?.title,
            busy
                ? null
                : () async {
                    final scope = await Navigator.of(context).push<ScanScope>(
                      MaterialPageRoute(builder: (_) => const DrawArea()),
                    );
                    if (scope != null && mounted) setState(() => drawn = scope);
                  },
          ),
        ] else ...[
          if (mode == ScopeInput.branch)
            _button(
              Icons.storefront_outlined,
              'اختر فرع النخبة',
              branch?.title,
              busy ? null : _selectBranch,
            ),
          if (mode == ScopeInput.branch && branch?.verification != null)
            Text(branch!.verification!, style: const TextStyle(color: muted)),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: latitude,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'خط العرض',
                    hintText: '24.75264',
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: TextField(
                  controller: longitude,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'خط الطول',
                    hintText: '46.58508',
                  ),
                ),
              ),
            ],
          ),
          TextButton.icon(
            onPressed: busy ? null : _map,
            icon: const Icon(Icons.map_outlined),
            label: const Text('حدد الموقع على الخريطة'),
          ),
          SwitchListTile(
            title: const Text('امسح كامل الحي الذي تقع فيه النقطة'),
            value: fullDistrict,
            onChanged: busy ? null : (v) => setState(() => fullDistrict = v),
          ),
          if (!fullDistrict) ...[
            TextField(
              controller: radiusField,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'نصف قطر المسح بالمتر',
                prefixIcon: Icon(Icons.radar_outlined),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final value in [500, 1000, 1500, 3000])
                  ActionChip(
                    label: Text('${amount(value)} م'),
                    onPressed: busy
                        ? null
                        : () => radiusField.text = value.toString(),
                  ),
              ],
            ),
          ],
          TextButton.icon(
            onPressed: () {
              final point = _inputPoint(), selected = branch;
              if (point != null ||
                  (mode == ScopeInput.branch && selected != null)) {
                showInGoogleMaps(
                  context,
                  point: point,
                  query: selected?.mapQuery,
                );
              } else {
                setState(() => note = 'حدد موقعًا لعرضه في Google Maps.');
              }
            },
            icon: const Icon(Icons.open_in_new),
            label: const Text('عرض الموقع في Google Maps'),
          ),
        ],
        const SizedBox(height: 9),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Heading('فئات المنافسة'),
              const SizedBox(height: 5),
              Wrap(
                spacing: 7,
                runSpacing: 3,
                children: [
                  FilterChip(
                    label: const Text('كل الفئات'),
                    avatar: const Icon(Icons.checklist, size: 17),
                    selected: sectors.length == Sector.all.length,
                    onSelected: busy
                        ? null
                        : (all) => setState(() {
                            sectors.clear();
                            if (all) sectors.addAll(Sector.all);
                          }),
                  ),
                  for (final s in Sector.all)
                    FilterChip(
                      label: Text(s.label),
                      avatar: Icon(sectorIcon(s), size: 17),
                      selected: sectors.contains(s),
                      onSelected: busy
                          ? null
                          : (selected) => setState(() {
                              if (selected) {
                                sectors.add(s);
                              } else {
                                sectors.remove(s);
                              }
                            }),
                    ),
                ],
              ),
              const SizedBox(height: 9),
              TextField(
                controller: words,
                minLines: 2,
                maxLines: 4,
                maxLength: 1500,
                decoration: const InputDecoration(
                  labelText: 'أسماء أو عبارات إضافية',
                  prefixIcon: Icon(Icons.manage_search),
                  hintText: 'بنده، السوبر ماركت، العثيم',
                ),
              ),
              const Text(
                'افصل العبارات بفاصلة أو سطر. يُراجع البحث اختلاف المسافات والتهجئة.',
                style: TextStyle(color: muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Panel(
          padding: EdgeInsets.zero,
          child: ExpansionTile(
            leading: const Icon(Icons.tune, color: moss),
            title: const Text('خيارات المطابقة'),
            children: [
              SwitchListTile(
                title: const Text('المطابقة الإملائية المرنة'),
                value: fuzzy,
                onChanged: busy ? null : (v) => setState(() => fuzzy = v),
              ),
              SwitchListTile(
                title: const Text('دمج النشاط بين المصادر'),
                value: merge,
                onChanged: busy ? null : (v) => setState(() => merge = v),
              ),
              SwitchListTile(
                title: const Text('إظهار الأنشطة الغذائية العامة للمراجعة'),
                value: reviewGeneral,
                onChanged: busy
                    ? null
                    : (v) => setState(() => reviewGeneral = v),
              ),
            ],
          ),
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              note!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (busy) const LinearProgressIndicator(),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: busy ? null : _launch,
          icon: const Icon(Icons.radar_rounded),
          label: const Text('ابدأ مسح المنافسين'),
        ),
      ],
    );
  }
}

class Choices<T> extends StatefulWidget {
  const Choices(this.title, this.options, {super.key});
  final String title;
  final Map<T, String> options;
  @override
  State<Choices<T>> createState() => _ChoicesState<T>();
}

class _ChoicesState<T> extends State<Choices<T>> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final rows =
        widget.options.entries
            .where((r) => compact(r.value).contains(compact(query)))
            .toList()
          ..sort((a, b) => a.value.compareTo(b.value));
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: .80,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading(widget.title),
              const SizedBox(height: 8),
              TextField(
                onChanged: (v) => setState(() => query = v),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'ابحث بالاسم أو الرمز',
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) => ListTile(
                    title: Text(rows[i].value),
                    onTap: () => Navigator.pop<T>(context, rows[i].key),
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

class _Run extends StatefulWidget {
  const _Run({
    required this.data,
    required this.history,
    required this.job,
    required this.showGoogle,
  });
  final DataSource data;
  final History history;
  final ScanJob job;
  final bool showGoogle;

  @override
  State<_Run> createState() => _RunState();
}

class _RunState extends State<_Run> {
  String message = 'تهيئة مسح المنافسين…';
  String saved = '';
  int completed = 0, total = 0;
  bool paused = false;
  late Future<Result> task;

  @override
  void initState() {
    super.initState();
    task = _start();
  }

  Future<Result> _start() async {
    final result = await ScanEngine(widget.data).resume(
      widget.job,
      checkpoint: widget.history.storeJob,
      cancelled: () => paused || !mounted,
      progress: (m, i, n) {
        if (mounted) {
          setState(() {
            message = m;
            completed = i;
            total = n;
          });
        }
      },
    );
    try {
      await widget.history.store(result);
      if (widget.job.incomplete) {
        saved = 'مسح جزئي · قابل للاستئناف من السجل';
      } else {
        await widget.history.removeJob(widget.job.time);
        saved = 'محفوظ على الجهاز';
      }
    } catch (_) {
      saved = 'حُفظت الدفعات. تعذر إنشاء العرض في السجل.';
    }
    return result;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: task,
    builder: (context, state) {
      final data = state.data;
      if (state.connectionState == ConnectionState.done && data != null) {
        return Results(
          data,
          savingState: saved,
          showGoogle: widget.showGoogle,
          onResume: widget.job.incomplete
              ? () => setState(() {
                  paused = false;
                  task = _start();
                })
              : null,
          onRemove: (updated, venue) async {
            widget.job.excluded.addAll(venue.evidence.map((row) => row.key));
            if (widget.job.incomplete) {
              await widget.history.storeJob(widget.job);
            }
            await widget.history.store(updated.without(venue));
          },
        );
      }
      return PopScope(
        canPop: state.hasError,
        child: Scaffold(
          appBar: AppBar(title: const Text('مسح المنافسين')),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Panel(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.radar_outlined, color: moss, size: 32),
                    const SizedBox(height: 6),
                    Heading(
                      widget.job.scope.title,
                      subtitle: state.hasError ? 'تعذر إكمال المسح' : message,
                    ),
                    if (total > 0)
                      Text('${amount(completed)} من ${amount(total)} دفعة'),
                    const SizedBox(height: 10),
                    if (state.hasError)
                      FilledButton(
                        onPressed: () => setState(() {
                          paused = false;
                          task = _start();
                        }),
                        child: const Text('إعادة المحاولة'),
                      )
                    else ...[
                      LinearProgressIndicator(
                        value: total == 0 ? null : completed / total,
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: paused
                            ? null
                            : () => setState(() => paused = true),
                        icon: const Icon(Icons.pause),
                        label: Text(
                          paused ? 'حفظ الدفعة الحالية…' : 'حفظ وإيقاف مؤقت',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
