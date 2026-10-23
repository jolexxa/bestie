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
/// Ctrl+T hint, the inspector's tabs and the shell tabs over the workspace,
/// wrapping onto more rows as they run out of room. Collapsed, the toggle
/// tucks in beside the gear.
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

/// What the S and XS top bar gives up, first to go first.
enum TopBarPart { brand, labelGap, chips, hintGap, nextTabHint, configKey }

const List<DropStep<TopBarPart>> topBarSteps = [
  DropStep.remove(TopBarPart.configKey),
  DropStep.remove(TopBarPart.nextTabHint),
  DropStep.remove(TopBarPart.hintGap),
  DropStep.remove(TopBarPart.brand),
  DropStep.remove(TopBarPart.labelGap),
];

/// Row 0: the brand at the left, the config gear one cell in from the right,
/// and between them the [content] the screen's size class calls for. The
/// split's toggle leads with its key when there is room; the gear, the `+`
/// and the shown shell's `×` name theirs while hovered. One thing is hovered
/// at a time, so every row keeps [revealWidth] free for the key it names.
/// Split tabs that run out of room wrap onto further rows, as many as [rows]
/// allows.
@view
class TopBar extends StatelessComponent {
  const TopBar({
    required this.content,
    required this.onConfig,
    this.rows = topBarRows,
    super.key,
  });

  final TopBarContent content;
  final VoidCallback onConfig;
  final int rows;

  static const String brand = '♥ bestie';
  static const String gear = '⚙';
  static const KeyHint configHint = KeyHint('Ctrl+O', gear, icon: true);
  static const String toggleKey = 'Ctrl+D';
  static const KeyHint newShellHint = KeyHint('Ctrl+N', '+', icon: true);

  /// Steps the workspace tabs, named before them.
  static const String nextTabKey = 'Ctrl+T';

  /// Closes the shown shell, named in its chip's hovered close button.
  static const String closeShellKey = 'Ctrl+W';
  static const String panesOpen = '─►';
  static const String panesClosed = '◄─';

  /// The gear's column from the right edge: the gear and one cell after it.
  static const int gearInset = 2;

  static final int brandWidth = UnicodeWidth.stringWidth(brand);
  static final int nextTabHintWidth = UnicodeWidth.stringWidth(nextTabKey);
  static final int toggleWidth = UnicodeWidth.stringWidth(panesOpen);

  /// The cells a key takes before its button, the space after it included.
  static final int configKeyWidth =
      UnicodeWidth.stringWidth(configHint.key) + 1;
  static final int toggleKeyWidth = UnicodeWidth.stringWidth(toggleKey) + 1;

  /// The cells the widest key named on hover takes, its space included.
  static final int revealWidth = [
    configHint.key,
    newShellHint.key,
    closeShellKey,
  ].map((key) => UnicodeWidth.stringWidth(key) + 1).reduce(math.max);

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return Container(
      color: theme.surfaceBase,
      child: SizedBox(
        height: rows.toDouble(),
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

  /// Rows the [content] wants at [width]: an open split's tabs wrap.
  static int rowsFor(TopBarContent content, int width) => switch (content) {
    final SplitContent split when !split.collapsed => _SplitLayout(
      split,
      width,
    ).tabRows.length,
    _ => topBarRows,
  };

  List<Component> _split(
    BuildContext context,
    SplitContent split,
    TopBarGeometry geometry,
    int width,
  ) {
    final theme = AppTheme.of(context);
    final layout = _SplitLayout(split, width);
    final room = layout.room;
    final brandRight = geometry.contentLeft + brandWidth + labelGap;
    final toggleEnd = split.collapsed
        ? room - configKeyWidth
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
          left: layout.hintLeft.toDouble(),
          top: 0,
          child: RichText(text: keyHintKeySpan(nextTabKey, theme)),
        ),
        for (final (index, row) in layout.tabRows.take(rows).indexed)
          Positioned(
            left: layout.chipsLeft.toDouble(),
            top: index.toDouble(),
            width: math.max(0, layout.room - layout.chipsLeft).toDouble(),
            child: ClipRect(child: _tabRow(split, row)),
          ),
      ],
      Positioned(
        right: (gearInset - 1).toDouble(),
        top: 0,
        child: _gear(theme, keyed: true),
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
        DropPart(TopBarPart.nextTabHint, ideal: nextTabHintWidth),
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
              if (layout.shows(TopBarPart.nextTabHint)) ...[
                Text(' ' * hintGap),
                RichText(text: keyHintKeySpan(nextTabKey, theme)),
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
    revealKey: true,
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

  Component _tabRow(SplitContent split, List<_TabSlot> row) => Row(
    children: [
      for (final (index, slot) in row.indexed) ...[
        if (index > 0) Text(' ' * slot.gap),
        switch (slot.tab) {
          null => KeyHintButton(
            hint: newShellHint,
            onTap: split.onNew,
            revealKey: true,
            chip: true,
          ),
          final tab when tab.placeholder => Chip.spacer(tab.label),
          final tab => Chip(
            label: tab.label,
            active: tab.id == split.activeId,
            onTap: () => split.onSelect(tab.id),
            onClose: tab.closable ? () => split.onClose(tab.id) : null,
            closeKey: _SplitLayout.closeKeyOf(split, tab),
          ),
        },
      ],
    ],
  );
}

/// One item along the split's tab strip: a tab, or the `+` when [tab] is
/// null, with the [gap] it keeps from the item before it on the same row.
final class _TabSlot {
  const _TabSlot({required this.tab, required this.gap, required this.width});

  final TopBarTab? tab;
  final int gap;

  /// Cells the item takes at rest.
  final int width;
}

/// Where an open split's tab strip sits on the bar and how it wraps: rows
/// after the first start under the first chip, each keeping
/// [TopBar.revealWidth] free.
final class _SplitLayout {
  _SplitLayout(this.split, int width)
    : room = width - TopBar.gearInset - gearGap;

  final SplitContent split;
  final int room;

  int get hintLeft => math.max(
    split.geometry.workspaceLeft,
    split.geometry.contentRight + toggleGap,
  );

  int get chipsLeft => hintLeft + TopBar.nextTabHintWidth + hintGap;

  /// Cells a row lays tabs out in.
  int get rowRoom => room - chipsLeft - TopBar.revealWidth;

  /// The shown shell names the key that closes it.
  static String? closeKeyOf(SplitContent split, TopBarTab tab) =>
      tab.closable && tab.id == split.activeId ? TopBar.closeShellKey : null;

  /// The inspector's tabs, the group gap, then every shell tab and the `+`.
  List<_TabSlot> get _slots => [
    for (final (index, tab) in split.inspectorTabs.indexed)
      _TabSlot(
        tab: tab,
        gap: index == 0 ? 0 : chipGap,
        width: Chip.widthOf(tab.label, closable: tab.closable),
      ),
    for (final (index, tab) in split.shellTabs.indexed)
      _TabSlot(
        tab: tab,
        gap: index == 0 ? tabGroupGap : chipGap,
        width: Chip.widthOf(tab.label, closable: tab.closable),
      ),
    _TabSlot(
      tab: null,
      gap: split.shellTabs.isEmpty ? tabGroupGap : chipGap,
      width: KeyHintButton.widthOf(
        TopBar.newShellHint,
        keyed: false,
        chip: true,
      ),
    ),
  ];

  /// The strip laid out greedily, a row never starting with a gap.
  late final List<List<_TabSlot>> tabRows = () {
    final rows = <List<_TabSlot>>[[]];
    var used = 0;
    for (final slot in _slots) {
      final gap = rows.last.isEmpty ? 0 : slot.gap;
      if (rows.last.isNotEmpty && used + gap + slot.width > rowRoom) {
        rows.add([]);
        used = 0;
      } else {
        used += gap;
      }
      rows.last.add(slot);
      used += slot.width;
    }
    return rows;
  }();
}
