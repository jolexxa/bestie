// The sample app the e2e driver spawns under a PTY: one editor filling the
// screen, with a status line that reports the selection and the version so
// a scenario can assert on state that is not visible as text.
import 'dart:async';
import 'dart:io';

import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:pl_detection/pl_detection.dart';
import 'package:val_highlight/languages/all.dart';
import 'package:val_highlight/themes/dark.dart';
import 'package:val_highlight/val_highlight.dart';

Future<void> main(List<String> args) async {
  final options = _Options.parse(args);
  final grammar = switch (options.grammar) {
    null => null,
    final name => _languages.lookup(name),
  };
  if (options.grammar != null && grammar == null) {
    stderr.writeln('no grammar called ${options.grammar}');
    exit(2);
  }
  final text = options.path == null
      ? ''
      : File(options.path!).readAsStringSync();
  await runApp(
    _Sample(options: options, grammar: grammar, text: text),
    enableHotReload: false,
  );
}

final LanguageRegistry _languages = allLanguagesRegistry();

/// The sample's palette: the highlighter's dark theme under the chip and
/// remote styles.
final _theme = EditorTheme(
  highlight: {
    for (final MapEntry(key: scope, value: style) in darkTheme.styles.entries)
      themeScopeFor(scope): _textStyleOf(style),
  },
  chip: const TextStyle(backgroundColor: Colors.blue),
  remote: const {'ai': TextStyle(backgroundColor: Colors.magenta)},
);

TextStyle _textStyleOf(Style style) => TextStyle(
  color: _colorOf(style.color),
  backgroundColor: _colorOf(style.background),
  fontWeight: style.bold ?? false ? FontWeight.bold : null,
  fontStyle: style.italic ?? false ? FontStyle.italic : null,
  decoration: switch ((
    style.underline ?? false,
    style.strikethrough ?? false,
  )) {
    (true, true) => TextDecoration.combine(
      const [TextDecoration.underline, TextDecoration.lineThrough],
    ),
    (true, false) => TextDecoration.underline,
    (false, true) => TextDecoration.lineThrough,
    (false, false) => null,
  },
);

Color? _colorOf(int? argb) => argb == null
    ? null
    : Color.fromRGB((argb >> 16) & 0xff, (argb >> 8) & 0xff, argb & 0xff);

/// What the driver asked for on the command line.
final class _Options {
  const _Options({
    required this.path,
    required this.indent,
    required this.resolve,
    required this.ai,
    required this.detect,
    required this.grammar,
    required this.lines,
  });

  factory _Options.parse(List<String> args) {
    String? path;
    var indent = false;
    var resolve = false;
    var ai = false;
    var detect = false;
    String? grammar;
    int? lines;
    for (var index = 0; index < args.length; index++) {
      switch (args[index]) {
        case '--open':
          path = args[++index];
        case '--indent':
          indent = true;
        case '--lines':
          lines = int.parse(args[++index]);
        case '--resolve':
          resolve = true;
        case '--ai':
          ai = true;
        case '--detect':
          detect = true;
        case '--grammar':
          grammar = args[++index];
      }
    }
    return _Options(
      path: path,
      indent: indent,
      resolve: resolve,
      ai: ai,
      detect: detect,
      grammar: grammar,
      lines: lines,
    );
  }

  final String? path;
  final bool indent;
  final bool resolve;
  final bool ai;
  final bool detect;
  final String? grammar;
  final int? lines;
}

/// What the sample AI peer streams after the text, one chunk at a time.
const _chunks = [' alpha', ' bravo', ' charlie'];
const _chunkInterval = Duration(milliseconds: 500);

/// The bodies the sample app's `@` and `/` tokens resolve to.
const _resolvers = [
  MapResolver(Sigil('@'), {
    'readme.md': 'README',
    'recipes/': 'recipes',
    'src/main.dart': 'main',
  }),
  MapResolver(Sigil('/', firstTokenOnly: true), {
    'help': 'help',
    'clear': 'clear',
  }),
];

class _Sample extends StatefulComponent {
  const _Sample({
    required this.options,
    required this.grammar,
    required this.text,
  });

  final _Options options;
  final Grammar? grammar;
  final String text;

  @override
  State<_Sample> createState() => _SampleState();
}

class _SampleState extends State<_Sample> {
  late final EditorController _controller = EditorController(
    text: component.text,
  )..addListener(_changed);

  late final Detector? _detector = component.options.detect
      ? Detector(allLanguages)
      : null;
  final _copied = <String>[];
  Authority? _authority;
  Timer? _streaming;

  @override
  void initState() {
    super.initState();
    if (component.options.ai) _startStreaming();
  }

  /// Streams the sample chunks after the opened text as an AI peer.
  void _startStreaming() {
    final authority = _authority = Authority(_controller);
    final stream = AiPeer(authority).stream(
      authority.text.length,
      readAt: authority.version,
    );
    var sent = 0;
    _streaming = Timer.periodic(_chunkInterval, (timer) {
      stream.write(_chunks[sent++]);
      if (sent == _chunks.length) timer.cancel();
    });
  }

  @override
  void dispose() {
    _streaming?.cancel();
    _authority?.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Component build(BuildContext context) {
    final selection = _controller.selection.main;
    final remote = _authority?.cursors.all.firstOrNull;
    final status =
        'sel ${selection.anchor}..${selection.head} '
        'v${_controller.version} copied ${_copied.length}'
        '${remote == null ? '' : ' ai ${remote.head}'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Editor(
            controller: _controller,
            focused: true,
            maxLines: component.options.lines,
            placeholder: 'type here',
            indent: component.options.indent
                ? const IndentPolicy(unit: '  ')
                : const IndentPolicy.off(),
            onCopy: (text) => setState(() => _copied.add(text)),
            resolvers: component.options.resolve ? _resolvers : const [],
            grammar: component.grammar,
            languages: _languages,
            detector: _detector,
            theme: _theme,
            remoteCursors: _authority?.cursors,
          ),
        ),
        Text(status, style: const TextStyle(reverse: true)),
      ],
    );
  }
}
