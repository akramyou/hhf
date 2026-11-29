import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

const ink = Color(0xff152d28);
const forest = Color(0xff123d34);
const moss = Color(0xff1d6857);
const cloud = Color(0xfff5f7f1);
const stroke = Color(0xffe0e7dd);
const muted = Color(0xff546963);
const amber = Color(0xfff0b067);

final digits = NumberFormat.decimalPattern('ar_SA');
String amount(num? n) => n == null ? 'غير متاح' : digits.format(n);
String simpleDate(DateTime date) => DateFormat(
  'dd MMM yyyy',
  'ar_SA',
).format(date.toUtc().add(const Duration(hours: 3)));

ThemeData theme() => ThemeData(
  useMaterial3: true,
  fontFamily: 'Tajawal',
  scaffoldBackgroundColor: cloud,
  colorScheme: ColorScheme.fromSeed(seedColor: moss)
      .copyWith(primary: moss, onSurface: ink, surface: Colors.white),
  textTheme: const TextTheme(
    headlineLarge: TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: 33,
      height: 1.16,
    ),
    headlineSmall: TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: 24,
      height: 1.24,
    ),
    titleLarge: TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: 21,
      height: 1.2,
    ),
    titleMedium: TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: 17,
      height: 1.24,
    ),
    bodyLarge: TextStyle(
      fontWeight: FontWeight.w500,
      fontSize: 16,
      height: 1.36,
    ),
    bodyMedium: TextStyle(
      fontWeight: FontWeight.w500,
      fontSize: 14,
      height: 1.38,
    ),
    labelLarge: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: cloud,
    foregroundColor: ink,
    scrolledUnderElevation: 0,
    centerTitle: false,
  ),
  navigationBarTheme: const NavigationBarThemeData(
    backgroundColor: Colors.white,
    indicatorColor: Color(0xffdceee2),
    height: 69,
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: const BorderSide(color: stroke),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: const BorderSide(color: stroke),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 50),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  ),
);

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color = Colors.white,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  @override
  Widget build(BuildContext context) => Material(
    color: color,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(21),
      side: const BorderSide(color: stroke),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.subtitle});
  final String text;
  final String? subtitle;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(text, style: Theme.of(context).textTheme.titleLarge),
      if (subtitle != null)
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(subtitle!, style: const TextStyle(color: muted)),
        ),
    ],
  );
}

class Metric extends StatelessWidget {
  const Metric(this.label, this.value, this.icon, {super.key, this.detail});
  final String label, value;
  final IconData icon;
  final String? detail;
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: moss, size: 18),
        const SizedBox(height: 8),
        Text(
          value,
          style: Theme.of(context).textTheme.titleLarge,
          overflow: TextOverflow.ellipsis,
        ),
        Text(label, style: const TextStyle(color: muted)),
        if (detail != null)
          Text(
            detail!,
            style: const TextStyle(color: muted, fontSize: 11),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    ),
  );
}

class BrandHero extends StatelessWidget {
  const BrandHero({super.key, required this.onStart});
  final VoidCallback onStart;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(30),
    child: CustomPaint(
      painter: _Contours(),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.my_location_rounded, color: amber, size: 18),
                SizedBox(width: 7),
                Flexible(
                  child: Text(
                    'دراسات التوسع في السعودية',
                    style: TextStyle(
                      color: Color(0xffc9e5d8),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 17),
            Text(
              'أين تفتح\nفرعك القادم؟',
              style: Theme.of(context).textTheme.headlineLarge!
                  .copyWith(color: Colors.white),
            ),
            const SizedBox(height: 10),
            const Text(
              'قارن الأحياء، افحص حركة الوصول إلى الموقع،\nواعرف من ينافسك في محيطه.',
              style: TextStyle(color: Color(0xffd2e8df)),
            ),
            const SizedBox(height: 19),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: amber,
                foregroundColor: ink,
              ),
              onPressed: onStart,
              icon: const Icon(Icons.arrow_outward_rounded),
              label: const Text('ابدأ دراسة'),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Contours extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xff09352e), Color(0xff155c4f)],
          begin: Alignment.centerRight,
          end: Alignment.bottomLeft,
        ).createShader(rect),
    );
    final lines = Paint()
      ..color = const Color(0xffa2ddbf).withValues(alpha: .18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < 8; i++) {
      final y = (i * 26).toDouble();
      final path = Path()
        ..moveTo(-35, 30 + y)
        ..cubicTo(
          size.width * .20,
          178 + y,
          size.width * .40,
          -115 + y,
          size.width * .52,
          71 + y,
        )
        ..cubicTo(
          size.width * .58,
          161 + y,
          size.width * .30,
          192 + y,
          -15,
          115 + y,
        );
      canvas.drawPath(path, lines);
    }
    canvas.drawCircle(
      Offset(size.width * .20, size.height * .50),
      5,
      Paint()..color = amber,
    );
    canvas.drawCircle(
      Offset(size.width * .20, size.height * .50),
      12,
      lines..color = amber.withValues(alpha: .55),
    );
  }

  @override
  bool shouldRepaint(_Contours oldDelegate) => false;
}
