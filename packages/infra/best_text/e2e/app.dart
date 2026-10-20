// The sample app the e2e driver spawns under a PTY: one editor filling the
// screen, with a status line that reports the selection and the version so
// a scenario can assert on state that is not visible as text.
import 'dart:io';

import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';

Future<void> main(List<String> args) async {
  final options = _Options.parse(args);
  final text = options.path == null
      ? ''
      : File(options.path!).readAsStringSync();
  await runApp(_Sample(options: options, text: text), enableHotReload: false);
}

/// What the driver asked for on the command line.
final class _Options {
  const _Options({
    required this.path,
    required this.indent,
    required this.resolve,
    required this.lines,
  });

  factory _Options.parse(List<String> args) {
    String? path;
    var indent = false;
    var resolve = false;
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
      }
    }
    return _Options(
      path: path,
      indent: indent,
      resolve: resolve,
      lines: lines,
    );
  }

  final String? path;
  final bool indent;
  final bool resolve;
  final int? lines;
}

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
  const _Sample({required this.options, required this.text});

  final _Options options;
  final String text;

  @override
  State<_Sample> createState() => _SampleState();
}

class _SampleState extends State<_Sample> {
  late final EditorController _controller = EditorController(
    text: component.text,
  )..addListener(_changed);

  final _copied = <String>[];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Component build(BuildContext context) {
    final selection = _controller.selection.main;
    final status =
        'sel ${selection.anchor}..${selection.head} '
        'v${_controller.version} copied ${_copied.length}';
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
            theme: const EditorTheme(
              chip: TextStyle(backgroundColor: Colors.blue),
            ),
          ),
        ),
        Text(status, style: const TextStyle(reverse: true)),
      ],
    );
  }
}
