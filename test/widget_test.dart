import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:namaa/main.dart';
import 'package:namaa/src/storage.dart';
import 'package:namaa/src/workbook.dart';

class EmptyStorage extends LocalStorage {
  @override
  Future<Workbook> workbook() async => const Workbook();

  @override
  Future<List<Map<String, dynamic>>> saved() async => [];
}

void main() {
  testWidgets('Arabic workspace opens coordinate and geographic inputs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await initializeDateFormatting('ar_SA');
    await tester.pumpWidget(Namaa(storage: EmptyStorage()));
    await tester.pumpAndSettle();
    expect(find.text('نماء'), findsOneWidget);
    await tester.tap(find.text('ابدأ دراسة'));
    await tester.pumpAndSettle();
    expect(find.text('المنطقة الإدارية'), findsOneWidget);
    await tester.tap(find.text('إحداثيات'));
    await tester.pumpAndSettle();
    expect(find.text('خط العرض'), findsOneWidget);
    expect(find.text('خط الطول'), findsOneWidget);
  });
}
