import 'package:best_text/src/collab/anchors.dart';
import 'package:best_text/src/collab/authority.dart';
import 'package:best_text/src/collab/peers.dart';
import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/view/editor_controller.dart';
import 'package:test/test.dart';

void main() {
  late EditorController controller;
  late Authority authority;
  late AiPeer peer;

  setUp(() {
    controller = EditorController(text: 'hello world');
    authority = Authority(controller);
    peer = AiPeer(authority);
  });

  tearDown(() => authority.dispose());

  void userTypes(String text, {required int at}) {
    controller.apply(
      ChangeSet.of([Change.insert(at, text)], controller.text.length),
      actor: Actor.user,
      kind: EditKind.typing,
    );
  }

  group('AiPeer', () {
    test('reads the text with its version', () {
      expect(peer.read(), const Reading(text: 'hello world', version: 0));
      expect(peer.actor, const Actor('ai'));
    });

    test('replaces and inserts against the version it read', () {
      final reading = peer.read();
      userTypes('oh ', at: 0);
      expect(
        peer.replace(const Span(6, 11), 'there', readAt: reading.version),
        const UpdateApplied(2),
      );
      expect(controller.text, 'oh hello there');
      expect(
        peer.insert(11, '!', readAt: reading.version),
        const UpdateApplied(3),
      );
      expect(controller.text, 'oh hello there!');
    });

    test('a stream lands chunks in order around the user typing', () {
      final reading = peer.read();
      final stream = peer.stream(11, readAt: reading.version);
      expect(stream.write(' one'), const UpdateApplied(1));
      expect(stream.offset, 15);
      expect(stream.version, 1);
      userTypes('oh ', at: 0);
      expect(stream.write(' two'), const UpdateApplied(3));
      expect(controller.text, 'oh hello world one two');
      expect(stream.offset, 22);
      expect(authority.cursors.of(peer.actor), AnchoredRange.cursor(22));
    });

    test('a stream stays put when a chunk is refused', () {
      final stream = peer.stream(3, readAt: 7);
      expect(
        stream.write('x'),
        const EditRejected(RejectReason.unknownVersion, 0),
      );
      expect(stream.offset, 3);
      expect(stream.version, 7);
    });

    test('a reading compares by value', () {
      const reading = Reading(text: 'a', version: 1);
      expect(reading, const Reading(text: 'a', version: 1));
      expect(reading.hashCode, const Reading(text: 'a', version: 1).hashCode);
      expect(reading, isNot(const Reading(text: 'a', version: 2)));
      expect(reading.toString(), 'Reading(1, 1 chars)');
    });
  });
}
