import 'package:best_text/src/collab/anchors.dart';
import 'package:best_text/src/collab/authority.dart';
import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/view/editor_controller.dart';
import 'package:test/test.dart';

const ai = Actor('ai');

void main() {
  late EditorController controller;
  late Authority authority;

  setUp(() {
    controller = EditorController(text: 'hello world');
    authority = Authority(controller);
  });

  tearDown(() => authority.dispose());

  void userTypes(String text, {required int at}) {
    controller.apply(
      ChangeSet.of([Change.insert(at, text)], controller.text.length),
      actor: Actor.user,
      kind: EditKind.typing,
    );
  }

  Update update(List<Change> changes, {int? at}) =>
      Update(changes: changes, actor: ai, baseVersion: at ?? authority.version);

  group('Authority', () {
    test('applies an update at the current version as its own group', () {
      final result = authority.receive(
        update(const [Change.insert(11, '!')]),
      );
      expect(result, const UpdateApplied(1));
      expect(authority.text, 'hello world!');
      expect(authority.version, 1);
      expect(authority.cursors.of(ai), AnchoredRange.cursor(12));
      expect(controller.history.canUndo(ai), isTrue);
      expect(controller.history.canUndo(Actor.user), isFalse);
    });

    test('rebases through what the user typed since the read', () {
      final readAt = authority.version;
      userTypes('big ', at: 6);
      final result = authority.receive(
        update(const [
          Change(from: 6, to: 11, insert: 'there'),
        ], at: readAt),
      );
      expect(result, const UpdateApplied(2));
      expect(authority.text, 'hello big there');
    });

    test('rebases an insertion past a user insertion at the same spot', () {
      final readAt = authority.version;
      userTypes('A', at: 5);
      final result = authority.receive(
        update(const [Change.insert(5, 'B')], at: readAt),
      );
      expect(result, const UpdateApplied(2));
      expect(authority.text, 'helloAB world');
    });

    test('rejects a replacement whose target the user edited', () {
      final readAt = authority.version;
      userTypes('X', at: 8);
      final result = authority.receive(
        update(const [
          Change(from: 6, to: 11, insert: 'there'),
        ], at: readAt),
      );
      expect(result, const EditRejected(RejectReason.targetChanged, 1));
      expect(authority.text, 'hello woXrld');
      controller.apply(
        ChangeSet.of(const [Change.delete(from: 10, to: 12)], 12),
        actor: Actor.user,
        kind: EditKind.deleting,
      );
      expect(
        authority.receive(
          update(const [Change.insert(11, '!')], at: readAt + 1),
        ),
        const EditRejected(RejectReason.targetChanged, 2),
      );
    });

    test('rejects a version it has not reached or no longer remembers', () {
      expect(
        authority.receive(update(const [], at: 5)),
        const EditRejected(RejectReason.unknownVersion, 0),
      );
      for (var round = 0; round < 10; round++) {
        userTypes('.', at: 0);
      }
      expect(
        authority.receive(update(const [], at: 0)),
        const EditRejected(RejectReason.forgottenVersion, 10),
      );
      controller.text = 'reloaded';
      expect(
        authority.receive(update(const [], at: 10)),
        const EditRejected(RejectReason.forgottenVersion, 11),
      );
    });

    test('rejects changes outside the base text', () {
      expect(
        authority.receive(update(const [Change.insert(12, 'x')])),
        const EditRejected(RejectReason.outOfRange, 0),
      );
      expect(
        authority.receive(
          update(const [Change(from: 4, to: 2, insert: 'x')]),
        ),
        const EditRejected(RejectReason.outOfRange, 0),
      );
      expect(
        authority.receive(update(const [Change.insert(-1, 'x')])),
        const EditRejected(RejectReason.outOfRange, 0),
      );
    });

    test('an empty update leaves the cursor at the end of the text', () {
      expect(authority.receive(update(const [])), const UpdateApplied(0));
      expect(authority.cursors.of(ai), AnchoredRange.cursor(11));
    });

    test('keeps remote cursors following the user and clears on reload', () {
      authority.receive(update(const [Change.insert(5, ',')]));
      expect(authority.cursors.of(ai), AnchoredRange.cursor(6));
      userTypes('oh ', at: 0);
      expect(authority.cursors.of(ai), AnchoredRange.cursor(9));
      controller.selection = Selection.cursor(0);
      expect(authority.cursors.of(ai), AnchoredRange.cursor(9));
      controller.text = 'reloaded';
      expect(authority.cursors.all, isEmpty);
    });

    test('stops following the controller once disposed', () {
      authority
        ..receive(update(const [Change.insert(5, ',')]))
        ..dispose();
      userTypes('oh ', at: 0);
      expect(authority.cursors.of(ai), AnchoredRange.cursor(6));
    });

    test('results compare by value', () {
      expect(const UpdateApplied(1), const UpdateApplied(1));
      expect(const UpdateApplied(1).hashCode, const UpdateApplied(1).hashCode);
      expect(const UpdateApplied(1), isNot(const UpdateApplied(2)));
      expect(const UpdateApplied(1).toString(), 'UpdateApplied(1)');
      const rejected = EditRejected(RejectReason.targetChanged, 3);
      expect(rejected, const EditRejected(RejectReason.targetChanged, 3));
      expect(
        rejected.hashCode,
        const EditRejected(RejectReason.targetChanged, 3).hashCode,
      );
      expect(rejected, isNot(const EditRejected(RejectReason.outOfRange, 3)));
      expect(rejected.toString(), 'EditRejected(targetChanged, 3)');
    });
  });
}
