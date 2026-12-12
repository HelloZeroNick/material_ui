/// 长按拖选到视口边缘时，自动滚动可滚动祖先。
///
/// ## 问题
///
/// `SelectableRegion` **没有任何自动滚动实现**：长按拖选时它只是把选区端点移到
/// 手指当前坐标（`selectable_region.dart` 的 `_handleTouchLongPressMoveUpdate`
/// 只有一行 `_selectEndTo(offset: details.globalPosition, ...)`）。手指移出屏幕
/// 之后，坐标还在屏幕外，内容不滚动 —— 于是只能选到屏幕里那一屏，
/// 想选后面的文字必须松手、滚动、再重新长按。
///
/// 这跟「纵向拖动归祖先 `Scrollable`」不冲突：那说的是**未长按**时的拖动
/// （`TapAndHorizontalDragGestureRecognizer` 只认横向，纵向留给滚动容器）。
/// 一旦进入长按，滚动容器已经输掉竞技场，没有任何一方负责滚动。
///
/// ## 为什么不改手势
///
/// 与 `selection_scroll_guard.dart` 的 [HorizontalScrollPriorityGuard] 同一个
/// 教训：抢竞技场（更小 slop、命中拦截、`cancelPointer`）会连带破坏长按选词本身
/// —— 长按和拖动在竞技场里是同一批竞争者，谁先 accept 谁独吞。
///
/// ## 做法：旁路驱动
///
/// [Listener] 只看指针事件、不参与竞技场；判定「已进入长按拖选」后，在手指
/// **越过视口边缘**时用 [Ticker] 逐帧推进滚动容器的 `ScrollPosition`。选区端点
/// 由 SDK 自己按手指坐标维护，内容一滚动，同一个屏幕坐标就落在新的文字上，
/// 选区自然跟着延伸（实测推进 180vp 后选区从 1 个字符变成 18 个字符）。
///
/// ## 只在越界后才滚
///
/// 手指还在视口内部时**绝不能**滚：那时用户可能只是想挪端点。只有指尖离开
/// 视口上下边缘才启动，越界越远滚得越快，与系统原生选区自动滚动的手感一致。
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'selection_edge_clamp.dart'
    show EdgeClampingSelectionAccess, EdgeClampingSelectionContainerDelegate;
import 'selection_menu.dart' show SelectionMenuSelectionCache;

/// 长按拖选到视口边缘时自动滚动。
///
/// 只在子树里确实有纵向滚动容器、且当前有选区（正在拖选）时才动手。
class VerticalSelectionAutoScrollGuard extends StatefulWidget {
  /// 创建守卫。
  const VerticalSelectionAutoScrollGuard({
    super.key,
    required this.enabled,
    this.selectionActive,
    required this.child,
  });

  /// 平台开关。
  ///
  /// 子树里是否真的有纵向滚动容器在**运行时**判断：`SelectionArea` 的 `context`
  /// 在滚动容器的**外层**（`ListView` 是它的子树），build 期查不到祖先
  /// `Scrollable`。
  final bool enabled;

  /// 额外判断「当前是否已有选区」。缺省读 [SelectionMenuSelectionCache] 的实时值。
  final bool Function()? selectionActive;

  /// 被保护的子树。
  final Widget child;

  @override
  State<VerticalSelectionAutoScrollGuard> createState() =>
      _VerticalSelectionAutoScrollGuardState();
}

class _VerticalSelectionAutoScrollGuardState
    extends State<VerticalSelectionAutoScrollGuard>
    with SingleTickerProviderStateMixin {
  /// 手指进入边缘多深开始滚动。
  ///
  /// 取 48（`kMinInteractiveDimension`）：太薄会在还没到边时就误滚，
  /// 太厚则要拖出屏幕才滚、手感迟滞。
  static const double _edgeZone = 48;

  /// 越界多远达到最大滚动速度。
  static const double _maxOvershoot = 160;

  /// 最大滚动速度（逻辑像素/秒）。
  static const double _maxVelocity = 1600;

  /// 逐帧驱动滚动。
  late final Ticker _ticker;

  /// 子树里的纵向滚动容器（缓存；卸载后重找）。
  ScrollableState? _scrollable;

  /// 指尖的全局位置；null 表示没有正在跟踪的手指。
  double? _fingerX;
  double? _fingerY;

  /// 视口在全局坐标里的上下边界。
  double? _viewportTop;
  double? _viewportBottom;

  /// 视口的完整全局矩形（夹取端点坐标要用横向边界）。
  Rect? _viewportRect;

  /// 按下时刻与位置，用于判定长按。
  ///
  /// 用 [SchedulerBinding.currentSystemFrameTimeStamp] 而不是指针事件的
  /// `timeStamp`：后者在部分输入路径/测试里不随移动推进（实测连续 move 的
  /// timeStamp 全为 0），长按判定会永远不成立。
  Duration? _downTime;
  Offset? _downPosition;

  /// 是否已进入「长按拖选」状态。
  bool _dragging = false;

  /// 上一帧的时间戳，用来算 dt。
  Duration? _lastTick;

  /// 当前滚动速度（正 = 视图向下滚）。
  double _velocity = 0;

  bool get _hasSelection {
    final bool Function()? read = widget.selectionActive;
    if (read != null) {
      return read();
    }
    final String? text = SelectionMenuSelectionCache.plainText;
    return text != null && text.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  /// 子树里的纵向滚动容器。
  ///
  /// **不能用 `Scrollable.maybeOf(context)`**：本守卫由 `SelectionArea` 构建，
  /// 而滚动容器（`ListView`）是它的**子树**，祖先链上没有 `Scrollable`。
  ScrollableState? _scrollableState() {
    final ScrollableState? cached = _scrollable;
    if (cached != null && cached.mounted) {
      return cached;
    }
    ScrollableState? found;
    void visit(Element element) {
      if (found != null) {
        return;
      }
      if (element is StatefulElement && element.state is ScrollableState) {
        final ScrollableState state = element.state as ScrollableState;
        final AxisDirection direction = state.axisDirection;
        if (direction == AxisDirection.down || direction == AxisDirection.up) {
          found = state;
          return;
        }
      }
      element.visitChildElements(visit);
    }

    (context as Element).visitChildElements(visit);
    _scrollable = found;
    return found;
  }

  /// 取当前的纵向 [ScrollPosition]（每帧现取，不用缓存）。
  ScrollPosition? _currentPosition() {
    final ScrollPosition? position = _scrollableState()?.position;
    if (position == null || !position.hasPixels) {
      return null;
    }
    return position;
  }

  /// 计算视口边界（全局坐标）。
  void _resolveViewport() {
    final ScrollableState? scrollable = _scrollableState();
    if (scrollable == null) {
      _viewportTop = null;
      _viewportBottom = null;
      _viewportRect = null;
      return;
    }
    final RenderObject? renderObject = scrollable.context.findRenderObject();
    if (renderObject is RenderBox &&
        renderObject.attached &&
        renderObject.hasSize) {
      final Offset topLeft = renderObject.localToGlobal(Offset.zero);
      _viewportTop = topLeft.dy;
      _viewportBottom = topLeft.dy + renderObject.size.height;
      _viewportRect = topLeft & renderObject.size;
    } else {
      _viewportTop = null;
      _viewportBottom = null;
      _viewportRect = null;
    }
  }

  void _onDown(PointerDownEvent event) {
    if (!widget.enabled) {
      return;
    }
    _downTime = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    _downPosition = event.position;
    _fingerX = event.position.dx;
    _fingerY = event.position.dy;
    _dragging = false;
    _velocity = 0;
  }

  void _onMove(PointerMoveEvent event) {
    if (!widget.enabled) {
      return;
    }
    _fingerX = event.position.dx;
    _fingerY = event.position.dy;
    final Offset? down = _downPosition;
    final Duration? downTime = _downTime;
    if (down == null || downTime == null) {
      return;
    }
    if (!_dragging) {
      // 只有触摸类指针才有「长按拖选」；鼠标是按下即拖选，不能接管，
      // 否则会把 SDK 的拖选变成「从起点重选」（实测会让拖出手柄的用例选过头）。
      if (!_isTouchLike(event.kind)) {
        return;
      }
      // 长按拖选：按下后经过长按时长，并且确实在拖（不是原地长按）。
      final bool longEnough = SchedulerBinding
              .instance
              .currentSystemFrameTimeStamp -
          downTime >=
          kLongPressTimeout;
      final bool movedEnough = (event.position - down).distance >= kTouchSlop;
      if (!longEnough || !movedEnough) {
        return;
      }
      // 必须有选区，否则这次拖动不是拖选（例如只是在滚动）。
      if (!_hasSelection) {
        return;
      }
      // 子树里没有纵向滚动容器就不接管。
      if (_currentPosition() == null) {
        return;
      }
      _dragging = true;
      _resolveViewport();
      _startTicker();
    }
    _updateVelocity();
  }

  /// 触摸类指针（长按拖选只在这些设备上发生）。
  bool _isTouchLike(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.touch ||
      kind == PointerDeviceKind.stylus ||
      kind == PointerDeviceKind.invertedStylus ||
      kind == PointerDeviceKind.unknown;

  /// 按指尖越界深度算滚动速度。
  void _updateVelocity() {
    final double? fingerY = _fingerY;
    final double? top = _viewportTop;
    final double? bottom = _viewportBottom;
    if (fingerY == null || top == null || bottom == null) {
      _velocity = 0;
      return;
    }
    double overshoot = 0;
    if (fingerY < top + _edgeZone) {
      // 越过上边缘：视图向上滚。
      overshoot = -(top + _edgeZone - fingerY);
    } else if (fingerY > bottom - _edgeZone) {
      // 越过下边缘：视图向下滚。
      overshoot = fingerY - (bottom - _edgeZone);
    }
    if (overshoot == 0) {
      _velocity = 0;
      return;
    }
    final double ratio = (overshoot.abs() / _maxOvershoot).clamp(0.0, 1.0);
    // 起手速度不要从 0 开始，否则刚越界时几乎不动。
    final double speed = _maxVelocity * (0.25 + 0.75 * ratio);
    _velocity = overshoot.isNegative ? -speed : speed;
  }

  void _startTicker() {
    if (_ticker.isActive) {
      return;
    }
    _lastTick = null;
    _ticker.start();
  }

  void _stopTicker() {
    if (_ticker.isActive) {
      _ticker.stop();
    }
    _lastTick = null;
    _velocity = 0;
  }

  void _onTick(Duration elapsed) {
    final Duration? last = _lastTick;
    _lastTick = elapsed;
    if (last == null) {
      return;
    }
    final double dt = (elapsed - last).inMicroseconds / 1e6;
    if (dt <= 0) {
      return;
    }
    // 每帧重算视口与速度：滚动会改变指尖与视口的相对位置，速度必须跟着走。
    _resolveViewport();
    _updateVelocity();
    final double velocity = _velocity;
    if (velocity == 0) {
      return;
    }
    final ScrollPosition? position = _currentPosition();
    if (position == null) {
      _stopTicker();
      return;
    }
    final double next = (position.pixels + velocity * dt).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (next != position.pixels) {
      position.jumpTo(next);
      // 关键：内容滚了，但手指没动 —— SDK 只在指针 move 时重算选区端点，
      // 所以这里必须按同一个手指坐标再派发一次端点事件，否则选区停在滚动前
      // 那一屏（实测滚到段落 24，选区只到段落 13）。
      _reselectAtFinger();
    } else {
      // 已经到头：停下，避免空转。
      _stopTicker();
    }
  }

  /// 按当前手指位置重新派发「选区终点」事件。
  ///
  /// 手指位置不变，但内容已经滚动，同一个屏幕坐标就落在新的文字上，
  /// 选区于是跟着滚出去的内容延伸。
  void _reselectAtFinger() {
    final double? fingerY = _fingerY;
    final double? fingerX = _fingerX;
    if (fingerY == null || fingerX == null) {
      return;
    }
    final EdgeClampingSelectionContainerDelegate? delegate =
        EdgeClampingSelectionAccess.maybeOf(context);
    if (delegate == null) {
      return;
    }
    // 坐标必须夹回滚动容器内：SDK 的 _ScrollableSelectionContainerDelegate 收到
    // 落在容器外的边缘事件会把位置推成 Offset.infinite
    // （scrollable.dart 的 _inferPositionRelatedToOrigin），接着
    // EdgeDraggingAutoScroller._scroll 的断言
    // 「Drag target size is larger than scrollable size」就失败 —— 真机上表现
    // 为「拖到边缘时报错」。夹回容器内既避开断言，语义也对：端点只能落在内容上。
    final double? top = _viewportTop;
    final double? bottom = _viewportBottom;
    double y = fingerY;
    if (top != null && bottom != null) {
      // 往里收 1vp，避免正好落在边界上被判为「容器外」。
      y = y.clamp(top + 1, bottom - 1);
    }
    double x = fingerX;
    final Rect? viewportRect = _viewportRect;
    if (viewportRect != null) {
      x = x.clamp(viewportRect.left + 1, viewportRect.right - 1);
    }
    delegate.extendSelectionEndTo(Offset(x, y));
  }

  void _onUp(PointerEvent event) {
    _downTime = null;
    _downPosition = null;
    _fingerX = null;
    _fingerY = null;
    _dragging = false;
    _stopTicker();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onUp,
      child: widget.child,
    );
  }
}
