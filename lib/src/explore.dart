import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';

import 'analysis.dart';
import 'model.dart';
import 'services.dart';
import 'style.dart';
import 'workbook.dart';

enum InputMode { geography, coordinate }

class Explore extends StatefulWidget {
  const Explore({
    super.key,
    required this.book,
    required this.geo,
    required this.run,
  });
  final Workbook book;
  final GeoServices geo;
  final void Function(Scope, List<String>, Weights, bool, bool, bool) run;
  @override
  State<Explore> createState() => _ExploreState();
}

class _ExploreState extends State<Explore> {
  final _lat = TextEditingController();
  final _lon = TextEditingController();
  final _words = TextEditingController();
  final _name = TextEditingController();
  final _catalog = <int, List<District>>{};
  InputMode mode = InputMode.geography;
  int? region;
  String? governorate, center, city;
  District? district;
  String? error, loading;
  double radius = 1500, generatorWeight = 30, overlapWeight = 20;
  bool live = false, travel = true, drive = true;

  List<District> get table => _catalog[region] ?? const [];
  List<District> get govs => governorate == null
      ? table
      : table.where((d) => d.governorateCode == governorate).toList();
  List<District> get centers => center == null
      ? govs
      : govs.where((d) => d.centerCode == center).toList();
  List<District> get cities => city == null
      ? centers
      : centers.where((d) => d.cityCode == city).toList();
  String? get selectedGovernorate =>
      govs.firstOrNull?.governorate ??
      widget.book.areas.where((a) => a.code == governorate).firstOrNull?.name;
  String? get selectedCenter => centers.firstOrNull?.center;
  String? get selectedCity => cities.firstOrNull?.city;

  @override
  void dispose() {
    for (final c in [_lat, _lon, _words, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _region(int newRegion) async {
    setState(() {
      region = newRegion;
      governorate = center = city = null;
      district = null;
      error = null;
      loading = _catalog.containsKey(newRegion)
          ? null
          : 'تحميل دليل المناطق والأحياء…';
    });
    if (_catalog.containsKey(newRegion)) return;
    try {
      final entries = await widget.geo.districts(newRegion, (message) {
        if (mounted && region == newRegion) setState(() => loading = message);
      });
      if (mounted) {
        setState(() {
          _catalog[newRegion] = entries;
          if (region == newRegion) loading = null;
        });
      }
    } catch (_) {
      if (mounted && region == newRegion) {
        setState(() {
          loading = null;
          error = 'تعذر جلب دليل الأحياء. يمكنك استخدام بيانات الملف أو إدخال إحداثيات.';
        });
      }
    }
  }

  Future<T?> _pick<T>(String title, Map<T, String> options) =>
      showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => _ChoiceSheet(title, options),
      );

  Area? _localArea(String region, String name, String level) {
    final matches = widget.book.areas
        .where(
          (a) =>
              a.region == region &&
              (level == 'منطقة'
                  ? a.code.startsWith('DS_REG_')
                  : a.name == name),
        )
        .toList();
    if (matches.length == 1) return matches.single;
    final prefix = norm(name.split('(').first);
    final alternatives = matches.isEmpty
        ? widget.book.areas
              .where(
                (a) =>
                    a.region == region &&
                    norm(a.name.split('(').first) == prefix,
              )
              .toList()
        : matches;
    return alternatives.length == 1 ? alternatives.single : null;
  }

  void _start() {
    FocusScope.of(context).unfocus();
    final terms = termsFrom(_words.text);
    if (terms.length > 60) {
      setState(() => error = 'أدخل حتى 60 اسمًا أو عبارة في الدراسة الواحدة.');
      return;
    }
    final weights = Weights(
      generators: generatorWeight,
      overlap: overlapWeight,
    );
    if (mode == InputMode.coordinate) {
      final lat = double.tryParse(westernDigits(_lat.text.trim()));
      final lon = double.tryParse(westernDigits(_lon.text.trim()));
      if (lat == null || lon == null || !inSaudi(LatLng(lat, lon))) {
        setState(
          () => error =
              'اكتب خط العرض ثم خط الطول بالأرقام العشرية داخل نطاق السعودية.',
        );
        return;
      }
      setState(() => error = null);
      widget.run(
        Scope(
          name: label(_name.text) ?? 'موقع عند الإحداثيات',
          point: LatLng(lat, lon),
          radius: radius,
        ),
        terms,
        weights,
        live,
        travel,
        drive,
      );
    } else if (region == null) {
      setState(() => error = 'اختر منطقة للبدء.');
    } else {
      final reg = regionNames[region]!;
      final name =
          district?.name ??
          selectedCity ??
          selectedCenter ??
          selectedGovernorate ??
          reg;
      final level = district != null
          ? 'حي'
          : city != null
          ? 'مدينة / تجمع'
          : center != null
          ? 'مركز'
          : governorate != null
          ? 'محافظة'
          : 'منطقة';
      final local = level == 'محافظة' || level == 'منطقة'
          ? _localArea(reg, name, level)
          : null;
      final area = Area(
        reg,
        name,
        level,
        code: local?.code ?? '',
        population: local?.population,
        housing: local?.housing,
        housingYear: local?.housingYear,
        households: local?.households,
        year: local?.year,
        point: local?.point,
        reference: local?.reference ?? '',
      );
      widget.run(
        Scope(name: name, area: area, district: district, districts: cities),
        terms,
        weights,
        live,
        false,
        drive,
      );
    }
  }

  Widget _selector(
    String title,
    String? selection,
    VoidCallback? onTap, {
    VoidCallback? clear,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      tileColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: stroke),
      ),
      title: Text(selection ?? title),
      subtitle: selection == null ? null : Text(title),
      onTap: onTap,
      trailing: clear == null
          ? const Icon(Icons.unfold_more_rounded)
          : IconButton(
              tooltip: 'مسح الاختيار',
              icon: const Icon(Icons.close),
              onPressed: clear,
            ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final govOptions = {
      for (final d in table) d.governorateCode: d.governorate,
    };
    if (govOptions.isEmpty && region != null) {
      govOptions.addEntries(
        widget.book.areas
            .where(
              (a) =>
                  a.region == regionNames[region] &&
                  a.code.startsWith('DS_GOV_'),
            )
            .map((a) => MapEntry(a.code, a.name)),
      );
    }
    final centerOptions = {
      for (final d in govs)
        if (d.center != null && d.centerCode.isNotEmpty)
          d.centerCode: d.center!,
    };
    final cityOptions = {
      for (final d in centers)
        if (d.city != null && d.cityCode.isNotEmpty) d.cityCode: d.city!,
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 25),
      children: [
        const Heading(
          'استكشف فرصة جديدة',
          subtitle: 'اختر نطاق الدراسة أو ابدأ من إحداثيات موقع محدد.',
        ),
        const SizedBox(height: 15),
        SegmentedButton<InputMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: InputMode.geography,
              label: Text('نطاق إداري'),
              icon: Icon(Icons.account_tree_outlined),
            ),
            ButtonSegment(
              value: InputMode.coordinate,
              label: Text('إحداثيات'),
              icon: Icon(Icons.my_location_rounded),
            ),
          ],
          selected: {mode},
          onSelectionChanged: (s) => setState(() {
            mode = s.single;
            error = null;
          }),
        ),
        const SizedBox(height: 14),
        if (mode == InputMode.geography) ...[
          _selector('المنطقة الإدارية', regionNames[region], () async {
            final v = await _pick('المنطقة الإدارية', regionNames);
            if (v != null && mounted) await _region(v);
          }),
          if (loading != null)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  const LinearProgressIndicator(),
                  const SizedBox(height: 6),
                  Text(loading!),
                ],
              ),
            ),
          if (loading == null && region != null) ...[
            _selector(
              'المحافظة · اختياري',
              governorate == null ? null : selectedGovernorate,
              govOptions.isEmpty
                  ? null
                  : () async {
                      final v = await _pick('المحافظة', govOptions);
                      if (v != null && mounted) {
                        setState(() {
                          governorate = v;
                          center = city = null;
                          district = null;
                        });
                      }
                    },
              clear: governorate == null
                  ? null
                  : () => setState(() {
                      governorate = center = city = null;
                      district = null;
                    }),
            ),
            if (centerOptions.isNotEmpty)
              _selector(
                'المركز · اختياري',
                selectedCenter,
                () async {
                  final v = await _pick('المركز', centerOptions);
                  if (v != null && mounted) {
                    setState(() {
                      center = v;
                      city = null;
                      district = null;
                    });
                  }
                },
                clear: center == null
                    ? null
                    : () => setState(() {
                        center = city = null;
                        district = null;
                      }),
              ),
            if (cityOptions.isNotEmpty)
              _selector(
                'المدينة أو التجمع · اختياري',
                selectedCity,
                () async {
                  final v = await _pick('المدينة أو التجمع', cityOptions);
                  if (v != null && mounted) {
                    setState(() {
                      city = v;
                      district = null;
                    });
                  }
                },
                clear: city == null
                    ? null
                    : () => setState(() {
                        city = null;
                        district = null;
                      }),
              ),
            if (cities.isNotEmpty)
              _selector(
                'الحي · اختياري',
                district?.name,
                () async {
                  final v = await _pick('الحي', {
                    for (final d in cities)
                      d: '${d.name} · ${d.city ?? d.governorate} · ${d.code}',
                  });
                  if (v != null && mounted) setState(() => district = v);
                },
                clear: district == null
                    ? null
                    : () => setState(() => district = null),
              ),
          ],
        ] else ...[
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'اسم الموقع · اختياري',
              prefixIcon: Icon(Icons.edit_location_alt_outlined),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _lat,
                  textDirection: TextDirection.ltr,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'خط العرض',
                    hintText: '24.75264',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _lon,
                  textDirection: TextDirection.ltr,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'خط الطول',
                    hintText: '46.58508',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (widget.book.places.any((p) => p.kind == PlaceKind.branch))
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await _pick('اختر فرعًا من الملف', {
                  for (final p in widget.book.places.where(
                    (p) => p.kind == PlaceKind.branch,
                  ))
                    p: '${p.name} · ${p.detail}',
                });
                if (picked == null || !mounted) return;
                _name.text = picked.name;
                _lat.text = picked.point.latitude.toString();
                _lon.text = picked.point.longitude.toString();
              },
              icon: const Icon(Icons.store_mall_directory_outlined),
              label: const Text('اختر فرعًا حاليًا'),
            ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'نصف قطر الحصر الجوي · ${amount(radius.toInt())} م',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Slider(
                  value: radius,
                  min: 500,
                  max: 3000,
                  divisions: 10,
                  label: '${radius.toInt()} م',
                  onChanged: (v) => setState(() => radius = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('نطاق الوصول حسب الطريق'),
                  value: travel,
                  onChanged: (v) => setState(() => travel = v),
                ),
                if (travel)
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: true,
                        label: Text('سيارة'),
                        icon: Icon(Icons.directions_car_outlined),
                      ),
                      ButtonSegment(
                        value: false,
                        label: Text('مشي'),
                        icon: Icon(Icons.directions_walk_rounded),
                      ),
                    ],
                    selected: {drive},
                    onSelectionChanged: (v) => setState(() => drive = v.single),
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
              const Heading(
                'المنافسون',
                subtitle: 'يشمل الحصر فئات التجزئة الغذائية. أضف أسماء محددة لتدقيقها كلٌّ على حدة.',
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _words,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'أسماء أو عبارات مفصولة بفاصلة أو سطر',
                  hintText: 'بنده، Panda، العثيم، تموينات',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('تحديث من OpenStreetMap'),
                subtitle: const Text(
                  'تعمل اللقطة المحلية تلقائيًا. البحث الحي يجلب تحديثًا عند توفره.',
                ),
                value: live,
                onChanged: (v) => setState(() => live = v),
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                title: const Text('أوزان ترتيب المواقع داخل النطاق'),
                children: [
                  Text('مولّدات الزيارة · ${generatorWeight.toInt()}'),
                  Slider(
                    value: generatorWeight,
                    min: 0,
                    max: 60,
                    divisions: 12,
                    onChanged: (v) => setState(() => generatorWeight = v),
                  ),
                  Text('تداخل الفروع الحالية · ${overlapWeight.toInt()}'),
                  Slider(
                    value: overlapWeight,
                    min: 0,
                    max: 60,
                    divisions: 12,
                    onChanged: (v) => setState(() => overlapWeight = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: loading == null || mode == InputMode.coordinate
              ? _start
              : null,
          icon: const Icon(Icons.analytics_outlined),
          label: const Text('حلّل النطاق'),
        ),
      ],
    );
  }
}

class _ChoiceSheet<T> extends StatefulWidget {
  const _ChoiceSheet(this.title, this.options);
  final String title;
  final Map<T, String> options;
  @override
  State<_ChoiceSheet<T>> createState() => _ChoiceSheetState<T>();
}

class _ChoiceSheetState<T> extends State<_ChoiceSheet<T>> {
  String filter = '';
  @override
  Widget build(BuildContext context) {
    final options =
        widget.options.entries
            .where(
              (v) =>
                  norm(westernDigits(v.value))
                      .contains(norm(westernDigits(filter))),
            )
            .toList()
          ..sort((a, b) => a.value.compareTo(b.value));
    return SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: .84,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading(widget.title),
              const SizedBox(height: 10),
              TextField(
                onChanged: (v) => setState(() => filter = v),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'ابحث بالاسم أو الرمز',
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: options.isEmpty
                    ? const Center(child: Text('لم تظهر خيارات مطابقة'))
                    : ListView.builder(
                        itemCount: options.length,
                        itemBuilder: (context, i) {
                          final e = options[i];
                          return ListTile(
                            title: Text(
                              e.value,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.pop<T>(context, e.key),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
