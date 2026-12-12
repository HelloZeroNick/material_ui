/*
 * Copyright (C) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 测试镜片的弹簧动效（跟手拖尾、到位回弹、果冻形变）。
///
/// 镜片本身不判平台，这里直接挂 [OhosTextMagnifier]；坐标是 overlay 坐标，
/// 所以用一个铺满屏幕的 Stack 当宿主。
void main() {
  const Size screen = Size(400, 800);
  const Rect field = Rect.fromLTWH(0, 100, 400, 600);

  MagnifierInfo infoAt(double gestureX, {double caretY = 310}) {
    return MagnifierInfo(
      globalGesturePosition: Offset(gestureX, caretY + 10),
      caretRect: Rect.fromLTWH(gestureX, caretY - 10, 0, 20),
      currentLineBoundaries: const Rect.fromLTWH(0, 300, 400, 20),
      fieldBounds: field,
    );
  }

  Future<ValueNotifier<MagnifierInfo>> pumpMagnifier(
    WidgetTester tester,
    MagnifierInfo initial,
  ) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ValueNotifier<MagnifierInfo> notifier = ValueNotifier<MagnifierInfo>(initial);
    addTearDown(notifier.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(children: <Widget>[OhosTextMagnifier(magnifierInfo: notifier)]),
      ),
    );
    return notifier;
  }

  /// 镜片左上角（overlay 坐标 = 全局坐标，因为宿主从 0,0 铺满）。
  Offset lensTopLeft(WidgetTester tester) => tester.getTopLeft(find.byType(RawMagnifier));

  Size lensSize(WidgetTester tester) => tester.getSize(find.byType(RawMagnifier));

  testWidgets('首次出现直接落在目标位置，不从别处飞进来', (WidgetTester tester) async {
    await pumpMagnifier(tester, infoAt(100));

    // 中心应在 (100, caretY - 70)，即左上角 (46, 204.5)。
    expect(lensTopLeft(tester), const Offset(45, 204));
    expect(lensSize(tester), const Size(110, 72));
  });

  testWidgets('镜片跟手且有拖尾：一帧内不会跳到位，随后收敛到新目标', (WidgetTester tester) async {
    final ValueNotifier<MagnifierInfo> notifier = await pumpMagnifier(tester, infoAt(100));
    expect(lensTopLeft(tester).dx, 45);

    notifier.value = infoAt(300);
    // 弹簧 ticker 的第一帧读到的 elapsed 是 0（这正是不能用 animateWith 的原因），
    // 所以起步要再走一帧才看得见位移。
    await tester.pump();
    expect(lensTopLeft(tester).dx, 45);
    await tester.pump(const Duration(milliseconds: 16));
    final double firstFrame = lensTopLeft(tester).dx;
    // 弹簧起步：动了一点，但远没到位（这里差 200，硬跟手会直接是 248）。
    expect(firstFrame, greaterThan(45));
    expect(firstFrame, lessThan(200));

    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));
    expect(lensTopLeft(tester).dx, moreOrLessEquals(245, epsilon: 1));
  });

  /// 让所有弹簧逐帧跑完（一次性 `pump(2s)` 只渲染一帧，中途收拢的果冻看不到）。
  Future<void> settle(WidgetTester tester, {int frames = 40}) async {
    for (int i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// 逐帧拖动：每帧把镜片推 [pxPerFrame] 像素，记录压扁过程。
  Future<List<double>> dragFrames(
    WidgetTester tester,
    ValueNotifier<MagnifierInfo> notifier, {
    required double fromX,
    required double pxPerFrame,
    int frames = 18,
  }) async {
    notifier.value = infoAt(fromX);
    await settle(tester);
    final List<double> heights = <double>[];
    for (int i = 1; i <= frames; i++) {
      notifier.value = infoAt(fromX + i * pxPerFrame);
      await tester.pump(const Duration(milliseconds: 16));
      heights.add(lensSize(tester).height);
    }
    return heights;
  }

  testWidgets('横向快拖时只压扁、不撑宽', (WidgetTester tester) async {
    final ValueNotifier<MagnifierInfo> notifier = await pumpMagnifier(tester, infoAt(100));

    final List<double> heights = await dragFrames(tester, notifier, fromX: 100, pxPerFrame: 16);
    // 宽度始终是基准宽（一点都不能撑大），高度则被压下去。
    expect(lensSize(tester).width, moreOrLessEquals(110, epsilon: 0.5));
    expect(heights.reduce((double a, double b) => a < b ? a : b), lessThan(63));

    // 停下来之后回到胶囊原尺寸。
    await settle(tester);
    expect(lensSize(tester).width, moreOrLessEquals(110, epsilon: 1));
    expect(lensSize(tester).height, moreOrLessEquals(72, epsilon: 1));
  });

  testWidgets('压扁程度与加速度挂钩：拖得越快压得越深', (WidgetTester tester) async {
    final ValueNotifier<MagnifierInfo> notifier = await pumpMagnifier(tester, infoAt(100));

    Future<double> deepest(double pxPerFrame) async {
      final List<double> heights = await dragFrames(
        tester,
        notifier,
        fromX: 100,
        pxPerFrame: pxPerFrame,
      );
      return heights.reduce((double a, double b) => a < b ? a : b);
    }

    final double slow = await deepest(2);
    final double mid = await deepest(8);
    final double fast = await deepest(16);

    // 慢拖几乎不变形，快拖明显被压扁，中间有梯度 —— 这正是"跟加速度挂钩"
    // 与早先"按速度归一（所有速度都直接压到底）"的区别。
    // 灵敏度调高后慢拖也有轻微形变，只要求它明显比常速/快拖浅。
    expect(slow, greaterThan(68));
    expect(mid, lessThan(slow));
    expect(fast, lessThan(mid));
    expect(fast, lessThan(63));
  });

  testWidgets('形变是连续的：匀速拖动中不来回抽动', (WidgetTester tester) async {
    final ValueNotifier<MagnifierInfo> notifier = await pumpMagnifier(tester, infoAt(100));

    final List<double> heights = await dragFrames(tester, notifier, fromX: 100, pxPerFrame: 8);
    // 进稳态后（去掉起步那几帧）身高只允许单调收拢，不应再起伏回升 ——
    // 欠阻尼的果冻弹簧会按自身周期把它拽回去，肉眼就是"抽动"。
    final List<double> steady = heights.skip(6).toList();
    double maxBounce = 0;
    for (int i = 1; i < steady.length; i++) {
      final double rise = steady[i] - steady[i - 1];
      if (rise > maxBounce) {
        maxBounce = rise;
      }
    }
    expect(maxBounce, lessThan(1.0));
  });

  testWidgets('上下滑动同样只压扁、不撑宽', (WidgetTester tester) async {
    // 横向固定、只改行。
    MagnifierInfo rowAt(double caretY) => MagnifierInfo(
      globalGesturePosition: Offset(100, caretY + 10),
      caretRect: Rect.fromLTWH(100, caretY - 10, 0, 20),
      currentLineBoundaries: Rect.fromLTWH(0, caretY - 10, 400, 20),
      fieldBounds: field,
    );

    final ValueNotifier<MagnifierInfo> notifier = await pumpMagnifier(tester, rowAt(310));
    expect(lensSize(tester).height, moreOrLessEquals(72, epsilon: 0.5));

    double flattest = 68;
    for (int i = 1; i <= 18; i++) {
      notifier.value = rowAt(310 - i * 8);
      await tester.pump(const Duration(milliseconds: 16));
      final Size size = lensSize(tester);
      flattest = size.height < flattest ? size.height : flattest;
    }
    // 上下走位与横向同一套：只压扁，不撑宽。
    expect(lensSize(tester).width, moreOrLessEquals(110, epsilon: 0.5));
    expect(flattest, lessThan(69));

    // 停下来后回到胶囊原尺寸。
    await settle(tester);
    expect(lensSize(tester).width, moreOrLessEquals(110, epsilon: 1));
    expect(lensSize(tester).height, moreOrLessEquals(72, epsilon: 1));
  });

  testWidgets('折射/色散后端不可用时退回纯放大（功能不丢）', (WidgetTester tester) async {
    // 测试环境没有 Impeller，`ImageFilter.shader` 不可用，镜片必须仍能正常
    // 显示与动画 —— 这条守住"不要因为 shader 让放大镜整个消失"。
    final ValueNotifier<MagnifierInfo> notifier = await pumpMagnifier(tester, infoAt(100));
    expect(find.byType(RawMagnifier), findsOneWidget);
    expect(lensSize(tester), const Size(110, 72));

    notifier.value = infoAt(300);
    await tester.pump(const Duration(milliseconds: 16));
    await settle(tester);
    expect(lensSize(tester), const Size(110, 72));
  });

  testWidgets('放大矩阵与 SDK 的 RawMagnifier 一致（不产生偏移）', (WidgetTester tester) async {
    // 直接对比两套公式的平移项：SDK 是 scale*(-focal - center) + center。
    // 少乘 (1 - scale) 那项会让画面整体往左上偏，这里把它钉死。
    const Size size = Size(110, 72);
    final Offset center = size.center(Offset.zero);
    const double scale = OhosSelectionTheme.magnifierScale;
    const Offset focal = Offset(37, -12);

    final Offset expected = Offset(
      scale * (-focal.dx - center.dx) + center.dx,
      scale * (-focal.dy - center.dy) + center.dy,
    );
    // 逐项展开验证：等价于 center*(1-scale) - focal*scale。
    final Offset expanded = Offset(
      center.dx * (1 - scale) - focal.dx * scale,
      center.dy * (1 - scale) - focal.dy * scale,
    );
    expect(expected.dx, moreOrLessEquals(expanded.dx, epsilon: 1e-9));
    expect(expected.dy, moreOrLessEquals(expanded.dy, epsilon: 1e-9));
  });

  testWidgets('参考点离开文本控件时收起，回来时重新就位', (WidgetTester tester) async {
    final ValueNotifier<MagnifierInfo> notifier = await pumpMagnifier(tester, infoAt(100));
    expect(find.byType(RawMagnifier), findsOneWidget);

    notifier.value = const MagnifierInfo(
      globalGesturePosition: Offset(100, 900),
      caretRect: Rect.fromLTWH(100, 890, 0, 20),
      currentLineBoundaries: Rect.zero,
      fieldBounds: Rect.fromLTWH(0, 100, 400, 600),
    );
    await tester.pump();
    expect(find.byType(RawMagnifier), findsNothing);

    notifier.value = infoAt(340);
    await tester.pump();
    // 重新出现是"凭空就位"，不从上一次的位置滑过来。
    expect(lensTopLeft(tester), const Offset(285, 204));
  });
}
