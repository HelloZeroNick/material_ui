// Test-support stand-in for the app's `reply_item_grpc.dart#showReplyCopyDialog`.
//
// Same widget tree the app builds (380-wide dialog + SelectionArea + Text.rich
// with the launch menu entry); it exists so the smoke test can exercise the
// selection machinery without depending on the app package.
import 'package:material_ui/material_ui.dart';
import 'package:material_ui/selection_region_ext.dart';

void showReplyCopyDialog(BuildContext context, String message) {
  showDialog<void>(
    context: context,
    builder: (BuildContext context) => Dialog(
      constraints: const BoxConstraints.tightFor(width: 380),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: SelectionArea(
          contextMenuBuilder: (_, SelectableRegionState state) {
            final buttonItems = state.contextMenuButtonItems;
            state.addLaunchMenuIfNeeded(buttonItems, index: 4);
            return AdaptiveTextSelectionToolbar.buttonItems(
              buttonItems: buttonItems,
              anchors: state.contextMenuAnchors,
            );
          },
          child: SingleChildScrollView(
            child: Text.rich(
              TextSpan(text: message),
              style: const TextStyle(fontSize: 15, height: 1.7),
            ),
          ),
        ),
      ),
    ),
  );
}