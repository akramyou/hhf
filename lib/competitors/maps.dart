import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../src/model.dart';
import '../src/style.dart';
import 'scan.dart';
import 'venue.dart';

IconData sectorIcon(Sector s) => switch (s) {
  Sector.grocery => Icons.shopping_bag_outlined,
  Sector.supermarket => Icons.shopping_cart_outlined,
  Sector.bakery => Icons.bakery_dining_outlined,
  Sector.specialty => Icons.eco_outlined,
  Sector.restaurant => Icons.restaurant_outlined,
  Sector.cafe => Icons.coffee_outlined,
  Sector.pharmacy => Icons.local_pharmacy_outlined,
  Sector.retail => Icons.storefront_outlined,
  Sector.services => Icons.handyman_outlined,
  Sector.other => Icons.help_outline,
};

Future<void> openLink(String raw) async {
  final url = Uri.tryParse(raw);
  if (url != null && {'https', 'http', 'tel', 'mailto'}.contains(url.scheme)) {
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }
}

Uri googleMapUri({String? query, LatLng? point}) {
  final search = point == null
      ? query?.trim()
      : '${point.latitude},${point.longitude}';
  return Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': search == null || search.isEmpty ? 'السعودية' : search,
  });
}

Future<void> showInGoogleMaps(
  BuildContext context, {
  String? query,
  LatLng? point,
}) async {
  try {
    if (await launchUrl(
      googleMapUri(query: query, point: point),
      mode: LaunchMode.externalApplication,
    )) {
      return;
    }
  } catch (_) {
    // Tell the user if the device has no handler for the link.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('تعذر فتح Google Maps.')));
  }
}

class AreaMap extends StatelessWidget {
  const AreaMap({
    super.key,
    this.scope,
    this.venues = const [],
    this.onLongPress,
    this.onVenue,
    this.onTap,
    this.vertices = const [],
    this.coverage = const [],
  });
  final ScanScope? scope;
  final List<Venue> venues;
  final void Function(LatLng)? onLongPress;
  final void Function(Venue)? onVenue;
  final void Function(LatLng)? onTap;
  final List<LatLng> vertices;
  final List<({Box box, Color color})> coverage;
  @override
  Widget build(BuildContext context) {
    final points = scope?.parts.expand((part) => part.shell).toList() ?? [];
    return FlutterMap(
      options: MapOptions(
        initialCenter: scope?.bounds.center ?? const LatLng(24.691, 46.684),
        initialZoom: scope == null ? 10 : 15,
        initialCameraFit: points.isEmpty
            ? null
            : CameraFit.bounds(
                bounds: LatLngBounds.fromPoints(points),
                padding: const EdgeInsets.all(25),
                maxZoom: 17,
              ),
        minZoom: 5,
        maxZoom: 19,
        onTap: (_, p) {
          if (inSaudi(p)) {
            onTap?.call(p);
          }
        },
        onLongPress: (_, p) {
          if (inSaudi(p)) onLongPress?.call(p);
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
        if (coverage.isNotEmpty)
          PolygonLayer(
            polygons: [
              for (final cell in coverage)
                Polygon(
                  points: [
                    LatLng(cell.box.s, cell.box.w),
                    LatLng(cell.box.n, cell.box.w),
                    LatLng(cell.box.n, cell.box.e),
                    LatLng(cell.box.s, cell.box.e),
                  ],
                  color: cell.color.withValues(alpha: .24),
                  borderColor: cell.color,
                  borderStrokeWidth: 2,
                ),
            ],
          ),
        if (scope != null)
          PolygonLayer(
            polygons: [
              for (final shape in scope!.parts)
                Polygon(
                  points: shape.shell,
                  holePointsList: shape.holes,
                  color: moss.withValues(alpha: .15),
                  borderColor: moss,
                  borderStrokeWidth: 2,
                ),
            ],
          ),
        if (vertices.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: [...vertices, if (vertices.length >= 3) vertices.first],
                color: moss,
                strokeWidth: 3,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            for (final (index, p) in vertices.indexed)
              Marker(
                point: p,
                width: 26,
                height: 26,
                child: CircleAvatar(
                  backgroundColor: forest,
                  foregroundColor: Colors.white,
                  child: Text(
                    '${index + 1}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),

            for (final v in venues.take(500))
              Marker(
                point: v.point,
                width: 32,
                height: 32,
                child: Material(
                  color: forest,
                  shape: const CircleBorder(
                    side: BorderSide(color: Colors.white, width: 2),
                  ),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => onVenue?.call(v),
                    child: Icon(
                      sectorIcon(v.sector),
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                ),
              ),
            if (scope?.point != null)
              Marker(
                point: scope!.point!,
                width: 34,
                height: 34,
                child: const CircleAvatar(
                  backgroundColor: forest,
                  foregroundColor: Colors.white,
                  child: Icon(Icons.my_location, size: 18),
                ),
              ),
          ],
        ),
        RichAttributionWidget(
          attributions: [
            TextSourceAttribution(
              '© OpenStreetMap contributors',
              onTap: () => openLink('https://www.openstreetmap.org/copyright'),
            ),
            if (venues.any((v) => v.providers.contains(Provider.overture)))
              TextSourceAttribution(
                '© Overture Maps Foundation',
                onTap: () =>
                    openLink('https://docs.overturemaps.org/attribution/'),
              ),
          ],
        ),
      ],
    );
  }
}

class DrawArea extends StatefulWidget {
  const DrawArea({super.key});
  @override
  State<DrawArea> createState() => _DrawAreaState();
}

class _DrawAreaState extends State<DrawArea> {
  final vertices = <LatLng>[];
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('ارسم نطاق المسح'),
      actions: [
        IconButton(
          tooltip: 'تراجع عن آخر نقطة',
          onPressed: vertices.isEmpty
              ? null
              : () => setState(() => vertices.removeLast()),
          icon: const Icon(Icons.undo),
        ),
        IconButton(
          tooltip: 'اعتماد النطاق',
          onPressed: vertices.length < 3
              ? null
              : () {
                  if (!simplePolygon(vertices)) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('ارسم مضلعًا دون تقاطع أو نقاط مكررة.'),
                      ),
                    );
                    return;
                  }
                  Navigator.pop(
                    context,
                    ScanScope(
                      title: 'نطاق مرسوم',
                      parts: [Shape(List.of(vertices), [])],
                    ),
                  );
                },
          icon: const Icon(Icons.check),
        ),
      ],
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            'انقر لإضافة ٣ نقاط أو أكثر ثم اضغط اعتماد · ${amount(vertices.length)} نقاط',
          ),
        ),
        Expanded(
          child: AreaMap(
            vertices: vertices,
            onTap: (p) {
              if (vertices.length < 40) setState(() => vertices.add(p));
            },
          ),
        ),
      ],
    ),
  );
}

bool simplePolygon(List<LatLng> vertices) {
  if (vertices.length < 3 || vertices.toSet().length != vertices.length) {
    return false;
  }
  double cross(LatLng a, LatLng b, LatLng c) =>
      (b.longitude - a.longitude) * (c.latitude - a.latitude) -
      (b.latitude - a.latitude) * (c.longitude - a.longitude);
  bool intersects(LatLng a, LatLng b, LatLng c, LatLng d) {
    final boxes = [
      Box.fromPoints([a, b]),
      Box.fromPoints([c, d]),
    ];
    if (boxes[0].s > boxes[1].n ||
        boxes[0].n < boxes[1].s ||
        boxes[0].w > boxes[1].e ||
        boxes[0].e < boxes[1].w) {
      return false;
    }
    return cross(a, b, c) * cross(a, b, d) <= 0 &&
        cross(c, d, a) * cross(c, d, b) <= 0;
  }

  var area = 0.0;
  for (var i = 0; i < vertices.length; i++) {
    final j = (i + 1) % vertices.length, a = vertices[i], b = vertices[j];
    area += a.longitude * b.latitude - b.longitude * a.latitude;
    for (var k = i + 2; k < vertices.length; k++) {
      final next = (k + 1) % vertices.length;
      if (next != i && intersects(a, b, vertices[k], vertices[next])) {
        return false;
      }
    }
  }
  return area.abs() > 1e-10;
}
