import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

List<ContextMenuButtonItem> _items(int count) => <ContextMenuButtonItem>[
  for (int i = 0; i < count; i++)
    ContextMenuButtonItem(label: '项$i', onPressed: () {}),
];

Widget _wrap(
  Widget child, {
  Size size = const Size(400, 700),
  ThemeData? theme,
}) {
  return MaterialApp(
    theme: theme,
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: Scaffold(body: Stack(children: <Widget>[child])),
    ),
  );
}

OhosTextSelectionToolbar _toolbar(List<ContextMenuButtonItem> items) {
  return OhosTextSelectionToolbar(
    anchorX: 150,
    anchorTop: 300,
    anchorBottom: 340,
    gapAbove: 22,
    gapBelow: 22,
    buttonItems: items,
  );
}

/// 胶囊容器（带菜单内边距的那层）。
final Finder _capsule = find.byWidgetPredicate(
  (Widget w) =>
      w is Container &&
      w.padding == const EdgeInsets.all(OhosSelectionTheme.menuPadding),
);

void main() {
  testWidgets('项少时不出溢出按钮，宽度够用', (tester) async {
    await tester.pumpWidget(_wrap(_toolbar(_items(3))));
    // 溢出按钮始终是第一个子节点，但没溢出时不绘制 → 只有 hitTestable 找不到它。
    expect(find.byIcon(Icons.expand_more_rounded).hitTestable(), findsNothing);
    expect(find.text('项0').hitTestable(), findsOneWidget);
    expect(find.text('项2').hitTestable(), findsOneWidget);
  });

  testWidgets('项多时收起右侧，按钮在行尾右侧', (tester) async {
    await tester.pumpWidget(
      _wrap(_toolbar(_items(10)), size: const Size(300, 700)),
    );
    final Finder nav = find.byIcon(Icons.expand_more_rounded).hitTestable();
    expect(nav, findsOneWidget);
    // 第一项必须可见（收的是右端），末项被收进二级菜单。
    expect(find.text('项0').hitTestable(), findsOneWidget);
    expect(find.text('项9').hitTestable(), findsNothing);

    // 按钮在最右端：它所在的按钮盒子右边就是胶囊内容的右边界
    // （图标本身比按钮窄，要量按钮盒子而不是 Icon）。
    final Rect navBox = tester.getRect(
      find
          .ancestor(of: nav, matching: find.byType(DecoratedBox))
          .first,
    );
    final Rect capsule = tester.getRect(_capsule);
    expect(
      navBox.right,
      closeTo(capsule.right - OhosSelectionTheme.menuPadding, 0.5),
    );
    // 而且确实排在这一行可见项的右边。
    expect(navBox.left, greaterThan(tester.getRect(find.text('项0')).right));
  });

  testWidgets('点箭头展开二级菜单（只显示被收起的项），再点收回', (tester) async {
    await tester.pumpWidget(
      _wrap(_toolbar(_items(10)), size: const Size(300, 700)),
    );
    await tester.tap(find.byIcon(Icons.expand_more_rounded).hitTestable());
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.expand_less_rounded).hitTestable(), findsOneWidget);
    expect(find.text('项9').hitTestable(), findsOneWidget);
    expect(find.text('项0').hitTestable(), findsNothing);

    await tester.tap(find.byIcon(Icons.expand_less_rounded).hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('项0').hitTestable(), findsOneWidget);
    expect(find.text('项9').hitTestable(), findsNothing);
  });

  testWidgets('展开态宽度不小于「4 个字」', (tester) async {
    await tester.pumpWidget(
      _wrap(_toolbar(_items(10)), size: const Size(300, 700)),
    );
    await tester.tap(find.byIcon(Icons.expand_more_rounded).hitTestable());
    await tester.pumpAndSettle();
    final Rect capsule = tester.getRect(_capsule);
    expect(
      capsule.width,
      greaterThanOrEqualTo(
        OhosSelectionTheme.menuOverflowMinWidth +
            OhosSelectionTheme.menuPadding * 2 -
            0.5,
      ),
    );
  });

  testWidgets('展开/收起有快速的形变动画', (tester) async {
    await tester.pumpWidget(
      _wrap(_toolbar(_items(10)), size: const Size(300, 700)),
    );
    final double collapsedHeight = tester.getSize(_capsule).height;
    await tester.tap(find.byIcon(Icons.expand_more_rounded).hitTestable());
    await tester.pump();
    await tester.pump(OhosSelectionTheme.menuOverflowAnimationDuration ~/ 2);
    final double midHeight = tester.getSize(_capsule).height;
    expect(midHeight, greaterThan(collapsedHeight));
    await tester.pumpAndSettle();
    expect(tester.getSize(_capsule).height, greaterThan(midHeight));
  });

  testWidgets('高度与字号按缩放后的主题值落地', (tester) async {
    await tester.pumpWidget(_wrap(_toolbar(_items(2))));
    expect(_capsule, findsOneWidget);
    expect(tester.getSize(_capsule).height, OhosSelectionTheme.menuToolbarHeight);
    final Text text = tester.widget<Text>(find.text('项0'));
    expect(text.style?.fontSize, OhosSelectionTheme.menuFontSize);
  });

  testWidgets('底色 = 背景色泛白一点点，不再模糊', (tester) async {
    const Color background = Color(0xFF123456);
    await tester.pumpWidget(
      _wrap(
        _toolbar(_items(2)),
        theme: ThemeData(scaffoldBackgroundColor: background),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    final Container container = tester.widget<Container>(
      find.byWidgetPredicate((Widget w) => w is Container && w.color != null),
    );
    expect(
      container.color,
      OhosSelectionTheme.whitenMenuBackground(background),
    );
    // 必须比原背景更「白」：三个通道都不减，且整体确实变亮。
    expect(container.color!.r, greaterThanOrEqualTo(background.r));
    expect(container.color!.g, greaterThanOrEqualTo(background.g));
    expect(container.color!.b, greaterThanOrEqualTo(background.b));
    expect(container.color, isNot(background));
    expect(container.color!.a, background.a);
  });

  test('深色背景也会变亮，而不是变暗', () {
    const Color dark = Color(0xFF000000);
    final Color whitened = OhosSelectionTheme.whitenMenuBackground(dark);
    expect(whitened.r, greaterThan(0));
    expect(whitened.g, greaterThan(0));
    expect(whitened.b, greaterThan(0));
    // 深色下也要保持不透明，别把深色页面透出来。
    expect(whitened.a, 1);
  });
}
