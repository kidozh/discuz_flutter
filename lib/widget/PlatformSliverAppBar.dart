import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';

class PlatformSliverAppBar
    extends PlatformWidgetBase<CupertinoSliverNavigationBar, SliverAppBar> {
  final Widget? largeTitle;

  /// A widget to place in the middle of the static navigation bar instead of
  /// the [largeTitle].
  ///
  /// This widget is visible in both collapsed and expanded states. The text
  /// supplied in [largeTitle] will no longer appear in collapsed state if a
  /// [middle] widget is provided.
  final Widget? middle;

  /// {@macro flutter.cupertino.CupertinoNavigationBar.trailing}
  ///
  /// This widget is visible in both collapsed and expanded states.
  final List<Widget>? trailingList;

  // final PlatformBuilder<MaterialAppBarData>? material;
  // final PlatformBuilder<CupertinoNavigationBarData>? cupertino;

  const PlatformSliverAppBar({
    Key? key,
    this.largeTitle,
    this.middle,
    this.trailingList,
  }) : super(key: key);

  @override
  CupertinoSliverNavigationBar createCupertinoWidget(BuildContext context) {
    final canPop = Navigator.maybeOf(context)?.canPop() ?? false;
    final actions = trailingList;
    return CupertinoSliverNavigationBar(
      backgroundColor: Colors.transparent,
      border: null,
      enableBackgroundFilterBlur: true,
      leading: usesLiquidGlass(context) && canPop
          ? const PlatformBackButton()
          : null,
      automaticallyImplyLeading: !(usesLiquidGlass(context) && canPop),
      automaticallyImplyTitle: true,
      transitionBetweenRoutes: true,
      trailing: actions == null || actions.isEmpty
          ? null
          : actions.length == 1
              ? actions.first
              : usesLiquidGlass(context)
                  ? PlatformLiquidGlassToolbarGroup(children: actions)
                  : Row(mainAxisSize: MainAxisSize.min, children: actions),
      largeTitle: this.largeTitle,
    );
  }

  @override
  SliverAppBar createMaterialWidget(BuildContext context) {
    return SliverAppBar(
      //title: this.middle,
      automaticallyImplyLeading: true,
      floating: false,
      pinned: true,
      snap: false,
      //expandedHeight: 140,
      flexibleSpace: new FlexibleSpaceBar(
        title: this.largeTitle,
        collapseMode: CollapseMode.pin,
      ),
      actions: this.trailingList,
    );
  }
}
