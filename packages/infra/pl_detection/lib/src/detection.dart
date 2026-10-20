import 'package:val_highlight/val_highlight.dart';

/// Where the detector stands for one region of unmarked code.
sealed class DetectionState {
  const DetectionState();
}

/// Still weighing the candidates, line by line.
final class Scoring extends DetectionState {
  const Scoring._(this._rules, this._candidates, this._text, this.lines);

  final DetectionRules _rules;
  final List<_Candidate> _candidates;
  final String _text;

  /// How many complete lines have been scored.
  final int lines;

  /// The candidates still in the running, best first.
  Iterable<Grammar> get candidates =>
      _candidates.map((candidate) => candidate.grammar);

  /// Scores one more complete [line], locking when a leader is clear or
  /// the line cap is reached.
  DetectionState completeLine(String line) {
    if (lines == 0 && line.startsWith('#!')) {
      final locked = _shebangMatch(line.substring(2));
      if (locked != null) return Locked(locked);
    }
    final text = '$_text$line\n';
    final readings = [
      for (final candidate in _candidates) candidate.read(text, _text.length),
    ];
    final commented = readings.any((reading) => reading.isComment);
    final window = text.substring(_windowStart);
    for (final (index, candidate) in _candidates.indexed) {
      candidate.scoreLine(readings[index], window, commented: commented);
    }
    final ranked = List.of(_candidates)
      ..sort((left, right) => right.score.compareTo(left.score));
    final count = lines + 1;
    final kept = count == _rules.pruneAfterLines
        ? ranked.take(_rules.keep).toList()
        : ranked;
    final next = Scoring._(_rules, kept, text, count);
    if (count >= _rules.lineCap) return next.finish();
    if (count >= _rules.minimumLines && next._leaderIsClear) {
      return next.finish();
    }
    return next;
  }

  /// Settles on the best candidate, or plaintext when none scored enough.
  DetectionState finish() {
    final leader = _candidates.firstOrNull;
    if (leader == null || leader.score < _rules.minimumScore) {
      return const Plaintext();
    }
    return Locked(leader.grammar);
  }

  int get _windowStart {
    var start = _text.length;
    for (var lines = 1; lines < _rules.signatureLines && start > 0; lines++) {
      start = start < 2 ? 0 : _text.lastIndexOf('\n', start - 2) + 1;
    }
    return start;
  }

  bool get _leaderIsClear {
    final leader = _candidates.first.score;
    final runnerUp = _candidates.length > 1 ? _candidates[1].score : 0.0;
    return leader >= _rules.lockScore && leader >= runnerUp * _rules.lockMargin;
  }

  Grammar? _shebangMatch(String shebang) {
    for (final candidate in _candidates) {
      for (final name in candidate.grammar.shebangs) {
        final pattern = RegExp(
          '(^|[/\\s])${RegExp.escape(name)}(\\s|\$|[0-9.])',
        );
        if (pattern.hasMatch(shebang)) return candidate.grammar;
      }
    }
    return null;
  }
}

/// The region is [grammar].
final class Locked extends DetectionState {
  /// Settled on [grammar].
  const Locked(this.grammar);

  /// The detected grammar.
  final Grammar grammar;
}

/// The region is not code worth colouring.
final class Plaintext extends DetectionState {
  /// Nothing detected.
  const Plaintext();
}

/// The weights and thresholds the detector scores with.
final class DetectionRules {
  /// Rules with the defaults tuned on the detection corpus.
  const DetectionRules({
    this.signatureWeight = 10,
    this.keywordWeight = 1,
    this.invalidPenalty = 5,
    this.minimumScore = 3,
    this.minimumLines = 2,
    this.lockScore = 20,
    this.lockMargin = 1.5,
    this.lineCap = 40,
    this.pruneAfterLines = 3,
    this.keep = 12,
    this.signatureLines = 8,
  });

  /// Added once per signature pattern that matches.
  final double signatureWeight;

  /// Added per keyword, literal or built-in type token.
  final double keywordWeight;

  /// Subtracted per invalid token.
  final double invalidPenalty;

  /// The least a leader may score and still lock.
  final double minimumScore;

  /// Lines scored before a clear leader may lock.
  final int minimumLines;

  /// The score a clear leader needs.
  final double lockScore;

  /// How far ahead of the runner-up a clear leader must be.
  final double lockMargin;

  /// Lines after which the leader locks regardless.
  final int lineCap;

  /// The line count at which the field is cut down to [keep].
  final int pruneAfterLines;

  /// How many candidates survive the cut.
  final int keep;

  /// How many lines, up to and including the one just completed, a
  /// signature may span.
  final int signatureLines;
}

/// Guesses the grammar of unmarked code, line by line.
final class Detector {
  /// Detects among the detectable grammars in [grammars] under [rules].
  Detector(Iterable<Grammar> grammars, {this.rules = const DetectionRules()})
    : _grammars = [
        for (final grammar in grammars)
          if (grammar.detectable) grammar,
      ];

  /// The weights and thresholds in use.
  final DetectionRules rules;

  final List<Grammar> _grammars;
  late final Map<Grammar, List<RegExp>> _signatures = {
    for (final grammar in _grammars)
      grammar: [
        for (final pattern in grammar.signatures)
          RegExp(
            pattern,
            multiLine: true,
            caseSensitive: !grammar.caseInsensitive,
            unicode: grammar.unicode,
          ),
      ],
  };
  final Map<String, DetectionState> _memo = {};

  /// How many settled scans are remembered.
  static const memoSize = 16;

  /// A fresh scoring state for a new region.
  DetectionState get initial => Scoring._(
    rules,
    [
      for (final grammar in _grammars)
        _Candidate(grammar, rules, _signatures[grammar]!),
    ],
    '',
    0,
  );

  /// The state after the completed lines of [text], still [Scoring] while
  /// no leader is clear; a trailing partial line waits for its newline. A
  /// settled state holds for every text that extends its lines, and is
  /// remembered for them.
  DetectionState scan(String text) {
    final completed = text.substring(0, text.lastIndexOf('\n') + 1);
    for (final MapEntry(key: prefix, value: settled) in _memo.entries) {
      if (completed.startsWith(prefix)) return settled;
    }
    final state = _score(initial, completed.split('\n')..removeLast());
    if (state is Scoring) return state;
    if (_memo.length >= memoSize) _memo.remove(_memo.keys.first);
    return _memo[completed] = state;
  }

  /// Every line of [text] scored and settled.
  DetectionState detect(String text) {
    final tail = text.substring(text.lastIndexOf('\n') + 1);
    return switch (_score(scan(text), [if (tail.isNotEmpty) tail])) {
      final Scoring scoring => scoring.finish(),
      final settled => settled,
    };
  }

  static DetectionState _score(DetectionState from, List<String> lines) {
    var state = from;
    for (final line in lines) {
      if (state case final Scoring scoring) state = scoring.completeLine(line);
    }
    return state;
  }
}

final class _Candidate {
  _Candidate(this.grammar, this.rules, this.signatures)
    : highlighter = IncrementalHighlighter(language: grammar);

  final Grammar grammar;
  final DetectionRules rules;
  final IncrementalHighlighter highlighter;
  final List<RegExp> signatures;
  final Set<int> matched = {};
  double score = 0;

  /// Highlights through [text] and reads the line starting at [lineStart].
  _LineReading read(String text, int lineStart) =>
      _LineReading(highlighter.update(text), lineStart);

  /// Scores the line [reading] ends with, signatures run over [window], the
  /// last few lines. The tokens of a [commented] line, one some
  /// candidate reads as a comment, count for no one, since words in a
  /// comment are prose.
  void scoreLine(
    _LineReading reading,
    String window, {
    required bool commented,
  }) {
    for (var index = 0; index < signatures.length; index++) {
      if (!matched.contains(index) && signatures[index].hasMatch(window)) {
        matched.add(index);
        score += rules.signatureWeight;
      }
    }
    if (commented) return;
    for (final scope in reading.scopes) {
      if (scope.startsWith('keyword') ||
          scope.startsWith('literal') ||
          scope.startsWith('type.builtin')) {
        score += rules.keywordWeight;
      } else if (scope.startsWith('invalid')) {
        score -= rules.invalidPenalty;
      }
    }
  }
}

/// The scoped tokens of one line as a grammar read it.
final class _LineReading {
  const _LineReading(this._result, this._lineStart);

  final HighlightResult _result;
  final int _lineStart;

  /// The scope of each scoped token on the line, in order.
  Iterable<String> get scopes sync* {
    for (
      var token = _result.tokenAt(_lineStart);
      token < _result.tokenCount;
      token++
    ) {
      final scope = _result.scopes.scopeOf(_result.tokenStack(token));
      if (scope != null) yield scope;
    }
  }

  /// Whether the line opens with a comment.
  bool get isComment => scopes.firstOrNull?.startsWith('comment') ?? false;
}
