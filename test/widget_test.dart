import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:namaa/main.dart';
import 'package:namaa/competitors/local.dart';
import 'package:namaa/competitors/network_status.dart';
import 'package:namaa/competitors/sources.dart';

class EmptyHistory extends History {
  @override
  Future<List<({String path, String name, DateTime date, int count})>>
  entries() async => [];
}

void main() {
  testWidgets(
    'competition-only Arabic app shows Wi-Fi and actual source availability at mobile width',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await initializeDateFormatting('ar_SA');
      final data = DataSource(
        client: MockClient((_) async => http.Response('{"count":1}', 200)),
      );
      await tester.pumpWidget(
        Namaa(
          history: EmptyHistory(),
          data: data,
          network: Stream.value(const NetworkStatus('wifi', true)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('متصل · واي فاي'), findsOneWidget);
      await tester.tap(find.text('إحداثيات'));
      await tester.pumpAndSettle();
      expect(find.text('خط العرض'), findsOneWidget);
      expect(find.text('خط الطول'), findsOneWidget);
      await tester.tap(find.byTooltip('حالة الاتصال'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('فحص اتصال المصدر'));
      await tester.pumpAndSettle();
      expect(find.text('متصل · أعاد استجابة صحيحة'), findsOneWidget);
    },
  );
}
