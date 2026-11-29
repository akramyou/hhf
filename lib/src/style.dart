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
