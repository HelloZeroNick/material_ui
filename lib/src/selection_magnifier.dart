import 'dart:async';
import 'dart:math' as math;

// foundation 的 ChangeNotifier / ValueListenable 不经 material_ui.dart 转出。
import 'dart:ui' as ui show FragmentProgram, FragmentShader, ImageFilter;

import 'package:flutter/foundation.dart' show ChangeNotifier, ValueListenable;
import 'package:flutter/rendering.dart' show BackdropFilterLayer, RenderProxyBox;
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation, Tolerance;
import 'package:flutter/scheduler.dart' show Ticker;

import '../material_ui.dart';

/// 鸿蒙（OpenHarmony）样式的手柄拖拽放大镜。
///
/// ## 与 SDK 自带镜片的差别
///
/// `TextMagnifier`（`material/magnifier.dart`）是 Android 的观感：77.37×37.9、
/// 1.25 倍、灰色蒙层、圆角 20 的方块，并且**位置规则绑在"行"上**（贴着当前行、
/// 跟手、行切换时做 70ms 位移动画）。鸿蒙的镜片是一枚 **104×68 的胶囊**（原生
/// 112×72 略收小）、放大 1.35 倍、白色描边、中心固定在参考点上方 70vp：
///
/// - 尺寸/倍数/描边/阴影/避让距离见 [OhosSelectionTheme]，取自
///   `core/components_ng/pattern/select_overlay/magnifier.h`；
/// - 定位见 `magnifier_controller.cpp` 的 `UpdateMagnifierOffsetX/Y`：
///   **横向跟手指**（`MagnifierInfo.globalGesturePosition`，夹进屏幕），
///   纵向"中心在参考点上方 `MAGNIFIER_OFFSETY`"，贴边时压缩这段距离；
/// - 参考点离开文本控件（`IsLocalOffsetInHostRange` 失败）或落在键盘区时不再显示；
/// - 进出场 150ms 淡入淡出（本实现只有淡入，SDK 的 overlay 是被同步移除的）。
///
/// ## 横向跟手指、纵向跟光标
///
/// 原生拖手柄时横向是**跟手**的：`OnHandleMove` 把当前拖拽点（`GetLocalOffset()`，
/// 即手指位置）传给 `SetLocalOffset`，镜片横向就停在那根手指正上方；纵向则固定
/// 「参考点上方 70vp」，避免镜片盖住手指。早先版本横向也取 `caretRect.center.dx`，
/// 结果手柄球有 14vp 宽、光标在球心偏一侧时镜片会横向偏移一个字符，
/// 与手指位置对不上 —— 按产品要求改回跟手。
///
/// 纵向的"参考点"仍取 [focusOf]（`caretRect` 中心）：手柄比文字行低一整颗球的高度，
/// 拿手指的 y 会把手指下方那段空白放大。横向用 `globalGesturePosition.dx`，
/// 纵向用 `caretRect.center.dy`。
///
/// ## 动效：跟手弹簧 + 到位回弹 + 果冻（借鉴 prism_ui 的导航栏 lens）
///
/// 原生是**硬跟手**（每帧直接落到目标位置），观感偏"贴纸"。这里把 prism_ui
/// （`lib/navigation_dock.dart` 的 `FloatingNavigationBar`）里选中高亮玻璃块滑动的
/// 那套弹簧搬了过来，只取"位置—弹簧"这一层，不涉及玻璃材质与 shader：
///
/// 1. **位置由一个弹簧驱动**，而不是每帧赋值。弹簧按绝对时间积分，可以随时改
///    目标而不断档（见 [_Spring] 里关于 `animateWith` 重启 ticker 的注释）；
/// 2. **拖动中用紧弹簧**（[_followSpring]，临界阻尼）：快但不甩、不过冲到隔壁
///    字符上 —— 放大镜是"对准"工具，位置要准；
/// 3. **手指停下/抬起后换一根带 bounce 的弹簧**（[_settleSpring]），目标不变、
///    只换弹簧，残余速度让它在落点轻轻过冲再回来 —— prism 里松手那一下"弹"；
/// 4. **果冻**：由弹簧的速度/加速度反推形变（[_wobble]），只做**压扁**——
///    走得越快高度收得越多（宽度不变），胶囊圆角跟着高度走。上下左右四个方向
///    观感一致；prism 那版还有"速度把宽度拉长"的一项，这里去掉了，因为镜片里
///    是文字，撑宽会让放大的字走形。
///
/// 采样点始终取**手指当前所在的列 × 光标所在的行**（[samplePointOf]），与镜片
/// 实际落点无关：于是镜片拖尾时是"玻璃在追手指"，而放大的那行字仍然对准手指，
/// 不会因为动画而放大到隔壁字符上。
///
/// ## 镜片里不画任何额外指示
///
/// 镜片显示的就是被放大 1.35 倍的真实内容（文本、选中高亮、光标）。曾经在正中央画过
/// 一根与手柄同宽同色的竖杆，产品反馈不需要，已移除。
///
/// ## 图层顺序
///
/// 镜片必须压在选择手柄之上（`shouldDisplayHandlesInMagnifier: true` →
/// `SelectionOverlay.showMagnifier` 里 `below: null`，即插在手柄 overlay 的上面），
/// 否则拖到行尾时镜片会被手柄球盖住一角。
///
/// ## 接入方式
///
/// `SelectableText` / `TextField` 的 `magnifierConfiguration` 缺省是 null，SDK 会回落到
/// `TextMagnifier.adaptiveMagnifierConfiguration`（`selectable_text.dart:796`、
/// `text_field.dart:1941`），那是全局可变静态字段 —— 调 [installOhosTextMagnifier]
/// 换掉它即可覆盖所有输入类控件；`SelectionArea` 由本包显式传参。
///
/// ## 什么时候会出镜片
///
/// **只有拖手柄**时。这条链是上游行为：`SelectionOverlay.showMagnifier` 由各手柄的
/// 拖动回调驱动，`SelectionArea`（`SelectableRegion`）也一样。
///
/// **长按定位光标不出镜片**：那条路在
/// `TextSelectionGestureDetectorBuilder._showMagnifierIfSupportedByPlatform` 里被平台
/// switch 挡掉了（只放 android/iOS），而它是 private、没有扩展点。本包不改 SDK，
/// 所以保持"长按无镜片、拖手柄有镜片"；要补上只能改 fork（两个 switch 加 ohos
/// 分支）或自己复刻一套长按判定并手动驱动 `selectionOverlay`。
class OhosTextMagnifier extends StatefulWidget {
  /// 创建镜片。
  const OhosTextMagnifier({super.key, required this.magnifierInfo});

  /// SDK 每次手势更新都会写这个 notifier（`SelectionOverlay.updateMagnifier`）。
  final ValueNotifier<MagnifierInfo> magnifierInfo;

  @override
  State<OhosTextMagnifier> createState() => _OhosTextMagnifierState();

  /// 计算镜片的**目标**矩形（overlay 坐标）。返回 null 表示当前不该显示。
  ///
  /// `MagnifierInfo` 里的坐标已经是 **root overlay 坐标**（SDK 在
  /// `_buildMagnifier` 里做过 `overlay.globalToLocal`），而本 widget 也是插在同一个
  /// overlay 里，所以两边直接用，不要再做一次坐标转换。
  ///
  /// 返回的是未加弹簧与果冻的目标矩形，动效在 [_OhosTextMagnifierState] 里叠加。
  static Rect? lensRectFor(MagnifierInfo info, Size screen) {
    const double width = OhosSelectionTheme.magnifierWidth;
    const double height = OhosSelectionTheme.magnifierHeight;
    if (info.fieldBounds.isEmpty) {
      return null;
    }
    // 原生用 `IsLocalOffsetInHostRange` 判控件可见区；留一个手柄直径的余量，
    // 免得把端点拖到末行下方一点点镜片就闪断。
    final Rect allowed = info.fieldBounds.inflate(OhosSelectionTheme.handleOuterDiameter);
    final Offset focus = focusOf(info);
    if (!allowed.contains(focus)) {
      return null;
    }
    // 横向跟手指（原生 `UpdateMagnifierOffsetX` 用的是拖拽点），不是跟选区/光标。
    final double horizontal = gestureXOf(info);
    final double left = _clamp(horizontal - width / 2, 0, math.max(0, screen.width - width));
    final double top = _clamp(
      focus.dy - OhosSelectionTheme.magnifierVerticalOffset - height / 2,
      0,
      math.max(0, screen.height - height),
    );
    return Rect.fromLTWH(left, top, width, height);
  }

  /// 镜片的纵向参考点（overlay 坐标）：光标/把柄中心，而不是手指。
  ///
  /// 依据见类头注释：拖手柄时手指按在球上，比光标低一整个手柄高度，照着手指取样会把
  /// 手指下方那段（通常已经是空白或下一行）放大。而 `MagnifierInfo.caretRect` 在拖把柄
  /// 与长按选词两条路径上都落在正确的那一行，直接取中心即可。
  static Offset focusOf(MagnifierInfo info) {
    final Rect caret = info.caretRect;
    // 注意 SelectableRegion 给的 caretRect 宽度为 0（只有 x + 行高），不能用 isEmpty。
    if (caret.height > 0 && caret.left.isFinite && caret.top.isFinite) {
      return caret.center;
    }
    return info.globalGesturePosition;
  }

  /// 镜片的横向锚点（overlay 坐标）：**手指当前位置**。
  static double gestureXOf(MagnifierInfo info) {
    final double x = info.globalGesturePosition.dx;
    if (x.isFinite) {
      return x;
    }
    return focusOf(info).dx;
  }

  /// 镜片采样的内容点（overlay 坐标）= 手指所在列 × 光标所在行。
  ///
  /// 镜片中心显示的就是这一点的内容，所以「手指横坐标」和「光标纵坐标」两件事都要。
  static Offset samplePointOf(MagnifierInfo info) {
    return Offset(gestureXOf(info), focusOf(info).dy);
  }

  static double _clamp(double value, double lower, double upper) {
    if (upper < lower) {
      upper = lower;
    }
    if (value < lower) {
      return lower;
    }
    return value > upper ? upper : value;
  }
}

// ---------------------------------------------------------------------------
// 弹簧参数
// ---------------------------------------------------------------------------

/// 拖动中跟手用的弹簧：**临界阻尼**（ratio 1.0），速度再快也不许冲过头。
///
/// 镜片和导航栏高亮条的诉求正好相反：那边为了让高亮块"甩"出去，阻尼比只给 0.9、
/// 刚度 1024；这里位置必须准，宁可手感实一点。刚度过低会让镜片明显拖后
/// （斜坡输入的稳态滞后 ≈ 2ζv/ω），2800 对应 ω ≈ 53 rad/s，600px/s 的快速拖动
/// 滞后约 23px —— 已经贴得很近，再硬就退化成"硬跟手"，弹簧的跟手感会消失。
final SpringDescription _followSpring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: 2800,
  ratio: 1.0,
);

/// 到位回弹用的弹簧：目标不变、只换一根更软的弹簧，让残余速度把它带过落点一点点。
///
/// prism 的 `_settleSpring` 是 500ms / bounce 0.32，那边是整条栏的视觉主角；
/// 镜片小、离眼睛近，过冲要收着点，取 330ms / bounce 0.25。
final SpringDescription _settleSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 330),
  bounce: 0.25,
);

/// 果冻形变自己的弹簧。
///
/// prism 那边用 stiffness 100，是因为它的 lens 迁移弹簧本身就只有 400ms；
/// 这里的跟手弹簧 ω 已经到 53 rad/s（峰值速度在 20ms 内就过去了），果冻必须
/// 跟得同样快，否则目标早就衰减完、形变才刚起步，看上去就像没动。
///
/// 阻尼比取 **1.0（临界阻尼）**，而不是 prism 的 0.4：果冻的目标每帧都在变，
/// 欠阻尼弹簧会被反复激起、按自身周期来回振铃 —— 实测 ratio 0.7 时镜片高度
/// 在 55~61 之间以约 100ms 的周期抽动，肉眼很明显。临界阻尼没有这一阶振铃，
/// 形变就是"跟着加速度包络走一遍、再平稳落回"。
final SpringDescription _jellySpring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: 1600,
  ratio: 1,
);

/// 手指停下多久算"这一下拖完了"，换 [_settleSpring] 收尾。
const Duration _settleDelay = Duration(milliseconds: 90);

/// 收尾时速度低于这个值就跳过回弹（慢慢松手时不该弹）。
const double _settleVelocity = 40;

/// 加速度到这个值时压扁到顶（逻辑像素 / 秒²）。
///
/// 跟手弹簧（stiffness 2800、临界阻尼）下，弹簧加速度几乎与手指速度成正比，
/// 实测（60Hz）：
///
/// | 手指速度 | 弹簧 \|a\| |
/// |---|---|
/// | 2px/帧（慢拖） | 2.3k |
/// | 6px/帧（常速） | 6.8k |
/// | 20px/帧（快拖） | 22.7k |
/// | 40px/帧（甩） | 45.4k |
///
/// 取 **12000**（原 20000）让果冻"更灵敏"：同样速度下形变更深 —— 常速拖动
/// （6.8k）从原来不到 0.5 的驱动量提到约 0.85，慢拖也开始有可见形变。
const double _jellyAccel = 12000;

/// 加速度在 [_jellyAccel] 之上的部分（甩动）另行线性增加的上限倍率。
///
/// 即最终压扁量最多到 `_jellySquash * (1 + _jellyOvershoot)`，避免甩得越猛
/// 镜片越薄、薄成一根线。
const double _jellyOvershoot = 0.35;

/// 最大压扁比例：高度最多收掉 26%（72→53 量级），宽度**不变**。
///
/// prism 的果冻是"速度拉长 + 刹车压扁"两项，其中拉长会把宽度撑大；镜片里的
/// 是文字，撑宽会连同放大的字一起走形，看上去"变粗"。这里只保留压扁一项，
/// 四个方向（上/下/左/右）一致：镜片永远只是被压扁，不会被撑胖。
const double _jellySquash = 0.26;

/// 加速度的低通时间常数。
///
/// 加速度是"滞后量×刚度 − 速度×阻尼"两股几乎等大反向的量相减出来的，逐帧
/// 采样时正负抖动很厉害（实测常速拖动时形变量在 61.8~66.1 之间来回跳），
/// 直接拿去驱动果冻会让镜片一路抽。用一个 ~40ms 的一阶低通把抖动抹平
/// （阈值调低后形变更敏感，低通也相应收快一点，免得反应变迟钝），
/// 只留"这一下拖得多猛"的包络。
const double _jellySmoothing = 0.04;

/// 把镜片裁成圆角胶囊。
class _LensClipper extends CustomClipper<Path> {
  const _LensClipper(this.radius);

  final double radius;

  @override
  Path getClip(Size size) {
    return Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)));
  }

  @override
  bool shouldReclip(_LensClipper oldClipper) => oldClipper.radius != radius;
}

/// 放大镜镜片的光学层：一次 `BackdropFilter` 完成「采样背景 + 1.35× 放大 +
/// 边缘折射 + 色散」。
///
/// ## 为什么用一个自定义 RenderObject
///
/// 试过三条捷径，都不成立（也都实测过）：
///
/// 1. `RawMagnifier(child: ImageFiltered(...))`：child 位置在 RawMagnifier 的
///    Stack 里是**盖在**采样结果之上的，滤镜只能拿到 child 自己画的那层描边，
///    作用不到放大后的画面 —— 没有色散、白边被滤掉。
/// 2. `ImageFiltered(child: RawMagnifier(...))`：离屏层会让 RawMagnifier 内部的
///    backdrop 采样不到背景 —— 镜片透明穿透。
/// 3. 直接 `BackdropFilter(shader)` 不套 RawMagnifier：输入快照带 padding，
///    坐标原点偏离镜片左上角 —— 内容偏移、且 `inset` 恒为 0 导致全屏色散。
///
/// ## 关键：把放大和折射合成**同一个** ImageFilter
///
/// `ImageFilter.compose(outer: shader, inner: matrix)` 里，引擎先跑 inner 得到
/// 一张快照，再把它当 shader 的输入纹理。于是 shader 拿到的 `uSize` 恰好是
/// 镜片尺寸、`FlutterFragCoord` 也铺满镜片区域，原点就是镜片左上角 —— 第 3 条
/// 里的坐标问题就此消失。
///
/// 我们只需要一层 `BackdropFilter`，它挂在裁剪好的镜片区域内，直接吃掉
/// 背后的背景，然后由这一个滤镜一次做完放大与弯折。
class _LensOptics extends SingleChildRenderObjectWidget {
  const _LensOptics({
    required this.lens,
    required this.canvas,
    required this.focalPoint,
    required this.shader,
    super.child,
  });

  /// 镜片矩形（overlay 坐标），决定滤镜的作用区域。
  final Rect lens;

  /// 滤镜所在画布的范围（通常是整屏）。`BackdropFilter` 喂给 shader 的是这整块，
  /// 所以要按它把镜片位置换算成 0..1 的比例传进去。
  final Rect canvas;

  /// 取样中心相对镜片中心的偏移（与 `RawMagnifier.focalPointOffset` 同义）。
  final Offset focalPoint;

  /// 已经加载好的折射/色散 shader。
  final ui.FragmentShader shader;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderLensOptics(
      lens: lens,
      canvas: canvas,
      focalPoint: focalPoint,
      shader: shader,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
  }

  @override
  void updateRenderObject(BuildContext context, _RenderLensOptics renderObject) {
    renderObject
      ..lens = lens
      ..canvas = canvas
      ..focalPoint = focalPoint
      ..shader = shader
      ..devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
  }
}

class _RenderLensOptics extends RenderProxyBox {
  _RenderLensOptics({
    required Rect lens,
    required Rect canvas,
    required Offset focalPoint,
    required ui.FragmentShader shader,
    required double devicePixelRatio,
  }) : _lens = lens,
       _canvas = canvas,
       _focalPoint = focalPoint,
       _shader = shader,
       _devicePixelRatio = devicePixelRatio;

  /// 滤镜所在画布的范围（通常是整屏），`BackdropFilter` 的输入就是这一整块。
  Rect _canvas;
  set canvas(Rect value) {
    if (value == _canvas) {
      return;
    }
    _canvas = value;
    markNeedsPaint();
  }

  Rect _lens;
  set lens(Rect value) {
    if (value == _lens) {
      return;
    }
    _lens = value;
    markNeedsPaint();
  }

  Offset _focalPoint;
  set focalPoint(Offset value) {
    if (value == _focalPoint) {
      return;
    }
    _focalPoint = value;
    markNeedsPaint();
  }

  ui.FragmentShader _shader;
  set shader(ui.FragmentShader value) {
    if (identical(value, _shader)) {
      return;
    }
    _shader = value;
    markNeedsPaint();
  }

  double _devicePixelRatio;
  set devicePixelRatio(double value) {
    if (value == _devicePixelRatio) {
      return;
    }
    _devicePixelRatio = value;
    markNeedsPaint();
  }

  /// 折射深度（逻辑像素）：边缘把背景"吸"进来的最大位移。
  static const double _refraction = 6;

  /// 色散强度（逻辑像素）：R 与 B 沿法线拉开的最大半宽。
  ///
  /// 0.55 → 0.72：彩边更明显一点。只加宽度不加范围 —— 收敛圈仍由 [_bevel]
  /// 决定（倒角 × 0.95），所以色散依旧只在贴边一圈，不会漫到镜片中间。
  static const double _dispersion = 0.72;

  /// 镜片投影：照工具栏（`selection_toolbar.dart` 的 capsule）那套参数 ——
  /// 6% 黑、20 模糊、下移 4。镜片小、贴着文字，用同一档的淡阴影既能把它"托"起来，
  /// 又不会比工具栏更抢眼。
  static const List<BoxShadow> _shadows = <BoxShadow>[
    BoxShadow(color: Color(0x1A000000), blurRadius: 20, offset: Offset(0, 4)),
  ];

  /// 倒角宽度（逻辑像素）：折射/色散只在贴边这么宽的一圈内生效。
  ///
  /// **不能取镜片半高**：深度沿 `1 - inset / bevel` 衰减，bevel 越大衰减越缓，
  /// 取半高时整块镜片都在偏折。
  ///
  /// 现在是 9 × 0.75 = 6.75：边缘那圈折射/色散比原来细四分之一，弯折更贴着
  /// 轮廓走，中间留给放大内容的面积也更大。
  static const double _bevel = 6.75;

  /// 组装本帧的滤镜：内层放大、外层折射/色散。
  ///
  /// [offset] 是本 RenderObject 在父坐标系里的落点，必须参与中心点的计算 ——
  /// `BackdropFilterLayer` 的 `ImageFilter.matrix` 作用在**父坐标系**上，镜片的
  /// 不动点必须也是父坐标系里的那个点，用局部中心会差出整整一个 (lens.left,
  /// lens.top)，表现就是画面整体往左上偏。
  ui.ImageFilter _buildFilter(Offset offset) {
    final double unit = _lens.height;
    // `BackdropFilter` 喂给滤镜的是**整屏** backdrop（实测：不传镜片位置时色散
    // 会跑到屏幕边缘），所以要把镜片在画布里的位置按比例告诉 shader。
    //
    // 传的是**屏幕坐标**（y 向下，与 `_lens` 同一套）。GLES 的 y 翻转由 shader
    // 内部统一处理，这里不要在 Dart 侧预翻 —— 早先一边翻一边不翻，导致形状与
    // 采样错位，色散圈就整体偏移到了镜片右下。
    // 按**设备像素**传镜片矩形，shader 里再除以 uSize 归一。这样比例不受
    // `uSize` 究竟是逻辑像素还是设备像素、纹理有没有缩放影响。
    final double dpr = _devicePixelRatio;
    _shader
      // 下标 0-1 的 `uSize` 由引擎写入，所以从 2 开始；sampler 不占浮点下标。
      ..setFloat(2, _lens.left * dpr)
      ..setFloat(3, _lens.top * dpr)
      ..setFloat(4, _lens.width * dpr)
      ..setFloat(5, _lens.height * dpr)
      ..setFloat(6, _bevel / unit)
      ..setFloat(7, _refraction / unit)
      ..setFloat(8, _dispersion / unit)
      ..setFloat(9, 1);

    // 内层：以镜片中心为不动点放大，并按 focalPoint 平移取样。
    //
    // 公式照抄 SDK 的 `_RenderMagnification`（widgets/magnifier.dart:631）：
    //
    //     thisCenter = Alignment.center.alongSize(size) + offset;
    //     translate  = scale * (-focal - thisCenter) + thisCenter
    //
    // 注意 SDK 的 `thisCenter` 带着 `offset`：它算的是**父坐标系**里的中心。我
    // 之前用局部中心，等于把不动点放在了镜片左上角附近，差出 (lens.left,
    // lens.top)，画面就整体往左上偏。
    final Offset center = _lens.size.center(offset);
    final double scale = OhosSelectionTheme.magnifierScale;
    final Matrix4 matrix = Matrix4.identity()
      ..translateByDouble(
        scale * (-_focalPoint.dx - center.dx) + center.dx,
        scale * (-_focalPoint.dy - center.dy) + center.dy,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, scale, 1);

    return ui.ImageFilter.compose(
      outer: ui.ImageFilter.shader(_shader),
      inner: ui.ImageFilter.matrix(matrix.storage, filterQuality: FilterQuality.high),
    );
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_lens.isEmpty) {
      return;
    }
    context.pushLayer(BackdropFilterLayer(filter: _buildFilter(offset)), super.paint, offset);
  }
}

/// 镜片的淡投影：一个圆角胶囊形状、完全透明的盒子，只投阴影。
///
/// 单独一层，是因为光学层被 `ClipPath` 裁住、投影画不到外面；而 `BoxShadow` 需要
/// 一个实心形状才会有边界，所以这里用一个铺满的透明 `DecoratedBox` 承担。
class _LensShadow extends StatelessWidget {
  const _LensShadow();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(1000)),
        boxShadow: _RenderLensOptics._shadows,
      ),
    );
  }
}

/// 一个按**绝对时间**积分的弹簧标量。
///
/// 照搬 prism_ui 的 `_Spring`：`AnimationController.animateWith` 每次重新设目标
/// 都会重启自己的 ticker，而重启后的第一帧读到的 elapsed 是 0，于是拖拽时手指
/// 每移动一帧就重设一次目标，值会被永远钉在原地。自己跑 [SpringSimulation] 并用
/// ticker 的绝对时间做基准，就能随时改目标而不断档 —— 这是"跟手且可打断"的
/// 前提，也是镜片能"追着手指跑"的原因。
class _Spring extends ChangeNotifier implements ValueListenable<double> {
  _Spring(TickerProvider vsync, double value, {this.rest = 0.1}) : _value = value, _target = value {
    _ticker = vsync.createTicker(_tick);
  }

  /// 认为"已经到位"的距离容差（逻辑像素）。
  final double rest;

  late final Ticker _ticker;
  double _value;
  double _target;
  SpringSimulation? _simulation;
  SpringDescription? _spring;
  double _now = 0;
  double _start = 0;

  /// 上一帧的时间步长（秒）。果冻按加速度驱动时要拿它做刷新率归一化。
  double get dt => _dt;
  double _dt = 1 / 60;

  @override
  double get value => _value;

  /// 若正在弹，返回它要去的地方；已经停下则返回当前值。
  double get target => _simulation == null ? _value : _target;

  double get velocity => _simulation?.dx(_now - _start) ?? 0;

  double get acceleration {
    final SpringDescription? spring = _spring;
    if (_simulation == null || spring == null) {
      return 0;
    }
    return (spring.stiffness * (_target - _value) - spring.damping * velocity) / spring.mass;
  }

  /// 直接把值放到 [value]，不跑动画（用于首次出现时"凭空就位"）。
  ///
  /// 不能走 [springTo] 再立刻停下：那会给监听者发通知，而首次就位发生在 build 里。
  void seed(double value) {
    _simulation = null;
    _spring = null;
    _ticker.stop();
    _value = value;
    _target = value;
  }

  void springTo(double target, SpringDescription spring) {
    _simulation = SpringSimulation(
      spring,
      _value,
      target,
      velocity,
      tolerance: Tolerance(
        distance: rest,
        velocity: rest * math.sqrt(spring.stiffness / spring.mass),
      ),
    );
    _spring = spring;
    _target = target;
    if (_ticker.isActive) {
      // 基准时间跟着走，否则新弹簧会把"从启动到现在的全部时间"都算进这次模拟。
      _start = _now;
      return;
    }
    _now = _start = 0;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final double now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (_now > 0 && now > _now) {
      _dt = now - _now;
    }
    _now = now;
    final SpringSimulation simulation = _simulation!;
    final double time = _now - _start;
    if (simulation.isDone(time)) {
      _value = _target;
      _simulation = null;
      _ticker.stop();
    } else {
      _value = simulation.x(time);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// 平滑饱和：把 [value] 压进 0..1，且两端都是缓的（prism 的 `_saturate`）。
double _saturate(double value) => 1 - 2 / (math.exp(2 * value) + 1);

class _OhosTextMagnifierState extends State<OhosTextMagnifier> with TickerProviderStateMixin {
  /// 镜片中心（overlay 坐标），横向跟手指、纵向跟光标行。
  late final _Spring _x = _Spring(this, 0);
  late final _Spring _y = _Spring(this, 0);

  /// 压扁量：0 = 原尺寸，越大越扁（只收高度，不动宽度）。
  late final _Spring _jelly = _Spring(this, 0, rest: 1e-3);

  late final Listenable _motion = Listenable.merge(<Listenable>[_x, _y, _jelly]);

  /// "这一下拖完了"的静默计时器：拖动期间每帧被重置，停下来才真正触发回弹。
  Timer? _settle;

  /// 折射/色散 shader；为 null 时（未就绪或后端不支持）退回纯放大。
  ui.FragmentShader? _shader;

  /// 低通之后的加速度大小，果冻的驱动量。
  double _smoothedAccel = 0;

  /// 距上次改目标过了多久。手势更新是逐帧的，用它判断"手指停了"，
  /// 从而只维护一个计时器（而不是每帧新建一个）。
  final Stopwatch _sinceTarget = Stopwatch();

  /// 是否已经就位过。为 false 时下一次出现直接 [seed] 到目标位置，不做
  /// "从上一处飞进来"的入场（prism 首次 hover 也是 jumpTo）。
  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    widget.magnifierInfo.addListener(_retarget);
    _x.addListener(_wobble);
    // 纵向也要抖：上下拖（跨行、自动滚动）过去只有横向弹簧在驱动果冻，所以
    // 上下滑时镜片纹丝不动。
    _y.addListener(_wobble);
    _loadShader();
  }

  @override
  void didUpdateWidget(OhosTextMagnifier oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.magnifierInfo != widget.magnifierInfo) {
      oldWidget.magnifierInfo.removeListener(_retarget);
      widget.magnifierInfo.addListener(_retarget);
    }
  }

  @override
  void dispose() {
    widget.magnifierInfo.removeListener(_retarget);
    _x.removeListener(_wobble);
    _y.removeListener(_wobble);
    _settle?.cancel();
    _x.dispose();
    _y.dispose();
    _jelly.dispose();
    super.dispose();
  }

  /// 异步加载折射/色散 shader；加载完成前用纯放大顶上。
  Future<void> _loadShader() async {
    if (!ui.ImageFilter.isShaderFilterSupported) {
      return;
    }
    try {
      final ui.FragmentProgram program = await ui.FragmentProgram.fromAsset(
        'packages/material_ui/shaders/magnifier_lens.frag',
      );
      if (!mounted) {
        return;
      }
      setState(() => _shader = program.fragmentShader());
    } catch (_) {
      // 资产缺失或编译失败：保持纯放大，不反复重试。
    }
  }

  /// 每次手势更新：把弹簧目标改成新的镜片中心。
  void _retarget() {
    final Rect? target = OhosTextMagnifier.lensRectFor(
      widget.magnifierInfo.value,
      MediaQuery.sizeOf(context),
    );
    if (target == null) {
      // 镜片要收起：下一轮出现重新就位，不要从上一次的位置滑过来。
      _settle?.cancel();
      _settle = null;
      _seeded = false;
      return;
    }
    if (!_seeded) {
      // 首次出现由 build 负责就位，这里什么都不做。
      return;
    }
    _x.springTo(target.center.dx, _followSpring);
    _y.springTo(target.center.dy, _followSpring);
    _sinceTarget
      ..reset()
      ..start();
    // 手势更新是逐帧的，所以只维护一个计时器：每次更新只是重置时间基准，
    // 手指真正停下来 [_settleDelay] 之后才轮询一次（而不是每帧新建 Timer）。
    _settle ??= Timer.periodic(_settleDelay, (Timer timer) {
      if (timer != _settle) {
        return;
      }
      if (_sinceTarget.elapsed < _settleDelay) {
        return;
      }
      timer.cancel();
      _settle = null;
      _arrive();
    });
  }

  /// 停下来之后换一根带 bounce 的弹簧收尾：目标不变，只让残余速度再过冲一点。
  void _arrive() {
    _settle = null;
    _sinceTarget.stop();
    final double speed = math.sqrt(_x.velocity * _x.velocity + _y.velocity * _y.velocity);
    if (speed < _settleVelocity) {
      return;
    }
    _x.springTo(_x.target, _settleSpring);
    _y.springTo(_y.target, _settleSpring);
  }

  /// 由速度/加速度反推果冻形变（改写自 prism 的 `_wobble`）：走得越快压得越扁，
  /// 正在刹车（加速度与速度反向）时再压一层。
  ///
  /// prism 的版本是"速度拉长 + 刹车压扁"两项相加，其中拉长会把宽度撑大；镜片里
  /// 装的是文字，撑宽会连放大的字一起走形（观感上是"变粗"），所以这里砍掉拉长项，
  /// 只留压扁，并且四个方向一视同仁。
  ///
  /// 取的是**合成速度**，不是只看横向：上下拖（跨行、自动滚动、拖到行首行尾）时
  /// 纵向弹簧单独运动，只看 `_x` 的话镜片会一动不动。合成之后横向、纵向、斜向
  /// 走位都按同一个"越快越扁"的规律变形；纯横向时 `vy = 0`、`ay = 0`，退化回
  /// 原来的公式，数值完全一致。
  void _wobble() {
    // 加速度取**大小**、不分方向：往哪边起步/刹车，镜片都只会被压扁。
    final double ax = _x.acceleration;
    final double ay = _y.acceleration;
    final double raw = math.sqrt(ax * ax + ay * ay);

    // 一阶低通，抹掉逐帧的来回抖动（见 [_jellySmoothing]）。
    final double dt = _x.dt.clamp(0.0, 0.1);
    final double alpha = 1 - math.exp(-dt / _jellySmoothing);
    _smoothedAccel += (raw - _smoothedAccel) * alpha;

    // 归一：0~[_jellyAccel] 缓着饱和，再往上线性补一点，甩动才有区分度。
    final double over = math.max(0.0, _smoothedAccel / _jellyAccel - 1);
    final double drive = _saturate(_smoothedAccel / _jellyAccel) + over * _jellyOvershoot;
    // 两根跟手弹簧都停下来之后加速度恒为 0，此时必须把目标归零：
    // 弹簧停 ticker 之后不会再发通知，光靠低通自己衰减会卡在一个很小的残留值上
    // （镜片于是永远比原尺寸扁一点点，看着像"没弹回去"）。
    final bool atRest = _x.velocity == 0 && _y.velocity == 0;
    final double goal = atRest ? 0 : _jellySquash * math.min(1, drive);
    // 两根跟手弹簧一停，就没有任何东西再触发本函数（ticker 停了不发通知），
    // 所以这里得自己把余下的形变收回去。
    if (atRest && _jelly.value.abs() > 1e-4) {
      _jelly.springTo(0, _jellySpring);
      return;
    }

    if (goal != _jelly.target) {
      _jelly.springTo(goal, _jellySpring);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Size screen = MediaQuery.sizeOf(context);
    return ValueListenableBuilder<MagnifierInfo>(
      valueListenable: widget.magnifierInfo,
      builder: (BuildContext context, MagnifierInfo info, Widget? child) {
        final Rect? target = OhosTextMagnifier.lensRectFor(info, screen);
        if (target == null) {
          // 参考点（光标）离开文本控件：原生直接收起镜片，这里退化成空 widget。
          _seeded = false;
          return const SizedBox.shrink();
        }
        if (!_seeded) {
          // 首次出现：直接落在目标位置（build 期间不能通知监听者，故用 seed）。
          _seeded = true;
          _x.seed(target.center.dx);
          _y.seed(target.center.dy);
          _jelly.seed(0);
        }
        return AnimatedBuilder(
          animation: _motion,
          builder: (BuildContext context, Widget? child) =>
              _buildLens(context, info, target, screen),
        );
      },
    );
  }

  Widget _buildLens(BuildContext context, MagnifierInfo info, Rect target, Size screen) {
    // 描边颜色亮暗统一用**亮色那档**（白 50%）。
    //
    // 原生在暗色下把它提到白 80%（`magnifierBorderOpacityDark`），因为深色背景上
    // 50% 的白圈几乎看不见；但本包的镜片底是同样的半透明玻璃，暗色下提高不透明度
    // 反而让那圈白边变成一条抢眼的实线。产品要求两个模式看起来一致，故固定取
    // [OhosSelectionTheme.magnifierBorderOpacityLight]。
    final Color borderColor = Color.fromRGBO(
      255,
      255,
      255,
      OhosSelectionTheme.magnifierBorderOpacityLight,
    );
    // 原生的轮廓宽是**物理像素**（3px，没有做 vp 换算），换算成逻辑像素才能对上，
    // 否则 3x 屏上会粗 3 倍。
    final double borderWidth =
        OhosSelectionTheme.magnifierBorderWidthPx / MediaQuery.devicePixelRatioOf(context);

    // 果冻：只压扁高度，宽度保持目标宽 —— 上下左右四个方向的走位观感一致。
    // 胶囊圆角仍取高度一半，压扁后依旧是正的胶囊。
    final double squash = _jelly.value.clamp(0.0, 0.4);
    final double width = target.width;
    final double height = math.max(1, target.height * (1 - squash));
    final Rect lens = _clampToScreen(
      Rect.fromCenter(center: Offset(_x.value, _y.value), width: width, height: height),
      screen,
    );
    // `RawMagnifier` 的 `focalPointOffset` 语义是「内容点 − 镜片中心」；取样点仍是
    // 手指所在列 × 光标所在行，与镜片被弹簧拖到哪里无关。
    final Offset focalPoint = OhosTextMagnifier.samplePointOf(info) - lens.center;
    final double radius = lens.height / 2;

    return Positioned(
      left: lens.left,
      top: lens.top,
      // 镜片只是视觉，绝不能抢走正在拖手柄的那根手指的命中测试。
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: OhosSelectionTheme.magnifierFadeDuration,
          // 原生是 `Curves::FRICTION`（快速起步后收尾），decelerate 最接近。
          curve: Curves.decelerate,
          builder: (BuildContext context, double opacity, Widget? child) {
            final Widget border = Opacity(
              opacity: opacity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.all(Radius.circular(radius)),
                  border: Border.all(color: borderColor, width: borderWidth),
                ),
              ),
            );

            final ui.FragmentShader? shader = _shader;
            // shader 未就绪（首次加载 / 后端不支持）：先用 RawMagnifier 的纯放大，
            // 避免镜片闪一下空白。
            final Widget body = shader == null
                ? RawMagnifier(
                    size: lens.size,
                    magnificationScale: OhosSelectionTheme.magnifierScale,
                    focalPointOffset: focalPoint,
                    clipBehavior: Clip.hardEdge,
                    decoration: _lensDecoration(opacity, radius),
                    child: border,
                  )
                // 光学层：裁成胶囊后，一次 BackdropFilter 完成放大 + 折射 + 色散。
                // 描边作为它的 child 画在滤镜之上，保持清晰。
                //
                // [Align.topLeft] 是必须的：默认会居中，`_RenderLensOptics` 拿到的
                // `offset` 就不再是镜片左上角，放大矩阵的不动点会跟着偏。
                : Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox.fromSize(
                      size: lens.size,
                      child: ClipPath(
                        clipper: _LensClipper(radius),
                        child: _LensOptics(
                          lens: lens,
                          canvas: Offset.zero & screen,
                          focalPoint: focalPoint,
                          shader: shader,
                          child: border,
                        ),
                      ),
                    ),
                  );

            // 投影：光学层自己往外画不了东西（裁剪在它外面），所以阴影单独铺一层
            // 垫在底下，形状与镜片完全一致。参数照工具栏那套（见 [_shadows]）。
            return Stack(
              children: <Widget>[
                Positioned.fromRect(
                  rect: Rect.fromLTWH(0, 0, lens.width, lens.height),
                  child: Opacity(opacity: opacity, child: const _LensShadow()),
                ),
                body,
              ],
            );
          },
        ),
      ),
    );
  }

  MagnifierDecoration _lensDecoration(double opacity, double radius) {
    return MagnifierDecoration(
      opacity: opacity,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(radius))),
      shadows: const <BoxShadow>[
        BoxShadow(color: Color(0x1F000000), blurRadius: OhosSelectionTheme.magnifierShadowSize),
      ],
    );
  }

  /// 把镜片夹回屏幕内（果冻让它在贴边时会探出去几个像素）。
  static Rect _clampToScreen(Rect rect, Size screen) {
    double dx = 0;
    double dy = 0;
    if (screen.width >= rect.width) {
      if (rect.left < 0) {
        dx = -rect.left;
      } else if (rect.right > screen.width) {
        dx = screen.width - rect.right;
      }
    } else {
      dx = -rect.left;
    }
    if (screen.height >= rect.height) {
      if (rect.top < 0) {
        dy = -rect.top;
      } else if (rect.bottom > screen.height) {
        dy = screen.height - rect.bottom;
      }
    } else {
      dy = -rect.top;
    }
    return dx == 0 && dy == 0 ? rect : rect.shift(Offset(dx, dy));
  }
}

/// 鸿蒙放大镜的 [TextMagnifierConfiguration]。
///
/// `shouldDisplayHandlesInMagnifier: true` —— 这个字段在
/// `SelectionOverlay.showMagnifier`（`widgets/text_selection.dart:1201-1205`）里只决定
/// overlay 的插入位置：传 true 时 `below: null`，镜片插在手柄 overlay **之上**，
/// 于是镜片盖住手柄（此前是 false，镜片被手柄球压住一角）。
///
/// 代价：手柄 overlay 进了 `BackdropFilter` 的取样范围。但镜片中心在参考点上方
/// [OhosSelectionTheme.magnifierVerticalOffset]（70vp），镜片下沿离参考点仍有 34vp，
/// 而止手柄/折叠光标的球挂在行下方，起手柄的球在行上方、热区边缘 —— 正常拖动时球
/// 只是偶尔擦到镜片底边，不会在镜片里出现一颗放大的球。真的要彻底排掉只能改 SDK
/// （让镜片的 BackdropFilter 跳过手柄 overlay 层）。
final TextMagnifierConfiguration ohosTextMagnifierConfiguration = TextMagnifierConfiguration(
  shouldDisplayHandlesInMagnifier: true,
  magnifierBuilder:
      (
        BuildContext context,
        MagnifierController controller,
        ValueNotifier<MagnifierInfo> magnifierInfo,
      ) {
        // 这个配置可能被手动用到非鸿蒙平台，那里保持"没有放大镜"。
        if (!isOhosPlatform) {
          return null;
        }
        return OhosTextMagnifier(magnifierInfo: magnifierInfo);
      },
);

/// 把 SDK 的默认放大镜换成鸿蒙镜片，`runApp` 之前调一次即可。
///
/// 改的是 `TextMagnifier.adaptiveMagnifierConfiguration` 这个**可变静态字段**
/// （`material/magnifier.dart:39`）：`SelectableText.magnifierConfiguration` 为 null 时
/// SDK 用 `?? TextMagnifier.adaptiveMagnifierConfiguration`，`TextField` 同理，所以
/// 换成鸿蒙配置后所有输入类控件自动生效，不需要逐个调用点传参。
///
/// 非鸿蒙平台直接返回，不改动任何全局状态。
void installOhosTextMagnifier() {
  if (!isOhosPlatform) {
    return;
  }
  TextMagnifier.adaptiveMagnifierConfiguration = ohosTextMagnifierConfiguration;
}
