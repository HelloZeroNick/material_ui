import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 回归：`SelectionArea` 里长按拖选到视口边缘时，必须自动滚动继续选下去。
///
/// ## 成因
///
/// `SelectableRegion` **没有任何自动滚动实现**。长按拖选的
/// `_handleTouchLongPressMoveUpdate` 只有一行
/// `_selectEndTo(offset: details.globalPosition, ...)` —— 把选区端点移到手指
/// 当前坐标。手指移出屏幕后坐标还在屏幕外，内容不滚动，于是只能选到当前这一屏。
///
/// 这跟「纵向拖动归祖先 `Scrollable`」不冲突：那说的是未长按时的拖动
/// （`TapAndHorizontalDragGestureRecognizer` 只认横向）。一旦进入长按，
/// 滚动容器已经输掉竞技场，没有任何一方负责滚动。
///
/// ## 修复
///
/// `selection_autoscroll.dart` 的 [VerticalSelectionAutoScrollGuard]：
/// `Listener` 旁听指针事件（不参与竞技场，不影响长按选词），判定进入长按拖选后，
/// 在指尖越过视口上下边缘时用 `Ticker` 逐帧推进 `ScrollPosition`。
/// 选区端点由 SDK 按手指坐标维护，内容一滚，同一屏幕坐标就落到新文字上，
/// 选区自然延伸。
const double _rowHeight = 48;

Future<ScrollController> _pumpList(WidgetTester tester, {int rows = 40}) async {
  final ScrollController controller = ScrollController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SelectionArea(
          child: ListView(
            controller: controller,
            children: <Widget>[
              for (int i = 0; i < rows; i++)
                SizedBox(
                  height: _rowHeight,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      '段落$i 内容用于占位撑满屏幕产生滚动效果。',
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

/// 长按第一段并按住不放。
Future<TestGesture> _longPressFirstRow(WidgetTester tester) async {
  final Offset start = tester.getCenter(find.textContaining('段落0 '));
  final TestGesture gesture = await tester.startGesture(
    start,
    kind: PointerDeviceKind.touch,
  );
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
  return gesture;
}

int _selectionLength() =>
    SelectionMenuSelectionCache.plainText?.length ?? 0;

/// 选区覆盖到的最大段落序号；没选中任何段落时返回 -1。
int _lastSelectedParagraph() {
  final String? text = SelectionMenuSelectionCache.plainText;
  if (text == null || text.isEmpty) {
    return -1;
  }
  int last = -1;
  for (final RegExpMatch match
      in RegExp(r'段落(\d+) ').allMatches(text)) {
    final int index = int.parse(match.group(1)!);
    if (index > last) {
      last = index;
    }
  }
  return last;
}

/// 视口里当前可见的最大段落序号。
int _lastVisibleParagraph(ScrollController controller) {
  final double bottom =
      controller.offset + controller.position.viewportDimension;
  // 每段 48vp（见 _pumpList）。
  return (bottom / _rowHeight).floor();
}

void main() {
  testWidgets('长按拖到视口底部之外会持续滚动，选区跟着延伸', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final ScrollController controller = await _pumpList(tester);
      expect(controller.offset, 0);

      final TestGesture gesture = await _longPressFirstRow(tester);
      final int lengthBefore = _selectionLength();

      // 拖到视口下方之外并保持按住。
      final Rect viewport = tester.getRect(find.byType(ListView));
      await gesture.moveTo(Offset(viewport.center.dx, viewport.bottom + 60));
      for (int i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      // 阈值要卡在「没有守卫时的滚动量」之上：实测 SDK 自身在越界时只把
      // 端点移到屏幕边缘（offset 约 60），继续按住不会滚。守卫启用后会持续
      // 推进（实测 460+），所以 200 能区分「守卫生效」与「只是端点跟随」。
      expect(
        controller.offset,
        greaterThan(200),
        reason: '指尖越过视口下边缘后必须持续自动滚动（不是只跟到边缘）',
      );
      expect(
        _selectionLength(),
        greaterThan(lengthBefore),
        reason: '滚动后选区应延伸到新出现的文字上',
      );

      await gesture.up();
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('长按拖到视口顶部之外会向上滚动', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final ScrollController controller = await _pumpList(tester);
      // 先滚到中间，再往上拖。
      controller.jumpTo(400);
      await tester.pumpAndSettle();
      final double startOffset = controller.offset;
      expect(startOffset, 400);

      final Offset start = tester.getCenter(find.textContaining('段落8 '));
      final TestGesture gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));

      final Rect viewport = tester.getRect(find.byType(ListView));
      await gesture.moveTo(Offset(viewport.center.dx, viewport.top - 60));
      for (int i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(
        controller.offset,
        lessThan(startOffset),
        reason: '指尖越过视口上边缘后必须向上滚动',
      );

      await gesture.up();
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('长按后只在视口内部拖动时不会自动滚动', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final ScrollController controller = await _pumpList(tester);

      final TestGesture gesture = await _longPressFirstRow(tester);
      // 只在视口中间移动，远离上下边缘。
      await gesture.moveBy(const Offset(0, 100));
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(
        controller.offset,
        0,
        reason: '指尖还在视口内时不该抢滚动（用户可能只是在挪端点）',
      );

      await gesture.up();
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('普通拖动滚动不受影响', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final ScrollController controller = await _pumpList(tester);

      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();

      expect(
        controller.offset,
        greaterThan(0),
        reason: '没有长按时，纵向拖动仍归滚动容器',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('抬起后停止滚动', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final ScrollController controller = await _pumpList(tester);

      final TestGesture gesture = await _longPressFirstRow(tester);
      final Rect viewport = tester.getRect(find.byType(ListView));
      await gesture.moveTo(Offset(viewport.center.dx, viewport.bottom + 60));
      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      final double afterUp = controller.offset;

      // 抬起后继续走帧，位置不能再变。
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        controller.offset,
        afterUp,
        reason: '手指抬起后必须停止自动滚动',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('滚动后选区必须覆盖到新出现的段落（不只是滚动前那一屏）', (tester) async {
    // 回归：自动滚动只推进了 ScrollPosition，SDK 不会因此重算选区端点
    // （它只在指针 move 时派发 SelectionEdgeUpdateEvent）。表现为「滚是滚了，
    // 但选区停在滚动前那一屏」——实测滚到段落 24，选区只到段落 13。
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final ScrollController controller = await _pumpList(tester, rows: 60);

      final TestGesture gesture = await _longPressFirstRow(tester);
      final Rect viewport = tester.getRect(find.byType(ListView));
      await gesture.moveTo(Offset(viewport.center.dx, viewport.bottom + 60));
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      final int lastSelected = _lastSelectedParagraph();
      final int lastVisible = _lastVisibleParagraph(controller);

      expect(
        controller.offset,
        greaterThan(200),
        reason: '前置条件：应当已经自动滚动',
      );
      expect(
        lastSelected,
        greaterThanOrEqualTo(lastVisible - 1),
        reason: '选区要跟着滚出去的内容延伸：'
            '滚动后可见到段落$lastVisible，但选区只到段落$lastSelected',
      );

      await gesture.up();
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('滚出视口后重派端点不产生 NaN（不触发 drag target 断言）', (tester) async {
    // 回归：内容滚出视口后，段落的 getTransformTo 会算出非有限值，_clamp 拿这个
    // 退化的行矩形去 clamp 坐标就得到 NaN。NaN 顺着事件传到 SDK，在
    // EdgeDraggingAutoScroller._scroll 里触发
    // 「Drag target size is larger than scrollable size」断言（真机报错文本）。
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final ScrollController controller = await _pumpList(tester, rows: 200);

      final TestGesture gesture = await _longPressFirstRow(tester);
      final Rect viewport = tester.getRect(find.byType(ListView));
      // 横向同时拖出视口，逼出 NaN 分支。
      await gesture.moveTo(Offset(viewport.right + 200, viewport.bottom + 80));
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      // 断言没炸就说明 NaN 没有传进 SDK；再确认滚动确实发生了。
      expect(controller.offset, greaterThan(0));
      expect(tester.takeException(), isNull,
          reason: '重派端点事件不该把 NaN 坐标传给 SDK');

      await gesture.up();
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
