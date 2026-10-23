import 'dart:math' as math;

import 'package:bestie_ui/src/chrome/chip.dart';
import 'package:bestie_ui/src/chrome/key_hint.dart';
import 'package:bestie_ui/src/input/hoverable.dart';
import 'package:bestie_ui/src/layout/breakpoints.dart';
import 'package:bestie_ui/src/layout/drop_order.dart';
import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:bestie_ui/src/layout/size_class.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart';

part 'top_bar.mapper.dart';

/// Where the chat content and the workspace sit on a split screen, so the
/// top bar's brand, toggle and chips line up with them.
@model
@MappableClass()
final class TopBarGeometry with TopBarGeometryMappable {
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
}

/// One workspace tab as the top bar shows it.
@model
@immutable
final class TopBarTab {
  const TopBarTab({
    required this.id,
    required this.label,
    this.closable = false,
    this.placeholder = false,
  });

  final String id;
  final String label;
  final bool closable;

  /// Whether the tab keeps its cells but is not on offer: nothing drawn,
  /// nothing to click, so the chips after it never move.
  final bool placeholder;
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
    required this.views,
    required this.activeIndex,
    required this.onSelect,
    required this.onCycle,
  });

  final List<TopBarTab> views;
  final int activeIndex;
  final void Function(int index) onSelect;

  /// Called with +1 or -1 from the pill's arrows.
  final void Function(int delta) onCycle;
}

/// The split: the collapse toggle at the chat content's right edge, then the
/// Tab hint, the inspector's tabs and the shell tabs over the workspace.
/// Collapsed, the toggle tucks in beside the gear.
@model
final class SplitContent extends TopBarContent {
  const SplitContent({
    required this.geometry,
    required this.collapsed,
    required this.onToggle,
    required this.inspectorTabs,
    required this.shellTabs,
    required this.activeId,
    required this.onSelect,
    required this.onClose,
    required this.onNew,
  });

  final TopBarGeometry geometry;
  final bool collapsed;
  final VoidCallback onToggle;

  /// The pinned tabs, every one keeping its slot.
  final List<TopBarTab> inspectorTabs;

  /// One per open shell, closable.
  final List<TopBarTab> shellTabs;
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

/// The shell keys the top bar names, given up last to first as room runs
/// out.
enum ShellKey {
  nextTab,
  newShell,
  closeShell;

  /// Whether this key is among the first [named].
  bool isNamed(int named) => index < named;
}

/// What the S and XS top bar gives up, first to go first.
enum TopBarPart { brand, labelGap, chips, hintGap, tabHint, configKey }

const List<DropStep<TopBarPart>> topBarSteps = [
  DropStep.remove(TopBarPart.configKey),
  DropStep.remove(TopBarPart.tabHint),
  DropStep.remove(TopBarPart.hintGap),
  DropStep.remove(TopBarPart.brand),
  DropStep.remove(TopBarPart.labelGap),
];

/// Row 0: the brand at the left, the config gear one cell in from the right,
/// and between them the [content] the screen's size class calls for. The
/// gear and the split's toggle lead with their keys when there is room.
@view
class TopBar extends StatelessComponent {
  const TopBar({required this.content, required this.onConfig, super.key});

  final TopBarContent content;
  final VoidCallback onConfig;

  static const String brand = '♥ bestie';
  static const String gear = '⚙';
  static const String tabKey = 'Tab';
  static const KeyHint configHint = KeyHint('Ctrl+O', gear, icon: true);
  static const String toggleKey = 'Ctrl+D';
  static const KeyHint newShellHint = KeyHint('Ctrl+N', '+', icon: true);

  /// Steps the workspace tabs, named in the gap before the shells.
  static const String nextTabKey = 'Ctrl+T';

  /// Closes the shown shell, named in its chip's close button.
  static const String closeShellKey = 'Ctrl+W';
  static const String panesOpen = '─►';
  static const String panesClosed = '◄─';

  /// The gear's column from the right edge: the gear and one cell after it.
  static const int gearInset = 2;

  static final int brandWidth = UnicodeWidth.stringWidth(brand);
  static final int tabHintWidth = UnicodeWidth.stringWidth(tabKey);
  static final int toggleWidth = UnicodeWidth.stringWidth(panesOpen);

  /// The cells a key takes before its button, the space after it included.
  static final int configKeyWidth =
      UnicodeWidth.stringWidth(configHint.key) + 1;
  static final int toggleKeyWidth = UnicodeWidth.stringWidth(toggleKey) + 1;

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
    final brandRight = geometry.contentLeft + brandWidth + labelGap;
    final hintLeft = math.max(
      geometry.workspaceLeft,
      geometry.contentRight + toggleGap,
    );
    final chipsLeft = hintLeft + tabHintWidth + hintGap;
    final shellKeys =
        ShellKey.values.length -
        ShellKey.values.reversed
            .takeWhile(
              (key) =>
                  chipsLeft + _tabsWidth(split, named: key.index + 1) > room,
            )
            .length;
    final chipsWidth = _tabsWidth(split, named: shellKeys);
    final configKeyed = split.collapsed
        ? brandRight + toggleWidth + configKeyWidth <= room
        : chipsLeft + chipsWidth <= room - configKeyWidth;
    final toggleEnd = split.collapsed
        ? room - (configKeyed ? configKeyWidth : 0)
        : geometry.contentRight;
    final toggleKeyed = brandRight + toggleKeyWidth + toggleWidth <= toggleEnd;
    final toggleLeft =
        toggleEnd - toggleWidth - (toggleKeyed ? toggleKeyWidth : 0);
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
          keyed: toggleKeyed,
          onTap: split.onToggle,
        ),
      ),
      if (!split.collapsed) ...[
        Positioned(
          left: hintLeft.toDouble(),
          top: 0,
          child: RichText(text: keyHintKeySpan(tabKey, theme)),
        ),
        Positioned(
          left: chipsLeft.toDouble(),
          top: 0,
          width: math.max(0, math.min(chipsWidth, room - chipsLeft)).toDouble(),
          child: ClipRect(child: _tabs(theme, split, named: shellKeys)),
        ),
      ],
      Positioned(
        right: (gearInset - 1).toDouble(),
        top: 0,
        child: _gear(theme, keyed: configKeyed),
      ),
    ];
  }

  List<Component> _views(BuildContext context, ViewsContent views, int width) {
    final theme = AppTheme.of(context);
    final widthClass = SizeClass.of(context).width;
    final sidePadding = widthClass.sidePadding;
    final pill = widthClass == WidthClass.xs;
    final chipsWidth = pill
        ? _pillWidth(views.views[views.activeIndex].label)
        : _labelsWidth(views.views);
    final room = width - gearInset - gearGap;
    final layout = DropOrder(
      parts: [
        DropPart(TopBarPart.brand, ideal: brandWidth),
        const DropPart(TopBarPart.labelGap, ideal: labelGap),
        DropPart(TopBarPart.chips, ideal: chipsWidth),
        const DropPart(TopBarPart.hintGap, ideal: hintGap),
        DropPart(TopBarPart.tabHint, ideal: tabHintWidth),
        DropPart(TopBarPart.configKey, ideal: configKeyWidth),
      ],
      steps: topBarSteps,
    ).fit(room - sidePadding);
    final configKeyed = layout.shows(TopBarPart.configKey);
    final rowWidth = room - sidePadding - (configKeyed ? configKeyWidth : 0);
    return [
      Positioned(
        left: sidePadding.toDouble(),
        top: 0,
        width: math.max(0, rowWidth).toDouble(),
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
                RichText(text: keyHintKeySpan(tabKey, theme)),
              ],
            ],
          ),
        ),
      ),
      Positioned(
        right: (gearInset - 1).toDouble(),
        top: 0,
        child: _gear(theme, keyed: configKeyed),
      ),
    ];
  }

  static int _labelsWidth(List<TopBarTab> views) =>
      views.fold(
        0,
        (sum, view) => sum + Chip.widthOf(view.label, closable: false),
      ) +
      chipGap * (views.length - 1);

  /// The inspector's tabs, the group gap, then every shell tab and the `+`,
  /// with the first [named] [ShellKey]s that work them.
  static int _tabsWidth(SplitContent split, {required int named}) =>
      _labelsWidth(split.inspectorTabs) +
      _groupGapWidth(split, named: named) +
      split.shellTabs.fold<int>(
        0,
        (sum, tab) =>
            sum +
            Chip.widthOf(
              tab.label,
              closable: tab.closable,
              closeKey: _closeKeyOf(split, tab, named: named),
            ),
      ) +
      KeyHintButton.widthOf(
        newShellHint,
        keyed: ShellKey.newShell.isNamed(named),
        chip: true,
      ) +
      chipGap * split.shellTabs.length;

  /// Between the pinned tabs and the shells: [nextTabKey] while there are
  /// shells to step to and room to name it, a blank otherwise.
  static int _groupGapWidth(SplitContent split, {required int named}) =>
      _namesNextTab(split, named: named)
      ? 2 * hintGap + UnicodeWidth.stringWidth(nextTabKey)
      : tabGroupGap;

  static bool _namesNextTab(SplitContent split, {required int named}) =>
      ShellKey.nextTab.isNamed(named) && split.shellTabs.isNotEmpty;

  /// The shown shell names the key that closes it, room allowing.
  static String? _closeKeyOf(
    SplitContent split,
    TopBarTab tab, {
    required int named,
  }) =>
      ShellKey.closeShell.isNamed(named) &&
          tab.closable &&
          tab.id == split.activeId
      ? closeShellKey
      : null;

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

  Component _gear(AppThemeData theme, {required bool keyed}) => KeyHintButton(
    hint: configHint,
    onTap: onConfig,
    keyed: keyed,
    ink: theme.textSecondary,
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
    required bool keyed,
    required VoidCallback onTap,
  }) => KeyHintButton(
    hint: KeyHint(
      toggleKey,
      collapsed ? panesClosed : panesOpen,
      icon: true,
    ),
    onTap: onTap,
    keyed: keyed,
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
          ' ${views.views[views.activeIndex].label} ',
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
      for (final (index, view) in views.views.indexed) ...[
        if (index > 0) Text(' ' * chipGap),
        if (view.placeholder)
          Chip.spacer(view.label)
        else
          Chip(
            label: view.label,
            active: index == views.activeIndex,
            onTap: () => views.onSelect(index),
          ),
      ],
    ],
  );

  Component _tabs(
    AppThemeData theme,
    SplitContent split, {
    required int named,
  }) => Row(
    children: [
      for (final (index, tab) in split.inspectorTabs.indexed) ...[
        if (index > 0) Text(' ' * chipGap),
        if (tab.placeholder)
          Chip.spacer(tab.label)
        else
          _tab(split, tab, named: named),
      ],
      if (!_namesNextTab(split, named: named))
        Text(' ' * tabGroupGap)
      else
        RichText(
          text: TextSpan(
            children: [
              TextSpan(text: ' ' * hintGap),
              keyHintKeySpan(nextTabKey, theme),
              TextSpan(text: ' ' * hintGap),
            ],
          ),
        ),
      for (final tab in split.shellTabs) ...[
        _tab(split, tab, named: named),
        Text(' ' * chipGap),
      ],
      KeyHintButton(
        hint: newShellHint,
        onTap: split.onNew,
        keyed: ShellKey.newShell.isNamed(named),
        chip: true,
      ),
    ],
  );

  Component _tab(
    SplitContent split,
    TopBarTab tab, {
    required int named,
  }) => Chip(
    label: tab.label,
    active: tab.id == split.activeId,
    onTap: () => split.onSelect(tab.id),
    onClose: tab.closable ? () => split.onClose(tab.id) : null,
    closeKey: _closeKeyOf(split, tab, named: named),
  );
}
