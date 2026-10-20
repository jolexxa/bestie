import 'dart:math' as math;

import 'package:meta/meta.dart';

/// Which side of an insertion a mapped position lands on.
enum Bias {
  /// The position stays before text inserted at it.
  before,

  /// The position moves past text inserted at it.
  after,
}

/// One replacement: the text in `[from, to)` becomes [insert].
@immutable
final class Change {
  /// The text in `[from, to)` becomes [insert].
  const Change({required this.from, required this.to, required this.insert});

  /// An insertion at [offset].
  const Change.insert(int offset, String text)
    : from = offset,
      to = offset,
      insert = text;

  /// A deletion of `[from, to)`.
  const Change.delete({required this.from, required this.to}) : insert = '';

  /// Where the replaced span starts.
  final int from;

  /// Where the replaced span ends.
  final int to;

  /// What replaces the span.
  final String insert;

  @override
  bool operator ==(Object other) =>
      other is Change &&
      other.from == from &&
      other.to == to &&
      other.insert == insert;

  @override
  int get hashCode => Object.hash(from, to, insert);

  @override
  String toString() => 'Change($from..$to → ${_quote(insert)})';
}

/// Visits one change as spans of the old and new documents.
typedef ChangeVisitor =
    void Function(int fromA, int toA, int fromB, int toB, String inserted);

/// A set of replacements against a document of a known length.
///
/// Change sets compose, map through each other, invert, and map positions
/// with a [Bias], so one value can anchor cursors and decorations, drive
/// layout invalidation, and be undone.
@immutable
final class ChangeSet {
  const ChangeSet._(this._sections, this._inserted);

  /// A set that changes nothing in a document of [length].
  ChangeSet.empty(int length)
    : this._(length == 0 ? const [] : [length, -1], const []);

  /// The set that applies [changes], given in any order, to a document of
  /// [length]. Overlapping changes apply in the order given.
  factory ChangeSet.of(Iterable<Change> changes, int length) {
    var sections = <int>[];
    var inserted = <String>[];
    var position = 0;
    ChangeSet? total;

    void flush({required bool force}) {
      if (!force && sections.isEmpty) return;
      if (position < length) _addSection(sections, length - position, -1);
      final set = ChangeSet._(sections, inserted);
      final sum = total;
      total = sum == null ? set : sum.compose(set.map(sum));
      sections = [];
      inserted = [];
      position = 0;
    }

    for (final change in changes) {
      assert(
        change.from >= 0 && change.from <= change.to && change.to <= length,
        'Change ${change.from}..${change.to} is outside a document of $length',
      );
      if (change.from < position) flush(force: false);
      if (change.from > position) {
        _addSection(sections, change.from - position, -1);
      }
      _addSection(sections, change.to - change.from, change.insert.length);
      _addInsert(inserted, sections, change.insert);
      position = change.to;
    }
    flush(force: total == null);
    return total!;
  }

  /// Alternating `(length, inserted)` pairs; an inserted value of -1 marks
  /// a span the set keeps as is.
  final List<int> _sections;

  /// The text each replacing section inserts, by section index.
  final List<String> _inserted;

  /// The length of the document this set applies to.
  int get length {
    var total = 0;
    for (var index = 0; index < _sections.length; index += 2) {
      total += _sections[index];
    }
    return total;
  }

  /// The length of the document after this set.
  int get newLength {
    var total = 0;
    for (var index = 0; index < _sections.length; index += 2) {
      final inserted = _sections[index + 1];
      total += inserted < 0 ? _sections[index] : inserted;
    }
    return total;
  }

  /// True when the set replaces nothing.
  bool get isEmpty {
    for (var index = 1; index < _sections.length; index += 2) {
      if (_sections[index] >= 0) return false;
    }
    return true;
  }

  /// The replacements in document order, against the original document.
  List<Change> get changes {
    final result = <Change>[];
    iterChanges((fromA, toA, fromB, toB, inserted) {
      result.add(Change(from: fromA, to: toA, insert: inserted));
    });
    return result;
  }

  /// Calls [visit] for every replaced span, merging adjacent replacements.
  void iterChanges(ChangeVisitor visit) {
    var positionA = 0;
    var positionB = 0;
    var index = 0;
    while (index < _sections.length) {
      var span = _sections[index++];
      var inserted = _sections[index++];
      if (inserted < 0) {
        positionA += span;
        positionB += span;
        continue;
      }
      var endA = positionA;
      var endB = positionB;
      final text = StringBuffer();
      while (true) {
        endA += span;
        endB += inserted;
        if (inserted > 0) text.write(_insertedAt((index - 2) >> 1));
        if (index == _sections.length || _sections[index + 1] < 0) break;
        span = _sections[index++];
        inserted = _sections[index++];
      }
      visit(positionA, endA, positionB, endB, text.toString());
      positionA = endA;
      positionB = endB;
    }
  }

  /// True when any replacement overlaps `[from, to]`.
  bool touchesRange(int from, [int? to]) {
    final end = to ?? from;
    var position = 0;
    for (var index = 0; index < _sections.length && position <= end;) {
      final span = _sections[index++];
      final inserted = _sections[index++];
      final spanEnd = position + span;
      if (inserted >= 0 && position <= end && spanEnd >= from) return true;
      position = spanEnd;
    }
    return false;
  }

  /// [text], which must have this set's [length], after the replacements.
  String apply(String text) {
    assert(
      text.length == length,
      'Applying a change set of length $length to text of ${text.length}',
    );
    final buffer = StringBuffer();
    var position = 0;
    iterChanges((fromA, toA, fromB, toB, inserted) {
      buffer
        ..write(text.substring(position, fromA))
        ..write(inserted);
      position = toA;
    });
    buffer.write(text.substring(position));
    return buffer.toString();
  }

  /// Where [position] in the original document sits after the replacements.
  ///
  /// A position inside a replaced span lands at the span's start, or past
  /// its replacement with [Bias.after].
  int mapPos(int position, [Bias bias = Bias.before]) {
    assert(
      position >= 0 && position <= length,
      'Position $position is outside a change set of length $length',
    );
    var positionA = 0;
    var positionB = 0;
    for (var index = 0; index < _sections.length;) {
      final span = _sections[index++];
      final inserted = _sections[index++];
      final endA = positionA + span;
      if (inserted < 0) {
        if (endA > position) return positionB + (position - positionA);
        positionB += span;
      } else {
        final insertionHere =
            endA == position && bias == Bias.before && span == 0;
        if (endA > position || insertionHere) {
          final staysBefore = position == positionA || bias == Bias.before;
          return staysBefore ? positionB : positionB + inserted;
        }
        positionB += inserted;
      }
      positionA = endA;
    }
    return positionB;
  }

  /// The set that undoes this one, given the [original] document it
  /// applied to.
  ChangeSet invert(String original) {
    assert(
      original.length == length,
      'Inverting against text of ${original.length}, expected $length',
    );
    final sections = List.of(_sections);
    final inserted = <String>[];
    var position = 0;
    for (var index = 0; index < sections.length; index += 2) {
      final span = sections[index];
      final insertedLength = sections[index + 1];
      if (insertedLength >= 0) {
        sections[index] = insertedLength;
        sections[index + 1] = span;
        final sectionIndex = index >> 1;
        while (inserted.length < sectionIndex) {
          inserted.add('');
        }
        inserted.add(original.substring(position, position + span));
      }
      position += span;
    }
    return ChangeSet._(sections, inserted);
  }

  /// This set followed by [other], as one set against this set's document.
  ChangeSet compose(ChangeSet other) {
    assert(
      newLength == other.length,
      'Composing a set producing $newLength with one expecting ${other.length}',
    );
    if (isEmpty) return other;
    if (other.isEmpty) return this;
    return _compose(this, other);
  }

  /// This set rebased over [other], which was made against the same
  /// document, so it can be applied after [other].
  ///
  /// When both insert at the same position, this set's text goes after
  /// [other]'s unless [before] is set.
  ChangeSet map(ChangeSet other, {bool before = false}) {
    assert(
      length == other.length,
      'Mapping a set of length $length over one of length ${other.length}',
    );
    if (other.isEmpty) return this;
    return _map(this, other, before: before);
  }

  String _insertedAt(int sectionIndex) =>
      sectionIndex < _inserted.length ? _inserted[sectionIndex] : '';

  @override
  bool operator ==(Object other) {
    if (other is! ChangeSet) return false;
    if (other._sections.length != _sections.length) return false;
    for (var index = 0; index < _sections.length; index++) {
      if (other._sections[index] != _sections[index]) return false;
    }
    for (var index = 0; index < (_sections.length >> 1); index++) {
      if (other._insertedAt(index) != _insertedAt(index)) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_sections);

  @override
  String toString() => 'ChangeSet(${changes.join(', ')})';
}

String _quote(String text) {
  final escaped = text
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\n', r'\n');
  return '"$escaped"';
}

void _addSection(
  List<int> sections,
  int span,
  int inserted, {
  bool forceJoin = false,
}) {
  if (span == 0 && inserted <= 0) return;
  final last = sections.length - 2;
  if (last >= 0 && inserted <= 0 && inserted == sections[last + 1]) {
    sections[last] += span;
  } else if (last >= 0 && span == 0 && sections[last] == 0) {
    sections[last + 1] += inserted;
  } else if (forceJoin) {
    sections[last] += span;
    sections[last + 1] += inserted;
  } else {
    sections
      ..add(span)
      ..add(inserted);
  }
}

void _addInsert(List<String> values, List<int> sections, String value) {
  if (value.isEmpty) return;
  final index = (sections.length - 2) >> 1;
  if (index < values.length) {
    values[values.length - 1] = values[values.length - 1] + value;
  } else {
    while (values.length < index) {
      values.add('');
    }
    values.add(value);
  }
}

/// Walks a set's sections one at a time, splitting them as needed.
final class _SectionIter {
  _SectionIter(this.set) {
    next();
  }

  final ChangeSet set;
  int index = 0;
  int span = 0;
  int inserted = -2;
  int offset = 0;

  void next() {
    final sections = set._sections;
    if (index < sections.length) {
      span = sections[index++];
      inserted = sections[index++];
    } else {
      span = 0;
      inserted = -2;
    }
    offset = 0;
  }

  bool get done => inserted == -2;

  int get spanAfter => inserted < 0 ? span : inserted;

  String get text => set._insertedAt((index - 2) >> 1);

  String textBit(int bitLength) {
    final whole = text;
    return whole.substring(offset, math.min(whole.length, offset + bitLength));
  }

  void forward(int amount) {
    if (amount == span) {
      next();
    } else {
      span -= amount;
      offset += amount;
    }
  }

  void forwardAfter(int amount) {
    if (inserted == -1) {
      forward(amount);
    } else if (amount == inserted) {
      next();
    } else {
      inserted -= amount;
      offset += amount;
    }
  }
}

ChangeSet _compose(ChangeSet setA, ChangeSet setB) {
  final sections = <int>[];
  final inserted = <String>[];
  final a = _SectionIter(setA);
  final b = _SectionIter(setB);
  var open = false;
  while (true) {
    if (a.done && b.done) return ChangeSet._(sections, inserted);
    if (a.inserted == 0) {
      _addSection(sections, a.span, 0, forceJoin: open);
      a.next();
    } else if (b.span == 0 && !b.done) {
      _addSection(sections, 0, b.inserted, forceJoin: open);
      _addInsert(inserted, sections, b.text);
      b.next();
    } else {
      assert(!a.done && !b.done, 'Mismatched change set lengths');
      final amount = math.min(a.spanAfter, b.span);
      final sectionCount = sections.length;
      if (a.inserted == -1) {
        final insertedB = b.inserted == -1
            ? -1
            : (b.offset > 0 ? 0 : b.inserted);
        _addSection(sections, amount, insertedB, forceJoin: open);
        if (insertedB > 0) _addInsert(inserted, sections, b.text);
      } else if (b.inserted == -1) {
        _addSection(
          sections,
          a.offset > 0 ? 0 : a.span,
          amount,
          forceJoin: open,
        );
        _addInsert(inserted, sections, a.textBit(amount));
      } else {
        _addSection(
          sections,
          a.offset > 0 ? 0 : a.span,
          b.offset > 0 ? 0 : b.inserted,
          forceJoin: open,
        );
        if (b.offset == 0) _addInsert(inserted, sections, b.text);
      }
      open =
          (a.inserted > amount || (b.inserted >= 0 && b.span > amount)) &&
          (open || sections.length > sectionCount);
      a.forwardAfter(amount);
      b.forward(amount);
    }
  }
}

ChangeSet _map(ChangeSet setA, ChangeSet setB, {required bool before}) {
  final sections = <int>[];
  final inserted = <String>[];
  final a = _SectionIter(setA);
  final b = _SectionIter(setB);
  var insertedIndex = -1;
  while (true) {
    assert(
      !((a.done && b.span > 0) || (b.done && a.span > 0)),
      'Mismatched change set lengths',
    );
    if (a.inserted == -1 && b.inserted == -1) {
      final amount = math.min(a.span, b.span);
      _addSection(sections, amount, -1);
      a.forward(amount);
      b.forward(amount);
    } else if (b.inserted >= 0 &&
        (a.inserted < 0 ||
            insertedIndex == a.index ||
            (a.offset == 0 &&
                (b.span < a.span || (b.span == a.span && !before))))) {
      var remaining = b.span;
      _addSection(sections, b.inserted, -1);
      while (remaining > 0) {
        final piece = math.min(a.span, remaining);
        if (a.inserted >= 0 && insertedIndex < a.index && a.span <= piece) {
          _addSection(sections, 0, a.inserted);
          _addInsert(inserted, sections, a.text);
          insertedIndex = a.index;
        }
        a.forward(piece);
        remaining -= piece;
      }
      b.next();
    } else if (a.inserted >= 0) {
      var amount = 0;
      var left = a.span;
      while (left > 0) {
        if (b.inserted == -1) {
          final piece = math.min(left, b.span);
          amount += piece;
          left -= piece;
          b.forward(piece);
        } else if (b.inserted == 0 && b.span < left) {
          left -= b.span;
          b.next();
        } else {
          break;
        }
      }
      _addSection(sections, amount, insertedIndex < a.index ? a.inserted : 0);
      if (insertedIndex < a.index) _addInsert(inserted, sections, a.text);
      insertedIndex = a.index;
      a.forward(a.span - left);
    } else {
      assert(a.done && b.done, 'Mismatched change set lengths');
      return ChangeSet._(sections, inserted);
    }
  }
}
