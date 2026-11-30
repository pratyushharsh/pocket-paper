import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_paper/controller/print_job_controller.dart';
import 'package:pocket_paper/decoder/esc_pos_decoder.dart';
import 'package:pocket_paper/ui/paper_roll_view.dart';

void main() {
  testWidgets('a decoded receipt is rendered on the paper roll', (
    tester,
  ) async {
    final controller = PrintJobController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PaperRollView(controller: controller)),
      ),
    );

    final receipt = <int>[
      0x1B,
      0x40,
      0x1B,
      0x61,
      0x01,
      ...'RECEIPT #001\n'.codeUnits,
      0x1B,
      0x61,
      0x00,
      ...'Espresso                  3.50\n'.codeUnits,
      0x1D,
      0x56,
      0x00,
    ];
    controller.addElements(EscPosDecoder().decode(Uint8List.fromList(receipt)));
    await tester.pumpAndSettle();

    expect(find.textContaining('RECEIPT #001', findRichText: true), findsOne);
    expect(find.textContaining('Espresso', findRichText: true), findsOne);
    expect(tester.takeException(), isNull);
  });
}
