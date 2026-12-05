import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;
import 'package:material_ui/src/selection_coverage.dart';

const String _text = 'AAAAAAAAAA\nBBBBBBBBBB\nCCCCCCCCCC';

Finder get _handles => find.byWidgetPredicate(
  (Widget w) => w is CustomPaint && w.painter is OhosSelectionHandlePainter,
);

/// 手柄是否真的可见（CustomPaint 在 Visibility 里被藏起来时 findsNothing 不成立，
/// 所以直接查 Visibility 的 visible）。
bool _handleVisible(WidgetTester tester, int index) {
  final Finder vis = find.descendant(
    of: find.byWidgetPredicate((Widget w) => w is Visibility),
    matching: find.byWidgetPredicate(
      (Widget w) => w is CustomPaint && w.painter is OhosSelectionHandlePainter,
    ),
  );
  final List<Visibility> boxes = tester
      .widgetList<Visibility>(find.ancestor(of: vis, matching: find.byType(Visibility)))
      .toList();
  if (index >= boxes.length) {
    return false;
  }
  return boxes[index].visible;
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('手柄所在行被浮层完全盖住 => 手柄隐藏', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: <Widget>[
                Center(
                  child: SizedBox(
                    width: 200,
                    child: shim.SelectionArea(
                      child: shim.Text(_text,
                          style: const TextStyle(fontSize: 14, height: 1.4)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final Rect r = tester.getRect(find.byType(shim.Text));
      await tester.longPressAt(Offset(r.left + 40, r.top + 30));
      await tester.pumpAndSettle();
      expect(_handles, findsNWidgets(2));
      expect(_handleVisible(tester, 0), isTrue, reason: '未覆盖时手柄应可见');

      // 运行时由 EdgeClampingSelectionScope 登记段落；这里手动登记以复现同一条件。
      SelectionTextRegistry.update(
        tester.allRenderObjects
            .where((RenderObject o) => o.runtimeType.toString().contains('RenderParagraph'))
            .toList(),
      );

      // 盖上浮层后重建
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: <Widget>[
                Center(
                  child: SizedBox(
                    width: 200,
                    child: shim.SelectionArea(
                      child: shim.Text(_text,
                          style: const TextStyle(fontSize: 14, height: 1.4)),
                    ),
                  ),
                ),
                const Positioned.fill(
                  child: AbsorbPointer(child: ColoredBox(color: Color(0xFFFFFFFF))),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(
        _handleVisible(tester, 0),
        isFalse,
        reason: '本行被完全盖住后手柄应隐藏',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('工具栏：上方行被盖住 => 放到底下', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      Widget toolbar({required bool aboveCovered}) => OhosTextSelectionToolbar(
            anchorX: 200,
            anchorTop: 300,
            anchorBottom: 340,
            gapAbove: 22,
            gapBelow: 22,
            isRowAboveCovered: aboveCovered,
            buttonItems: <ContextMenuButtonItem>[
              ContextMenuButtonItem(label: '复制', onPressed: () {}),
            ],
          );
      // 工具栏外层是撑满约束的 CustomSingleChildLayout，要量**胶囊**本身。
      Rect rectOf(WidgetTester t) => t.getRect(find.byType(DecoratedBox).first);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 700,
              child: Stack(children: <Widget>[toolbar(aboveCovered: false)]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final Rect aboveRect = rectOf(tester);
      expect(aboveRect.bottom, lessThanOrEqualTo(300),
          reason: '未覆盖时应放在选区上方（底边不高于 anchorTop），实际 ' + aboveRect.toString());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 700,
              child: Stack(children: <Widget>[toolbar(aboveCovered: true)]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final Rect belowRect = rectOf(tester);
      expect(belowRect.top, greaterThanOrEqualTo(340),
          reason: '上方被盖住时应放到选区下方（顶边不低于 anchorBottom），实际 ' + belowRect.toString());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('工具栏：下方行被盖住 => 留在上面', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 700,
              child: Stack(
              children: <Widget>[
                OhosTextSelectionToolbar(
                  anchorX: 200,
                  // 上方空间不够（会翻到下方），但下方被盖住 => 应留在上方
                  anchorTop: 30,
                  anchorBottom: 60,
                  gapAbove: 22,
                  gapBelow: 22,
                  isRowBelowCovered: true,
                  buttonItems: <ContextMenuButtonItem>[
                    ContextMenuButtonItem(label: '复制', onPressed: () {}),
                  ],
                ),
              ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // 量胶囊（外层 CustomSingleChildLayout 会撑满约束）。
      final Rect rect = tester.getRect(find.byType(DecoratedBox).first);
      // 「留在上方」= 胶囊整体在选区上方（可能被安全区往下夹一点），
      // 而不是翻到 anchorBottom(60) 之下的下方位置。
      expect(
        rect.center.dy,
        lessThan(60),
        reason: '下方被盖住时不该翻到下方，实际 ' + rect.toString(),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
