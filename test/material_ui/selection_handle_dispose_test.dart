// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/// 鸿蒙选区手柄拖动（`_HandleTapRelay`）的两个真机回归：
///
/// 1. 拖动途中手柄被移除：按下时的命中结果被缓存，后续 move/up 仍派发到**已卸载**
///    的 State，`context.findRenderObject()` 抛
///    「This widget has been unmounted, so the State no longer has a context」。
/// 2. 拖动落点被投影到**首行**中线（复用了双击选词的 `_clampToTextRow`），
///    手指往下一拖端点就跳回第一行：表现为「一拖就整段被选中」，端点越过另一端
///    还会让选区反向。
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as m;

Finder _ohosHandles() => find.byWidgetPredicate(
  (Widget widget) =>
      widget is CustomPaint &&
      (widget.painter?.runtimeType.toString().contains(
            'OhosSelectionHandlePainter',
          ) ??
          false),
);

const String _fourLines =
    'line one abc\nline two def\nline three ghi\nline four jkl';

Future<void> _pumpSelectableText(WidgetTester tester, String text) async {
  await tester.pumpWidget(
    m.MaterialApp(
      home: m.Scaffold(
        body: Center(
          child: SizedBox(
            width: 240,
            child: m.SelectableText(text, style: const TextStyle(fontSize: 20)),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 长按第 [line] 行（0 起）中间，选中一个词并弹出手柄。
Future<void> _longPressWord(WidgetTester tester, {required int line}) async {
  final Rect rect = tester.getRect(find.byType(m.SelectableText));
  final double lineHeight = rect.height / _fourLines.split('\n').length;
  final TestGesture gesture = await tester.startGesture(
    rect.topLeft + Offset(rect.width / 2, lineHeight * line + lineHeight / 2),
    kind: PointerDeviceKind.touch,
  );
  addTearDown(gesture.removePointer);
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
  await gesture.up();
  await tester.pumpAndSettle();
}

RenderEditable _editable(WidgetTester tester) =>
    tester.allRenderObjects.whereType<RenderEditable>().first;

void main() {
  testWidgets(
    '拖动手柄期间手柄被移除：不应在已卸载的 State 上取 context',
    (WidgetTester tester) async {
      await _pumpSelectableText(tester, 'hello world this is a test');
      final Rect rect = tester.getRect(find.byType(m.SelectableText));
      final TestGesture longPress = await tester.startGesture(
        rect.topLeft + const Offset(50, 10),
        kind: PointerDeviceKind.touch,
      );
      addTearDown(longPress.removePointer);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await longPress.up();
      await tester.pumpAndSettle();

      expect(_ohosHandles(), findsWidgets, reason: '长按选词后应出现鸿蒙手柄');

      final Rect handleRect = tester.getRect(_ohosHandles().first);
      final TestGesture drag = await tester.startGesture(
        handleRect.center,
        kind: PointerDeviceKind.touch,
      );
      addTearDown(drag.removePointer);
      await tester.pump();
      // 越过 kTouchSlop，进入「拖动手柄」状态。
      await drag.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '正常拖动手柄不该抛异常');

      // 拖动途中手柄被移除（选区变化 / Overlay 重建 / 所在组件销毁）。
      await tester.pumpWidget(
        m.MaterialApp(home: m.Scaffold(body: m.Text('other'))),
      );
      await tester.pump();

      // 按下时的命中结果仍指向旧手柄：move 仍会送到已卸载的 State。
      await drag.moveBy(const Offset(0, 20));
      await tester.pump();
      expect(
        tester.takeException(),
        isNull,
        reason: '手柄已卸载后继续拖动，不应在 defunct element 上取 context',
      );

      await drag.up();
      await tester.pumpAndSettle();
    },
    variant: const TargetPlatformVariant(<TargetPlatform>{TargetPlatform.ohos}),
  );

  testWidgets(
    '拖动手柄向下：端点跟手走到下一行，不跳回首行、不反向',
    (WidgetTester tester) async {
      await _pumpSelectableText(tester, _fourLines);
      await _longPressWord(tester, line: 1);
      final RenderEditable editable = _editable(tester);
      final TextSelection before = editable.selection!;
      expect(before.isValid, isTrue);
      expect(before.isCollapsed, isFalse);

      // 拖止手柄往下 40px（约两行）。
      // 取「止手柄」：车离选区末端最近的那个手柄。
      final List<TextSelectionPoint> endpoints =
          editable.getEndpointsForSelection(before);
      final Offset endPoint = editable.localToGlobal(endpoints.last.point);
      final Rect handleRect = _ohosHandles()
          .evaluate()
          .map((Element e) => tester.getRect(find.byElementPredicate((Element x) => x == e)))
          .reduce((Rect a, Rect b) =>
              (a.center - endPoint).distance <= (b.center - endPoint).distance ? a : b);
      final TestGesture drag = await tester.startGesture(
        handleRect.center,
        kind: PointerDeviceKind.touch,
      );
      addTearDown(drag.removePointer);
      await tester.pump();
      await drag.moveBy(const Offset(0, 40));
      await tester.pump();

      final TextSelection after = editable.selection!;
      expect(tester.takeException(), isNull);
      // 修复前：端点被投影到首行 => 选区反向（base > extent）或整段被选中。
      expect(
        after.isNormalized,
        isTrue,
        reason: '拖动不应把选区拖反，before=$before after=$after',
      );
      expect(
        after.extentOffset,
        greaterThan(before.extentOffset),
        reason: '端点应跟手往下走，而不是跳回首行，before=$before after=$after',
      );
      expect(
        after.baseOffset,
        lessThan(after.extentOffset),
        reason: '选区不该反向，before=$before after=$after',
      );

      await drag.up();
      await tester.pumpAndSettle();
    },
    variant: const TargetPlatformVariant(<TargetPlatform>{TargetPlatform.ohos}),
  );
}
