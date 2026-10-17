import 'dart:math' as math;

import 'package:bestie_ui/src/chrome/chip.dart';
import 'package:bestie_ui/src/input/hoverable.dart';
import 'package:bestie_ui/src/layout/breakpoints.dart';
import 'package:bestie_ui/src/layout/drop_order.dart';
import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:bestie_ui/src/layout/size_class.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart';

/// Where the chat content and the workspace sit on a split screen, so the
/// top bar's brand, toggle and chips line up with them.
@model
@immutable
final class TopBarGeometry {
  const TopBarGeometry({
    required this.contentLeft,
    required this.contentRight,
    required this.workspaceLeft,
  });

  /// The chat text's first column.
  final int contentLeft;

  /// One past the chat text's last column.
  final int contentRight;

  /// The workspace content's first column.
  final int workspaceLeft;

  @override
  bool operator ==(Object other) =>
      other is TopBarGeometry &&
      other.contentLeft == contentLeft &&
      other.contentRight == contentRight &&
      other.workspaceLeft == workspaceLeft;

  @override
  int get hashCode => Object.hash(contentLeft, contentRight, workspaceLeft);
}

/// One workspace tab as the top bar shows it.
@model
@immutable
final class TopBarTab {
  const TopBarTab({
    required this.id,
    required this.label,
    this.closable = false,
  });

  final String id;
  final String label;
  final bool closable;
}

/// What the top bar shows after the brand.
@model
sealed class TopBarContent {
  const TopBarContent();
}

/// One view at a time: view chips at S, the `‹ view ›` pill at XS.
@model
final class ViewsContent extends TopBarContent {
  const ViewsContent({
    required this.labels,
    required this.activeIndex,
    required this.onSelect,
    required this.onCycle,
  });

  final List<String> labels;
  final int activeIndex;
  final void Function(int index) onSelect;

  /// Called with +1 or -1 from the pill's arrows.
  final void Function(int delta) onCycle;
}

/// The split: the collapse toggle at the chat content's right edge, the
/// workspace's tabs over the workspace. Collapsed, the toggle tucks in beside
/// the gear.
@model
final class SplitContent extends TopBarContent {
  const SplitContent({
    required this.geometry,
    required this.collapsed,
    required this.onToggle,
    required this.tabs,
    required this.activeId,
    required this.onSelect,
    required this.onClose,
    required this.onNew,
  });

  final TopBarGeometry geometry;
  final bool collapsed;
  final VoidCallback onToggle;
  final List<TopBarTab> tabs;
  final String? activeId;
  final void Function(String id) onSelect;
  final void Function(String id) onClose;
  final VoidCallback onNew;
}

/// A page of its own, named in the accent pill where the gear sits.
@model
final class PageContent extends TopBarContent {
  const PageContent(this.title);

  final String title;
}

/// What the S and XS top bar gives up, first to go first.
enum TopBarPart { brand, labelGap, chips, hintGap, tabHint }

const List<DropStep<TopBarPart>> topBarSteps = [
  DropStep.remove(TopBarPart.tabHint),
  DropStep.remove(TopBarPart.hintGap),
  DropStep.remove(TopBarPart.brand),
  DropStep.remove(TopBarPart.labelGap),
];

/// Row 0: the brand at the left, the config gear one cell in from the right,
/// and between them the [content] the screen's size class calls for.
@view
class TopBar extends StatelessComponent {
  const TopBar({required this.content, required this.onConfig, super.key});

  final TopBarContent content;
  final VoidCallback onConfig;

  static const String brand = '♥ bestie';
  static const String gear = '⚙';
  static const String tabHint = 'Tab';
  static const String newTab = '+';
  static const String panesOpen = '─►';
  static const String panesClosed = '◄─';

  /// The gear's column from the right edge: the gear and one cell after it.
  static const int gearInset = 2;

  static final int brandWidth = UnicodeWidth.stringWidth(brand);
  static final int tabHintWidth = UnicodeWidth.stringWidth(tabHint);
  static final int toggleWidth = UnicodeWidth.stringWidth(panesOpen);

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return Container(
      color: theme.surfaceBase,
      child: SizedBox(
        height: topBarRows.toDouble(),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth.toInt();
            return Stack(
              children: [
                const SizedBox.expand(),
                ...switch (content) {
                  SplitContent(:final geometry) => _split(
                    context,
                    content as SplitContent,
                    geometry,
                    width,
                  ),
                  ViewsContent() => _views(
                    context,
                    content as ViewsContent,
                    width,
                  ),
                  PageContent(:final title) => [
                    Positioned(
                      left: SizeClass.of(context).width.sidePadding.toDouble(),
                      top: 0,
                      child: _brand(theme),
                    ),
                    Positioned(
                      right: (gearInset - 1).toDouble(),
                      top: 0,
                      child: _configPill(theme, title),
                    ),
                  ],
                },
              ],
            );
          },
        ),
      ),
    );
  }

  List<Component> _split(
    BuildContext context,
    SplitContent split,
    TopBarGeometry geometry,
    int width,
  ) {
    final theme = AppTheme.of(context);
    final room = width - gearInset - gearGap;
    final toggleEnd = split.collapsed ? room : geometry.contentRight;
    final toggleLeft = toggleEnd - toggleWidth;
    final chipsLeft = math.max(
      geometry.workspaceLeft,
      geometry.contentRight + toggleGap,
    );
    final chipsWidth = _tabsWidth(split.tabs);
    final chipsEnd = chipsLeft + chipsWidth;
    final showsTab = chipsEnd + hintGap + tabHintWidth <= room;
    return [
      Positioned(
        left: geometry.contentLeft.toDouble(),
        top: 0,
        child: _brand(theme),
      ),
      Positioned(
        left: toggleLeft.toDouble(),
        top: 0,
        child: _toggle(
          theme,
          collapsed: split.collapsed,
          onTap: split.onToggle,
        ),
      ),
      if (!split.collapsed) ...[
        Positioned(
          left: chipsLeft.toDouble(),
          top: 0,
          width: math.max(0, math.min(chipsWidth, room - chipsLeft)).toDouble(),
          child: ClipRect(child: _tabs(split)),
        ),
        if (showsTab)
          Positioned(
            left: (chipsEnd + hintGap).toDouble(),
            top: 0,
            child: _tabHint(theme),
          ),
      ],
      Positioned(
        right: (gearInset - 1).toDouble(),
        top: 0,
        child: _gear(theme),
      ),
    ];
  }

  List<Component> _views(BuildContext context, ViewsContent views, int width) {
    final theme = AppTheme.of(context);
    final widthClass = SizeClass.of(context).width;
    final sidePadding = widthClass.sidePadding;
    final pill = widthClass == WidthClass.xs;
    final chipsWidth = pill
        ? _pillWidth(views.labels[views.activeIndex])
        : _labelsWidth(views.labels);
    final room = width - gearInset - gearGap;
    final layout = DropOrder(
      parts: [
        DropPart(TopBarPart.brand, ideal: brandWidth),
        const DropPart(TopBarPart.labelGap, ideal: labelGap),
        DropPart(TopBarPart.chips, ideal: chipsWidth),
        const DropPart(TopBarPart.hintGap, ideal: hintGap),
        DropPart(TopBarPart.tabHint, ideal: tabHintWidth),
      ],
      steps: topBarSteps,
    ).fit(room - sidePadding);
    return [
      Positioned(
        left: sidePadding.toDouble(),
        top: 0,
        width: math.max(0, room - sidePadding).toDouble(),
        child: ClipRect(
          child: Row(
            children: [
              if (layout.shows(TopBarPart.brand)) ...[
                _brand(theme),
                Text(' ' * labelGap),
              ],
              if (pill) _pill(theme, views) else _viewChips(views),
              if (layout.shows(TopBarPart.tabHint)) ...[
                Text(' ' * hintGap),
                _tabHint(theme),
              ],
            ],
          ),
        ),
      ),
      Positioned(
        right: (gearInset - 1).toDouble(),
        top: 0,
        child: _gear(theme),
      ),
    ];
  }

  static int _labelsWidth(List<String> labels) =>
      labels.fold(
        0,
        (sum, label) => sum + Chip.widthOf(label, closable: false),
      ) +
      chipGap * (labels.length - 1);

  static int _tabsWidth(List<TopBarTab> tabs) =>
      tabs.fold(
        0,
        (sum, tab) => sum + Chip.widthOf(tab.label, closable: tab.closable),
      ) +
      Chip.widthOf(newTab, closable: false) +
      chipGap * tabs.length;

  static int _pillWidth(String label) =>
      UnicodeWidth.stringWidth(_pillText(label));

  static String _pillText(String label) =>
      '${' ' * pillPadding}‹ $label ›${' ' * pillPadding}';

  Component _brand(AppThemeData theme) => RichText(
    text: TextSpan(
      children: [
        TextSpan(
          text: '♥ ',
          style: TextStyle(color: theme.accent.text),
        ),
        TextSpan(
          text: 'bestie',
          style: TextStyle(
            color: theme.textSecondary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    ),
    softWrap: false,
    maxLines: 1,
  );

  Component _tabHint(AppThemeData theme) => Text(
    tabHint,
    style: TextStyle(color: theme.textMuted, fontWeight: FontWeight.bold),
  );

  Component _gear(AppThemeData theme) => Hoverable(
    onTap: onConfig,
    builder: (context, {required hovered}) => Text(
      gear,
      style: TextStyle(
        color: hovered ? theme.accent.text : theme.textSecondary,
        backgroundColor: hovered ? theme.surfaceHover : theme.surfaceBase,
      ),
    ),
  );

  Component _configPill(AppThemeData theme, String title) => Hoverable(
    onTap: onConfig,
    builder: (context, {required hovered}) => Text(
      '${' ' * pillPadding}$title $gear${' ' * pillPadding}',
      style: TextStyle(
        color: theme.accent.onSolid,
        backgroundColor: theme.accent.solid,
        fontWeight: FontWeight.bold,
      ),
    ),
  );

  Component _toggle(
    AppThemeData theme, {
    required bool collapsed,
    required VoidCallback onTap,
  }) => Hoverable(
    onTap: onTap,
    builder: (context, {required hovered}) => Text(
      collapsed ? panesClosed : panesOpen,
      style: TextStyle(
        color: hovered ? theme.accent.text : theme.textMuted,
        backgroundColor: hovered ? theme.surfaceHover : theme.surfaceBase,
      ),
    ),
  );

  Component _pill(AppThemeData theme, ViewsContent views) => Container(
    color: theme.surfaceChip,
    child: Row(
      children: [
        Text(
          ' ' * pillPadding,
          style: TextStyle(backgroundColor: theme.surfaceChip),
        ),
        _arrow(theme, '‹', () => views.onCycle(-1)),
        Text(
          ' ${views.labels[views.activeIndex]} ',
          style: TextStyle(
            color: theme.text,
            backgroundColor: theme.surfaceChip,
            fontWeight: FontWeight.bold,
          ),
        ),
        _arrow(theme, '›', () => views.onCycle(1)),
        Text(
          ' ' * pillPadding,
          style: TextStyle(backgroundColor: theme.surfaceChip),
        ),
      ],
    ),
  );

  Component _arrow(AppThemeData theme, String glyph, VoidCallback onTap) =>
      Hoverable(
        onTap: onTap,
        builder: (context, {required hovered}) => Text(
          glyph,
          style: TextStyle(
            color: hovered ? theme.accent.text : theme.textMuted,
            backgroundColor: theme.surfaceChip,
          ),
        ),
      );

  Component _viewChips(ViewsContent views) => Row(
    children: [
      for (var index = 0; index < views.labels.length; index++) ...[
        if (index > 0) Text(' ' * chipGap),
        Chip(
          label: views.labels[index],
          active: index == views.activeIndex,
          onTap: () => views.onSelect(index),
        ),
      ],
    ],
  );

  Component _tabs(SplitContent split) => Row(
    children: [
      for (final tab in split.tabs) ...[
        Chip(
          label: tab.label,
          active: tab.id == split.activeId,
          onTap: () => split.onSelect(tab.id),
          onClose: tab.closable ? () => split.onClose(tab.id) : null,
        ),
        Text(' ' * chipGap),
      ],
      Chip(label: newTab, active: false, onTap: split.onNew),
    ],
  );
}
