import 'package:bestie_chat_view/src/view/components/agents_zone/zone_readings.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// A tray's header row: its [title], an optional [subtitle] and [reading]
/// beside it, and the [hints] that fit on the right.
@view
class ZoneTrayHeader extends StatelessComponent {
  const ZoneTrayHeader({
    required this.title,
    this.subtitle,
    this.reading,
    this.hints = const [],
    super.key,
  });

  final String title;
  final String? subtitle;
  final Component? reading;
  final List<KeyHint> hints;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final subtitle = this.subtitle;
    final reading = this.reading;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: barInset.toDouble()),
      child: Row(
        children: [
          Text(title, style: theme.heading(HeadingLevel.minor)),
          if (subtitle != null)
            Text(' $subtitle', style: TextStyle(color: theme.textFaint)),
          if (reading != null) ...[
            SizedBox(width: labelGap.toDouble()),
            reading,
          ],
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => Align(
                alignment: Alignment.centerRight,
                child: KeyHintLine(
                  fitHints(hints, constraints.maxWidth.toInt() - hintGap),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A raised tray: its [header], then [rows] in [height] rows, scrolling
/// under [controller] with a scrollbar once they overflow, keeping the row
/// at [highlight] in view, or [empty] when there are none.
@view
class ZoneTray extends StatelessComponent {
  const ZoneTray({
    required this.header,
    required this.rows,
    required this.height,
    required this.controller,
    required this.highlight,
    this.empty,
    super.key,
  });

  final Component header;
  final List<Component> rows;
  final int height;
  final ScrollController controller;
  final int highlight;
  final String? empty;

  bool get overflows => rows.length > height;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    if (overflows) _keepHighlightVisible();
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isEmpty && empty != null)
          Padding(
            padding: EdgeInsets.only(left: 2 * barInset.toDouble()),
            child: Text(empty!, style: TextStyle(color: theme.textFaint)),
          ),
        ...rows,
      ],
    );
    return Container(
      color: theme.surfaceRaised,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: 1, child: header),
          SizedBox(
            height: height.toDouble(),
            child: overflows
                ? AppScrollbar(
                    controller: controller,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: controller,
                      child: list,
                    ),
                  )
                : list,
          ),
        ],
      ),
    );
  }

  void _keepHighlightVisible() =>
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => controller.ensureVisible(
          itemOffset: highlight.toDouble(),
          itemExtent: 1,
        ),
      );
}
