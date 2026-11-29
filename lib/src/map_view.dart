import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'analysis.dart';
import 'model.dart';
import 'style.dart';

Color placeColor(PlaceKind kind) => switch (kind) {
  PlaceKind.competitor => const Color(0xffb44935),
  PlaceKind.branch => const Color(0xff157258),
  PlaceKind.generator => const Color(0xff355a9a),
  PlaceKind.parking => const Color(0xff7454a5),
};
IconData placeIcon(PlaceKind kind) => switch (kind) {
  PlaceKind.competitor => Icons.shopping_basket_outlined,
  PlaceKind.branch => Icons.storefront_rounded,
  PlaceKind.generator => Icons.place_outlined,
  PlaceKind.parking => Icons.local_parking_rounded,
};

Future<void> openReference(String raw) async {
  final uri = Uri.tryParse(raw.trim());
  if (uri != null &&
      ['https', 'http'].contains(uri.scheme) &&
      uri.host.isNotEmpty) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

class StudyMap extends StatefulWidget {
  const StudyMap(
    this.study, {
    super.key,
    required this.onPoint,
    required this.onOpportunity,
  });
  final Study study;
  final void Function(LatLng) onPoint;
  final void Function(Opportunity) onOpportunity;
  @override
  State<StudyMap> createState() => _StudyMapState();
}

class _StudyMapState extends State<StudyMap> {
  final controller = MapController();
  final filters = {PlaceKind.competitor, PlaceKind.branch};
  bool showTime = true;
  @override
  Widget build(BuildContext context) {
    final s = widget.study;
    final mapped = s.areas.expand((v) => v.shell).toList();
    final initial =
        s.scope.point ??
        s.scope.area?.point ??
        (mapped.isNotEmpty
            ? Box.fromPoints(mapped).center
            : const LatLng(24.5, 44.5));
    final visible = s.places
        .where((p) => filters.contains(p.kind))
        .take(700)
        .toList();
    final opportunities = s.opportunities
        .where((o) => o.point != null)
        .take(18)
        .toList();
    final hasLimit =
        s.places.where((p) => filters.contains(p.kind)).length > 700;
    Polygon polygon(Shape s, Color color) => Polygon(
      points: s.shell,
      holePointsList: s.holes,
      color: color.withValues(alpha: .15),
      borderColor: color,
      borderStrokeWidth: 2,
    );
    final timeOrder = s.isochrones.keys.toList()
      ..sort((a, b) => b.compareTo(a));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final kind in PlaceKind.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: FilterChip(
                      avatar: Icon(
                        placeIcon(kind),
                        size: 17,
                        color: placeColor(kind),
                      ),
                      label: Text(kind.label),
                      selected: filters.contains(kind),
                      onSelected: (yes) => setState(() {
                        if (yes) {
                          filters.add(kind);
                        } else {
                          filters.remove(kind);
                        }
                      }),
                    ),
                  ),
                if (s.isochrones.isNotEmpty)
                  FilterChip(
                    label: Text(s.drive ? 'زمن السيارة' : 'زمن المشي'),
                    selected: showTime,
                    onSelected: (v) => setState(() => showTime = v),
                  ),
              ],
            ),
          ),
        ),
        if (hasLimit)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'تظهر أول 700 نقطة من الفئات المحددة. جميع النتائج متاحة في قائمة المنشآت.',
            ),
          ),
        Expanded(
          child: FlutterMap(
            mapController: controller,
            options: MapOptions(
              initialCenter: initial,
              initialZoom: s.scope.point != null ? 14 : 6,
              minZoom: 5,
              maxZoom: 19,
              initialCameraFit: mapped.isNotEmpty
                  ? CameraFit.bounds(
                      bounds: LatLngBounds.fromPoints(mapped),
                      padding: const EdgeInsets.all(28),
                      maxZoom: 16,
                    )
                  : null,
              onLongPress: (_, point) {
                if (inSaudi(point)) widget.onPoint(point);
              },
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'sa.namaa.namaa',
                maxNativeZoom: 19,
                panBuffer: 0,
              ),
              PolygonLayer(
                polygons: [
                  for (final p in s.areas) polygon(p, moss),
                  if (showTime)
                    for (final time in timeOrder)
                      for (final p in s.isochrones[time]!)
                        polygon(p, switch (time) {
                          5 => const Color(0xff3976bd),
                          10 => const Color(0xff7254aa),
                          _ => const Color(0xffa64d69),
                        }),
                ],
              ),
              MarkerLayer(
                markers: [
                  for (final p in visible)
                    Marker(
                      point: p.point,
                      height: 33,
                      width: 33,
                      child: _Pin(
                        icon: placeIcon(p.kind),
                        color: placeColor(p.kind),
                        onTap: () => showPlace(context, p, s.scope.point),
                      ),
                    ),
                  for (final p in opportunities)
                    Marker(
                      point: p.point!,
                      height: 27,
                      width: 27,
                      child: _Pin(
                        icon: Icons.star_rounded,
                        color: const Color(0xff956019),
                        onTap: () => widget.onOpportunity(p),
                      ),
                    ),
                  if (s.scope.point != null)
                    Marker(
                      point: s.scope.point!,
                      height: 38,
                      width: 38,
                      child: const _Pin(
                        icon: Icons.my_location_rounded,
                        color: forest,
                      ),
                    ),
                ],
              ),
              RichAttributionWidget(
                attributions: [
                  TextSourceAttribution(
                    '© OpenStreetMap contributors',
                    onTap: () => openReference(
                      'https://www.openstreetmap.org/copyright',
                    ),
                  ),
                  if (s.scope.area != null || s.district != null)
                    const TextSourceAttribution(
                      'الهيئة العامة للإحصاء · حدود مرجعية',
                    ),
                ],
              ),
            ],
          ),
        ),
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.touch_app_outlined, size: 17, color: moss),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  showTime && timeOrder.isNotEmpty
                      ? 'طبقات الوصول: ٥ و١٠ و١٥ دقيقة · اضغط مطولًا لدراسة نقطة'
                      : 'اضغط مطولًا على الخريطة لدراسة نقطة',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin({required this.icon, required this.color, this.onTap});
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: color,
    shape: const CircleBorder(side: BorderSide(color: Colors.white, width: 2)),
    elevation: 2,
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Icon(icon, color: Colors.white, size: 17),
    ),
  );
}

void showPlace(BuildContext context, Place p, LatLng? origin) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Heading(p.name, subtitle: '${p.kind.label} · ${p.source}'),
            const SizedBox(height: 7),
            if (p.detail.isNotEmpty) Text(p.detail),
            Text(coordinate(p.point), textDirection: TextDirection.ltr),
            if (origin != null)
              Text('${amount(metres(origin, p.point).round())} مترًا جويًا'),
            if (p.reference.startsWith('http'))
              TextButton.icon(
                onPressed: () => openReference(p.reference),
                icon: const Icon(Icons.open_in_new),
                label: const Text('فتح مرجع الموقع'),
              ),
          ],
        ),
      ),
    ),
  );
}
