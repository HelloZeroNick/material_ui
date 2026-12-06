import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 回归测试：可输入文本（TextField / SelectableText / SearchBar）的选区菜单
/// 在鸿蒙上必须换成原生样式的 [OhosTextSelectionToolbar]。
///
/// 背景：这三处的默认 `contextMenuBuilder` 原本直接返回
/// `AdaptiveTextSelectionToolbar.editableText(...)`，而该构造函数不带
/// `SelectableRegionState`（state == null），于是工具栏 build 里的鸿蒙分支被
/// 跳过、退回 Material 胶囊样式。修复方式是改走
/// `buildEditableTextSelectionMenu`。
void main() {
  testWidgets('TextField 长按选中后使用鸿蒙工具栏', (tester) async {
    // isOhosPlatform 读的是 defaultTargetPlatform；必须在 testWidgets 内部设置，
    // 并在结束前复位（否则框架会报 foundation debug variable 被改动）。
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    final TextEditingController controller = TextEditingController(text: 'hello world');
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              child: TextField(controller: controller),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(TextField));
    await tester.pumpAndSettle();

    expect(find.byType(OhosTextSelectionToolbar), findsOneWidget);
    expect(find.byType(TextSelectionToolbar), findsNothing);

    debugDefaultTargetPlatformOverride = null;
  });
}