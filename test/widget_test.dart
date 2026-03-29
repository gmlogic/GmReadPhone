import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gm_read_phone/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('gm_read_phone/call_log');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'hasCallLogPermission':
              return true;
            case 'requestCallLogPermission':
              return true;
            case 'getCallLogs':
              return <Map<String, Object?>>[
                {
                  'id': '1',
                  'number': '+306981007470',
                  'cachedName': 'Stavros',
                  'type': 2,
                  'date': DateTime(2026, 3, 28, 14, 30).millisecondsSinceEpoch,
                  'duration': 120,
                },
                {
                  'id': '2',
                  'number': '698 100 7470',
                  'cachedName': 'Stavros',
                  'type': 1,
                  'date': DateTime(2026, 3, 27, 11, 15).millisecondsSinceEpoch,
                  'duration': 60,
                },
                {
                  'id': '3',
                  'number': '2101234567',
                  'cachedName': 'Office',
                  'type': 2,
                  'date': DateTime(2026, 2, 20, 10, 0).millisecondsSinceEpoch,
                  'duration': 30,
                },
              ];
            case 'saveFileToDownloads':
              return 'Downloads/export_test.csv';
            default:
              return null;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'filter merges number formats and date filters the visible history',
    (tester) async {
      await tester.pumpWidget(const CallLogApp());
      await tester.pumpAndSettle();

      expect(find.text('GM Read Phone'), findsOneWidget);
      expect(find.text('Stavros'), findsWidgets);
      expect(find.text('Office'), findsWidgets);

      await tester.enterText(find.byType(TextField), '6981007470');
      await tester.pumpAndSettle();

      expect(find.text('Stavros'), findsWidgets);
      expect(find.text('Office'), findsNothing);

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      expect(find.text('Outgoing • 28/03/2026 14:30'), findsOneWidget);
      expect(find.text('Incoming • 27/03/2026 11:15'), findsOneWidget);
    },
  );
}
