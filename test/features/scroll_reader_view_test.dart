import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/features/reader/widgets/scroll_reader_view.dart';

void main() {
  testWidgets('上方多页同时加载、重试和回看时保持当前页位置', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final heights = [24.0, 24.0, 900.0, 900.0, 900.0];
    Future<void> render() => tester.pumpWidget(
      MaterialApp(
        home: ScrollReaderView(
          controller: controller,
          total: heights.length,
          onPageChanged: (_) {},
          itemBuilder: (_, i) => SizedBox(key: ValueKey(i), height: heights[i]),
        ),
      ),
    );
    await render();
    controller.jumpTo(100);
    await tester.pump();
    final current = find.byKey(const ValueKey(2));
    expect(tester.getTopLeft(current).dy, -52);
    heights[0] = 800;
    heights[1] = 150;
    await render();
    expect(tester.getTopLeft(current).dy, -52);
    heights[1] = 24;
    await render();
    expect(tester.getTopLeft(current).dy, -52);
    heights[1] = 1200;
    await render();
    expect(tester.getTopLeft(current).dy, -52);
    heights[3] = 1600;
    await render();
    expect(controller.offset, 2052);
    controller.jumpTo(800);
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(const ValueKey(1))).dy, 0);
  });
}
