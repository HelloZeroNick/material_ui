import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        GestureBinding,
        PointerCancelEvent,
        PointerDownEvent,
        PointerEvent,
        PointerMoveEvent,
        PointerUpEvent,
        kDoubleTapSlop,
        kDoubleTapTimeout,
        kTouchSlop;
import 'package:flutter/rendering.dart' show RenderEditable;

import '../material_ui.dart' hide SelectionArea;
import 'selection_coverage.dart';

/// 鸿蒙（`TargetPlatform.ohos`）下的文本选择手柄：**杆 + 球**造型。
///
/// ## 为什么要换掉 Material 的水滴
///
/// SDK 的 `MaterialTextSelectionControls.buildHandle`（`package:flutter/src/material/
/// text_selection.dart`）画的是 22x22 的水滴（`_TextSelectionHandlePainter` 在左上
/// 象限挖一个方块再旋转 45°/90°），是 Android 的观感。鸿蒙的手柄是「一根细杆 + 一端
/// 一个环」，尺寸见 [OhosSelectionTheme]（取自系统主题，不是代码里的缺省值）：
///
/// - 球：描边圆心直径 **14vp**、内芯 12vp、描边 **2vp**（描边跨在半径上，所以**视觉
///   外径 16vp**），**固定不随行高缩放**；
/// - 杆：宽 **2vp**（= 光标宽）、圆头、长度 = 文本行高，与行严格同高；
/// - 球与杆相切：起手柄的球贴在这一行的**上沿之外**，止手柄的球贴在**下沿之外**；
/// - 折叠光标：原生是「杆 + 球」，杆压在光标上、球挂在行下方
///   （`select_overlay_content_modifier.cpp:339-371` 的 `handleOnTop=false`）。
///   **这里只画球**：Flutter 的 `RenderEditable` 自己会画一根闪烁光标，再叠一根杆
///   会出现重影/粗细跳变（真机验证过），所以杆交给输入框、我们只补下方那颗球。
///
/// ## 与 SDK overlay 的配合（定位的关键，别改错）
///
/// `_SelectionHandleOverlayState.build`（SDK `widgets/text_selection.dart:2081`）把
/// 手柄放在 `CompositedTransformFollower(offset: -handleAnchor - padding.topLeft)`，
/// leader 是选区端点，也就是文本行的**下沿**（折叠光标则是光标下沿）。所以 widget 里
/// 任一点 `q` 的全局位置是 `选区端点 + (q - handleAnchor)`，
/// **`getHandleAnchor` 返回的点会落在行的下沿上**。
///
/// - 起（左）手柄：盒子比图形高出一截热区，球在上、杆在下，锚点取杆的下端，
///   于是杆正好压住这一行、球挂在行上方 [OhosHandleMetrics.hotZoneOutward] 处；
/// - 止（右）手柄：球在下、杆在上，锚点取杆的下端（= 行下沿）。**不再用
///   `Transform.rotate`**：几何本身已经上下对称，直接画更省事，也不会因为旋转
///   把锚点算错（早先版本右手柄就掉到文字下方过）；
/// - 折叠光标：盒子与止手柄同形（锚点 = 行下沿），但**只画下方那颗球**，
///   杆由输入框自己的光标负责（见上面「折叠光标」那条）。
///
/// ## 热区
///
/// 原生热区（`select_overlay_pattern.cpp:177-246` 的 `UpdateHandleHotZone`）是
/// 横向 `2 * hotZone` = 28vp、纵向在线高之外再**向外**扩 `2 * hotZone` = 28vp，
/// 也就是「往外多给、往正文少给」。这里把盒子直接做成 28 × (行高 + 28)，图形贴在
/// 靠正文那一侧；SDK 只会在盒子小于 48 时**以盒子中心对称**补足，图形位置不受影响。
///
/// ## 拖动手感
///
/// 原生拖手柄时每越过一个字符就轻震一下（`StartVibratorByIndexChange` →
/// `StartVibraFeedback("slide")`）。Flutter 里这条触发点在 SDK 的
/// `SelectionOverlay.selectionEndpoints` setter 里，且只对 android 生效；不改 SDK 的话
/// 就在手柄自己身上做：`Listener` 拿到 pointer down/move，走 [OhosSelectionHaptics]
/// 节流后触发。指针按下时命中结果已被缓存，后续 move/up 会一直送到同一个 Listener。
class OhosTextSelectionHandleControls extends MaterialTextSelectionControls
    with TextSelectionHandleControls {
  /// 创建控件。无状态，可直接用 [ohosTextSelectionHandleControls] 这个共享实例。
  OhosTextSelectionHandleControls();

  @override
  Size getHandleSize(double textLineHeight) {
    return OhosHandleMetrics.forLineHeight(textLineHeight).size;
  }

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textHeight, [
    VoidCallback? onTap,
  ]) {
    final ThemeData theme = Theme.of(context);
    final Color foreground =
        TextSelectionTheme.of(context).selectionHandleColor ??
        theme.colorScheme.primary;
    // 球心是挖空的，填充要用页面底色（原生是 `handle_inner_color`，
    // 亮色纯白 / 暗色 #E5E5E5，见 OhosSelectionTheme.handleInnerColor）。
    final Color background = theme.scaffoldBackgroundColor;
    final Size size = getHandleSize(textHeight);

    // 手柄图形（球/杆）压在文字上或紧贴文字行，双击的**第二击**经常正好落在
    // 这里。手柄在 Overlay 里层级最高，命中测试到它就终止，下面的文本收不到
    // 第二击（`TapAndDragGestureRecognizer.consecutiveTapCount` 停在 1），
    // 双击选词于是失效 —— 这就是「第二下点到手柄就选不了文本」。
    //
    // 由手柄自己接管：[_HandleTapRelay] 统计连击，第二击时把选词转发给文本；
    // 单击仍是原来的 onTap（切换工具栏）；拖动由 SDK 外层的 PanGestureRecognizer
    // 负责，不受影响。
    final Widget handle = SizedBox.fromSize(
      size: size,
      child: _HapticHandle(
        child: _HandleTapRelay(
          onTap: onTap,
          child: CustomPaint(
            size: size,
            painter: OhosSelectionHandlePainter(
              foreground: foreground,
              background: background,
              textLineHeight: textHeight,
              // 起手柄球在上，止手柄/折叠光标球在下。
              ballAbove: type == TextSelectionHandleType.left,
              // 输入框自己会画闪烁光标：折叠光标再画一根杆就和它叠在一起，
              // 真机上表现为「重影 / 宽度忽粗忽细」。只保留球。
              drawBar: type != TextSelectionHandleType.collapsed,
            ),
          ),
        ),
      ),
    );

    // 手柄所在行被其他组件完全盖住时隐藏（见 selection_coverage.dart）。
    // 外面那层 [SelectionChromeScope] 同时让覆盖检测认出「这是自己人」，
    // 不会把另一个手柄当成遮住文字的东西。
    return SelectionChromeScope(
      child: _RowCoverageAwareHandle(
        type: type,
        lineHeight: textHeight,
        child: handle,
      ),
    );
  }

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) {
    final OhosHandleMetrics metrics = OhosHandleMetrics.forLineHeight(
      textLineHeight,
    );
    return switch (type) {
      TextSelectionHandleType.left => metrics.leftAnchor,
      TextSelectionHandleType.right => metrics.rightAnchor,
      TextSelectionHandleType.collapsed => metrics.collapsedAnchor,
    };
  }
}

/// 按「本行是否被其他组件完全覆盖」决定是否显示手柄。
///
/// 手柄由 SDK 的 Overlay 直接构建、直接贴到选区端点上，本包没有插入点去改它的
/// 位置；但可以在**它自己布局完成之后**读到它的全局矩形，据此判断这一行有没有被
/// 上层组件盖住，盖住就整体隐藏（[Visibility] 保留占位，避免改变 overlay 尺寸）。
///
/// 判定放在下一帧（`addPostFrameCallback`）而不是 build 里：覆盖检测要做命中测试，
/// 必须等本帧渲染树（含手柄自身、含页面滚动后的新位置）稳定下来。
class _RowCoverageAwareHandle extends StatefulWidget {
  const _RowCoverageAwareHandle({
    required this.type,
    required this.lineHeight,
    required this.child,
  });

  /// 手柄类型：起手柄的球挂在行上方，止手柄/折叠光标挂在行下方，
  /// 所以「代表这一行」的那段矩形要按类型挑。
  final TextSelectionHandleType type;

  /// 文本行高（手柄几何与「哪一段是文字行」都依赖它）。
  final double lineHeight;

  /// 真正的手柄内容。
  final Widget child;

  @override
  State<_RowCoverageAwareHandle> createState() =>
      _RowCoverageAwareHandleState();
}

class _RowCoverageAwareHandleState extends State<_RowCoverageAwareHandle> {
  bool _covered = false;

  /// 本轮是否已经安排过检测，避免一帧内重复排。
  bool _checkScheduled = false;

  @override
  void initState() {
    super.initState();
    _scheduleCheck();
    // 滚动结束 / 主动请求时立刻重查（见 SelectionCoverageSignal 的说明）。
    SelectionCoverageSignal.instance.addListener(_scheduleCheck);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _scheduleCheck();
      }
    });
  }

  @override
  void dispose() {
    SelectionCoverageSignal.instance.removeListener(_scheduleCheck);
    super.dispose();
  }

  @override
  void didUpdateWidget(_RowCoverageAwareHandle oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleCheck();
  }

  /// 滚动/布局导致位置变化的通知入口。

  void _scheduleCheck() {
    if (_checkScheduled) {
      return;
    }
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted) {
        return;
      }
      _recheck();
      // 再约下一帧：覆盖状态可能因为上层组件出现/消失而变化，而本 widget 不会重建。
      _scheduleCheck();
    });
  }

  void _recheck() {
    final RenderObject? renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      return;
    }
    // 手柄盒子：定位到「球」那一端所在的文字行。
    // 起手柄球在行上方、杆压在行上；止手柄/折叠光标杆压在行上、球在行下方。
    // 无论哪种，**杆覆盖的那一段就是这一行的文字**，所以取杆的范围做检测。
    final Rect handleRect =
        renderObject.localToGlobal(Offset.zero) & renderObject.size;
    final OhosHandleMetrics metrics = OhosHandleMetrics.forLineHeight(
      widget.lineHeight,
    );
    final double barTop;
    final double barBottom;
    if (widget.type == TextSelectionHandleType.left) {
      barTop = handleRect.top + metrics.startBarTop;
      barBottom = handleRect.top + metrics.startBarBottom;
    } else {
      barTop = handleRect.top + metrics.endBarTop;
      barBottom = handleRect.top + metrics.endBarBottom;
    }
    if (!(barBottom > barTop)) {
      return;
    }
    final Rect rowRect = Rect.fromLTRB(
      handleRect.left,
      barTop,
      handleRect.right,
      barBottom,
    );
    // 用**文字段落**的矩形做命中测试；手柄自己的盒子在 Overlay 最上层，
    // 拿它做命中测试只会命中它自己，看不到下层有没有被盖住。
    final RenderObject? paragraph = SelectionTextRegistry.paragraphAt(rowRect);

    if (paragraph == null) {
      return;
    }
    final Rect? textRect = SelectionTextRegistry.textRectOf(
      paragraph,
      rowRect.center.dy,
    );

    if (textRect == null) {
      return;
    }
    final bool covered = isTextRectCoveredByOthers(
      textRect,
      _viewId(),
      paragraph: paragraph,
    );

    if (covered != _covered) {
      setState(() => _covered = covered);
    }
  }



  /// 每帧检查一次。
  ///
  /// 不能只在 `didUpdateWidget` 里查：本手柄的 widget 不会因为「页面上多了一层浮层」
  /// 而重建，那样盖住之后手柄仍然留在原地。逐帧比对代价很小（三个命中测试），
  /// 换了别的时刻才能及时发现「盖住」与「露出来」。

  /// 命中测试必须落到本控件所在的 View（分屏 / 多窗口时不止一个）。
  int _viewId() => View.of(context).viewId;

  @override
  Widget build(BuildContext context) {
    // 不能直接返回 SizedBox.shrink：一旦尺寸变化，SDK 的 overlay 会重排，
    // 覆盖判定又会跟着变，容易出现「闪一下就没」。保留占位、只藏起来。
    //
    // 外层挂 [NotificationListener]：**滚动是覆盖状态变化的主要来源**（页面滑走
    // 之后，原来遮着的浮层可能露出手柄，或反之），而滚动不会让本 widget 重建、
    // 逐帧轮询在真实滚动里也不可靠（合成器驱动，帧回调可能被合并/跳过）。
    // 滚动一结束就立刻重查一次，保证「滑动完成后」的结果是对的。
    return NotificationListener<ScrollNotification>(
      onNotification: (ScrollNotification notification) {
        if (notification is ScrollEndNotification ||
            notification is ScrollUpdateNotification) {
          _scheduleCheck();
        }
        return false;
      },
      child: Visibility(
        visible: !_covered,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: widget.child,
      ),
    );
  }
}

/// 手柄几何。四处（`getHandleSize` / `buildHandle` / `getHandleAnchor` / painter）
/// 必须共用同一套数字，否则锚点错位会表现成「手柄整根跑到文字上方或下方」。
///
/// 数值来源见 [OhosSelectionTheme]：外径 14vp、内径 12vp、描边/杆宽 2vp、
/// 热区半径 14vp；行高只决定杆长与盒子高度。
class OhosHandleMetrics {
  const OhosHandleMetrics._({
    required this.ballDiameter,
    required this.innerDiameter,
    required this.strokeWidth,
    required this.textLineHeight,
  });

  /// 按文本行高计算尺寸。
  factory OhosHandleMetrics.forLineHeight(double textLineHeight) {
    return OhosHandleMetrics._(
      ballDiameter: OhosSelectionTheme.handleOuterDiameter,
      innerDiameter: OhosSelectionTheme.handleInnerDiameter,
      strokeWidth: OhosSelectionTheme.handleStrokeWidth,
      textLineHeight: textLineHeight,
    );
  }

  /// 外圈**描边圆心所在的直径**（原生 `handle_outer_diameter` = 14vp，与行高无关）。
  ///
  /// 注意这不是视觉外径：原生 `PaintHandle` 用 `canvas.DrawCircle(…, handleRadius)`
  /// 配 2vp 的 pen，描边是跨在半径上的，所以**视觉外径 = 本值 + 描边宽 = 16vp**。
  /// 内芯是半径 6vp 的实心圆（`handle_inner_diameter` = 12vp）。
  final double ballDiameter;

  /// 内芯实心圆直径（原生 `handle_inner_diameter` = 12vp）。
  final double innerDiameter;

  /// 杆宽，也是球的描边宽度（原生 2vp）。
  final double strokeWidth;

  /// 文本行高，同时也是杆的长度。
  final double textLineHeight;

  /// 触摸热区在**远离正文**一侧额外延伸的距离：原生是 `2 * hotZone` = 28vp。
  double get hotZoneOutward => OhosSelectionTheme.handleHotZoneRadius * 2;

  /// 手柄盒子宽度 = 横向热区宽度（原生 `2 * hotZone` = 28vp）；球与杆水平居中。
  ///
  /// 不要再改宽：锚点 `ballCenterX = width / 2` 跟着它走，盒子一变宽，图形整体
  /// 横向偏移（试过补到 [kMinInteractiveDimension]，图形偏移 10vp，`SelectionArea`
  /// 的端点断言直接挂掉）。
  ///
  /// 交互区靠 [OhosSelectionHandlePainter.hitTest] 在**盒子范围内**铺满到边
  /// （±14vp，与原生热区一致），不再只认 2vp 的杆 —— 见那条注释。
  double get width => OhosSelectionTheme.handleHotZoneRadius * 2;

  /// 手柄盒子高度 = 行高 + 外侧热区。
  double get height => textLineHeight + hotZoneOutward;

  /// 盒子尺寸。
  Size get size => Size(width, height);

  /// 杆长 = 文本行高（首尾与文字齐平，不上下出头）。
  double get barLength => textLineHeight;

  /// 球心横坐标（盒子水平正中）。
  double get ballCenterX => width / 2;

  /// 起手柄：球在行**上沿之外**、与行相切；杆占 `[hotZoneOutward, +行高]`。
  double get startBallCenterY => hotZoneOutward - ballDiameter / 2;
  double get startBarTop => hotZoneOutward;
  double get startBarBottom => hotZoneOutward + barLength;

  /// 止手柄 / 折叠光标：球在行**下沿之外**；杆占 `[0, 行高]`。
  double get endBallCenterY => barLength + ballDiameter / 2;
  double get endBarTop => 0;
  double get endBarBottom => barLength;

  /// 起（左）手柄的锚点：杆的下端，正好对齐行的下沿。
  Offset get leftAnchor => Offset(ballCenterX, startBarBottom);

  /// 止（右）手柄的锚点：杆的下端 (= 行下沿)，盒子从行上沿开始。
  Offset get rightAnchor => Offset(ballCenterX, endBarBottom);

  /// 折叠光标的锚点：光标下沿（leader 就是光标底部），与止手柄同形。
  Offset get collapsedAnchor => Offset(ballCenterX, endBarBottom);
}

/// 手绘「球 + 杆」，球贴在杆的一端。公开是为了让测试能直接光栅化取色验证配色。
class OhosSelectionHandlePainter extends CustomPainter {
  const OhosSelectionHandlePainter({
    required this.foreground,
    required this.background,
    required this.textLineHeight,
    required this.ballAbove,
    this.drawBar = true,
  });

  final Color foreground;
  final Color background;
  final double textLineHeight;

  /// 球在杆的上方还是下方：起手柄在上，止手柄/折叠光标在下。
  final bool ballAbove;

  /// 是否画杆。折叠光标靠输入框自己的光标，不再重复画（见 `buildHandle`）。
  final bool drawBar;

  @override
  void paint(Canvas canvas, Size size) {
    final OhosHandleMetrics metrics = OhosHandleMetrics.forLineHeight(
      textLineHeight,
    );
    final double cx = metrics.ballCenterX;
    final double barTop = ballAbove
        ? metrics.startBarTop
        : metrics.endBarTop;
    final double barBottom = ballAbove
        ? metrics.startBarBottom
        : metrics.endBarBottom;
    final double ballCenterY = ballAbove
        ? metrics.startBallCenterY
        : metrics.endBallCenterY;

    // 杆：圆头竖线，与文字行严格同高。
    if (drawBar) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            cx - metrics.strokeWidth / 2,
            barTop,
            cx + metrics.strokeWidth / 2,
            barBottom,
          ),
          Radius.circular(metrics.strokeWidth / 2),
        ),
        Paint()..color = foreground,
      );
    }

    // 球：按原生 `PaintHandle` 的画法 —— 先铺内芯实心圆（内径 12/2），再把描边
    // **跨在外径上**（`DrawCircle(…, handleRadius, penWidth=2)`），于是视觉外径
    // = 14 + 2 = 16vp。早先把描边画在半径内侧，视觉只有 14vp，比系统小一圈。
    final Offset ballCenter = Offset(cx, ballCenterY);
    canvas
      ..drawCircle(
        ballCenter,
        metrics.innerDiameter / 2,
        Paint()..color = background,
      )
      ..drawCircle(
        ballCenter,
        math.max(0, metrics.ballDiameter / 2),
        Paint()
          ..color = foreground
          ..style = PaintingStyle.stroke
          ..strokeWidth = metrics.strokeWidth,
      );
  }

  @override
  bool shouldRepaint(OhosSelectionHandlePainter oldDelegate) {
    return foreground != oldDelegate.foreground ||
        background != oldDelegate.background ||
        textLineHeight != oldDelegate.textLineHeight ||
        ballAbove != oldDelegate.ballAbove ||
        drawBar != oldDelegate.drawBar;
  }

  /// 只在**实际画出来的图形**（球 + 杆）上命中。
  ///
  /// 手柄盒子是 28 × (行高+28) 的热区（SDK 还会按 48 的最小可交互尺寸再向四周
  /// 补齐），如果整盒都算命中，手柄就会把落点附近的指针事件全部吃掉：
  /// 双击选词时第二击经常正好落在刚弹出的手柄热区里，事件到不了下面的文本，
  /// 表现为「碰到手柄就无法再选择文本」。
  ///
  /// 但热区不能缩到只剩图形：杆只有 2vp 宽，手指横向偏 3vp 就落到下层文字上
  /// （实测 dx=3 时 `hitHandle=false`），那时拖的是文本、手柄纹丝不动
  /// （`handleMoved=0.0`）—— 这就是「杆拖不动」的真正原因。
  ///
  /// 所以按**原生热区**（`2 * hotZone` = 28vp，即盒子全宽）命中：
  ///
  /// - 球：以球心为中心、热区半径（14vp）为半径的圆；
  /// - 杆：占盒子全宽、覆盖杆全长的竖条。
  ///
  /// 注意盒子不能再改宽（锚点跟着 `width / 2` 走），所以横向放宽到盒子边缘为止。
  @override
  bool? hitTest(Offset position) {
    final OhosHandleMetrics metrics = OhosHandleMetrics.forLineHeight(
      textLineHeight,
    );
    final double cx = metrics.ballCenterX;
    final double hotRadius = OhosSelectionTheme.handleHotZoneRadius;

    // 球：热区圆（比视觉外径大，手指容易点中）。
    final double ballCenterY = ballAbove
        ? metrics.startBallCenterY
        : metrics.endBallCenterY;
    if ((position - Offset(cx, ballCenterY)).distance <= hotRadius) {
      return true;
    }

    // 折叠光标不画杆（输入框自己画光标），此时杆不参与命中。
    if (!drawBar) {
      return false;
    }
    // 杆：横向铺满盒子（±hotRadius），纵向覆盖杆全长并各外扩一点，
    // 让「按住杆的上端/下端」也能抓到。
    final double barTop = ballAbove
        ? metrics.startBarTop
        : metrics.endBarTop;
    final double barBottom = ballAbove
        ? metrics.startBarBottom
        : metrics.endBarBottom;
    // 纵向不外扩：杆本来就与文字行齐平，上下再扩会把盒子四角也吃进来，
    // 那里必须让给下层文本（双击选词）。
    final Rect barZone = Rect.fromLTRB(
      cx - hotRadius,
      barTop,
      cx + hotRadius,
      barBottom,
    );
    return barZone.contains(position);
  }
}

/// 给 `SelectionArea` / `SelectionText` 用的共享实例。
final TextSelectionControls ohosTextSelectionHandleControls =
    OhosTextSelectionHandleControls();

/// 手柄图形上的点击分发：**第二击转发成文本的「双击选词」**。
///
/// ## 为什么需要
///
/// 手柄（球 + 杆）画在 Overlay 最上层，命中测试到它就终止，下面的
/// `RenderEditable` / `SelectableRegion` 收不到这一击。而双击的两次落点几乎相同，
/// 第一击又常常正好把光标放在那里（`TextField` 聚焦后折叠手柄就贴在光标上），
/// 于是**第二击几乎必然打在手柄上**：文本侧的 `TapAndDragGestureRecognizer` 的
/// `consecutiveTapCount` 停在 1，`onDoubleTapDown` 永不触发 —— 表现为
/// 「第二下点到手柄就选不了文本」。
///
/// ## 做法
///
/// 不把事件「透传」给下层：球挂在文字行之外，那里根本没有文字可命中，透传也没用。
/// 由手柄自己识别连击并主动转发：
///
/// - 第 1 击：交给 [onTap]（保持原来的「点击手柄切换工具栏」语义）；
/// - 第 2 击（间隔在 [kDoubleTapTimeout] 内、落点在 [kDoubleTapSlop] 内）：
///   调 [_relayDoubleTap] 把选词下发给文本；
/// - 拖动：`GestureDetector` 的 tap 识别器越过 `kTouchSlop` 后自行放弃，
///   SDK 外层的 `PanGestureRecognizer` 照旧赢得竞技场，拖手柄不受影响。
///
/// 判定用 `onTapDown`（手指按下即到）而不是 `onTap`（抬起才到）：第二击必须在
/// **按下**时就转发，否则文本侧的连击窗口会先超时。
class _HandleTapRelay extends StatefulWidget {
  const _HandleTapRelay({required this.onTap, required this.child});

  /// 单击手柄（保持 SDK 原有语义：切换工具栏）。
  final VoidCallback? onTap;

  /// 被包裹的手柄内容。
  final Widget child;

  @override
  State<_HandleTapRelay> createState() => _HandleTapRelayState();
}

class _HandleTapRelayState extends State<_HandleTapRelay> {
  /// 全局观察到的「最近一次指针按下」（时间 + 落点），**包含落在文字上的按下**。
  ///
  /// 双击的**第一击落在文字上**（那时光标手柄还没出现，或不在落点上），只有第二
  /// 击才会落到手柄图形上。手柄自己看不到第一击，所以必须从全局指针路由旁听。
  ///
  /// 全局路由在手柄挂载时注册；那时页面早已在运行，第一击之后手柄才出现 ——
  /// 注册发生在第二击**之前**，因此能拿到正确的「上一次按下」。
  static Duration? _lastDownTime;
  static Offset? _lastDownPosition;

  /// 当前挂载中的 relay 数量（多个手柄会同时存在：起/止两个）。
  ///
  /// 用引用计数挂全局路由：第一个 relay 挂上时注册，最后一个销毁时注销，
  /// 避免路由常驻（它会被每个指针事件调用）。
  static int _relayCount = 0;

  @override
  void initState() {
    super.initState();
    _relayCount++;
    if (_relayCount == 1) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_routeGlobalDown);
    }
  }

  @override
  void dispose() {
    _relayCount--;
    if (_relayCount == 0) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_routeGlobalDown);
      // 顺手清掉缓存，避免下一次手柄出现时拿到陈旧的「上一击」。
      _lastDownTime = null;
      _lastDownPosition = null;
    }
    super.dispose();
  }

  /// 记录所有指针按下（只旁听，不参与竞技场）。
  static void _routeGlobalDown(PointerEvent event) {
    if (event is! PointerDownEvent) {
      return;
    }
    _lastDownTime = event.timeStamp;
    _lastDownPosition = event.position;
  }

  /// 正在跟踪的指针（按下后尚未决定是「点击」还是「拖拽」）。
  int? _pointer;
  Offset? _downPosition;

  /// 这一次按下是否可能是双击的第二击（决定抬起时要不要转发选词）。
  bool _maybeSecondTap = false;

  /// 这一次按下是否已经进入「拖动端点」状态。
  bool _draggingEndpoint = false;

  /// 拖动时被拖的那一端：true = 选区起点（base），false = 终点（extent）。
  bool _dragBase = false;

  void _handlePointerDown(PointerDownEvent event) {
    // 手柄可能在拖动途中被移除（选区变化、Overlay 重建、所在组件销毁）。
    // 按下时的命中结果被缓存，后续 move/up 仍会派发到这个**已卸载**的 State，
    // 这里必须挡住：否则 `context.findRenderObject()` 会抛
    // 「This widget has been unmounted, so the State no longer has a context」。
    if (!mounted) {
      return;
    }
    final Duration? lastTime = _lastDownTime;
    final Offset? lastPosition = _lastDownPosition;
    final bool isSecondTap;
    if (lastTime == null || lastPosition == null) {
      // 全局路由还没记录到任何按下：说明手柄是**刚刚**才挂上的（双击的第一击
      // 之后），这一击就是双击的第二击。
      isSecondTap = true;
    } else {
      // 有上一击的记录：间隔在双击窗口内、落点相近 → 这就是双击的第二击。
      isSecondTap =
          event.timeStamp - lastTime <= kDoubleTapTimeout &&
          (event.position - lastPosition).distance <= kDoubleTapSlop;
    }
    _pointer = event.pointer;
    _downPosition = event.position;
    _maybeSecondTap = isSecondTap;
    _draggingEndpoint = false;
    // 这一端是选区起点还是终点：按落点离哪一端更近判断。
    _dragBase = _nearestEndpointIsBase(event.position);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!mounted || event.pointer != _pointer) {
      return;
    }
    final Offset? down = _downPosition;
    if (down == null) {
      return;
    }
    if (!_draggingEndpoint) {
      if ((event.position - down).distance <= kTouchSlop) {
        return;
      }
      // 越过触摸阈值：这是拖动手柄，不是点击。改为自己驱动选区，
      // 并在拖动期间不再把这一串事件当成双击。
      _draggingEndpoint = true;
      _maybeSecondTap = false;
    }
    _dragSelectionTo(event.position);
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (!mounted || event.pointer != _pointer) {
      return;
    }
    final Offset? down = _downPosition;
    final bool wasDragging = _draggingEndpoint;
    final bool maybeSecondTap = _maybeSecondTap;
    _pointer = null;
    _downPosition = null;
    _draggingEndpoint = false;
    _maybeSecondTap = false;
    if (down == null) {
      return;
    }
    if (wasDragging) {
      // 拖动结束：位置已经由 move 驱动到位，抬起时补一次收尾。
      _dragSelectionTo(event.position);
      return;
    }
    if ((event.position - down).distance > kTouchSlop) {
      return;
    }
    if (!maybeSecondTap) {
      return;
    }
    _relayDoubleTap(event.position);
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (!mounted || event.pointer != _pointer) {
      return;
    }
    _pointer = null;
    _downPosition = null;
    _draggingEndpoint = false;
    _maybeSecondTap = false;
  }

  /// 按落点判断被拖的是选区的起点还是终点。
  ///
  /// 手柄的球绘制在选中文字的两端：起手柄跟 `base` 走、止手柄跟 `extent` 走。
  /// 拖动时要保持另一端不动，所以先认出这一端是谁。
  bool _nearestEndpointIsBase(Offset globalPosition) {
    final RenderEditable? editable = _findRenderEditable(globalPosition);
    if (editable == null) {
      return false;
    }
    final TextSelection? selection = editable.selection;
    if (selection == null || !selection.isValid || selection.isCollapsed) {
      return false;
    }
    final List<TextSelectionPoint> endpoints =
        editable.getEndpointsForSelection(selection);
    if (endpoints.length < 2) {
      return false;
    }
    double distanceTo(TextSelectionPoint point) =>
        (editable.localToGlobal(point.point) - globalPosition).distance;
    return distanceTo(endpoints.first) <= distanceTo(endpoints.last);
  }

  /// 把选区被拖的那一端移到 [globalPosition]，另一端保持不动。
  ///
  /// 直接驱动 `RenderEditable` 而不是依赖 SDK 的 `PanGestureRecognizer`：
  /// 杆位于文字行**之内**，文本自己的拖选识别器在同一个竞技场里会抢先获胜
  /// （实测拖动杆时是文本在扩选、手柄纹丝不动），球因为挂在行外才没这个竞争。
  /// 由手柄自己改选区，杆和球的行为就一致了。
  void _dragSelectionTo(Offset globalPosition) {
    final RenderEditable? editable = _findRenderEditable(globalPosition);
    if (editable == null) {
      return;
    }
    final TextSelection? selection = editable.selection;
    if (selection == null || !selection.isValid || selection.isCollapsed) {
      return;
    }
    final List<TextSelectionPoint> endpoints =
        editable.getEndpointsForSelection(selection);
    if (endpoints.length < 2) {
      return;
    }
    // 落点可能滑到文字行之外（拖到首/末行之外、拖出视口），夹回可编辑区域。
    // 不能夹到「首行中线」：那是双击选词的投影（球心挂在行外），拖动时会把端点
    // 钉在第一行，手指往下一拖就整段被选中、还会反向。
    final Offset clamped = _clampToEditableRect(editable, globalPosition);
    // `selectPositionAt` 以 (from, to) 设定两端：被拖的一端用落点，另一端保持原位。
    final Offset basePoint = _dragBase
        ? clamped
        : editable.localToGlobal(endpoints.first.point);
    final Offset extentPoint = _dragBase
        ? editable.localToGlobal(endpoints.last.point)
        : clamped;
    editable.selectPositionAt(
      from: basePoint,
      to: extentPoint,
      cause: SelectionChangedCause.drag,
    );
  }

  /// 把「双击选词」转发给手柄所属的文本。
  ///
  /// 手柄由 SDK 的 Overlay 直接构建，本包没有插入点去拿 `EditableTextState`；
  /// 但手柄的 `context` 在渲染树里，可以顺着祖先找到文本的渲染对象。
  void _relayDoubleTap(Offset globalPosition) {
    final RenderObject? renderObject = context.findRenderObject();
    if (renderObject == null || !renderObject.attached) {
      return;
    }
    // 输入框（TextField / SelectableText）：直接驱动 RenderEditable。
    final RenderEditable? editable = _findRenderEditable(globalPosition);
    if (editable != null) {
      final Offset clamped = _clampToTextRow(editable, globalPosition);
      editable.selectWordsInRange(
        from: clamped,
        cause: SelectionChangedCause.doubleTap,
      );
      return;
    }
    // 找不到所属文本（例如手柄属于 SelectionArea 的只读选区）：不处理，
    // 保持 SDK 原行为（单击手柄切换工具栏）。
  }

  /// 把落点投影回**文字行**内。
  ///
  /// 球的圆心挂在文字行**之外**（起手柄在行上沿之上、止手柄/折叠光标在行下沿
  /// 之下）。`RenderEditable.selectWordsInRange` 内部按 `globalToLocal(from)` 求
  /// 文本位置，点落在行外（尤其超出 `RenderEditable` 的矩形）时算出来的词不可靠，
  /// 常常选不出词。所以把纵向坐标换成**首行文字的中线**，横向保持不变 ——
  /// 这样选出来的词正是手指所指的那一列。
  /// 把落点夹进可编辑文本的矩形内（x、y 都夹），用于**拖动手柄**。
  ///
  /// 不要复用 [_clampToTextRow]：那把 y 固定到**首行**中线（双击选词专用，
  /// 球心挂在行外需要投影回文字行）。拖动时若把 y 钉在首行，手指往下一拖端点
  /// 就跳回第一行 —— 表现为「一拖就整段被选中」，端点越过另一端还会让选区反向。
  Offset _clampToEditableRect(RenderEditable editable, Offset globalPosition) {
    final Offset origin = editable.localToGlobal(Offset.zero);
    final Rect rect = origin & editable.size;
    // 贴着边缘算内侧：点正好落在边线上时 offset 解析会跳到相邻行。
    const double inset = 0.5;
    final double top = rect.top + inset;
    final double bottom = math.max(top, rect.bottom - inset);
    return Offset(
      globalPosition.dx.clamp(rect.left, rect.right),
      globalPosition.dy.clamp(top, bottom),
    );
  }

  Offset _clampToTextRow(RenderEditable editable, Offset globalPosition) {
    final Offset origin = editable.localToGlobal(Offset.zero);
    final Rect rect = origin & editable.size;
    // 首行中线：行高从 RenderEditable 拿，取第一行的竖直中心。
    final double lineCenterY =
        origin.dy + editable.preferredLineHeight / 2;
    return Offset(
      globalPosition.dx.clamp(rect.left, rect.right),
      lineCenterY.clamp(rect.top, rect.bottom),
    );
  }

  /// 找这个手柄所属的可编辑文本。
  ///
  /// 不能按落点找：球的圆心挂在文字行**之外**（起手柄在上、止手柄/折叠光标在
  /// 下），`RenderEditable` 的矩形根本不含球的位置。
  ///
  /// 手柄只会在文本有选区时出现，而手柄的落点对应选区的一个端点。所以按
  /// 「选区端点离这个手柄最近」来认领：遍历渲染树里的 `RenderEditable`，
  /// 取端点距离最小的那个（阈值放宽到一个手柄盒子的尺寸，避免认错）。
  RenderEditable? _findRenderEditable(Offset globalPosition) {
    final RenderObject? root = _renderView;
    if (root == null) {
      return null;
    }
    RenderEditable? best;
    double bestDistance = double.infinity;
    void visit(RenderObject node) {
      if (node is RenderEditable && node.attached && node.hasSize) {
        final TextSelection? selection = node.selection;
        if (selection != null && selection.isValid) {
          for (final TextSelectionPoint endpoint
              in node.getEndpointsForSelection(selection)) {
            final Offset global = node.localToGlobal(endpoint.point);
            final double distance = (global - globalPosition).distance;
            if (distance < bestDistance) {
              bestDistance = distance;
              best = node;
            }
          }
        }
      }
      node.visitChildren(visit);
    }
    root.visitChildren(visit);
    // 超过两个手柄盒子的距离就不认（说明这个手柄不属于任何可编辑文本）。
    if (bestDistance > OhosHandleMetrics.forLineHeight(20).size.height * 4) {
      return null;
    }
    return best;
  }

  /// 当前 View 的根渲染对象（`RenderView` 的子树根）。
  ///
  /// 手柄在根 `Overlay` 里，从它往上只能走到 `RenderView`；`RenderView` 自身
  /// 不是可命中节点，但它的 `child` 是整棵树的根，从那里往下能搜到页面里的
  /// `RenderEditable`。
  RenderObject? get _renderView {
    if (!mounted) {
      return null;
    }
    final RenderObject? renderObject = context.findRenderObject();
    RenderObject? current = renderObject;
    while (current != null && current.parent != null) {
      current = current.parent;
    }
    // current 此时是 RenderView；真正要遍历的是它的子树。
    return current;
  }

  @override
  Widget build(BuildContext context) {
    // [Listener] 只用来拿原始指针事件（不参与竞技场）；单击语义仍由
    // [GestureDetector] 的 onTap 负责。
    return Listener(
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerUp,
      onPointerCancel: _handlePointerCancel,
      child: GestureDetector(onTap: widget.onTap, child: widget.child),
    );
  }
}

/// 拖**手柄**时的触感反馈。
///
/// 手柄拖动的手指必然压在把手上（把手跟着手指走），所以这里按命中盒判断是安全的。
/// 长按拖选（手指可以滑到文字外）不走这条，由 `selection_haptics.dart` 的
/// [notifySelectionChanged] 按选区变化驱动；两条路径都汇到
/// [OhosSelectionHaptics.selectionTick] 的 60ms 节流里，重叠时合并成一次。
///
/// 三重门槛（页面滚动时手柄会从手指下方滑走，不加会「没拖也一直震」）：
/// 指针位移超过 [kTouchSlop]、手柄自身位置变了、指针仍在手柄范围内。
class _HapticHandle extends StatefulWidget {
  const _HapticHandle({required this.child});

  final Widget child;

  @override
  State<_HapticHandle> createState() => _HapticHandleState();
}

class _HapticHandleState extends State<_HapticHandle> {
  final GlobalKey _boxKey = GlobalKey();
  int? _pointer;
  Offset? _downPosition;
  Offset? _lastTopLeft;

  RenderBox? get _box {
    final RenderObject? renderObject =
        _boxKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      return null;
    }
    return renderObject;
  }

  void _handleDown(PointerDownEvent event) {
    _pointer = event.pointer;
    _downPosition = event.position;
    _lastTopLeft = _box?.localToGlobal(Offset.zero);
  }

  void _handleMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) {
      return;
    }
    final Offset? down = _downPosition;
    if (down == null || (event.position - down).distance < kTouchSlop) {
      return;
    }
    final RenderBox? box = _box;
    if (box == null) {
      return;
    }
    final Offset topLeft = box.localToGlobal(Offset.zero);
    // 手指已离开手柄（页面滚动/被别的手势接管）：不震。
    if (!(topLeft & box.size).contains(event.position)) {
      return;
    }
    final bool handleMoved = _lastTopLeft != topLeft;
    _lastTopLeft = topLeft;
    if (handleMoved) {
      OhosSelectionHaptics.selectionTick();
    }
  }

  void _reset() {
    _pointer = null;
    _downPosition = null;
    _lastTopLeft = null;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      key: _boxKey,
      // 必须 translucent：子级（GestureDetector）命中后本层仍要留在事件路径上，
      // 否则拿不到 move。
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handleDown,
      onPointerMove: _handleMove,
      onPointerUp: (PointerUpEvent _) => _reset(),
      onPointerCancel: (PointerCancelEvent _) => _reset(),
      child: widget.child,
    );
  }
}
