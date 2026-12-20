import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/utils/responsive_layout.dart';

void main() {
  testWidgets('Responsive layout selects mobile, tablet, and desktop widths', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;

    Future<void> pumpAtWidth(double width) async {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(
        MaterialApp(
          home: ResponsiveLayout(
            mobile: const Text('mobile'),
            tablet: const Text('tablet'),
            desktop: const Text('desktop'),
          ),
        ),
      );
    }

    await pumpAtWidth(390);
    expect(find.text('mobile'), findsOneWidget);

    await pumpAtWidth(800);
    expect(find.text('tablet'), findsOneWidget);

    await pumpAtWidth(1280);
    expect(find.text('desktop'), findsOneWidget);
  });
}
