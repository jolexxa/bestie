import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:completion_protocol/completion_protocol.dart';

/// One occurrence. A repeated snapshot still consumes another prompt slot.
final class StepImage {
  const StepImage(
    this.entry,
    this.index,
    this.response, {
    required this.foldable,
  });

  final TranscriptEntryId entry;
  final int index;
  final ToolCallSucceeded response;
  final bool foldable;
  ImageRef get reference => response.images[index];
  String get key => '${entry.value}/$index';
  String get label =>
      '${response.content} (image ${index + 1}, call ${response.callId})';
}

final class ImagePlan {
  ImagePlan(Transcript transcript, int retained, this.excluded) {
    final window = transcript.activeWindow;
    for (var i = 0; i < window.length; i++) {
      final entry = window[i];
      if (entry.role != Role.tool) continue;
      final result = entry.toolResponseBlocks.firstOrNull?.response;
      if (result is! ToolCallSucceeded) continue;
      for (var j = 0; j < result.images.length; j++) {
        items.add(
          StepImage(
            entry.id,
            j,
            result,
            foldable: i < window.length - retained,
          ),
        );
      }
    }
  }

  final items = <StepImage>[];
  final Map<String, String> excluded;

  Future<StepImages> resolve(
    SnapshotReader reader,
    CancellationToken cancellationToken,
  ) async {
    final result = StepImages();
    final budget = PromptImageBudget();
    for (final item in items) {
      if (cancellationToken.isCancellationRequested) break;
      final prior = excluded[item.key];
      if (prior != null) {
        result.omit(item, prior);
        continue;
      }
      final size = item.reference.byteCount;
      if (!budget.canReserveBytes(size)) {
        result
          ..overflow = true
          ..omit(item, PromptImageBudget.exceeded);
        continue;
      }
      final read = await reader.read(item.reference);
      if (read is ImageRead && read.image.bytes.length == size) {
        budget.reserveBytes(size);
        result.included.add(item);
        result.add(item, read.image);
      } else {
        result.omit(item, 'Snapshot missing or damaged. Read the file again.');
      }
    }
    return result;
  }
}

/// Pixel data lives only for the handoff into the completion request.
final class StepImages {
  final parts = <TranscriptEntryId, List<PromptPart>>{};
  final included = <StepImage>[];
  final notices = <String>[];
  bool overflow = false;

  void add(StepImage item, PromptPart part) =>
      (parts[item.entry] ??= []).add(part);

  void omit(StepImage item, String reason) {
    final message = 'Image unavailable — ${item.label}. $reason';
    notices.add(message);
    add(item, PromptText('\n[$message]'));
  }
}
