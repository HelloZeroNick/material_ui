import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart' as sdk_rendering;
import 'package:material_ui/material_ui.dart' as shim;
import 'package:material_ui/src/selection_coverage.dart';
import 'package:material_ui/src/compat/paragraph.dart' as compat;

const String _text = 'AAAAA BBBBB CCCCC DDDDD EEEEE FFFFF';

/// 找到本帧里的段落渲染对象，登记给覆盖检测。
int _registerParagraphs(WidgetTester tester) {
  final List<RenderObject> paragraphs = tester.allRenderObjects
      .where((RenderObject o) => o is compat.RenderParagraph || o is sdk_rendering.RenderParagraph)
      .toList();
  SelectionTextRegistry.update(paragraphs);
  return paragraphs.length;
}

void main() {
  tearDown(() {
    SelectionTextRegistry.clear();
    shim.SelectionMenuConfig.reset();
  });

  testWidgets('未被覆盖：命中文字本身 => 不算覆盖', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              child: shim.SelectionArea(
                child: shim.Text(_text, style: const TextStyle(fontSize: 14)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_registerParagraphs(tester), greaterThan(0));
    final Rect r = tester.getRect(find.byType(shim.Text));
    final int viewId = tester.view.viewId;
    expect(
      isPointCoveredByOthers(r.center, viewId),
      isFalse,
      reason: '文字上的点不该被判成被其他组件覆盖',
    );
    expect(isRowFullyCoveredByOthers(r, viewId), isFalse);
  });

  testWidgets('整行被浮层盖住 => 判定为完全覆盖', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: <Widget>[
              Center(
                child: SizedBox(
                  width: 200,
                  child: shim.SelectionArea(
                    child: shim.Text(_text, style: const TextStyle(fontSize: 14)),
                  ),
                ),
              ),
              // 直接压在文字上的一块不透明浮层
              const Positioned.fill(
                child: AbsorbPointer(
                  child: ColoredBox(color: Color(0xFFFFFFFF)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _registerParagraphs(tester);
    final Rect r = tester.getRect(find.byType(shim.Text));
    expect(
      isRowFullyCoveredByOthers(r, tester.view.viewId),
      isTrue,
      reason: '整行都在不透明浮层下，应判为完全覆盖',
    );
  });

  testWidgets('只盖住一半 => 不算完全覆盖', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: <Widget>[
              Center(
                child: SizedBox(
                  width: 200,
                  child: shim.SelectionArea(
                    child: shim.Text(_text, style: const TextStyle(fontSize: 14)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _registerParagraphs(tester);
    final Rect r = tester.getRect(find.byType(shim.Text));
    // 只盖右半行
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: <Widget>[
              Center(
                child: SizedBox(
                  width: 200,
                  child: shim.SelectionArea(
                    child: shim.Text(_text, style: const TextStyle(fontSize: 14)),
                  ),
                ),
              ),
              Positioned(
                left: r.center.dx,
                top: r.top - 2,
                width: r.width / 2,
                height: r.height + 4,
                child: const AbsorbPointer(
                  child: ColoredBox(color: Color(0xFFFFFFFF)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _registerParagraphs(tester);
    expect(
      isRowFullyCoveredByOthers(r, tester.view.viewId),
      isFalse,
      reason: '只盖住一半不该判为完全覆盖',
    );
  });
}
