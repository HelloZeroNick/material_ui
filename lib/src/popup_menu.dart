// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/// @docImport 'menu_anchor.dart';
/// @docImport 'text_button.dart';
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'button_style.dart';
import 'color_scheme.dart';
import 'colors.dart';
import 'constants.dart';
import 'debug.dart';
import 'divider.dart';
import 'icon_button.dart';
import 'icons.dart';
import 'ink_well.dart';
import 'list_tile.dart';
import 'list_tile_theme.dart';
import 'material.dart';
import 'material_localizations.dart';
import 'popup_menu_theme.dart';
import 'shadows.dart';
import 'spring_curve.dart';
import 'text_theme.dart';
import 'theme.dart';
import 'tooltip.dart';

part 'generated/popup_menu_defaults_m3.g.dart';

// Examples can assume:
// enum Commands { heroAndScholar, hurricaneCame }
// late bool _heroAndScholar;
// late dynamic _selection;
// late BuildContext context;
// void setState(VoidCallback fn) { }
// enum Menu { itemOne, itemTwo, itemThree, itemFour }

const Duration _kMenuDuration = Duration(milliseconds: 300);
const double _kMenuCloseIntervalEnd = 2.0 / 3.0;
const double _kMenuDividerHeight = 16.0;
const double _kMenuMaxWidth = 5.0 * _kMenuWidthStep;
const double _kMenuMinWidth = 2.0 * _kMenuWidthStep;
const double _kMenuWidthStep = 56.0;
const double _kMenuScreenPadding = 8.0;

// Locks the popup menu to one look on OpenHarmony, ignoring both the ambient
// PopupMenuTheme and the arguments passed to showMenu/PopupMenuButton.
//
// The lock steps aside when the app asks for a background that is neither fully
// opaque nor one of the theme's own surface colors: that means the app wants a
// menu of its own (the player's translucent quality menu, for instance).
const bool _kLockPopupMenuStyle = true;
const double _kMenuLockedRadius = 16.0;
const double _kMenuLockedElevation = 3.0;
// The menu's own padding: the reference insets the menu vertically only, so the
// items reach the card's side edges.
const double _kMenuLockedMenuVerticalPadding = 4.0;
// Each item is a rounded button with a small gap around it, much smaller than
// the menu's own padding so the items still read as one group.
const EdgeInsets _kMenuLockedItemOuterPadding = EdgeInsets.symmetric(
  horizontal: 4.0,
  vertical: 2.0,
);
const double _kMenuLockedItemRadius = 12.0;
const double _kMenuLockedItemPadding = 12.0;
const double _kMenuLockedFontSize = 14.0;
const double _kMenuLockedIconSize = 20.0;

/// Whether [color] is one of the theme's own surface colors, i.e. a color the
/// app could have got from the theme rather than one it invented.
bool _isThemeSurfaceColor(Color color, ThemeData theme) {
  final ColorScheme colors = theme.colorScheme;
  return <Color>{
    colors.surface,
    colors.surfaceDim,
    colors.surfaceBright,
    colors.surfaceContainerLowest,
    colors.surfaceContainerLow,
    colors.surfaceContainer,
    colors.surfaceContainerHigh,
    colors.surfaceContainerHighest,
    colors.surfaceVariant,
    colors.background,
    colors.primaryContainer,
    colors.secondaryContainer,
    colors.tertiaryContainer,
    colors.inverseSurface,
    theme.cardColor,
    theme.canvasColor,
    theme.scaffoldBackgroundColor,
  }.contains(color);
}

/// Whether the app asked for a background the locked style should leave alone.
///
/// A fully opaque color that the theme itself provides is not a customization:
/// the menu stays locked. Anything else - a translucent color, or a color that
/// is not one of the theme's surfaces - hands the menu back to the app.
bool _customizedMenuColor(Color? color, ThemeData theme) {
  if (color == null) {
    return false;
  }
  return color.a != 1.0 || !_isThemeSurfaceColor(color, theme);
}

/// The label style every popup menu item uses on OpenHarmony, regardless of the
/// app's theme: `labelLarge`, medium weight, 0.1 letter spacing.
TextStyle _lockedMenuItemStyle(ThemeData theme, Set<WidgetState> states) {
  final ColorScheme colors = theme.colorScheme;
  final TextStyle style = (theme.textTheme.labelLarge ?? const TextStyle()).copyWith(
    fontSize: _kMenuLockedFontSize,
    letterSpacing: 0.1,
    fontWeight: FontWeight.w500,
  );
  if (states.contains(WidgetState.disabled)) {
    return style.apply(color: colors.onSurface.withValues(alpha: 0.38));
  }
  if (states.contains(WidgetState.selected)) {
    return style.apply(color: colors.onSecondaryContainer);
  }
  return style.apply(color: colors.onSurface);
}

// The morphing menu card. It appears already half grown instead of as a point,
// which reads as a menu blooming out of its anchor rather than a zoom from
// nothing.
const double _kMenuStartScale = 0.5;
const double _kMenuPlatterHeight = 48.0;
const double _kMenuPlatterRadius = _kMenuPlatterHeight / 2;

// FlClash's own popup menu plays its morph over [_kMenuReferenceDuration]; this
// route is shorter, so the springs are scaled along with it. Scaling the play
// window *and* the spring duration keeps the bounce of the reference instead of
// cutting the spring off before it ever overshoots.
const Duration _kMenuReferenceDuration = Duration(milliseconds: 750);

final double _kMenuTimeScale =
    _secondsOf(_kMenuDuration) / _secondsOf(_kMenuReferenceDuration);

/// Builds a [SpringCurve] for [duration] and [bounce], scaled to
/// [_kMenuDuration], optionally mirrored for the reverse (closing) animation.
Curve _menuSpring({required Duration duration, double bounce = 0.0, bool reverse = false}) {
  final Duration scaled = Duration(
    microseconds: (duration.inMicroseconds * _kMenuTimeScale).round(),
  );
  final SpringCurve curve = SpringCurve(
    SpringDescription.withDurationAndBounce(duration: scaled, bounce: bounce),
    seconds: _secondsOf(scaled),
  );
  return reverse ? curve.flipped : curve;
}

final Curve _kMenuGrowSpring = _menuSpring(
  duration: const Duration(milliseconds: 500),
  bounce: 0.3,
);

final Curve _kMenuShrinkSpring = _menuSpring(
  duration: const Duration(milliseconds: 340),
  reverse: true,
);

double _secondsOf(Duration duration) =>
    duration.inMicroseconds / Duration.microsecondsPerSecond;

/// A base class for entries in a Material Design popup menu.
///
/// The popup menu widget uses this interface to interact with the menu items.
/// To show a popup menu, use the [showMenu] function. To create a button that
/// shows a popup menu, consider using [PopupMenuButton].
///
/// The type `T` is the type of the value(s) the entry represents. All the
/// entries in a given menu must represent values with consistent types.
///
/// A [PopupMenuEntry] may represent multiple values, for example a row with
/// several icons, or a single entry, for example a menu item with an icon (see
/// [PopupMenuItem]), or no value at all (for example, [PopupMenuDivider]).
///
/// See also:
///
///  * [PopupMenuItem], a popup menu entry for a single value.
///  * [PopupMenuDivider], a popup menu entry that is just a horizontal line.
///  * [CheckedPopupMenuItem], a popup menu item with a checkmark.
///  * [showMenu], a method to dynamically show a popup menu at a given location.
///  * [PopupMenuButton], an [IconButton] that automatically shows a menu when
///    it is tapped.
abstract class PopupMenuEntry<T> extends StatefulWidget {
  /// Abstract const constructor. This constructor enables subclasses to provide
  /// const constructors so that they can be used in const expressions.
  const PopupMenuEntry({super.key});

  /// The amount of vertical space occupied by this entry.
  ///
  /// This value is used at the time the [showMenu] method is called, if the
  /// `initialValue` argument is provided, to determine the position of this
  /// entry when aligning the selected entry over the given `position`. It is
  /// otherwise ignored.
  double get height;

  /// Whether this entry represents a particular value.
  ///
  /// This method is used by [showMenu], when it is called, to align the entry
  /// representing the `initialValue`, if any, to the given `position`, and then
  /// later is called on each entry to determine if it should be highlighted (if
  /// the method returns true, the entry will have its background color set to
  /// the ambient [ThemeData.highlightColor]). If `initialValue` is null, then
  /// this method is not called.
  ///
  /// If the [PopupMenuEntry] represents a single value, this should return true
  /// if the argument matches that value. If it represents multiple values, it
  /// should return true if the argument matches any of them.
  bool represents(T? value);
}

/// A horizontal divider in a Material Design popup menu.
///
/// This widget adapts the [Divider] for use in popup menus.
///
/// See also:
///
///  * [PopupMenuItem], for the kinds of items that this widget divides.
///  * [showMenu], a method to dynamically show a popup menu at a given location.
///  * [PopupMenuButton], an [IconButton] that automatically shows a menu when
///    it is tapped.
class PopupMenuDivider extends PopupMenuEntry<Never> {
  /// Creates a horizontal divider for a popup menu.
  ///
  /// By default, the divider has a height of 16 logical pixels.
  const PopupMenuDivider({
    super.key,
    this.height = _kMenuDividerHeight,
    this.thickness,
    this.indent,
    this.endIndent,
    this.radius,
    this.color,
  });

  /// The height of the divider entry.
  ///
  /// Defaults to 16 pixels.
  @override
  final double height;

  /// The thickness of the line drawn within the [PopupMenuDivider].
  ///
  /// {@macro material_ui.Divider.thickness}
  final double? thickness;

  /// The amount of empty space to the leading edge of the [PopupMenuDivider].
  ///
  /// {@macro material_ui.Divider.indent}
  final double? indent;

  /// The amount of empty space to the trailing edge of the [PopupMenuDivider].
  ///
  /// {@macro material_ui.Divider.endIndent}
  final double? endIndent;

  /// The amount of radius for the border of the [PopupMenuDivider].
  ///
  /// {@macro material_ui.Divider.radius}
  final BorderRadiusGeometry? radius;

  /// {@macro material_ui.Divider.color}
  ///
  /// <callout-box>
  ///
  // TODO(framework): Add unit tests to this code snippet.
  // https://github.com/flutter/flutter/issues/188530
  ///
  /// ```dart
  /// const PopupMenuDivider(
  ///   color: Colors.deepOrange,
  /// )
  /// ```
  ///
  /// </callout-box>
  final Color? color;

  @override
  bool represents(void value) => false;

  @override
  State<PopupMenuDivider> createState() => _PopupMenuDividerState();
}

class _PopupMenuDividerState extends State<PopupMenuDivider> {
  @override
  Widget build(BuildContext context) {
    return Divider(
      height: widget.height,
      thickness: widget.thickness,
      indent: widget.indent,
      color: widget.color,
      endIndent: widget.endIndent,
      radius: widget.radius,
    );
  }
}

// This widget only exists to enable _PopupMenuRoute to save the sizes of
// each menu item. The sizes are used by _PopupMenuRouteLayout to compute the
// y coordinate of the menu's origin so that the center of selected menu
// item lines up with the center of its PopupMenuButton.
class _MenuItem extends SingleChildRenderObjectWidget {
  const _MenuItem({required this.onLayout, required super.child});

  final ValueChanged<Size> onLayout;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderMenuItem(onLayout);
  }

  @override
  void updateRenderObject(BuildContext context, covariant _RenderMenuItem renderObject) {
    renderObject.onLayout = onLayout;
  }
}

class _RenderMenuItem extends RenderShiftedBox {
  _RenderMenuItem(this.onLayout, [RenderBox? child]) : super(child);

  ValueChanged<Size> onLayout;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    return child?.getDryLayout(constraints) ?? Size.zero;
  }

  @override
  double? computeDryBaseline(covariant BoxConstraints constraints, TextBaseline baseline) {
    return child?.getDryBaseline(constraints, baseline);
  }

  @override
  void performLayout() {
    if (child == null) {
      size = Size.zero;
    } else {
      child!.layout(constraints, parentUsesSize: true);
      size = constraints.constrain(child!.size);
      final childParentData = child!.parentData! as BoxParentData;
      childParentData.offset = Offset.zero;
    }
    onLayout(size);
  }
}

/// An item in a Material Design popup menu.
///
/// To show a popup menu, use the [showMenu] function. To create a button that
/// shows a popup menu, consider using [PopupMenuButton].
///
/// To show a checkmark next to a popup menu item, consider using
/// [CheckedPopupMenuItem].
///
/// Typically the [child] of a [PopupMenuItem] is a [Text] widget. More
/// elaborate menus with icons can use a [ListTile]. By default, a
/// [PopupMenuItem] is [kMinInteractiveDimension] pixels high. If you use a widget
/// with a different height, it must be specified in the [height] property.
///
/// <callout-box>
///
// TODO(framework): Add unit tests to this code snippet.
// https://github.com/flutter/flutter/issues/188530
///
/// Here, a [Text] widget is used with a popup menu item. The `Menu` type
/// is an enum, not shown here.
///
/// ```dart
/// const PopupMenuItem<Menu>(
///   value: Menu.itemOne,
///   child: Text('Item 1'),
/// )
/// ```
///
/// </callout-box>
///
/// See the example at [PopupMenuButton] for how this example could be used in a
/// complete menu, and see the example at [CheckedPopupMenuItem] for one way to
/// keep the text of [PopupMenuItem]s that use [Text] widgets in their [child]
/// slot aligned with the text of [CheckedPopupMenuItem]s or of [PopupMenuItem]
/// that use a [ListTile] in their [child] slot.
///
/// See also:
///
///  * [PopupMenuDivider], which can be used to divide items from each other.
///  * [CheckedPopupMenuItem], a variant of [PopupMenuItem] with a checkmark.
///  * [showMenu], a method to dynamically show a popup menu at a given location.
///  * [PopupMenuButton], an [IconButton] that automatically shows a menu when
///    it is tapped.
class PopupMenuItem<T> extends PopupMenuEntry<T> {
  /// Creates an item for a popup menu.
  ///
  /// By default, the item is [enabled].
  const PopupMenuItem({
    super.key,
    this.value,
    this.onTap,
    this.enabled = true,
    this.height = kMinInteractiveDimension,
    this.padding,
    this.textStyle,
    this.labelTextStyle,
    this.mouseCursor,
    required this.child,
  });

  /// The value that will be returned by [showMenu] if this entry is selected.
  final T? value;

  /// Called when the menu item is tapped.
  final VoidCallback? onTap;

  /// Whether the user is permitted to select this item.
  ///
  /// Defaults to true. If this is false, then the item will not react to
  /// touches.
  final bool enabled;

  /// The minimum height of the menu item.
  ///
  /// Defaults to [kMinInteractiveDimension] pixels.
  @override
  final double height;

  /// The padding of the menu item.
  ///
  /// The [height] property may interact with the applied padding. For example,
  /// If a [height] greater than the height of the sum of the padding and [child]
  /// is provided, then the padding's effect will not be visible.
  ///
  /// If this is null and [ThemeData.useMaterial3] is true, the horizontal padding
  /// defaults to 12.0 on both sides.
  ///
  /// If this is null and [ThemeData.useMaterial3] is false, the horizontal padding
  /// defaults to 16.0 on both sides.
  final EdgeInsets? padding;

  /// The text style of the popup menu item.
  ///
  /// If this property is null, then [PopupMenuThemeData.textStyle] is used.
  /// If [PopupMenuThemeData.textStyle] is also null, then [TextTheme.titleMedium]
  /// of [ThemeData.textTheme] is used.
  final TextStyle? textStyle;

  /// The label style of the popup menu item.
  ///
  /// When [ThemeData.useMaterial3] is true, this styles the text of the popup menu item.
  ///
  /// If this property is null, then [PopupMenuThemeData.labelTextStyle] is used.
  /// If [PopupMenuThemeData.labelTextStyle] is also null, then [TextTheme.labelLarge]
  /// is used with the [ColorScheme.onSurface] color when popup menu item is enabled and
  /// the [ColorScheme.onSurface] color with 0.38 opacity when the popup menu item is disabled.
  final WidgetStateProperty<TextStyle?>? labelTextStyle;

  /// {@template material_ui.popupmenu.mouseCursor}
  /// The cursor for a mouse pointer when it enters or is hovering over the
  /// widget.
  ///
  /// If [mouseCursor] is a [WidgetStateMouseCursor],
  /// [WidgetStateProperty.resolve] is used for the following [WidgetState]s:
  ///
  ///  * [WidgetState.hovered].
  ///  * [WidgetState.focused].
  ///  * [WidgetState.disabled].
  /// {@endtemplate}
  ///
  /// If null, then the value of [PopupMenuThemeData.mouseCursor] is used. If
  /// that is also null, then [WidgetStateMouseCursor.adaptiveClickable] is used.
  final MouseCursor? mouseCursor;

  /// The widget below this widget in the tree.
  ///
  /// Typically a single-line [ListTile] (for menus with icons) or a [Text]. An
  /// appropriate [DefaultTextStyle] is put in scope for the child. In either
  /// case, the text should be short enough that it won't wrap.
  final Widget? child;

  @override
  bool represents(T? value) => value == this.value;

  @override
  PopupMenuItemState<T, PopupMenuItem<T>> createState() =>
      PopupMenuItemState<T, PopupMenuItem<T>>();
}

/// Publishes the menu's lock decision to its items, so an item and the card it
/// sits in can never disagree about which style is in effect.
class _PopupMenuLockScope extends InheritedWidget {
  const _PopupMenuLockScope({required this.locked, required super.child});

  final bool locked;

  static bool isLocked(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PopupMenuLockScope>()?.locked ?? false;

  @override
  bool updateShouldNotify(_PopupMenuLockScope oldWidget) => locked != oldWidget.locked;
}

/// Marks the item of a locked menu that is the selected one, so that item can
/// paint its own selected surface.
class _LockedSelectedItem extends InheritedWidget {
  const _LockedSelectedItem({required super.child});

  @override
  bool updateShouldNotify(_LockedSelectedItem oldWidget) => false;
}

/// The [State] for [PopupMenuItem] subclasses.
///
/// By default this implements the basic styling and layout of Material Design
/// popup menu items.
///
/// The [buildChild] method can be overridden to adjust exactly what gets placed
/// in the menu. By default it returns [PopupMenuItem.child].
///
/// The [handleTap] method can be overridden to adjust exactly what happens when
/// the item is tapped. By default, it uses [Navigator.pop] to return the
/// [PopupMenuItem.value] from the menu route.
///
/// This class takes two type arguments. The second, `W`, is the exact type of
/// the [Widget] that is using this [State]. It must be a subclass of
/// [PopupMenuItem]. The first, `T`, must match the type argument of that widget
/// class, and is the type of values returned from this menu.
class PopupMenuItemState<T, W extends PopupMenuItem<T>> extends State<W> {
  /// Whether this item is the selected one of a locked menu.
  bool _lockedSelectionOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LockedSelectedItem>() != null;

  /// The menu item contents.
  ///
  /// Used by the [build] method.
  ///
  /// By default, this returns [PopupMenuItem.child]. Override this to put
  /// something else in the menu entry.
  @protected
  Widget? buildChild() => widget.child;

  /// The handler for when the user selects the menu item.
  ///
  /// Used by the [InkWell] inserted by the [build] method.
  ///
  /// By default, uses [Navigator.pop] to return the [PopupMenuItem.value] from
  /// the menu route.
  @protected
  void handleTap() {
    // Need to pop the navigator first in case onTap may push new route onto navigator.
    Navigator.pop<T>(context, widget.value);

    widget.onTap?.call();
  }

  @protected
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final PopupMenuThemeData popupMenuTheme = PopupMenuTheme.of(context);
    final PopupMenuThemeData defaults = theme.useMaterial3
        ? _PopupMenuDefaultsM3(context)
        : _PopupMenuDefaultsM2(context);
    final bool locked = _PopupMenuLockScope.isLocked(context);
    final bool selected = locked && _lockedSelectionOf(context);
    final states = <WidgetState>{
      if (!widget.enabled) WidgetState.disabled,
      if (selected) WidgetState.selected,
    };

    TextStyle style = locked
        ? _lockedMenuItemStyle(theme, states)
        : theme.useMaterial3
        ? (widget.labelTextStyle?.resolve(states) ??
              popupMenuTheme.labelTextStyle?.resolve(states)! ??
              defaults.labelTextStyle!.resolve(states)!)
        : (widget.textStyle ?? popupMenuTheme.textStyle ?? defaults.textStyle!);

    if (!widget.enabled && !theme.useMaterial3) {
      style = style.copyWith(color: theme.disabledColor);
    }
    final EdgeInsetsGeometry padding = locked
        ? const EdgeInsets.symmetric(horizontal: _kMenuLockedItemPadding)
        : widget.padding ??
              (theme.useMaterial3
                  ? _PopupMenuDefaultsM3.menuItemPadding
                  : _PopupMenuDefaultsM2.menuItemPadding);

    Widget item = AnimatedDefaultTextStyle(
      style: style,
      duration: kThemeChangeDuration,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: widget.height),
        child: Padding(
          padding: padding,
          child: Align(alignment: AlignmentDirectional.centerStart, child: buildChild()),
        ),
      ),
    );

    if (!widget.enabled) {
      final isDark = theme.brightness == Brightness.dark;
      item = IconTheme.merge(
        data: IconThemeData(opacity: isDark ? 0.5 : 0.38),
        child: item,
      );
    }

    if (locked) {
      // Each item is its own rounded button, inset from the menu's edge by a
      // small margin so the items read as a group inside the card. The selected
      // one is filled with secondaryContainer, the way the reference does it.
      const BorderRadius radius = BorderRadius.all(Radius.circular(_kMenuLockedItemRadius));
      return MergeSemantics(
        child: buildSemantics(
          child: Padding(
            padding: _kMenuLockedItemOuterPadding,
            child: Material(
              color: selected ? theme.colorScheme.secondaryContainer : Colors.transparent,
              borderRadius: radius,
              child: InkWell(
                onTap: widget.enabled ? handleTap : null,
                canRequestFocus: widget.enabled,
                borderRadius: radius,
                mouseCursor: _EffectiveMouseCursor(widget.mouseCursor, popupMenuTheme.mouseCursor),
                child: ListTileTheme.merge(
                  contentPadding: EdgeInsets.zero,
                  titleTextStyle: style,
                  iconColor: selected
                      ? theme.colorScheme.onSecondaryContainer
                      : theme.colorScheme.outline,
                  child: item,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return MergeSemantics(
      child: buildSemantics(
        child: InkWell(
          onTap: widget.enabled ? handleTap : null,
          canRequestFocus: widget.enabled,
          mouseCursor: _EffectiveMouseCursor(widget.mouseCursor, popupMenuTheme.mouseCursor),
          child: ListTileTheme.merge(
            contentPadding: EdgeInsets.zero,
            titleTextStyle: style,
            child: item,
          ),
        ),
      ),
    );
  }

  /// Builds the semantic wrapper for the popup menu item.
  ///
  /// This method creates the [Semantics] widget that provides accessibility
  /// information for the menu item. By default, it sets the semantic role to
  /// [SemanticsRole.menuItem] and includes the enabled state and button flag.
  ///
  /// Subclasses can override this method to customize the semantic properties.
  /// For example, [CheckedPopupMenuItem] overrides this to use
  /// [SemanticsRole.menuItemCheckbox] and include checked state information.
  @protected
  Widget buildSemantics({required Widget child}) {
    return Semantics(
      role: SemanticsRole.menuItem,
      enabled: widget.enabled,
      button: true,
      child: child,
    );
  }
}

/// An item with a checkmark in a Material Design popup menu.
///
/// To show a popup menu, use the [showMenu] function. To create a button that
/// shows a popup menu, consider using [PopupMenuButton].
///
/// A [CheckedPopupMenuItem] is kMinInteractiveDimension pixels high, which
/// matches the default minimum height of a [PopupMenuItem]. The horizontal
/// layout uses [ListTile]; the checkmark is an [Icons.done] icon, shown in the
/// [ListTile.leading] position.
///
/// <callout-box>
///
// TODO(framework): Add unit tests to this code snippet.
// https://github.com/flutter/flutter/issues/188530
///
/// Suppose a `Commands` enum exists that lists the possible commands from a
/// particular popup menu, including `Commands.heroAndScholar` and
/// `Commands.hurricaneCame`, and further suppose that there is a
/// `_heroAndScholar` member field which is a boolean. The example below shows a
/// menu with one menu item with a checkmark that can toggle the boolean, and
/// one menu item without a checkmark for selecting the second option. (It also
/// shows a divider placed between the two menu items.)
///
/// ```dart
/// PopupMenuButton<Commands>(
///   onSelected: (Commands result) {
///     switch (result) {
///       case Commands.heroAndScholar:
///         setState(() { _heroAndScholar = !_heroAndScholar; });
///       case Commands.hurricaneCame:
///         // ...handle hurricane option
///         break;
///       // ...other items handled here
///     }
///   },
///   itemBuilder: (BuildContext context) => <PopupMenuEntry<Commands>>[
///     CheckedPopupMenuItem<Commands>(
///       checked: _heroAndScholar,
///       value: Commands.heroAndScholar,
///       child: const Text('Hero and scholar'),
///     ),
///     const PopupMenuDivider(),
///     const PopupMenuItem<Commands>(
///       value: Commands.hurricaneCame,
///       child: ListTile(leading: Icon(null), title: Text('Bring hurricane')),
///     ),
///     // ...other items listed here
///   ],
/// )
/// ```
///
/// </callout-box>
///
/// In particular, observe how the second menu item uses a [ListTile] with a
/// blank [Icon] in the [ListTile.leading] position to get the same alignment as
/// the item with the checkmark.
///
/// See also:
///
///  * [PopupMenuItem], a popup menu entry for picking a command (as opposed to
///    toggling a value).
///  * [PopupMenuDivider], a popup menu entry that is just a horizontal line.
///  * [showMenu], a method to dynamically show a popup menu at a given location.
///  * [PopupMenuButton], an [IconButton] that automatically shows a menu when
///    it is tapped.
class CheckedPopupMenuItem<T> extends PopupMenuItem<T> {
  /// Creates a popup menu item with a checkmark.
  ///
  /// By default, the menu item is [enabled] but unchecked. To mark the item as
  /// checked, set [checked] to true.
  const CheckedPopupMenuItem({
    super.key,
    super.value,
    this.checked = false,
    super.enabled,
    super.padding,
    super.height,
    super.labelTextStyle,
    super.mouseCursor,
    super.child,
    super.onTap,
  });

  /// Whether to display a checkmark next to the menu item.
  ///
  /// Defaults to false.
  ///
  /// When true, an [Icons.done] checkmark is displayed.
  ///
  /// When this popup menu item is selected, the checkmark will fade in or out
  /// as appropriate to represent the implied new state.
  final bool checked;

  /// The widget below this widget in the tree.
  ///
  /// Typically a [Text]. An appropriate [DefaultTextStyle] is put in scope for
  /// the child. The text should be short enough that it won't wrap.
  ///
  /// This widget is placed in the [ListTile.title] slot of a [ListTile] whose
  /// [ListTile.leading] slot is an [Icons.done] icon.
  @override
  Widget? get child => super.child;

  @override
  PopupMenuItemState<T, CheckedPopupMenuItem<T>> createState() => _CheckedPopupMenuItemState<T>();
}

class _CheckedPopupMenuItemState<T> extends PopupMenuItemState<T, CheckedPopupMenuItem<T>>
    with SingleTickerProviderStateMixin {
  static const Duration _fadeDuration = Duration(milliseconds: 150);
  late AnimationController _controller;
  Animation<double> get _opacity => _controller.view;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(duration: _fadeDuration, vsync: this)
      ..value = widget.checked ? 1.0 : 0.0
      ..addListener(
        () => setState(() {
          /* animation changed */
        }),
      );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void handleTap() {
    // This fades the checkmark in or out when tapped.
    if (widget.checked) {
      _controller.reverse();
    } else {
      _controller.forward();
    }
    super.handleTap();
  }

  @override
  Widget buildSemantics({required Widget child}) {
    return Semantics(
      role: SemanticsRole.menuItemCheckbox,
      enabled: widget.enabled,
      checked: widget.checked,
      button: true,
      child: child,
    );
  }

  @override
  Widget buildChild() {
    final ThemeData theme = Theme.of(context);
    final PopupMenuThemeData popupMenuTheme = PopupMenuTheme.of(context);
    final PopupMenuThemeData defaults = theme.useMaterial3
        ? _PopupMenuDefaultsM3(context)
        : _PopupMenuDefaultsM2(context);
    final states = <WidgetState>{if (widget.checked) WidgetState.selected};
    final WidgetStateProperty<TextStyle?>? effectiveLabelTextStyle =
        widget.labelTextStyle ?? popupMenuTheme.labelTextStyle ?? defaults.labelTextStyle;
    return IgnorePointer(
      child: ListTileTheme.merge(
        contentPadding: EdgeInsets.zero,
        child: ListTile(
          enabled: widget.enabled,
          titleTextStyle: effectiveLabelTextStyle?.resolve(states),
          leading: FadeTransition(
            opacity: _opacity,
            child: Icon(_controller.isDismissed ? null : Icons.done),
          ),
          title: widget.child,
        ),
      ),
    );
  }
}

class _PopupMenu<T> extends StatefulWidget {
  const _PopupMenu({
    required this.itemKeys,
    required this.route,
    required this.semanticLabel,
    this.constraints,
    required this.clipBehavior,
  });

  final List<GlobalKey> itemKeys;
  final _PopupMenuRoute<T> route;
  final String? semanticLabel;
  final BoxConstraints? constraints;
  final Clip clipBehavior;

  @override
  State<_PopupMenu<T>> createState() => _PopupMenuState<T>();
}

class _PopupMenuState<T> extends State<_PopupMenu<T>> {
  CurvedAnimation? _grow;
  CurvedAnimation? _reveal;

  @override
  void initState() {
    super.initState();
    _createAnimations();
  }

  @override
  void didUpdateWidget(covariant _PopupMenu<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route.animation != widget.route.animation) {
      _disposeAnimations();
      _createAnimations();
    }
  }

  void _createAnimations() {
    final Animation<double> parent = widget.route.animation!;
    // An explicit AnimationStyle.curve takes over the growth: the route
    // animation has already applied that curve to its value.
    _grow = widget.route.popUpAnimationStyle?.curve == null &&
            widget.route.popUpAnimationStyle?.reverseCurve == null
        ? CurvedAnimation(
            parent: parent,
            curve: _kMenuGrowSpring,
            reverseCurve: _kMenuShrinkSpring,
          )
        : null;
    _reveal = CurvedAnimation(
      parent: parent,
      curve: const Interval(0.04, 0.45, curve: Curves.easeOutCubic),
      reverseCurve: const Interval(0.5, 1.0, curve: Curves.easeIn),
    );
  }

  void _disposeAnimations() {
    _grow?.dispose();
    _reveal?.dispose();
    _grow = null;
    _reveal = null;
  }

  @override
  void dispose() {
    _disposeAnimations();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    final ThemeData theme = Theme.of(context);
    final PopupMenuThemeData popupMenuTheme = PopupMenuTheme.of(context);
    final PopupMenuThemeData defaults = theme.useMaterial3
        ? _PopupMenuDefaultsM3(context)
        : _PopupMenuDefaultsM2(context);

    // On OpenHarmony the menu is locked to one look: the app's theme and the
    // per-call arguments are ignored, so every menu in every app matches. A
    // background the app invented (translucent, or not a theme surface) opts the
    // menu back out of the locked style.
    final bool locked =
        _kLockPopupMenuStyle &&
        defaultTargetPlatform == TargetPlatform.ohos &&
        !_customizedMenuColor(widget.route.color ?? popupMenuTheme.color, theme);
    final int selectedIndex = !locked || widget.route.initialValue == null
        ? -1
        : widget.route.items.indexWhere(
            (PopupMenuEntry<T> entry) => entry.represents(widget.route.initialValue),
          );

    for (var i = 0; i < widget.route.items.length; i += 1) {
      Widget item = widget.route.items[i];
      item = _PopupMenuLockScope(locked: locked, child: item);
      if (locked) {
        // The locked style paints the selected surface on the item itself, so
        // the item only needs to know that it is the selected one.
        if (i == selectedIndex) {
          item = _LockedSelectedItem(child: item);
        }
      } else if (widget.route.initialValue != null &&
          widget.route.items[i].represents(widget.route.initialValue)) {
        item = ColoredBox(color: Theme.of(context).highlightColor, child: item);
      }
      children.add(
        _MenuItem(
          onLayout: (Size size) {
            widget.route.itemSizes[i] = size;
          },
          // The key stays on the item itself, so scrolling the initial value
          // into view keeps working without a per-item fade to hang it on.
          child: KeyedSubtree(key: widget.itemKeys[i], child: item),
        ),
      );
    }

    final ColorScheme colors = theme.colorScheme;

    final ShapeBorder? shape = locked
        ? const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(_kMenuLockedRadius)),
          )
        : widget.route.shape ?? popupMenuTheme.shape ?? defaults.shape;
    // Passed through as-is, so an unthemed menu keeps inheriting Material's own
    // default surface.
    final Color? color = locked
        ? colors.surfaceContainerLow
        : widget.route.color ?? popupMenuTheme.color ?? defaults.color;
    // The color the morphing card is painted with while the animation runs.
    final Color fillColor =
        color ?? (theme.useMaterial3 ? theme.colorScheme.surfaceContainer : theme.cardColor);
    final double elevation = locked
        ? _kMenuLockedElevation
        : widget.route.elevation ?? popupMenuTheme.elevation ?? defaults.elevation!;
    final Color? shadowColor = locked
        ? colors.shadow
        : widget.route.shadowColor ?? popupMenuTheme.shadowColor ?? defaults.shadowColor;
    final Color? surfaceTintColor = locked
        ? Colors.transparent
        : widget.route.surfaceTintColor ??
              popupMenuTheme.surfaceTintColor ??
              defaults.surfaceTintColor;
    final EdgeInsetsGeometry? menuPadding = locked
        ? const EdgeInsets.symmetric(vertical: _kMenuLockedMenuVerticalPadding)
        : widget.route.menuPadding ?? popupMenuTheme.menuPadding ?? defaults.menuPadding;
    final Clip clipBehavior = locked ? Clip.antiAlias : widget.clipBehavior;
    final BorderRadius borderRadius = _menuBorderRadius(shape, Directionality.of(context));

    final Widget child = ConstrainedBox(
      constraints:
          widget.constraints ??
          const BoxConstraints(minWidth: _kMenuMinWidth, maxWidth: _kMenuMaxWidth),
      child: IntrinsicWidth(
        stepWidth: _kMenuWidthStep,
        child: Semantics(
          role: SemanticsRole.menu,
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: widget.semanticLabel,
          child: SingleChildScrollView(
            padding: menuPadding,
            child: locked
                // The locked style also pins the icon size.
                ? IconTheme.merge(
                    data: const IconThemeData(size: _kMenuLockedIconSize),
                    child: ListBody(children: children),
                  )
                : ListBody(children: children),
          ),
        ),
      ),
    );

    final Widget card = Material(
      shape: shape,
      color: color,
      clipBehavior: clipBehavior,
      type: MaterialType.card,
      elevation: elevation,
      shadowColor: shadowColor,
      surfaceTintColor: surfaceTintColor,
      child: child,
    );

    return AnimatedBuilder(
      animation: widget.route.animation!,
      builder: (BuildContext context, Widget? card) {
        final Animation<double> animation = widget.route.animation!;
        return _PopupMenuSurface(
          animation: animation,
          grow: _grow ?? animation,
          reveal: _reveal!.value.clamp(0.0, 1.0),
          closing: animation.status == AnimationStatus.reverse,
          color: fillColor,
          shadowColor: shadowColor,
          elevation: elevation,
          borderRadius: borderRadius,
          clipBehavior: clipBehavior,
          textDirection: Directionality.of(context),
          child: card,
        );
      },
      child: card,
    );
  }

  /// The corner radius the morphing platter settles at. It falls back to the
  /// radius [MaterialType.card] gives a menu that does not provide a shape.
  static BorderRadius _menuBorderRadius(ShapeBorder? shape, TextDirection directionality) {
    final BorderRadiusGeometry geometry = switch (shape) {
      RoundedRectangleBorder(:final BorderRadius borderRadius) => borderRadius,
      StadiumBorder() => const BorderRadius.all(Radius.circular(_kMenuWidthStep)),
      null => const BorderRadius.all(Radius.circular(2.0)),
      _ => BorderRadius.zero,
    };
    return geometry.resolve(directionality);
  }
}

/// The menu card while the route animation runs.
///
/// The card grows out of its top-end corner - where a popup menu's anchor is -
/// the way a HyperOS/iOS style menu leaves its button: the card's size is
/// driven by a spring, its corner radius settles from a capsule to the menu's
/// own radius, and its content fades in as it is revealed.
///
/// The spring mirrors FlClash's own popup menu, played over the shorter
/// duration of this route; closing plays the mirrored spring.
class _PopupMenuSurface extends SingleChildRenderObjectWidget {
  const _PopupMenuSurface({
    required this.animation,
    required this.grow,
    required this.reveal,
    required this.closing,
    required this.color,
    required this.shadowColor,
    required this.elevation,
    required this.borderRadius,
    required this.clipBehavior,
    required this.textDirection,
    super.child,
  });

  final Animation<double> animation;
  final Animation<double> grow;
  final double reveal;
  final bool closing;
  final Color color;
  final Color? shadowColor;
  final double elevation;
  final BorderRadius borderRadius;
  final Clip clipBehavior;
  final TextDirection textDirection;

  @override
  _RenderPopupMenuSurface createRenderObject(BuildContext context) {
    return _RenderPopupMenuSurface(
      animation: animation,
      grow: grow,
      reveal: reveal,
      closing: closing,
      color: color,
      shadowColor: shadowColor,
      elevation: elevation,
      borderRadius: borderRadius,
      clipBehavior: clipBehavior,
      textDirection: textDirection,
    );
  }

  @override
  void updateRenderObject(BuildContext context, _RenderPopupMenuSurface renderObject) {
    renderObject
      ..animation = animation
      ..grow = grow
      ..reveal = reveal
      ..closing = closing
      ..color = color
      ..shadowColor = shadowColor
      ..elevation = elevation
      ..borderRadius = borderRadius
      ..clipBehavior = clipBehavior
      ..textDirection = textDirection;
  }
}

/// Grows and paints the menu card.
///
/// The box is sized to the card's size at the current point of the animation,
/// so the route positions and grows the menu by its animated size, anchored at
/// its top-end corner. The child is always laid out at the settled size and is
/// scaled into the animated box while the animation runs; once the animation
/// is complete the child is painted untouched, so the settled menu is exactly
/// the widget tree that was built.
class _RenderPopupMenuSurface extends RenderProxyBox {
  _RenderPopupMenuSurface({
    required Animation<double> animation,
    required Animation<double> grow,
    required double reveal,
    required bool closing,
    required Color color,
    required Color? shadowColor,
    required double elevation,
    required BorderRadius borderRadius,
    required Clip clipBehavior,
    required TextDirection textDirection,
  }) : _textDirection = textDirection,
       _animation = animation,
       _grow = grow,
       _reveal = reveal,
       _closing = closing,
       _color = color,
       _shadowColor = shadowColor,
       _elevation = elevation,
       _borderRadius = borderRadius,
       _clipBehavior = clipBehavior;

  double _reveal;

  bool _closing;

  Color _color;

  Color? _shadowColor;

  double _elevation;

  BorderRadius _borderRadius;

  Clip _clipBehavior;

  TextDirection _textDirection;

  Animation<double> _animation;

  Animation<double> _grow;

  /// The size the card settles at, i.e. the size of the child.
  Size _settledSize = Size.zero;

  set animation(Animation<double> value) {
    if (value == _animation) {
      return;
    }
    if (attached) {
      _animation.removeListener(markNeedsLayout);
      value.addListener(markNeedsLayout);
    }
    _animation = value;
    markNeedsLayout();
  }

  set grow(Animation<double> value) {
    if (value == _grow) {
      return;
    }
    if (attached) {
      _grow.removeListener(markNeedsLayout);
      value.addListener(markNeedsLayout);
    }
    _grow = value;
    markNeedsLayout();
  }

  set reveal(double value) {
    if (value == _reveal) {
      return;
    }
    _reveal = value;
    markNeedsPaint();
  }

  set closing(bool value) {
    if (value == _closing) {
      return;
    }
    _closing = value;
    markNeedsLayout();
  }

  set color(Color value) {
    if (value == _color) {
      return;
    }
    _color = value;
    markNeedsPaint();
  }

  set shadowColor(Color? value) {
    if (value == _shadowColor) {
      return;
    }
    _shadowColor = value;
    markNeedsPaint();
  }

  set elevation(double value) {
    if (value == _elevation) {
      return;
    }
    _elevation = value;
    markNeedsPaint();
  }

  set borderRadius(BorderRadius value) {
    if (value == _borderRadius) {
      return;
    }
    _borderRadius = value;
    markNeedsPaint();
  }

  set clipBehavior(Clip value) {
    if (value == _clipBehavior) {
      return;
    }
    _clipBehavior = value;
    markNeedsPaint();
  }

  set textDirection(TextDirection value) {
    if (value == _textDirection) {
      return;
    }
    _textDirection = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addListener(markNeedsLayout);
    _grow.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _animation.removeListener(markNeedsLayout);
    _grow.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  /// How much of the settled card is present, from [_kMenuStartScale] to 1.
  ///
  /// The box is laid out at this size, so the route keeps positioning the menu
  /// by its animated size while it grows away from its anchor. The spring's
  /// overshoot is kept: the card grows slightly past its settled size and
  /// settles back, which is the bounce the reference menu has.
  double get _progress {
    final double t = _grow.value;
    return _kMenuStartScale + (1.0 - _kMenuStartScale) * (t < 0.0 ? 0.0 : t);
  }

  /// Whether the morph has settled and the child can be painted untouched.
  bool get _settled => _animation.isCompleted && !_closing;

  Size _sizeFor(Size settled) => Size(settled.width * _progress, settled.height * _progress);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final Size? childSize = child?.getDryLayout(constraints);
    if (childSize == null) {
      return constraints.smallest;
    }
    return constraints.constrain(_sizeFor(childSize));
  }

  @override
  void performLayout() {
    final RenderBox? child = this.child;
    if (child == null) {
      _settledSize = Size.zero;
      size = constraints.smallest;
      return;
    }
    child.layout(constraints, parentUsesSize: true);
    _settledSize = child.size;
    size = constraints.constrain(_sizeFor(child.size));
  }

  BorderRadius _radiusAt(double progress) {
    // Map the card's scale back onto 0..1 so the corner radius settles exactly
    // when the card does.
    final double t = ((progress - _kMenuStartScale) / (1.0 - _kMenuStartScale)).clamp(0.0, 1.0);
    Radius mix(Radius settled) =>
        Radius.circular(lerpDouble(settled.x, _kMenuPlatterRadius, 1 - t)!);
    return BorderRadius.only(
      topLeft: mix(_borderRadius.topLeft),
      topRight: mix(_borderRadius.topRight),
      bottomLeft: mix(_borderRadius.bottomLeft),
      bottomRight: mix(_borderRadius.bottomRight),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final RenderBox? child = this.child;
    if (child == null || size.isEmpty) {
      return;
    }
    if (_settled) {
      context.paintChild(child, offset);
      return;
    }

    final Rect rect = Offset.zero & size;
    final BorderRadius radiusAt = _radiusAt(_progress);
    final RRect rounded = RRect.fromRectAndCorners(
      rect,
      topLeft: radiusAt.topLeft,
      topRight: radiusAt.topRight,
      bottomLeft: radiusAt.bottomLeft,
      bottomRight: radiusAt.bottomRight,
    );

    final double alpha = _reveal.clamp(0.0, 1.0);
    final Path shape = Path()..addRRect(rounded.shift(offset));
    final Canvas canvas = context.canvas;

    // The shadow rides with the growing card, so the settled card does not pop
    // a hard shadow into view the moment its content becomes visible.
    if (_elevation > 0.0) {
      final Color base = _shadowColor ?? const Color(0xFF000000);
      final List<BoxShadow> shadows =
          kElevationToShadow[_elevation.round()] ?? kElevationToShadow[8]!;
      for (final BoxShadow shadow in shadows) {
        canvas.drawPath(
          shape.shift(shadow.offset),
          shadow.toPaint()..color = base.withValues(alpha: shadow.color.a * alpha),
        );
      }
    }

    canvas.drawPath(shape, Paint()..color = _color.withValues(alpha: _color.a * alpha));

    if (alpha <= 0.0) {
      return;
    }

    final Matrix4 transform = _contentTransform(rect);
    void paintContent(PaintingContext context, Offset offset) {
      context.pushOpacity(
        offset,
        Color.getAlphaFromOpacity(alpha),
        (context, offset) => context.pushTransform(
          needsCompositing,
          offset,
          transform,
          (context, offset) => context.paintChild(child, offset),
        ),
      );
    }

    if (_clipBehavior == Clip.none) {
      paintContent(context, offset);
      return;
    }
    context.pushClipPath(needsCompositing, offset, rect, Path()..addRRect(rounded), paintContent);
  }

  /// Keeps the content pinned to the card's top-end corner while the card
  /// grows, which is the corner the menu grows out of.
  Matrix4 _contentTransform(Rect rect) {
    final Size settled = _settledSize;
    if (settled.width <= 0.0 || settled.height <= 0.0) {
      return Matrix4.identity();
    }
    final double scale = math.min(rect.width / settled.width, rect.height / settled.height);
    final double dx = switch (_textDirection) {
      TextDirection.rtl => rect.left,
      TextDirection.ltr => rect.right - settled.width * scale,
    };
    return Matrix4.translationValues(dx, rect.top, 0)..scaleByDouble(scale, scale, 1, 1);
  }
}

// Positioning of the menu on the screen.
class _PopupMenuRouteLayout extends SingleChildLayoutDelegate {
  _PopupMenuRouteLayout(
    this.position,
    this.itemSizes,
    this.selectedItemIndex,
    this.textDirection,
    this.padding,
    this.avoidBounds,
  );

  // Rectangle of underlying button, relative to the overlay's dimensions.
  final RelativeRect position;

  // The sizes of each item are computed when the menu is laid out, and before
  // the route is laid out.
  List<Size?> itemSizes;

  // The index of the selected item, or null if PopupMenuButton.initialValue
  // was not specified.
  final int? selectedItemIndex;

  // Whether to prefer going to the left or to the right.
  final TextDirection textDirection;

  // The padding of unsafe area.
  EdgeInsets padding;

  // List of rectangles that we should avoid overlapping. Unusable screen area.
  final Set<Rect> avoidBounds;

  // We put the child wherever position specifies, so long as it will fit within
  // the specified parent size padded (inset) by 8. If necessary, we adjust the
  // child's position so that it fits.

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    // The menu can be at most the size of the overlay minus 8.0 pixels in each
    // direction.
    return BoxConstraints.loose(constraints.biggest)
        .deflate(const EdgeInsets.all(_kMenuScreenPadding) + padding);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final double y = position.top;

    // Find the ideal horizontal position.
    // size: The size of the overlay.
    // childSize: The size of the menu, when fully open, as determined by
    // getConstraintsForChild.
    double x;
    if (position.left > position.right) {
      // Menu button is closer to the right edge, so grow to the left, aligned to the right edge.
      x = size.width - position.right - childSize.width;
    } else if (position.left < position.right) {
      // Menu button is closer to the left edge, so grow to the right, aligned to the left edge.
      x = position.left;
    } else {
      // Menu button is equidistant from both edges, so grow in reading direction.
      x = switch (textDirection) {
        TextDirection.rtl => size.width - position.right - childSize.width,
        TextDirection.ltr => position.left,
      };
    }
    final wantedPosition = Offset(x, y);
    final Offset originCenter = position.toRect(Offset.zero & size).center;
    final Iterable<Rect> subScreens = DisplayFeatureSubScreen.subScreensInBounds(
      Offset.zero & size,
      avoidBounds,
    );
    final Rect subScreen = _closestScreen(subScreens, originCenter);
    return _fitInsideScreen(subScreen, childSize, wantedPosition);
  }

  Rect _closestScreen(Iterable<Rect> screens, Offset point) {
    Rect closest = screens.first;
    for (final screen in screens) {
      if ((screen.center - point).distance < (closest.center - point).distance) {
        closest = screen;
      }
    }
    return closest;
  }

  Offset _fitInsideScreen(Rect screen, Size childSize, Offset wantedPosition) {
    double x = wantedPosition.dx;
    double y = wantedPosition.dy;
    // Avoid going outside an area defined as the rectangle 8.0 pixels from the
    // edge of the screen in every direction.
    if (x < screen.left + _kMenuScreenPadding + padding.left) {
      x = screen.left + _kMenuScreenPadding + padding.left;
    } else if (x + childSize.width > screen.right - _kMenuScreenPadding - padding.right) {
      x = screen.right - childSize.width - _kMenuScreenPadding - padding.right;
    }
    if (y < screen.top + _kMenuScreenPadding + padding.top) {
      y = _kMenuScreenPadding + padding.top;
    } else if (y + childSize.height > screen.bottom - _kMenuScreenPadding - padding.bottom) {
      y = screen.bottom - childSize.height - _kMenuScreenPadding - padding.bottom;
    }

    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_PopupMenuRouteLayout oldDelegate) {
    // If called when the old and new itemSizes have been initialized then
    // we expect them to have the same length because there's no practical
    // way to change length of the items list once the menu has been shown.
    assert(itemSizes.length == oldDelegate.itemSizes.length);

    return position != oldDelegate.position ||
        selectedItemIndex != oldDelegate.selectedItemIndex ||
        textDirection != oldDelegate.textDirection ||
        !listEquals(itemSizes, oldDelegate.itemSizes) ||
        padding != oldDelegate.padding ||
        !setEquals(avoidBounds, oldDelegate.avoidBounds);
  }
}

class _PopupMenuRoute<T> extends PopupRoute<T> {
  _PopupMenuRoute({
    this.position,
    this.positionBuilder,
    required this.items,
    required this.itemKeys,
    this.initialValue,
    this.elevation,
    this.surfaceTintColor,
    this.shadowColor,
    required this.barrierLabel,
    this.semanticLabel,
    this.shape,
    this.menuPadding,
    this.color,
    required this.capturedThemes,
    this.constraints,
    required this.clipBehavior,
    super.settings,
    super.requestFocus,
    this.popUpAnimationStyle,
  }) : assert(
         (position != null) != (positionBuilder != null),
         'Either position or positionBuilder must be provided.',
       ),
       itemSizes = List<Size?>.filled(items.length, null),
       // Menus always cycle focus through their items irrespective of the
       // focus traversal edge behavior set in the Navigator.
       super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);

  final RelativeRect? position;
  final PopupMenuPositionBuilder? positionBuilder;
  final List<PopupMenuEntry<T>> items;
  final List<GlobalKey> itemKeys;
  final List<Size?> itemSizes;
  final T? initialValue;
  final double? elevation;
  final Color? surfaceTintColor;
  final Color? shadowColor;
  final String? semanticLabel;
  final ShapeBorder? shape;
  final EdgeInsetsGeometry? menuPadding;
  final Color? color;
  final CapturedThemes capturedThemes;
  final BoxConstraints? constraints;
  final Clip clipBehavior;
  final AnimationStyle? popUpAnimationStyle;

  CurvedAnimation? _animation;

  @override
  Animation<double> createAnimation() {
    if (popUpAnimationStyle != AnimationStyle.noAnimation) {
      return _animation ??= CurvedAnimation(
        parent: super.createAnimation(),
        curve: popUpAnimationStyle?.curve ?? Curves.linear,
        reverseCurve:
            popUpAnimationStyle?.reverseCurve ?? const Interval(0.0, _kMenuCloseIntervalEnd),
      );
    }
    return super.createAnimation();
  }

  void scrollTo(int selectedItemIndex) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (itemKeys[selectedItemIndex].currentContext != null) {
        Scrollable.ensureVisible(itemKeys[selectedItemIndex].currentContext!);
      }
    });
  }

  @override
  Duration get transitionDuration => popUpAnimationStyle?.duration ?? _kMenuDuration;

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor => null;

  @override
  final String barrierLabel;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    int? selectedItemIndex;
    if (initialValue != null) {
      for (var index = 0; selectedItemIndex == null && index < items.length; index += 1) {
        if (items[index].represents(initialValue)) {
          selectedItemIndex = index;
        }
      }
    }
    if (selectedItemIndex != null) {
      scrollTo(selectedItemIndex);
    }

    final Widget menu = _PopupMenu<T>(
      route: this,
      itemKeys: itemKeys,
      semanticLabel: semanticLabel,
      constraints: constraints,
      clipBehavior: clipBehavior,
    );
    final MediaQueryData mediaQuery = MediaQuery.of(context);
    return MediaQuery.removePadding(
      context: context,
      removeTop: true,
      removeBottom: true,
      removeLeft: true,
      removeRight: true,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return CustomSingleChildLayout(
            delegate: _PopupMenuRouteLayout(
              positionBuilder?.call(context, constraints) ?? position!,
              itemSizes,
              selectedItemIndex,
              Directionality.of(context),
              mediaQuery.padding,
              _avoidBounds(mediaQuery),
            ),
            child: capturedThemes.wrap(menu),
          );
        },
      ),
    );
  }

  Set<Rect> _avoidBounds(MediaQueryData mediaQuery) {
    return DisplayFeatureSubScreen.avoidBounds(mediaQuery).toSet();
  }

  @override
  void dispose() {
    _animation?.dispose();
    super.dispose();
  }
}

/// A builder that creates a [RelativeRect] to position a popup menu.
/// Both [BuildContext] and [BoxConstraints] are from the [PopupRoute] that
/// displays this menu.
///
/// The returned [RelativeRect] determines the position of the popup menu relative
/// to the bounds of the [Navigator]'s overlay. The menu dimensions are not yet
/// known when this callback is invoked, as they depend on the items and other
/// properties of the menu.
///
/// The coordinate system used by the [RelativeRect] has its origin at the top
/// left of the [Navigator]'s overlay. Positive y coordinates are down (below the
/// origin), and positive x coordinates are to the right of the origin.
///
/// See also:
///
///  * [RelativeRect.fromLTRB], which creates a [RelativeRect] from left, top,
///    right, and bottom coordinates.
///  * [RelativeRect.fromRect], which creates a [RelativeRect] from two [Rect]s,
///    one representing the size of the popup menu and one representing the size
///    of the overlay.
typedef PopupMenuPositionBuilder = RelativeRect Function(
  BuildContext context,
  BoxConstraints constraints,
);

/// Shows a popup menu that contains the `items` at `position`.
///
/// The `items` parameter must not be empty.
///
/// Only one of [position] or [positionBuilder] should be provided. Providing both
/// throws an assertion error. The [positionBuilder] is called at the time the
/// menu is shown to compute its position and every time the layout is updated,
/// which is useful when the position needs
/// to be determined at runtime based on the current layout.
///
/// If `initialValue` is specified then the first item with a matching value
/// will be highlighted and the value of `position` gives the rectangle whose
/// vertical center will be aligned with the vertical center of the highlighted
/// item (when possible).
///
/// If `initialValue` is not specified then the top of the menu will be aligned
/// with the top of the `position` rectangle.
///
/// In both cases, the menu position will be adjusted if necessary to fit on the
/// screen.
///
/// Horizontally, the menu is positioned so that it grows in the direction that
/// has the most room. For example, if the `position` describes a rectangle on
/// the left edge of the screen, then the left edge of the menu is aligned with
/// the left edge of the `position`, and the menu grows to the right. If both
/// edges of the `position` are equidistant from the opposite edge of the
/// screen, then the ambient [Directionality] is used as a tie-breaker,
/// preferring to grow in the reading direction.
///
/// The positioning of the `initialValue` at the `position` is implemented by
/// iterating over the `items` to find the first whose
/// [PopupMenuEntry.represents] method returns true for `initialValue`, and then
/// summing the values of [PopupMenuEntry.height] for all the preceding widgets
/// in the list.
///
/// The `elevation` argument specifies the z-coordinate at which to place the
/// menu. The elevation defaults to 8, the appropriate elevation for popup
/// menus.
///
/// The `context` argument is used to look up the [Navigator] and [Theme] for
/// the menu. It is only used when the method is called. Its corresponding
/// widget can be safely removed from the tree before the popup menu is closed.
///
/// The `useRootNavigator` argument is used to determine whether to push the
/// menu to the [Navigator] furthest from or nearest to the given `context`. It
/// is `false` by default.
///
/// The `semanticLabel` argument is used by accessibility frameworks to
/// announce screen transitions when the menu is opened and closed. If this
/// label is not provided, it will default to
/// [MaterialLocalizations.popupMenuLabel].
///
/// The `clipBehavior` argument is used to clip the shape of the menu. Defaults to
/// [Clip.none].
///
/// The `requestFocus` argument specifies whether the menu should request focus
/// when it appears. If it is null, [Navigator.requestFocus] is used instead.
///
/// See also:
///
///  * [PopupMenuItem], a popup menu entry for a single value.
///  * [PopupMenuDivider], a popup menu entry that is just a horizontal line.
///  * [CheckedPopupMenuItem], a popup menu item with a checkmark.
///  * [PopupMenuButton], which provides an [IconButton] that shows a menu by
///    calling this method automatically.
///  * [SemanticsConfiguration.namesRoute], for a description of edge triggered
///    semantics.
@awaitNotRequired
Future<T?> showMenu<T>({
  required BuildContext context,
  RelativeRect? position,
  PopupMenuPositionBuilder? positionBuilder,
  required List<PopupMenuEntry<T>> items,
  T? initialValue,
  double? elevation,
  Color? shadowColor,
  Color? surfaceTintColor,
  String? semanticLabel,
  ShapeBorder? shape,
  EdgeInsetsGeometry? menuPadding,
  Color? color,
  bool useRootNavigator = false,
  BoxConstraints? constraints,
  Clip clipBehavior = Clip.none,
  RouteSettings? routeSettings,
  AnimationStyle? popUpAnimationStyle,
  bool? requestFocus,
}) {
  assert(items.isNotEmpty);
  assert(debugCheckHasMaterialLocalizations(context));
  assert(
    (position != null) != (positionBuilder != null),
    'Either position or positionBuilder must be provided.',
  );

  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
      break;
    case TargetPlatform.android:
    case TargetPlatform.ohos:
    case TargetPlatform.fuchsia:
    case TargetPlatform.linux:
    case TargetPlatform.windows:
      semanticLabel ??= MaterialLocalizations.of(context).popupMenuLabel;
  }

  final menuItemKeys = List<GlobalKey>.generate(items.length, (int index) => GlobalKey());
  final NavigatorState navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return navigator.push(
    _PopupMenuRoute<T>(
      position: position,
      positionBuilder: positionBuilder,
      items: items,
      itemKeys: menuItemKeys,
      initialValue: initialValue,
      elevation: elevation,
      shadowColor: shadowColor,
      surfaceTintColor: surfaceTintColor,
      semanticLabel: semanticLabel,
      barrierLabel: MaterialLocalizations.of(context).menuDismissLabel,
      shape: shape,
      menuPadding: menuPadding,
      color: color,
      capturedThemes: InheritedTheme.capture(from: context, to: navigator.context),
      constraints: constraints,
      clipBehavior: clipBehavior,
      settings: routeSettings,
      popUpAnimationStyle: popUpAnimationStyle,
      requestFocus: requestFocus,
    ),
  );
}

/// Signature for the callback invoked when a menu item is selected. The
/// argument is the value of the [PopupMenuItem] that caused its menu to be
/// dismissed.
///
/// Used by [PopupMenuButton.onSelected].
typedef PopupMenuItemSelected<T> = void Function(T value);

/// Signature for the callback invoked when a [PopupMenuButton] is dismissed
/// without selecting an item.
///
/// Used by [PopupMenuButton.onCanceled].
typedef PopupMenuCanceled = void Function();

/// Signature used by [PopupMenuButton] to lazily construct the items shown when
/// the button is pressed.
///
/// Used by [PopupMenuButton.itemBuilder].
typedef PopupMenuItemBuilder<T> = List<PopupMenuEntry<T>> Function(BuildContext context);

/// Displays a menu when pressed and calls [onSelected] when the menu is dismissed
/// because an item was selected. The value passed to [onSelected] is the value of
/// the selected menu item.
///
/// One of [child] or [icon] may be provided, but not both. If [icon] is provided,
/// then [PopupMenuButton] behaves like an [IconButton].
///
/// If both are null, then a standard overflow icon is created (depending on the
/// platform).
///
/// ## Updating to [MenuAnchor]
///
/// There is a Material 3 component,
/// [MenuAnchor] that is preferred for applications that are configured
/// for Material 3 (see [ThemeData.useMaterial3]).
/// The [MenuAnchor] widget's visuals
/// are a little bit different, see the Material 3 spec at
/// <https://m3.material.io/components/menus/guidelines> for
/// more details.
///
/// The [MenuAnchor] widget's API is also slightly different.
/// [MenuAnchor]'s were built to be lower level interface for
/// creating menus that are displayed from an anchor.
///
/// There are a few steps you would take to migrate from
/// [PopupMenuButton] to [MenuAnchor]:
///
/// 1. Instead of using the [PopupMenuButton.itemBuilder] to build
/// a list of [PopupMenuEntry]s, you would use the [MenuAnchor.menuChildren]
/// which takes a list of [Widget]s. Usually, you would use a list of
/// [MenuItemButton]s as shown in the example below.
///
/// 2. Instead of using the [PopupMenuButton.onSelected] callback, you would
/// set individual callbacks for each of the [MenuItemButton]s using the
/// [MenuItemButton.onPressed] property.
///
/// 3. To anchor the [MenuAnchor] to a widget, you would use the [MenuAnchor.builder]
/// to return the widget of choice - usually a [TextButton] or an [IconButton].
///
/// 4. You may want to style the [MenuItemButton]s, see the [MenuItemButton]
/// documentation for details.
///
/// Use the sample below for an example of migrating from [PopupMenuButton] to
/// [MenuAnchor].
///
/// <callout-box>
///
/// This example shows a menu with three items, selecting between an enum's
/// values and setting a `selectedMenu` field based on the selection.
///
// TODO(framework): Replace the following block with a @dartpad directive
// when it's supported. https://github.com/dart-lang/dartdoc/issues/4123
/// {@macro material_ui.dartpad_guide}
///
/// {@example /example/lib/popup_menu/popup_menu.0.dart#body}
///
/// </callout-box>
///
/// <callout-box>
///
/// This example shows how to migrate the above to a [MenuAnchor].
///
// TODO(framework): Replace the following block with a @dartpad directive
// when it's supported. https://github.com/dart-lang/dartdoc/issues/4123
/// {@macro material_ui.dartpad_guide}
///
/// {@example /example/lib/menu_anchor/menu_anchor.2.dart#body}
///
/// </callout-box>
///
/// <callout-box>
///
/// This sample shows the creation of a popup menu, as described in:
/// https://m3.material.io/components/menus/overview
///
// TODO(framework): Replace the following block with a @dartpad directive
// when it's supported. https://github.com/dart-lang/dartdoc/issues/4123
/// {@macro material_ui.dartpad_guide}
///
/// {@example /example/lib/popup_menu/popup_menu.1.dart#body}
///
/// </callout-box>
///
/// <callout-box>
///
/// This sample showcases how to override the [PopupMenuButton] animation
/// curves and duration using [AnimationStyle].
///
// TODO(framework): Replace the following block with a @dartpad directive
// when it's supported. https://github.com/dart-lang/dartdoc/issues/4123
/// {@macro material_ui.dartpad_guide}
///
/// {@example /example/lib/popup_menu/popup_menu.2.dart#body}
///
/// </callout-box>
///
/// See also:
///
///  * [PopupMenuItem], a popup menu entry for a single value.
///  * [PopupMenuDivider], a popup menu entry that is just a horizontal line.
///  * [CheckedPopupMenuItem], a popup menu item with a checkmark.
///  * [showMenu], a method to dynamically show a popup menu at a given location.
class PopupMenuButton<T> extends StatefulWidget {
  /// Creates a button that shows a popup menu.
  const PopupMenuButton({
    super.key,
    required this.itemBuilder,
    this.initialValue,
    this.onOpened,
    this.onSelected,
    this.onCanceled,
    this.tooltip,
    this.elevation,
    this.shadowColor,
    this.surfaceTintColor,
    this.padding = const EdgeInsets.all(8.0),
    this.menuPadding,
    this.child,
    this.borderRadius,
    this.splashRadius,
    this.icon,
    this.iconSize,
    this.offset = Offset.zero,
    this.enabled = true,
    this.shape,
    this.color,
    this.iconColor,
    this.enableFeedback,
    this.constraints,
    this.position,
    this.clipBehavior = Clip.none,
    this.useRootNavigator = false,
    this.popUpAnimationStyle,
    this.routeSettings,
    this.style,
    this.requestFocus,
  }) : assert(!(child != null && icon != null), 'You can only pass [child] or [icon], not both.');

  /// Called when the button is pressed to create the items to show in the menu.
  final PopupMenuItemBuilder<T> itemBuilder;

  /// The value of the menu item, if any, that should be highlighted when the menu opens.
  final T? initialValue;

  /// Called when the popup menu is shown.
  final VoidCallback? onOpened;

  /// Called when the user selects a value from the popup menu created by this button.
  ///
  /// If the popup menu is dismissed without selecting a value, [onCanceled] is
  /// called instead.
  final PopupMenuItemSelected<T>? onSelected;

  /// Called when the user dismisses the popup menu without selecting an item.
  ///
  /// If the user selects a value, [onSelected] is called instead.
  final PopupMenuCanceled? onCanceled;

  /// Text that describes the action that will occur when the button is pressed.
  ///
  /// This text is displayed when the user long-presses on the button and is
  /// used for accessibility.
  final String? tooltip;

  /// The z-coordinate at which to place the menu when open. This controls the
  /// size of the shadow below the menu.
  ///
  /// Defaults to 8, the appropriate elevation for popup menus.
  final double? elevation;

  /// The color used to paint the shadow below the menu.
  ///
  /// If null then the ambient [PopupMenuThemeData.shadowColor] is used.
  /// If that is null too, then the overall theme's [ThemeData.shadowColor]
  /// (default black) is used.
  final Color? shadowColor;

  /// The color used as an overlay on [color] to indicate elevation.
  ///
  /// This is not recommended for use. [Material 3 spec](https://m3.material.io/styles/color/the-color-system/color-roles)
  /// introduced a set of tone-based surfaces and surface containers in its [ColorScheme],
  /// which provide more flexibility. The intention is to eventually remove surface tint color from
  /// the framework.
  ///
  /// If null, [PopupMenuThemeData.surfaceTintColor] is used. If that
  /// is also null, the default value is [Colors.transparent].
  ///
  /// See [Material.surfaceTintColor] for more details on how this
  /// overlay is applied.
  final Color? surfaceTintColor;

  /// Matches IconButton's 8 dps padding by default. In some cases, notably where
  /// this button appears as the trailing element of a list item, it's useful to be able
  /// to set the padding to zero.
  final EdgeInsetsGeometry padding;

  /// If provided, menu padding is used for empty space around the outside
  /// of the popup menu.
  ///
  /// If this property is null, then [PopupMenuThemeData.menuPadding] is used.
  /// If [PopupMenuThemeData.menuPadding] is also null, then vertical padding
  /// of 8 pixels is used.
  final EdgeInsetsGeometry? menuPadding;

  /// The splash radius.
  ///
  /// If null, default splash radius of [InkWell] or [IconButton] is used.
  final double? splashRadius;

  /// If provided, [child] is the widget used for this button
  /// and the button will utilize an [InkWell] for taps.
  final Widget? child;

  /// The border radius for the [InkWell] that wraps the [child].
  ///
  /// Defaults to null, which indicates no border radius should be applied.
  final BorderRadius? borderRadius;

  /// If provided, the [icon] is used for this button
  /// and the button will behave like an [IconButton].
  final Widget? icon;

  /// The offset is applied relative to the initial position
  /// set by the [position].
  ///
  /// When not set, the offset defaults to [Offset.zero].
  final Offset offset;

  /// Whether this popup menu button is interactive.
  ///
  /// Defaults to true.
  ///
  /// If true, the button will respond to presses by displaying the menu.
  ///
  /// If false, the button is styled with the disabled color from the
  /// current [Theme] and will not respond to presses or show the popup
  /// menu and [onSelected], [onCanceled] and [itemBuilder] will not be called.
  ///
  /// This can be useful in situations where the app needs to show the button,
  /// but doesn't currently have anything to show in the menu.
  final bool enabled;

  /// If provided, the shape used for the menu.
  ///
  /// If this property is null, then [PopupMenuThemeData.shape] is used.
  /// If [PopupMenuThemeData.shape] is also null, then the default shape for
  /// [MaterialType.card] is used. This default shape is a rectangle with
  /// rounded edges of BorderRadius.circular(2.0).
  final ShapeBorder? shape;

  /// If provided, the background color used for the menu.
  ///
  /// If this property is null, then [PopupMenuThemeData.color] is used.
  /// If [PopupMenuThemeData.color] is also null, then
  /// [ThemeData.cardColor] is used in Material 2. In Material3, defaults to
  /// [ColorScheme.surfaceContainer].
  final Color? color;

  /// If provided, this color is used for the button icon.
  ///
  /// If this property is null, then [PopupMenuThemeData.iconColor] is used.
  /// If [PopupMenuThemeData.iconColor] is also null then defaults to
  /// [IconThemeData.color].
  final Color? iconColor;

  /// Whether detected gestures should provide acoustic and/or haptic feedback.
  ///
  /// For example, on Android a tap will produce a clicking sound and a
  /// long-press will produce a short vibration, when feedback is enabled.
  ///
  /// See also:
  ///
  ///  * [Feedback] for providing platform-specific feedback to certain actions.
  final bool? enableFeedback;

  /// If provided, the size of the [Icon].
  ///
  /// If this property is null, then [IconThemeData.size] is used.
  /// If [IconThemeData.size] is also null, then
  /// default size is 24.0 pixels.
  final double? iconSize;

  /// Optional size constraints for the menu.
  ///
  /// When unspecified, defaults to:
  /// ```dart
  /// const BoxConstraints(
  ///   minWidth: 2.0 * 56.0,
  ///   maxWidth: 5.0 * 56.0,
  /// )
  /// ```
  ///
  /// The default constraints ensure that the menu width matches maximum width
  /// recommended by the Material Design guidelines.
  /// Specifying this parameter enables creation of menu wider than
  /// the default maximum width.
  final BoxConstraints? constraints;

  /// Whether the popup menu is positioned over or under the popup menu button.
  ///
  /// [offset] is used to change the position of the popup menu relative to the
  /// position set by this parameter.
  ///
  /// If this property is `null`, then [PopupMenuThemeData.position] is used. If
  /// [PopupMenuThemeData.position] is also `null`, then the position defaults
  /// to [PopupMenuPosition.over] which makes the popup menu appear directly
  /// over the button that was used to create it.
  final PopupMenuPosition? position;

  /// {@macro cupertino_ui.Material.clipBehavior}
  ///
  /// The [clipBehavior] argument is used the clip shape of the menu.
  ///
  /// Defaults to [Clip.none].
  final Clip clipBehavior;

  /// Used to determine whether to push the menu to the [Navigator] furthest
  /// from or nearest to the given `context`.
  ///
  /// Defaults to false.
  final bool useRootNavigator;

  /// Used to override the default animation curves and durations of the popup
  /// menu's open and close transitions.
  ///
  /// If [AnimationStyle.curve] is provided, it will be used to override
  /// the default popup animation curve. Otherwise, defaults to [Curves.linear].
  ///
  /// If [AnimationStyle.reverseCurve] is provided, it will be used to
  /// override the default popup animation reverse curve. Otherwise, defaults to
  /// `Interval(0.0, 2.0 / 3.0)`.
  ///
  /// If [AnimationStyle.duration] is provided, it will be used to override
  /// the default popup animation duration. Otherwise, defaults to 300ms.
  ///
  /// To disable the theme animation, use [AnimationStyle.noAnimation].
  ///
  /// If this is null, then the default animation will be used.
  final AnimationStyle? popUpAnimationStyle;

  /// Optional route settings for the menu.
  ///
  /// See [RouteSettings] for details.
  final RouteSettings? routeSettings;

  /// Customizes this icon button's appearance.
  ///
  /// The [style] is only used for Material 3 [IconButton]s. If [ThemeData.useMaterial3]
  /// is set to true, [style] is preferred for icon button customization, and any
  /// parameters defined in [style] will override the same parameters in [IconButton].
  ///
  /// Null by default.
  final ButtonStyle? style;

  /// Whether to request focus when the menu appears.
  ///
  /// If null, [Navigator.requestFocus] will be used instead.
  final bool? requestFocus;

  @override
  PopupMenuButtonState<T> createState() => PopupMenuButtonState<T>();
}

/// The [State] for a [PopupMenuButton].
///
/// See [showButtonMenu] for a way to programmatically open the popup menu
/// of your button state.
class PopupMenuButtonState<T> extends State<PopupMenuButton<T>> {
  bool _isMenuExpanded = false;
  RelativeRect? _lastPosition;
  late PopupMenuThemeData _popupMenuTheme;
  RenderBox? _cachedButtonRenderBox;
  RenderBox? _cachedOverlayRenderBox;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateCachedObjects();
  }

  /// Caches some objects relying on context used in _positionBuilder()
  /// to avoid crashing when the popup menu is inactive.
  /// See https://github.com/flutter/flutter/issues/171422 for more details.
  void _updateCachedObjects() {
    if (mounted) {
      _popupMenuTheme = PopupMenuTheme.of(context);

      final RenderObject? buttonRenderObject = context.findRenderObject();
      if (buttonRenderObject is RenderBox) {
        _cachedButtonRenderBox = buttonRenderObject;
      }
      try {
        final NavigatorState navigator = Navigator.of(
          context,
          rootNavigator: widget.useRootNavigator,
        );
        final RenderObject? overlayRenderObject = navigator.overlay?.context.findRenderObject();
        if (overlayRenderObject is RenderBox) {
          _cachedOverlayRenderBox = overlayRenderObject;
        }
      } catch (e) {
        _cachedButtonRenderBox = null;
        _cachedOverlayRenderBox = null;
      }
    }
  }

  RelativeRect _getDefaultPosition(BoxConstraints constraints) {
    return _lastPosition ?? RelativeRect.fromSize(Rect.zero, constraints.biggest);
  }

  RelativeRect _positionBuilder(BuildContext _, BoxConstraints constraints) {
    if (!mounted) {
      // When the route is displayed, the `_positionBuilder` closure is stored.
      // Even after the button has been unmounted and the context becomes invalid,
      // the route might keep displaying, and `_positionBuilder` must continue to
      // work in that case.
      return _getDefaultPosition(constraints);
    }

    final PopupMenuThemeData popupMenuTheme = _popupMenuTheme;

    // Use cached render objects if available.
    final RenderBox? button = _cachedButtonRenderBox;
    final RenderBox? overlay = _cachedOverlayRenderBox;

    // Check if cached render objects are available and still attached.
    if (button == null || overlay == null || !button.attached || !overlay.attached) {
      // Render objects are not available or detached, return cached position or default.
      return _getDefaultPosition(constraints);
    }
    final PopupMenuPosition popupMenuPosition =
        widget.position ?? popupMenuTheme.position ?? PopupMenuPosition.over;
    late Offset offset;
    switch (popupMenuPosition) {
      case PopupMenuPosition.over:
        offset = widget.offset;
      case PopupMenuPosition.under:
        offset = Offset(0.0, button.size.height) + widget.offset;
        if (widget.child == null) {
          // Remove the padding of the icon button.
          offset -= Offset(0.0, widget.padding.vertical / 2);
        }
    }
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(offset, ancestor: overlay),
        button.localToGlobal(button.size.bottomRight(Offset.zero) + offset, ancestor: overlay),
      ),
      Offset.zero & overlay.size,
    );

    return _lastPosition = position;
  }

  /// A method to show a popup menu with the items supplied to
  /// [PopupMenuButton.itemBuilder] at the position of your [PopupMenuButton].
  ///
  /// By default, it is called when the user taps the button and [PopupMenuButton.enabled]
  /// is set to `true`. Moreover, you can open the button by calling the method manually.
  ///
  /// You would access your [PopupMenuButtonState] using a [GlobalKey] and
  /// show the menu of the button with `globalKey.currentState.showButtonMenu`.
  void showButtonMenu() {
    // Ensure cached render objects are initialized
    _updateCachedObjects();
    final List<PopupMenuEntry<T>> items = widget.itemBuilder(context);
    // Only show the menu if there is something to show
    if (items.isNotEmpty) {
      widget.onOpened?.call();
      setState(() {
        _isMenuExpanded = true;
      });
      showMenu<T?>(
        context: context,
        elevation: widget.elevation,
        shadowColor: widget.shadowColor,
        surfaceTintColor: widget.surfaceTintColor,
        items: items,
        initialValue: widget.initialValue,
        positionBuilder: _positionBuilder,
        shape: widget.shape,
        menuPadding: widget.menuPadding,
        color: widget.color,
        constraints: widget.constraints,
        clipBehavior: widget.clipBehavior,
        useRootNavigator: widget.useRootNavigator,
        popUpAnimationStyle: widget.popUpAnimationStyle,
        routeSettings: widget.routeSettings,
        requestFocus: widget.requestFocus,
      ).then<void>((T? newValue) {
        if (!mounted) {
          return null;
        }
        setState(() {
          _isMenuExpanded = false;
        });
        if (newValue == null) {
          widget.onCanceled?.call();
          return null;
        }
        widget.onSelected?.call(newValue);
      });
    }
  }

  bool get _canRequestFocus {
    final NavigationMode mode =
        MediaQuery.maybeNavigationModeOf(context) ?? NavigationMode.traditional;
    return switch (mode) {
      NavigationMode.traditional => widget.enabled,
      NavigationMode.directional => true,
    };
  }

  @protected
  @override
  Widget build(BuildContext context) {
    final IconThemeData iconTheme = IconTheme.of(context);
    final PopupMenuThemeData popupMenuTheme = PopupMenuTheme.of(context);
    final bool enableFeedback =
        widget.enableFeedback ?? PopupMenuTheme.of(context).enableFeedback ?? true;

    assert(debugCheckHasMaterialLocalizations(context));

    if (widget.child != null) {
      final Widget child = Tooltip(
        message: widget.tooltip ?? MaterialLocalizations.of(context).showMenuTooltip,
        child: InkWell(
          borderRadius: widget.borderRadius,
          onTap: widget.enabled ? showButtonMenu : null,
          canRequestFocus: _canRequestFocus,
          radius: widget.splashRadius,
          enableFeedback: enableFeedback,
          child: widget.child,
        ),
      );
      final MaterialTapTargetSize tapTargetSize =
          widget.style?.tapTargetSize ?? MaterialTapTargetSize.shrinkWrap;
      final Widget result = tapTargetSize == MaterialTapTargetSize.padded
          ? ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: kMinInteractiveDimension,
                minHeight: kMinInteractiveDimension,
              ),
              child: child,
            )
          : child;
      // The button semantics are added here rather than by the [InkWell] so
      // that assistive technologies describe the popup menu button the same way
      // regardless of whether it is built from [child] or from [icon], in which
      // case the semantics come from the [IconButton].
      return Semantics(
        button: true,
        enabled: widget.enabled,
        expanded: _isMenuExpanded,
        child: result,
      );
    }

    return Semantics(
      child: IconButton(
        key: StandardComponentType.moreButton.key,
        icon: Semantics(expanded: _isMenuExpanded, child: widget.icon ?? Icon(Icons.adaptive.more)),
        padding: widget.padding,
        splashRadius: widget.splashRadius,
        iconSize: widget.iconSize ?? popupMenuTheme.iconSize ?? iconTheme.size,
        color: widget.iconColor ?? popupMenuTheme.iconColor ?? iconTheme.color,
        tooltip: widget.tooltip ?? MaterialLocalizations.of(context).showMenuTooltip,
        onPressed: widget.enabled ? showButtonMenu : null,
        enableFeedback: enableFeedback,
        style: widget.style,
      ),
    );
  }
}

// This WidgetStateProperty is passed along to the menu item's InkWell which
// resolves the property against WidgetState.disabled, WidgetState.hovered,
// WidgetState.focused.
class _EffectiveMouseCursor extends WidgetStateMouseCursor {
  const _EffectiveMouseCursor(this.widgetCursor, this.themeCursor);

  final MouseCursor? widgetCursor;
  final WidgetStateProperty<MouseCursor?>? themeCursor;

  @override
  MouseCursor resolve(Set<WidgetState> states) {
    return WidgetStateProperty.resolveAs<MouseCursor?>(widgetCursor, states) ??
        themeCursor?.resolve(states) ??
        WidgetStateMouseCursor.adaptiveClickable.resolve(states);
  }

  @override
  String get debugDescription => 'WidgetStateMouseCursor(PopupMenuItemState)';
}

class _PopupMenuDefaultsM2 extends PopupMenuThemeData {
  _PopupMenuDefaultsM2(this.context) : super(elevation: 8.0);

  final BuildContext context;
  late final ThemeData _theme = Theme.of(context);
  late final TextTheme _textTheme = _theme.textTheme;

  @override
  TextStyle? get textStyle => _textTheme.titleMedium;

  @override
  EdgeInsets? get menuPadding => const EdgeInsets.symmetric(vertical: 8.0);

  static EdgeInsets menuItemPadding = const EdgeInsets.symmetric(horizontal: 16.0);
}
