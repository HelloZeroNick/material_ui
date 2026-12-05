# 把 PiliPlus 的 material_ui shim 下沉进真实包

## 1. 背景与目标

Flutter 3.47 上游把 Material/Cupertino 从 SDK 拆成独立 pub 包，PiliPlus 的 import
全部改成了 `package:material_ui/...`。鸿蒙 fork 的 SDK 里 Material 尚未拆出，
PiliPlus 因此在 `packages/material_ui` 放了一个 **映射 shim**：
`export 'package:flutter/material.dart' hide <替换名单>` + 一批「SDK 补丁等价实现」。

本仓库是 **真实的 material_ui 包**（上游 flutter/packages 的 fork，ohos 适配）。
本次改动把 shim 的全部功能下沉进来，使 PiliPlus 可以 `path:` 或 git 直接依赖本包，
删掉 shim。目标：

- PiliPlus 的 `lib/**` 相对上游的 import 行**不再需要任何适配**；
- shim 的行为（鸿蒙选择体系、自适应波纹、手势注入、公开面补丁）在本包内
  以「改自己源码」的方式等价实现。

## 2. 三层迁移策略

shim 的文件按「能否落进本包源码」分三层处置：

| 层 | 判据 | 处置 | 文件 |
| --- | --- | --- | --- |
| L1 纯新增 | 本包没有对应物 | 原样搬入 `lib/src/`，只改 import | `selection_*`（12 个）、`ohos_selection_theme`、`arkui_scroll_physics`、`ripple/`（3 个）、`selection_region_ext` |
| L2 就地合并 | 本包有同源源码 | 把 shim 的 diff 打进真源码，**不留包装类** | `theme`、`ink_well`、`navigation_drawer`、`bottom_sheet`、`scaffold`、`selectable_text`、`text_field`、`selection_area`、`adaptive_text_selection_toolbar`、`tabs` |
| L3 widgets 层副本 | 类在 `flutter/widgets`，本包无源码 | 放 `lib/src/compat/`，barrel 对 widgets 转出加 `hide` | `scrollable`、`scrollable_helpers`、`page_view`、`draggable_scrollable_sheet`、`paragraph`、`rich_text`、`text` |

### 2.1 为什么 L2 不留包装类

shim 只能用「同名包装 + barrel hide」因为改不了 SDK。本包就是 Material 本身，
包装会造出**第二套类型**（两个 `ThemeData`、两个 `MaterialLocalizations`），
`Theme.of` / `debugCheckHasMaterialLocalizations` 会查不到正确的继承链。
所以 L2 一律改真源码：

| shim 文件 | 本包落点 | 等价改动 |
| --- | --- | --- |
| `compat/theme.dart` | `src/theme.dart` | `Theme.build` 经 `_withRippleSplash` 注入；`AnimatedTheme`/`_InheritedTheme.wrap` 自动幂等 |
| `compat/ink_well.dart` | `src/ink_well.dart` | `_createSplash` 过 `resolveSplashFactory` |
| `compat/material.dart` / `compat/scaffold.dart` | 无需改动 | Theme 注入已覆盖 `Theme.of` 的所有读取方 |
| `compat/navigation_drawer.dart` | `src/navigation_drawer.dart` | `flex` 参数 + 目的地 `Material(transparency)` |
| `compat/bottom_sheet.dart` | `src/bottom_sheet.dart` | `typedef BottomSheetState<T>`、`childKey`、`handleDrag*` |
| `generated/bottom_sheet_defaults_m3.g.dart` | 同名文件 | `typedef BottomSheetDefaultsM3` |
| `compat/scaffold.dart` + `compat/standard_bottom_sheet.dart` | `src/scaffold.dart` | `StandardBottomSheet(State)` 去私有 + 泛型化；`PersistentBottomSheetController` 公开构造 + `isLocalHistoryEntry`；`ScaffoldFeatureController` 公开 `widget`/`completer` |
| `selection_widgets.dart` | `src/selectable_text.dart` / `src/text_field.dart` | ohos 分支默认 `ohosTextSelectionHandleControls`；`selectAllOnFocus = false` |
| `selection_adaptive_toolbar.dart` | `src/adaptive_text_selection_toolbar.dart` | `buttonItems` 构造抓取 `SelectionMenuSelectionCache.currentState`；ohos 分支补分享按钮 + 胶囊工具栏 |
| `selection_area.dart`（包装） | `src/selection_area.dart`（真类） | `SelectionAreaState.build` 内：指针跟踪、ohos 手柄/放大镜、菜单缓存、`EdgeClampingSelectionScope`、`HorizontalScrollPriorityGuard` |
| `compat/tabs.dart` | `src/tabs.dart` | `TabBarView` 加 `scrollDirection`/`hitTestBehavior`/`horizontalDragGestureRecognizer`，内部 `PageView` 换 `compat.PageView` 透传 |

## 3. 与 shim 的行为差异

| 点 | shim | 本包 | 影响 |
| --- | --- | --- | --- |
| `TargetPlatform.ohos` | 用 `toString()` 比较规避（兼容官方 SDK CI） | 直接使用真实枚举分支 | 本包**只能**在鸿蒙 SDK 上编译 |
| `Text`/`RichText`/`RenderParagraph` | barrel hide SDK 名 | 仍 hide，但 compat `Text` **extends SDK `Text`** | `find.text()`/`is Text` 判断不失效 |
| cupertino_ui | 本地 shim → `flutter/cupertino.dart` | git 依赖 `HelloZeroNick/cupertino_ui`（ohos fork，17 处 ohos 分支） | pub 版不认 `ohos`，编译失败 |
| `selection_widgets.dart` / `selection_adaptive_toolbar.dart` | 独立文件 | **已删除**，语义并入真源码 | 公开名不变，但 `import 'package:material_ui/src/selection_widgets.dart'` 会 404 |

## 4. 宿主接入须知

1. **同时 import `cupertino_ui` 的文件**必须 `hide` 被本包替换的 widgets 层名
   （至少 `Text`；用到哪个 hide 哪个）——fork 的 `cupertino_ui` 会把 SDK widgets
   再导出一次。上游 `bggRGjQaUbCoE/PiliPlus` 不需要这步，因为它跑官方 SDK。
2. **`flutter_localizations` 不要 import**。`GlobalMaterialLocalizations.delegates`
   （内含 Cupertino/Material/Widgets 三个 delegate）由本包提供。
3. 启动时注入业务动作：
   ```dart
   SelectionMenuConfig.shareText = ShareUtils.shareText;
   SelectionMenuConfig.openLink = PageUtils.handleWebview;
   SelectionMenuConfig.searchText = (String keyword) => ...;
   installOhosTextMagnifier();
   ```
   不注入则选择菜单没有分享 / 打开 / 站内搜索三项（其余功能不受影响）。
4. `SelectionMenuSelectionCache` / `notifySelectionChanged` 等由本包内部维护，
   宿主侧 `SelectableRegionStateExt` 从 `package:material_ui/selection_region_ext.dart`
   转出即可。

## 5. 验证

```bash
dart analyze lib          # 0 issue
dart analyze test         # 0 error
dart analyze example      # 0 error
flutter test test/material_ui   # 87/87（含 TabBarView 三参数用例）
```

冒烟测试 `test/material_ui/`（24 个文件 + `support/`）从 shim 时代的测试同步而来，
其中 3 个依赖 app 业务模型（grpc / reply_item）的用例改成了包内等价 fixture
（`support/selection_text.dart`、`support/reply_copy_dialog.dart`）。

## 6. 已知边界

- `lib/common/widgets/flutter/text_field/**`（上游 L3，耦合业务模型）**不在**本包，
  宿主保留自己的 vendored 副本；本包的 `EditableText` 即 SDK 版本。
- `compat/scrollable.dart` 自带 `_ScrollableScope`，与 SDK 各一份。SDK 内部
  `Scrollbar`/`ReorderableListView`/`DropdownMenu` 的 `Scrollable.of` 反查在
  副本子树内会落空——这是 shim 时代既有的「约束一」，未在本包引入或放大。
- 官方（非 ohos）Flutter SDK 无法编译本包；上游 CI 的 `flutter-version: 3.47.x`
  （subosito 官方版）跑不了本包的 `dart analyze`，宿主 CI 需改用 gitcode fork。
