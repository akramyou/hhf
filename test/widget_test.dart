import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:namaa/main.dart';

void main() {
  testWidgets('Arabic workspace opens coordinate and geographic inputs', (
    tester,
  ) async {
    await initializeDateFormatting('ar_SA');
    await tester.pumpWidget(const Namaa());
    await tester.pumpAndSettle();
    expect(find.text('نماء'), findsOneWidget);
    await tester.tap(find.text('ابدأ دراسة'));
    await tester.pumpAndSettle();
    expect(find.text('المنطقة الإدارية'), findsOneWidget);
    await tester.tap(find.text('إحداثيات'));
    await tester.pumpAndSettle();
    expect(find.text('خط العرض'), findsOneWidget);
    expect(find.text('خط الطول'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
