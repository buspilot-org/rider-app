import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Text, lists and forms stay readable on a tablet: no wider than this.
const double pageMaxWidth = 720;

/// The free space on each side of a page that is [width] wide. Nothing on a
/// phone held upright.
double pageMargin(double width) => math.max(0, (width - pageMaxWidth) / 2);

/// A list that fills the screen and keeps its content readable on a tablet.
/// The space beside the content scrolls too.
class PageListView extends StatelessWidget {
  const PageListView({required this.children, this.padding, this.controller, super.key});

  final List<Widget> children;
  final EdgeInsets? padding;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final margin = pageMargin(box.maxWidth);
      return ListView(
        controller: controller,
        // Without a margin as before: a list without padding keeps clear of
        // the system bars by itself.
        padding: margin == 0
            ? padding
            : (padding ?? EdgeInsets.only(top: MediaQuery.paddingOf(context).top, bottom: MediaQuery.paddingOf(context).bottom)) +
                  EdgeInsets.symmetric(horizontal: margin),
        children: children,
      );
    },
  );
}
