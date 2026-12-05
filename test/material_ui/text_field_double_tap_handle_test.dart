import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide SelectionArea;

/// 回归：可输入文本里，双击的**第二击落在选择手柄图形上**时，选词必须仍然生效。
///
/// ## 成因
///
/// 选区手柄（球 + 杆）画在根 `Overlay` 的最上层，命中测试到它就终止。而双击的
/// 两次落点几乎相同，第一击又常常正好把光标放在那里（`TextField` 聚焦后折叠手柄
/// 就贴在光标上、杆正好压在这行光标处），于是**第二击几乎必然打在手柄上**：
/// 文本侧的 `TapAndDragGestureRecognizer` 收不到这一击，`consecutiveTapCount`
/// 停在 1，`onDoubleTapDown` 永不触发 —— 表现为「第二下点到手柄就选不了文本」。
///
/// 手柄在 `Overlay` 下，`EditableTextState` 不可达（祖先链里没有文本），
/// 所以「把事件透传给下层」也修不了（球挂在文字行之外，那里根本没有文字）。
///
/// ## 修复
///
/// 由手柄自己识别「这是双击的第二击」并主动把选词转发给所属文本
/// （见 selection_handle.dart 的 `_HandleTapRelay`）。
const String _text = 'internationalization hello world second sentence here';

Future<void> _pump(WidgetTester tester, {Widget? child}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(8),
          child:
              child ??
              TextField(
                controller: TextEditingController(text: _text),
                style: const TextStyle(fontSize: 16, height: 1.7),
              ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 只读选区控件（`SelectableText`）的同一场景。
Future<void> _pumpSelectableText(WidgetTester tester) => _pump(
  tester,
  child: const SelectableText(
    _text,
    style: TextStyle(fontSize: 16, height: 1.7),
  ),
);

Future<void> _tapAt(WidgetTester tester, Offset position) async {
  final TestGesture gesture = await tester.startGesture(
    position,
    kind: PointerDeviceKind.touch,
  );
  await gesture.up();
  await tester.pump(const Duration(milliseconds: 20));
  await tester.pumpAndSettle();
}

Finder get _handles => find.byWidgetPredicate(
  (Widget widget) =>
      widget is CustomPaint && widget.painter is OhosSelectionHandlePainter,
);

TextSelection _selection(WidgetTester tester) => tester
    .widget<EditableText>(find.byType(EditableText))
    .controller
    .selection;

String _selectedText(WidgetTester tester) {
  final TextSelection selection = _selection(tester);
  if (!selection.isValid || selection.isCollapsed) {
    return '';
  }
  return selection.textInside(_text);
}

/// 手柄**球心**的全局坐标（起手柄球在上、止手柄/折叠光标球在下）。
Offset _ballCenter(WidgetTester tester, int index) {
  final CustomPaint paint = tester.widget<CustomPaint>(_handles.at(index));
  final OhosSelectionHandlePainter painter =
      paint.painter! as OhosSelectionHandlePainter;
  final OhosHandleMetrics metrics = OhosHandleMetrics.forLineHeight(
    painter.textLineHeight,
  );
  final Rect rect = tester.getRect(_handles.at(index));
  final double centerY = painter.ballAbove
      ? metrics.startBallCenterY
      : metrics.endBallCenterY;
  return rect.topLeft + Offset(metrics.ballCenterX, centerY);
}

void main() {
  testWidgets('双击第二击落在折叠手柄的球上仍能选词', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);

      // 第一击：放光标，折叠光标手柄随即出现（球挂在文字行下方）。
      final Offset wordPosition =
          tester.getTopLeft(find.byType(EditableText)) + const Offset(60, 8);
      await _tapAt(tester, wordPosition);
      expect(_selection(tester).isCollapsed, isTrue, reason: '单击应只放光标');
      expect(_handles, findsOneWidget, reason: '光标处应出现折叠手柄');

      // 第二击：正好打在球心上 —— 这是用户报告的落点。
      await _tapAt(tester, _ballCenter(tester, 0));
      expect(
        _selectedText(tester),
        'internationalization',
        reason: '第二击落在手柄球上时，双击选词不能被手柄吞掉',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('双击第二击落在起手柄的球上仍能选词', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);

      // 先双击选出一个词，让起/止两个手柄都出现。
      final Offset wordPosition =
          tester.getTopLeft(find.byType(EditableText)) + const Offset(60, 8);
      await _tapAt(tester, wordPosition);
      await _tapAt(tester, wordPosition);
      expect(_handles, findsNWidgets(2));

      // 在另一个词上双击：第一击落文字、第二击落起手柄的球。
      await tester.pump(const Duration(milliseconds: 400));
      final Offset otherWord =
          tester.getTopLeft(find.byType(EditableText)) + const Offset(220, 8);
      await _tapAt(tester, otherWord);
      await _tapAt(tester, _ballCenter(tester, 0));
      expect(
        _selectedText(tester),
        isNotEmpty,
        reason: '第二击落在起手柄球上时仍应选出词',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('连续两轮双击都能选词', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);

      final Offset first =
          tester.getTopLeft(find.byType(EditableText)) + const Offset(60, 8);
      await _tapAt(tester, first);
      await _tapAt(tester, _ballCenter(tester, 0));
      expect(_selectedText(tester), 'internationalization');

      // 换一个词，再双击一轮（手柄不会重建，验证不是「一次性」修复）。
      await tester.pump(const Duration(milliseconds: 400));
      final Offset second =
          tester.getTopLeft(find.byType(EditableText)) + const Offset(220, 8);
      await _tapAt(tester, second);
      await _tapAt(tester, _ballCenter(tester, 0));
      expect(
        _selectedText(tester),
        isNotEmpty,
        reason: '第二轮双击同样不能被手柄吞掉',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('拖动止手柄仍然能改选区（不误伤拖拽）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);

      final Offset wordPosition =
          tester.getTopLeft(find.byType(EditableText)) + const Offset(60, 8);
      await _tapAt(tester, wordPosition);
      await _tapAt(tester, wordPosition);
      expect(_handles, findsNWidgets(2));

      await tester.pump(const Duration(milliseconds: 400));
      final TextSelection before = _selection(tester);
      final TestGesture drag = await tester.startGesture(
        _ballCenter(tester, 1),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 20));
      await drag.moveBy(const Offset(60, 0));
      await tester.pump(const Duration(milliseconds: 20));
      await drag.moveBy(const Offset(60, 0));
      await tester.pump(const Duration(milliseconds: 20));
      await drag.up();
      await tester.pumpAndSettle();

      expect(
        _selection(tester).extentOffset,
        greaterThan(before.extentOffset),
        reason: '拖动止手柄必须仍然能扩大选区',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('停留后再单击手柄不改选区（不误伤单击切换工具栏）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);

      final Offset wordPosition =
          tester.getTopLeft(find.byType(EditableText)) + const Offset(60, 8);
      await _tapAt(tester, wordPosition);
      await _tapAt(tester, wordPosition);
      final TextSelection before = _selection(tester);

      // 等过双击窗口，再单击起手柄：应只切换工具栏，不动选区。
      await tester.pump(const Duration(milliseconds: 600));
      await _tapAt(tester, _ballCenter(tester, 0));
      final TextSelection after = _selection(tester);
      expect(after.baseOffset, before.baseOffset);
      expect(after.extentOffset, before.extentOffset);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('SelectableText：双击第二击落在折叠手柄球上仍能选词', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pumpSelectableText(tester);

      final Offset wordPosition =
          tester.getTopLeft(find.byType(EditableText)) + const Offset(60, 8);
      await _tapAt(tester, wordPosition);
      expect(_handles, findsOneWidget, reason: '单击后应出现折叠手柄');

      await _tapAt(tester, _ballCenter(tester, 0));
      expect(
        _selectedText(tester),
        'internationalization',
        reason: 'SelectableText 的第二击落在手柄球上时同样要能选词',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
