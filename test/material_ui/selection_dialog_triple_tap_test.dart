import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;
import 'package:material_ui/src/compat/paragraph.dart' as compat;

import 'support/reply_copy_dialog.dart';

// 真实评论形态：多段（\n）+ 每段都比较长，在 380 宽弹窗里会折行。
const String _multi = '第一段评论内容，比较长，会折行显示出来，需要多行才能放得下这段文字。\n'
    '第二段评论内容，同样比较长，也会折行，包含一些补充说明的文字内容。\n'
    '第三段。';

Future<void> _tapN(WidgetTester tester, int n, Offset pos) async {
  for (int i = 0; i < n; i++) {
    final TestGesture g =
        await tester.startGesture(pos, kind: PointerDeviceKind.touch);
    await g.up();
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('自由复制弹窗：三击选中整段，且两个手柄都落在选中文字那一行', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(builder: (BuildContext c) {
              ctx = c;
              return const SizedBox.shrink();
            }),
          ),
        ),
      );
      showReplyCopyDialog(ctx, _multi);
      await tester.pumpAndSettle();

      final Finder textFinder = find.byType(shim.Text);
      final Rect r = tester.getRect(textFinder.first);
      // 点第 1 段第一行 => 三击应选中第 1 段（含结尾 \n）
      await _tapN(tester, 3, r.topLeft + const Offset(30, 12));

      final String? selected = SelectionMenuSelectionCache.plainText;
      expect(selected, isNotNull, reason: '三击后应有选区');
      expect(
        selected,
        startsWith('第一段评论内容'),
        reason: '三击应选中所在整段，实际 ' + selected.toString(),
      );

      // 端点几何必须正常：两个手柄都要落在「该段有字形的行」上，而不是退化 / 跑到别处。
      final compat.RenderParagraph p =
          tester.allRenderObjects.whereType<compat.RenderParagraph>().first;
      final String plain = p.text.toPlainText();
      final int startOffset = plain.indexOf(selected!);
      expect(startOffset, isNonNegative);
      final SelectableRegionState st =
          tester.state<SelectableRegionState>(find.byType(SelectableRegion));
      final List<Offset> eps = st.selectionEndpoints.map((e) => e.point).toList();
      expect(eps, hasLength(2));
      // 两端不能重合（重合意味着手柄叠在一起 = 视觉上「没有手柄」）
      expect(
        (eps[0] - eps[1]).distance,
        greaterThan(1.0),
        reason: '两个手柄不应重合，实际 ' + eps.toString(),
      );
      // 端点行必须落在该段覆盖的行范围内
      final List<TextBox> selBoxes = p.getBoxesForSelection(
        TextSelection(
          baseOffset: startOffset,
          extentOffset: startOffset + selected.length,
        ),
        boxHeightStyle: BoxHeightStyle.includeLineSpacingMiddle,
      );
      final double top = selBoxes.map((b) => b.top).reduce((a, b) => a < b ? a : b);
      final double bottom =
          selBoxes.map((b) => b.bottom).reduce((a, b) => a > b ? a : b);
      for (final Offset o in eps) {
        expect(
          o.dy >= top - 1.5 && o.dy <= bottom + 1.5,
          isTrue,
          reason: '端点应在选中文字所在行范围 [' +
              top.toString() +
              ',' +
              bottom.toString() +
              ']，实际 ' +
              eps.toString(),
        );
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
