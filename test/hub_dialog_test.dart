import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:r3_controller/theme.dart';
import 'package:r3_controller/ui/connect_dialog.dart';

void main() {
  testWidgets('the Wi-Fi option asks for an address and a 6-digit code', (tester) async {
    tester.view.physicalSize = const Size(2400, 1080); // a phone in landscape
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildR3Theme(),
      home: const Scaffold(body: HubDialog(slotLabel: 'A')),
    ));
    final connect = find.widgetWithText(FilledButton, 'Connect');
    expect(tester.widget<FilledButton>(connect).onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, '192.168.1.5');
    await tester.enterText(find.byType(TextField).last, '12345');
    await tester.pump();
    expect(tester.widget<FilledButton>(connect).onPressed, isNull); // one digit short
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.pump();
    expect(tester.widget<FilledButton>(connect).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
