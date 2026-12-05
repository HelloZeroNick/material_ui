import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Mirrors the exact usage in PiliPlus lib/common/widgets/scroll_physics.dart.
// If these three parameters are missing from TabBarView this file won't compile.
Widget _tabBarView({required List<Widget> children, TabController? controller}) =>
    TabBarView(
      controller: controller,
      hitTestBehavior: HitTestBehavior.opaque,
      horizontalDragGestureRecognizer: HorizontalDragGestureRecognizer.new,
      children: children,
    );

void main() {
  testWidgets('TabBarView 接受 scrollDirection / hitTestBehavior / recognizer', (tester) async {
    final TabController controller = TabController(length: 2, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _tabBarView(
            controller: controller,
            children: const <Widget>[Text('one'), Text('two')],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('one'), findsOneWidget);
  });

  testWidgets('scrollDirection 生效', (tester) async {
    final TabController controller = TabController(length: 2, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TabBarView(
            controller: controller,
            scrollDirection: Axis.vertical,
            children: const <Widget>[Text('one'), Text('two')],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final PageView pageView = tester.widget<PageView>(find.byType(PageView));
    expect(pageView.scrollDirection, Axis.vertical);
  });

  testWidgets('注入的 recognizer 被 PageView 采用', (tester) async {
    final TabController controller = TabController(length: 2, vsync: const TestVSync());
    addTearDown(controller.dispose);
    final HorizontalDragGestureRecognizer shared = HorizontalDragGestureRecognizer();
    addTearDown(shared.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TabBarView(
            controller: controller,
            horizontalDragGestureRecognizer: () => shared,
            children: const <Widget>[Text('one'), Text('two')],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final PageView pageView = tester.widget<PageView>(find.byType(PageView));
    expect(pageView.horizontalDragGestureRecognizer, isNotNull);
    expect(identical(pageView.horizontalDragGestureRecognizer!(), shared), isTrue);
  });
}