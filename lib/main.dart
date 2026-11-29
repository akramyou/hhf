import 'dart:async';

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
  StreamSubscription<NetworkStatus>? subscription;
  NetworkStatus? status;
  bool? service;
  bool probing = false;
  int page = 0;
  late Future<List<({String path, String name, DateTime date, int count})>>
  saved;

  @override
  void initState() {
    super.initState();
    saved = history.entries();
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
    bool live,
    SearchMaps maps,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => maps == SearchMaps.google
            ? GoogleSearches(scope, terms, sectors)
            : _Run(
                data: data,
                history: history,
                scope: scope,
                terms: terms,
                sectors: sectors,
                live: live,
                both: maps == SearchMaps.both,
              ),
      ),
    );
    if (mounted) setState(() => saved = history.entries());
  }

  Future<void> _open(String path) async {
    try {
      final result = await history.load(path);
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => Results(result, savingState: 'محفوظ على الجهاز'),
          ),
        );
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
          onPressed: () => setState(() => page = 2),
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: IndexedStack(
        index: page,
        children: [
          ScanForm(data: data, status: status, onRun: _start),
          _history(),
          _sources(),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: page,
      onDestinationSelected: (v) => setState(() => page = v),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.radar), label: 'مسح المنافسين'),
        NavigationDestination(icon: Icon(Icons.history), label: 'السجل'),
        NavigationDestination(
          icon: Icon(Icons.wifi_tethering),
          label: 'الاتصال',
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
                    : 'يمكن استخدام لقطة OpenStreetMap المحلّية بالإحداثيات.',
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
              subtitle: Text('فهرس مستقل يُبحث عبر الإنترنت حسب حدود الدراسة.'),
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

enum ScopeInput { district, point, draw }

class ScanForm extends StatefulWidget {
  const ScanForm({
    super.key,
    required this.data,
    required this.status,
    required this.onRun,
  });
  final DataSource data;
  final NetworkStatus? status;
  final void Function(
    ScanScope,
    List<SearchTerm>,
    Set<Sector>,
    bool,
    SearchMaps,
  )
  onRun;
  @override
  State<ScanForm> createState() => _ScanFormState();
}

class _ScanFormState extends State<ScanForm> {
  ScopeInput mode = ScopeInput.district;
  SearchMaps maps = SearchMaps.open;
  ScanScope? drawn;
  District? district;
  int? region;
  String? city;
  final words = TextEditingController(),
      latitude = TextEditingController(),
      longitude = TextEditingController();
  final sectors = {...Sector.foodRetail};
  String? note;
  bool live = true, fullDistrict = false, busy = false;
  double radius = 1200;

  @override
  void dispose() {
    words.dispose();
    latitude.dispose();
    longitude.dispose();
    super.dispose();
  }

  List<District> get districts => widget.data.catalog[region] ?? [];
  List<District> get filtered => city == null
      ? districts
      : districts.where((x) => x.cityCode == city).toList();

  Future<T?> _pick<T>(String title, Map<T, String> options) =>
      showModalBottomSheet<T>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => Choices<T>(title, options),
      );

  Future<void> _loadRegion(int code) async {
    setState(() {
      busy = true;
      note = null;
      region = code;
      city = null;
      district = null;
    });
    try {
      await widget.data.districts(code);
    } catch (_) {
      if (mounted) {
        setState(
          () => note =
              'تعذّر تنزيل قائمة الأحياء. افحص الاتصال أو استخدم الإحداثيات.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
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
      mode = ScopeInput.point;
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
    if (ts.isEmpty && selected.isEmpty) {
      setState(() => note = 'اختر تصنيفًا أو اكتب عبارة بحث واحدة على الأقل.');
      return;
    }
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
        widget.onRun(selectedArea, ts, selected, live, maps);
        return;
      }
      var chosen = district;
      LatLng? point;
      if (mode == ScopeInput.point) {
        final lat = number(latitude.text), lon = number(longitude.text);
        if (lat == null || lon == null || !inSaudi(LatLng(lat, lon))) {
          throw const SourceFailure(
            'اكتب خط العرض والطول بالصيغة العشرية داخل نطاق السعودية.',
          );
        }
        point = LatLng(lat, lon);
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
          if (mounted) {
            widget.onRun(
              ScanScope(
                title: 'محيط ${coordinate(point)}',
                parts: [Shape.circle(point, radius)],
                point: point,
                radius: radius,
              ),
              ts,
              selected,
              live,
              maps,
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
          live,
          maps,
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
    final list = widget.data.catalog[region] ?? [];
    final cities = {
      for (final d in list)
        if (d.city != null && d.cityCode.isNotEmpty) d.cityCode: d.city!,
    };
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
        DropdownButtonFormField<SearchMaps>(
          initialValue: maps,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'مصدر البحث',
            prefixIcon: Icon(Icons.layers_outlined),
          ),
          items: SearchMaps.values
              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
              .toList(),
          onChanged: busy
              ? null
              : (v) {
                  if (v != null) setState(() => maps = v);
                },
        ),
        const SizedBox(height: 8),
        if (maps != SearchMaps.open)
          const Padding(
            padding: EdgeInsets.only(bottom: 7),
            child: Text(
              'Google Maps يفتح العبارات في خرائط Google. الجمع والحفظ الآليان من المصادر المفتوحة.',
            ),
          ),
        SegmentedButton<ScopeInput>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: ScopeInput.district,
              icon: Icon(Icons.map_outlined),
              label: Text('حي كامل'),
            ),
            ButtonSegment(
              value: ScopeInput.point,
              icon: Icon(Icons.my_location),
              label: Text('إحداثيات'),
            ),
            ButtonSegment(value: ScopeInput.draw, label: Text('ارسم نطاقًا')),
          ],
          selected: {mode},
          onSelectionChanged: busy
              ? null
              : (v) => setState(() {
                  mode = v.single;
                  note = null;
                }),
        ),
        const SizedBox(height: 9),
        if (mode == ScopeInput.district) ...[
          _button(
            Icons.pin_drop_outlined,
            'المنطقة الإدارية',
            regionNames[region],
            busy
                ? null
                : () async {
                    final code = await _pick('المنطقة الإدارية', regionNames);
                    if (code != null && mounted) await _loadRegion(code);
                  },
          ),
          if (cities.isNotEmpty)
            _button(
              Icons.location_city_outlined,
              'المدينة · اختيارية',
              cities[city],
              busy
                  ? null
                  : () async {
                      final selected = await _pick('المدينة', {
                        ...cities,
                        '': 'جميع المدن',
                      });
                      if (selected != null && mounted) {
                        setState(() {
                          city = selected.isEmpty ? null : selected;
                          district = null;
                        });
                      }
                    },
            ),
          if (list.isNotEmpty)
            _button(
              Icons.select_all_outlined,
              'الحي',
              district?.name,
              busy
                  ? null
                  : () async {
                      final selected = await _pick('الحي', {
                        for (final d in filtered)
                          d: '${d.name} · ${d.city ?? d.governorate} · ${d.code}',
                      });
                      if (selected != null && mounted) {
                        setState(() => district = selected);
                      }
                    },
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
            Text('نصف قطر المسح · ${amount(radius.round())} م'),
            Slider(
              value: radius,
              min: 400,
              max: 4000,
              divisions: 18,
              onChanged: busy ? null : (v) => setState(() => radius = v),
            ),
          ],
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
              if (maps != SearchMaps.google)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.cloud_sync_outlined, color: moss),
                  title: const Text('المسح الحي مع إعادة المحاولة'),
                  subtitle: const Text(
                    'طبقة استكمال Overture تُفحص عبر الإنترنت بصورة مستقلة.',
                  ),
                  value: live,
                  onChanged: busy ? null : (v) => setState(() => live = v),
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
    required this.scope,
    required this.terms,
    required this.sectors,
    required this.live,
    required this.both,
  });
  final DataSource data;
  final History history;
  final ScanScope scope;
  final List<SearchTerm> terms;
  final Set<Sector> sectors;
  final bool live, both;
  @override
  State<_Run> createState() => _RunState();
}

class _RunState extends State<_Run> {
  String message = 'تهيئة مسح المنافسين…';
  String saved = '';
  int completed = 0, total = 0;
  late Future<Result> task;
  @override
  void initState() {
    super.initState();
    task = _start();
  }

  Future<Result> _start() => Future(() async {
    final result = await ScanEngine(widget.data).scan(
      widget.scope,
      widget.terms,
      widget.sectors,
      live: widget.live,
      cancelled: () => !mounted,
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
    if (!mounted) return result;
    try {
      await widget.history.store(result);
      saved = 'محفوظ على الجهاز';
    } catch (_) {
      saved = 'تعذر الحفظ المحلي، والتصدير متاح';
    }
    return result;
  });
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: task,
    builder: (context, state) {
      final data = state.data;
      if (data != null) {
        return Results(data, savingState: saved, showGoogle: widget.both);
      }
      return Scaffold(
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
                    widget.scope.title,
                    subtitle: state.hasError ? 'تعذر إكمال المسح' : message,
                  ),
                  if (total > 0)
                    Text('${amount(completed)} من ${amount(total)} مناطق'),
                  const SizedBox(height: 10),
                  if (state.hasError)
                    FilledButton(
                      onPressed: () => setState(() => task = _start()),
                      child: const Text('إعادة المحاولة'),
                    )
                  else
                    LinearProgressIndicator(
                      value: total == 0 ? null : completed / total,
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
