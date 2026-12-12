// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/// @docImport 'app.dart';
/// @docImport 'material_localizations.dart';
/// @docImport 'selectable_text.dart';
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';

import 'adaptive_text_selection_toolbar.dart';
import 'debug.dart';
import 'desktop_text_selection.dart';
import 'magnifier.dart';
import 'selection_autoscroll.dart';
import 'selection_edge_clamp.dart';
import 'selection_haptics.dart';
import 'selection_handle.dart';
import 'selection_magnifier.dart';
import 'selection_menu.dart';
import 'selection_platform.dart';
import 'selection_scroll_guard.dart';
import 'text_selection.dart';
import 'theme.dart';

/// A widget that introduces an area for user selections with adaptive selection
/// controls.
///
/// This widget creates a [SelectableRegion] with platform-adaptive selection
/// controls.
///
/// Flutter widgets are not selectable by default. To enable selection for
/// a specific screen, consider wrapping the body of the [Route] with a
/// [SelectionArea].
///
/// The [SelectionArea] widget must have a [Localizations] ancestor that
/// contains a [MaterialLocalizations] delegate; using the [MaterialApp] widget
/// ensures that such an ancestor is present.
///
/// <callout-box>
///
/// This example shows how to make a screen selectable.
///
// TODO(framework): Replace the following block with a @dartpad directive
// when it's supported. https://github.com/dart-lang/dartdoc/issues/4123
/// {@macro material_ui.dartpad_guide}
///
/// {@example /example/lib/selection_area/selection_area.0.dart#body}
///
/// </callout-box>
///
/// See also:
///
///  * [SelectableRegion], which provides an overview of the selection system.
///  * [SelectableText], which enables selection on a single run of text.
///  * [SelectionListener], which enables accessing the [SelectionDetails] of
///    the selectable subtree it wraps.
class SelectionArea extends StatefulWidget {
  /// Creates a [SelectionArea].
  ///
  /// If [selectionControls] is null, a platform specific one is used.
  const SelectionArea({
    super.key,
    this.focusNode,
    this.selectionControls,
    this.contextMenuBuilder = _defaultContextMenuBuilder,
    this.magnifierConfiguration,
    this.onSelectionChanged,
    required this.child,
  });

  /// The configuration for the magnifier in the selection region.
  ///
  /// By default, builds a [CupertinoTextMagnifier] on iOS and [TextMagnifier]
  /// on Android, and builds nothing on all other platforms. To suppress the
  /// magnifier, consider passing [TextMagnifierConfiguration.disabled].
  ///
  /// {@macro flutter.widgets.magnifier.intro}
  final TextMagnifierConfiguration? magnifierConfiguration;

  /// {@macro flutter.widgets.Focus.focusNode}
  final FocusNode? focusNode;

  /// The delegate to build the selection handles and toolbar.
  ///
  /// If it is null, the platform specific selection control is used.
  final TextSelectionControls? selectionControls;

  /// {@macro flutter.widgets.EditableText.contextMenuBuilder}
  ///
  /// If not provided, will build a default menu based on the ambient
  /// [ThemeData.platform].
  ///
  /// <callout-box>
  ///
  /// This example shows how to build a custom context menu for any selected
  /// content in a SelectionArea.
  ///
  // TODO(framework): Replace the following block with a @dartpad directive
  // when it's supported. https://github.com/dart-lang/dartdoc/issues/4123
  /// {@macro material_ui.dartpad_guide}
  ///
  /// {@example /example/lib/context_menu/selectable_region_toolbar_builder.0.dart#body}
  ///
  /// </callout-box>
  ///
  /// See also:
  ///
  ///  * [AdaptiveTextSelectionToolbar], which is built by default.
  final SelectableRegionContextMenuBuilder? contextMenuBuilder;

  /// Called when the selected content changes.
  final ValueChanged<SelectedContent?>? onSelectionChanged;

  /// The child widget this selection area applies to.
  ///
  /// {@macro flutter.widgets.ProxyWidget.child}
  final Widget child;

  static Widget _defaultContextMenuBuilder(
    BuildContext context,
    SelectableRegionState selectableRegionState,
  ) {
    // The framework's builder asserts on `contextMenuAnchors`, which force-unwraps
    // selection points that can legitimately be null when an endpoint is scrolled
    // out of view. buildSelectionContextMenu rebuilds equivalent anchors from
    // SelectableRegionState.selectionEndpoints, which already null-falls back, and
    // supplies the share / open / in-app-search actions the framework does not
    // provide on OpenHarmony (see selection_menu.dart).
    if (isOhosPlatform) {
      return buildSelectionContextMenu(context, selectableRegionState);
    }
    return AdaptiveTextSelectionToolbar.selectableRegion(
      selectableRegionState: selectableRegionState,
    );
  }

  @override
  State<StatefulWidget> createState() => SelectionAreaState();
}

/// State for a [SelectionArea].
class SelectionAreaState extends State<SelectionArea> {
  final GlobalKey<SelectableRegionState> _selectableRegionKey = GlobalKey<SelectableRegionState>();

  /// The [State] of the [SelectableRegion] for which this [SelectionArea] wraps.
  SelectableRegionState get selectableRegion => _selectableRegionKey.currentState!;

  @protected
  @override
  Widget build(BuildContext context) {
    assert(debugCheckHasMaterialLocalizations(context));

    // Pointer tracking has to start during build: if the first pointer-down
    // happens before this runs, the very first gesture is misclassified as a
    // scrub instead of a selection (see selection_handle.dart).
    if (isOhosPlatform) {
      SelectionPointerTracker.instance.startTracking();
    }

    final TextSelectionControls controls =
        widget.selectionControls ??
        switch (Theme.of(context).platform) {
          // OpenHarmony uses the system's stem-and-ball handles rather than the
          // Material teardrops (see selection_handle.dart).
          TargetPlatform.ohos => ohosTextSelectionHandleControls,
          TargetPlatform.android || TargetPlatform.fuchsia => materialTextSelectionHandleControls,
          TargetPlatform.linux || TargetPlatform.windows => desktopTextSelectionHandleControls,
          TargetPlatform.iOS => cupertinoTextSelectionHandleControls,
          TargetPlatform.macOS => cupertinoDesktopTextSelectionHandleControls,
        };

    // Wraps the caller's contextMenuBuilder so that the selection geometry is
    // captured while the menu is built; app-side builders (written the upstream
    // way) rely on it to read the current selection (selection_menu.dart).
    Widget buildMenu(BuildContext context, SelectableRegionState state) {
      SelectionMenuSelectionCache.beginMenu(state);
      try {
        return (widget.contextMenuBuilder ?? SelectionArea._defaultContextMenuBuilder)(
          context,
          state,
        );
      } finally {
        SelectionMenuSelectionCache.endMenu();
      }
    }

    return SelectableRegion(
      key: _selectableRegionKey,
      selectionControls: controls,
      focusNode: widget.focusNode,
      contextMenuBuilder: buildMenu,
      // OpenHarmony uses the system capsule magnifier (112x72) instead of the
      // Material square one (77x38); see selection_magnifier.dart.
      magnifierConfiguration:
          widget.magnifierConfiguration ??
          (isOhosPlatform
              ? ohosTextMagnifierConfiguration
              : TextMagnifier.adaptiveMagnifierConfiguration),
      // Haptic feedback on selection changes has to be driven here rather than by
      // the caller, so that it also fires while a drag leaves the text/handles.
      onSelectionChanged: (SelectedContent? content) {
        notifySelectionChanged(content?.plainText);
        widget.onSelectionChanged?.call(content);
      },
      // When a handle is dragged past the left/right edge of the text, the
      // framework snaps the endpoint to the start/end of the whole paragraph.
      // This scope clamps the incoming positions back onto the row under the
      // finger before they reach the selectable (selection_edge_clamp.dart).
      child: EdgeClampingSelectionScope(
        contextMenuBuilder: buildMenu,
        // Inside a horizontally scrollable ancestor, the framework's horizontal
        // recognizer wins the arena eagerly but produces no selection, so the
        // content cannot be scrolled at all. This guard drives the scroll
        // alongside instead of competing for the gesture
        // (selection_scroll_guard.dart).
        // Dragging a long-press selection past the top/bottom of the viewport
        // has to keep scrolling, otherwise the selection is limited to what is
        // currently on screen. The framework implements no auto-scroll at all
        // (selectable_region.dart only moves the endpoint to the finger), so
        // drive the scroll alongside the gesture (selection_autoscroll.dart).
        child: VerticalSelectionAutoScrollGuard(
          enabled: isOhosPlatform,
          child: HorizontalScrollPriorityGuard(
            enabled: isOhosPlatform && hasHorizontalScrollableAncestor(context),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
