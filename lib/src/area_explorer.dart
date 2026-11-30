import 'package:material_ui/material_ui.dart';

import '../competitors/maps.dart';
import 'area_directory.dart';
import 'model.dart';
import 'style.dart';

class AreaExplorer extends StatefulWidget {
  const AreaExplorer({
    super.key,
    required this.directory,
    required this.onDistrict,
    required this.buildings,
    this.onCountBuildings,
    this.rank = true,
  });

  final Future<AreaDirectory> directory;
  final ValueChanged<District> onDistrict;
  final Map<String, int> buildings;
  final Future<void> Function(District)? onCountBuildings;
  final bool rank;

  @override
  State<AreaExplorer> createState() => _AreaExplorerState();
}

class _AreaExplorerState extends State<AreaExplorer> {
  final search = TextEditingController();
  final custom = TextEditingController();
  final minimum = TextEditingController();
  final maximum = TextEditingController();
  String? region, governorate, city, center;
  AreaMetric metric = AreaMetric.name;
  int? limit;
  bool ascending = false;
  String? counting;

  @override
  void initState() {
    super.initState();
    if (widget.rank) {
      metric = AreaMetric.density;
      limit = 20;
    }
  }

  @override
  void dispose() {
    for (final controller in [search, custom, minimum, maximum]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _reset() {
    search.clear();
    custom.clear();
    minimum.clear();
    maximum.clear();
    setState(() {
      region = governorate = city = center = null;
      metric = AreaMetric.name;
      limit = null;
      ascending = false;
    });
  }

  Future<void> _count(District district) async {
    setState(() => counting = district.key);
    try {
      await widget.onCountBuildings!(district);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر عد المباني. أعد المحاولة عند توفر الاتصال أو صغّر نطاق الدراسة.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => counting = null);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: widget.directory,
    builder: (context, state) {
      if (state.hasError) {
        return const Center(child: Text('تعذّر فتح دليل الأحياء المرفق.'));
      }
      final directory = state.data;
      if (directory == null) {
        return const Center(child: CircularProgressIndicator());
      }
      final regional = directory.filter(region: region);
      final governors = {
        for (final d in regional)
          if (d.governorateCode.isNotEmpty) d.governorateCode: d.governorate,
      };
      bool inAdmin(DirectoryPlace p) =>
          (region == null || p.regionKey == region) &&
          (governorate == null || p.governorateKey == governorate);
      final centers = {
        for (final p in directory.centers.where(inAdmin)) p.key: p.name,
      };
      final places = {
        for (final p in directory.places.where(
          (p) => inAdmin(p) && (center == null || p.centerKey == center),
        ))
          p.key: p.name,
      };
      final selectedPlace = city == null
          ? null
          : directory.places.where((p) => p.key == city).firstOrNull;
      final filtered = directory.filter(
        region: region,
        governorate: governorate,
        city: city,
        center: center,
        query: search.text,
      );
      final min = number(minimum.text);
      final max = number(maximum.text);
      final eligible = filtered.where((d) {
        if (metric == AreaMetric.name) return true;
        final value = metric.read(d, widget.buildings);
        return value != null &&
            (min == null || value >= min) &&
            (max == null || value <= max);
      }).toList();
      eligible.sort((a, b) {
        final byMetric = metric == AreaMetric.name
            ? 0
            : metric
                  .read(a, widget.buildings)!
                  .compareTo(metric.read(b, widget.buildings)!);
        if (byMetric != 0) return ascending ? byMetric : -byMetric;
        final byName = a.name.compareTo(b.name);
        return byName == 0 ? a.key.compareTo(b.key) : byName;
      });
      final shown = limit == null
          ? eligible.length
          : eligible.length.clamp(0, limit!);
      return CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 7, 16, 10),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Heading(
                    widget.rank ? 'استكشاف الأحياء' : 'اختيار حي',
                    subtitle:
                        'ابحث بالاسم أو رتّب الأحياء داخل النطاق الذي تختاره.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'ابحث عن حي أو مدينة',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'مسح عبارة البحث',
                              onPressed: () => setState(search.clear),
                              icon: const Icon(Icons.close),
                            ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  Panel(
                    padding: EdgeInsets.zero,
                    child: ExpansionTile(
                      leading: const Icon(Icons.tune, color: moss),
                      title: const Text('النطاق والترتيب'),
                      subtitle: Text(
                        [
                          directory.regions[region] ?? 'المملكة',
                          governors[governorate],
                          centers[center],
                          selectedPlace?.name,
                          metric.label,
                        ].nonNulls.join(' · '),
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      children: [
                        _filter(
                          'المنطقة',
                          directory.regions,
                          region,
                          (v) => setState(() {
                            region = v;
                            governorate = city = center = null;
                          }),
                        ),
                        _filter(
                          'المحافظة',
                          governors,
                          governorate,
                          (v) => setState(() {
                            governorate = v;
                            city = center = null;
                          }),
                        ),
                        _filter(
                          'المركز الإداري',
                          centers,
                          center,
                          (v) => setState(() {
                            center = v;
                            city = null;
                          }),
                        ),
                        _filter(
                          'المدينة أو التجمع',
                          places,
                          city,
                          (v) => setState(() => city = v),
                        ),
                        if (selectedPlace != null)
                          TextButton.icon(
                            onPressed: () => showInGoogleMaps(
                              context,
                              query: selectedPlace.mapQuery,
                            ),
                            icon: const Icon(Icons.open_in_new),
                            label: const Text('عرض المدينة في Google Maps'),
                          ),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<AreaMetric>(
                          key: ValueKey(metric),
                          initialValue: metric,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'ترتيب حسب',
                          ),
                          items: [
                            for (final metric in AreaMetric.values)
                              DropdownMenuItem(
                                value: metric,
                                child: Text(metric.label),
                              ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              metric = v;
                              minimum.clear();
                              maximum.clear();
                            });
                          },
                        ),
                        if (metric != AreaMetric.name) ...[
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('عرض القيم الأصغر أولًا'),
                            value: ascending,
                            onChanged: (v) => setState(() => ascending = v),
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: _numberField(minimum, 'الحد الأدنى'),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _numberField(maximum, 'الحد الأعلى'),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final size in <int?>[10, 20, 40, 100, null])
                              ChoiceChip(
                                label: Text(
                                  size == null ? 'الكل' : amount(size),
                                ),
                                selected: limit == size,
                                onSelected: (_) => setState(() {
                                  limit = size;
                                  custom.clear();
                                }),
                              ),
                          ],
                        ),
                        _numberField(custom, 'عدد نتائج مخصص', whole: true),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            onPressed: _reset,
                            icon: const Icon(Icons.restart_alt),
                            label: const Text('إعادة ضبط الفلاتر'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${amount(shown)} معروض من ${amount(eligible.length)} مطابق'
                    '${metric == AreaMetric.name ? '' : ' · النطاق يشمل ${amount(filtered.length)} حيًا'}',
                    style: const TextStyle(color: muted),
                  ),
                  if (metric == AreaMetric.density)
                    const Text(
                      'الكثافة = عدد السكان ÷ مساحة حدود الحي.',
                      style: TextStyle(color: muted),
                    ),
                  if (metric == AreaMetric.buildings)
                    const Text(
                      'يُرتّب فقط الأحياء التي تم عد بصمات مبانيها في OpenStreetMap. افتح تفاصيل الحي لتشغيل العد.',
                      style: TextStyle(color: muted),
                    ),
                  if (shown == 0)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Panel(
                        child: Text(
                          'لا توجد نتائج توافق البحث والمؤشر المختار.',
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverList.builder(
              itemCount: shown,
              itemBuilder: (context, i) {
                final d = eligible[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Panel(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: cloud,
                        foregroundColor: moss,
                        child: metric == AreaMetric.name
                            ? const Icon(Icons.location_on_outlined)
                            : Text(amount(i + 1)),
                      ),
                      title: Text(d.name),
                      subtitle: Text(
                        [
                          d.context,
                          if (metric != AreaMetric.name) _metric(metric, d),
                        ].where((s) => s.isNotEmpty).join('\n'),
                      ),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => _details(d),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    },
  );

  String _metric(AreaMetric metric, District district) {
    final value = metric.read(district, widget.buildings);
    final display = amount(value == null ? null : (value * 100).round() / 100);
    return value == null ? display : '$display ${metric.unit}';
  }

  Widget _filter(
    String title,
    Map<String, String> options,
    String? active,
    ValueChanged<String?> apply,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: Text(options[active] ?? 'الكل'),
    trailing: const Icon(Icons.expand_more),
    enabled: options.isNotEmpty,
    onTap: () async {
      final chosen = await pickDirectoryValue(context, title, {
        '': 'الكل',
        ...options,
      });
      if (mounted && chosen != null) apply(chosen.isEmpty ? null : chosen);
    },
  );

  Widget _numberField(
    TextEditingController controller,
    String label, {
    bool whole = false,
  }) => TextField(
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(decimal: !whole),
    decoration: InputDecoration(labelText: label),
    onChanged: (text) => setState(() {
      if (!whole) return;
      final count = int.tryParse(westernDigits(text));
      if (text.trim().isEmpty) {
        limit = null;
      } else if (count != null && count >= 1 && count <= 26342) {
        limit = count;
      }
    }),
  );

  Future<void> _details(District district) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Heading(district.name, subtitle: district.context),
            const SizedBox(height: 8),
            for (final metric in AreaMetric.values.where(
              (m) => m != AreaMetric.name,
            ))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(metric.label),
                trailing: Text(_metric(metric, district)),
              ),
            const Text(
              'السكان والمساكن من طبقات نشر الهيئة العامة للإحصاء ٢٠٢٣. المساحة من حدود الحي بإسقاط متساوي المساحات.',
              style: TextStyle(color: muted),
            ),
            if (widget.onCountBuildings != null &&
                district.code.isNotEmpty &&
                counting == null)
              TextButton.icon(
                icon: const Icon(Icons.apartment),
                label: const Text('عد المباني المرسومة'),
                onPressed: () {
                  Navigator.pop(sheet);
                  _count(district);
                },
              ),
            Wrap(
              spacing: 7,
              children: [
                FilledButton.icon(
                  onPressed: district.code.isEmpty
                      ? null
                      : () {
                          Navigator.pop(sheet);
                          widget.onDistrict(district);
                        },
                  icon: const Icon(Icons.radar),
                  label: const Text('استخدم الحي في المسح'),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      showInGoogleMaps(sheet, query: district.mapQuery),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Google Maps'),
                ),
              ],
            ),
            if (district.code.isEmpty)
              const Text('يتطلب مسح هذا الحي رسم نطاق أو اختيار نقطة.'),
          ],
        ),
      ),
    ),
  );
}

Future<String?> pickDirectoryValue(
  BuildContext context,
  String title,
  Map<String, String> options,
) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _DirectoryChoices(title, options),
);

class _DirectoryChoices extends StatefulWidget {
  const _DirectoryChoices(this.title, this.options);
  final String title;
  final Map<String, String> options;

  @override
  State<_DirectoryChoices> createState() => _DirectoryChoicesState();
}

class _DirectoryChoicesState extends State<_DirectoryChoices> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final rows = widget.options.entries
        .where((row) => norm(row.value).contains(query))
        .toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .67,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            MediaQuery.viewInsetsOf(context).bottom
                .clamp(0, MediaQuery.sizeOf(context).height * .3),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading(widget.title),
              const SizedBox(height: 8),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'بحث',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (s) => setState(() => query = norm(s)),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: rows.length,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemBuilder: (context, i) => ListTile(
                    title: Text(rows[i].value),
                    onTap: () => Navigator.pop(context, rows[i].key),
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

class BranchPicker extends StatefulWidget {
  const BranchPicker(this.directory, {super.key});
  final Future<AreaDirectory> directory;

  @override
  State<BranchPicker> createState() => _BranchPickerState();
}

class _BranchPickerState extends State<BranchPicker> {
  String query = '';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('فروع أسواق النخبة')),
    body: FutureBuilder(
      future: widget.directory,
      builder: (context, state) {
        if (state.hasError) {
          return const Center(child: Text('تعذّر فتح دليل الفروع.'));
        }
        final directory = state.data;
        if (directory == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final words = norm(query).split(' ').where((s) => s.isNotEmpty);
        final rows = directory.branches
            .where((b) => words.every(b.searchKey.contains))
            .toList();
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'ابحث بالفرع أو الحي أو المدينة',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) => setState(() => query = v),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '${amount(rows.length)} فرع',
                    style: const TextStyle(color: muted),
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, i) {
                      final branch = rows[i];
                      return Panel(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: const Icon(
                            Icons.storefront_outlined,
                            color: moss,
                          ),
                          title: Text(branch.title),
                          subtitle: Text(
                            [
                              branch.context,
                              if (branch.point == null)
                                'يتطلب تحديد موقع الفرع',
                              if (branch.verification != null)
                                branch.verification!,
                            ].where((s) => s.isNotEmpty).join('\n'),
                          ),
                          trailing: IconButton(
                            tooltip: 'عرض في Google Maps',
                            icon: const Icon(Icons.open_in_new),
                            onPressed: () => showInGoogleMaps(
                              context,
                              query: branch.mapQuery,
                              point: branch.point,
                            ),
                          ),
                          onTap: () => Navigator.pop(context, branch),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
