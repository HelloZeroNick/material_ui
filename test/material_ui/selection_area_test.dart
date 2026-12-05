import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
// 故意只在这里用 shim 的 SelectionArea，其余控件取 SDK 版本。
import 'package:material_ui/material_ui.dart' as shim;

/// 回归测试：`SelectionArea` 的默认上下文菜单必须能正常弹出。
///
/// 背景见 `packages/material_ui/lib/src/selection_area.dart`：SDK 默认的
/// `AdaptiveTextSelectionToolbar.selectableRegion` 在选区端点滚出视口时会
/// 抛 `Null check operator used on a null value`，本 shim 换了一条 null 安全的
/// 锚点路径。这里保证：
/// 1. shim 的 `SelectionArea` 能被挂载、能被长按选中；
/// 2. 默认菜单项（复制/全选）正常构建，构建过程中不抛异常；
/// 3. 内部多插的那层 SelectionContainer 不会阻断长按选中（见下方 pump 的说明）。
void main() {
  testWidgets('shim SelectionArea 长按后弹出默认上下文菜单', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: shim.SelectionArea(
            child: const Center(child: Text('hello world')),
          ),
        ),
      ),
    );

    // shim 在 SelectionArea 内部多插了一层 SelectionContainer（越界夹取用），
    // SelectionContainer 的注册依赖 hasContent 的逐帧传播，多泵几帧让注册链稳定，
    // 否则长按会落在 `_selectable == null` 的空窗期（真机上天然有很多帧，不会踩到）。
    for (int i = 0; i < 4; i++) {
      await tester.pump();
    }
    await tester.longPress(find.text('hello world'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // 菜单项由 contextMenuButtonItems 生成，文案来自
    // DefaultMaterialLocalizations（en）。
    expect(find.text('Copy'), findsOneWidget);
  });
}
