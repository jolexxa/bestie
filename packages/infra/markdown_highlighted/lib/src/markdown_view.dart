import 'package:markdown_highlighted/src/internal/backdrop.dart';
import 'package:markdown_highlighted/src/internal/incremental_markdown_parser.dart';
import 'package:markdown_highlighted/src/internal/markdown_block.dart';
import 'package:markdown_highlighted/src/markdown_builders.dart';
import 'package:markdown_highlighted/src/markdown_scope.dart';
import 'package:markdown_highlighted/src/markdown_visitor.dart';
import 'package:markdown_highlighted/src/theme/highlight_theme.dart';
import 'package:markdown_highlighted/src/theme/markdown_theme.dart';
import 'package:markdown_highlighted/src/theme/math_theme.dart';
import 'package:markdown_highlighted/src/wide_block_room.dart';
import 'package:nocterm/nocterm.dart';

/// Renders a markdown document with syntax-highlighted code blocks and
/// optional diff rendering.
///
/// Parses [data] with GitHub-flavored markdown, walks the AST through a
/// [MarkdownVisitor], and lays the result out as a column of block
/// components — prose paragraphs, backdropped code blocks, rules, centred
/// math, tables. Each block is its own selectable with locally-indexed
/// selection, so a pane resize can reflow layout without shifting the
/// selectable text of any block: width never appears in a block's text.
///
/// As [data] grows, only its unsettled tail is parsed and visited again; the
/// blocks of every settled top-level node are kept.
///
/// Code blocks and inline code spans are routed through [builders] — pass
/// [MarkdownBuilders.defaults] (the default) to get syntax highlighting and
/// auto-routing of ` ```diff ` fences through `diffSpan`.
class MarkdownView extends StatefulComponent {
  /// Creates a markdown view.
  const MarkdownView(
    this.data, {
    super.key,
    this.theme,
    this.builders,
    this.highlightTheme,
    this.mathTheme,
    this.streaming = false,
  });

  /// The markdown source.
  final String data;

  /// Whether [data] is still growing.
  final bool streaming;

  /// Overrides for this view on top of the enclosing [MarkdownScope]'s prose
  /// theme, which itself layers over [MarkdownTheme.terminal].
  final MarkdownTheme? theme;

  /// Code block + inline code rendering hooks. When `null`, defaults to
  /// [MarkdownBuilders.defaults] (uses [highlightTheme]).
  final MarkdownBuilders? builders;

  /// Highlight theme for the auto-supplied [MarkdownBuilders.defaults] when
  /// [builders] is null; ignored when [builders] is non-null. When `null`,
  /// taken from the enclosing [MarkdownScope].
  final HighlightTheme? highlightTheme;

  /// Styling for display math. When `null`, taken from the enclosing
  /// [MarkdownScope] — and [MathTheme.none] where there is none, which
  /// renders math exactly as it would without colorization.
  final MathTheme? mathTheme;

  @override
  State<MarkdownView> createState() => _MarkdownViewState();
}

class _MarkdownViewState extends State<MarkdownView> {
  final _parser = IncrementalMarkdownParser();
  MarkdownParse _parse = const MarkdownParse(nodes: [], stableCount: 0);
  List<List<MarkdownBlock>> _blocksByNode = const [];
  List<MarkdownBlock> _blocks = const [];
  late MarkdownVisitor _visitor;
  late MarkdownTheme _effectiveTheme;
  var _bound = false;

  String? _lastData;
  MarkdownTheme? _lastTheme;
  MarkdownTheme? _lastScopeTheme;
  MarkdownBuilders? _lastBuilders;
  HighlightTheme? _lastHighlightTheme;
  MathTheme? _lastMathTheme;
  int? _lastMaxWidth;
  bool? _lastStreaming;

  @override
  Component build(BuildContext context) {
    final styles = MarkdownScope.of(context);
    final mathTheme = component.mathTheme ?? styles.math;
    final scopeTheme = styles.markdown;
    final highlightTheme = component.highlightTheme ?? styles.highlight;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth.toInt()
            : null;

        final settingsChanged =
            !_bound ||
            component.theme != _lastTheme ||
            scopeTheme != _lastScopeTheme ||
            component.builders != _lastBuilders ||
            highlightTheme != _lastHighlightTheme ||
            mathTheme != _lastMathTheme ||
            component.streaming != _lastStreaming ||
            maxWidth != _lastMaxWidth;
        final dataChanged = component.data != _lastData;

        if (settingsChanged) {
          _bindVisitor(scopeTheme, highlightTheme, mathTheme, maxWidth);
        }
        if (dataChanged) {
          _lastData = component.data;
          _parse = _parser.update(component.data);
        }
        if (settingsChanged || dataChanged) {
          _layOut(keeping: settingsChanged ? 0 : _parse.stableCount);
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, block) in _blocks.indexed) ...[
              if (index > 0 && _blocks[index - 1] is! HeadingBlock)
                const SizedBox(height: 1),
              _buildBlock(block),
            ],
          ],
        );
      },
    );
  }

  /// The visitor's settings decide every block's spans, so a change to any
  /// of them re-visits the whole document while the parse is kept.
  void _bindVisitor(
    MarkdownTheme scopeTheme,
    HighlightTheme highlightTheme,
    MathTheme mathTheme,
    int? maxWidth,
  ) {
    _bound = true;
    _lastTheme = component.theme;
    _lastScopeTheme = scopeTheme;
    _lastBuilders = component.builders;
    _lastHighlightTheme = highlightTheme;
    _lastMathTheme = mathTheme;
    _lastMaxWidth = maxWidth;
    _lastStreaming = component.streaming;

    final scoped = MarkdownTheme.terminal().merge(scopeTheme);
    final overrides = component.theme;
    _effectiveTheme = overrides == null ? scoped : scoped.merge(overrides);
    _visitor = MarkdownVisitor(
      theme: _effectiveTheme,
      builders:
          component.builders ??
          MarkdownBuilders.defaults(theme: highlightTheme),
      mathTheme: mathTheme,
      maxWidth: maxWidth,
      codeBlockBackground: highlightTheme.background,
      streaming: component.streaming,
    );
  }

  /// Keeps the blocks of the first [keeping] nodes and visits the rest.
  void _layOut({required int keeping}) {
    final nodes = _parse.nodes;
    _blocksByNode = [
      ..._blocksByNode.take(keeping),
      for (var index = keeping; index < nodes.length; index++)
        _visitor.blocksFor(nodes[index], last: index == nodes.length - 1),
    ];
    _blocks = [for (final blocks in _blocksByNode) ...blocks];
  }

  /// One row of text over the effective paragraph style — the cascade every
  /// block inherited from the document root when it was a single paragraph.
  Component _richText(InlineSpan span, {bool softWrap = true}) => RichText(
    text: TextSpan(style: _effectiveTheme.paragraphStyle, children: [span]),
    softWrap: softWrap,
  );

  /// A heading over its rule. The rule is paint only and sits flush left,
  /// as wide as the heading's text.
  Component _ruled(InlineSpan span, HeadingRule rule) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _richText(span),
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: rule.width.toDouble(),
          child: Divider(
            style: rule.style,
            color:
                rule.color ??
                _effectiveTheme.paragraphStyle?.color ??
                Color.defaultColor,
          ),
        ),
      ),
    ],
  );

  /// [block] centered on the view and free to spill into its bleed.
  Component _wide(Component block) {
    final bleed = WideBlockRoom.of(context);
    if (bleed == 0) return block;
    return LayoutBuilder(
      builder: (context, constraints) => OverflowBox(
        maxWidth: constraints.maxWidth + 2 * bleed,
        child: block,
      ),
    );
  }

  Component _buildBlock(MarkdownBlock block) {
    switch (block) {
      case ProseBlock(:final span):
      case TableBlock(:final span):
        return _richText(span);
      case HeadingBlock(:final span, :final rule):
        return rule == null ? _richText(span) : _ruled(span, rule);
      case CodeBlock(:final span, :final background):
        return paintBackdrop(_richText(span), background);
      case RuleBlock():
        return const Divider(color: Colors.grey);
      case MathBlock(:final span):
        return _wide(
          Center(
            child: ClipRect(child: _richText(span, softWrap: false)),
          ),
        );
    }
  }
}
