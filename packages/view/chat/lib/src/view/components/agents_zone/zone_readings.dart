import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';

const KeyHint browseHint = KeyHint('↓', 'Browse');
const KeyHint previewHint = KeyHint('↑↓', 'Preview');
const KeyHint intoJobsHint = KeyHint('→', 'Jobs');
const KeyHint browseJobsHint = KeyHint('↑↓', 'Jobs');
const KeyHint backToAgentsHint = KeyHint('←', 'Agents');
const KeyHint dismissHint = KeyHint('Del', 'Dismiss');
const KeyHint zoneStopHint = KeyHint('Esc', 'Stop');

/// The call number distinguishes transcripts with the same agent name.
extension AgentReading on ZoneAgent {
  String get label => switch (summary) {
    VoiceSummary(:final callNumber) => '$name #$callNumber',
    _ => name,
  };
}

/// What the zone's keys do from where it stands.
extension ZoneHints on AgentsZoneState {
  List<KeyHint> get hints => switch (this) {
    ZoneIdle() => const [browseHint],
    BrowsingAgents() => [
      if (dismissibleVoice != null) dismissHint,
      previewHint,
      if (highlightedJobs.isNotEmpty) intoJobsHint,
      if (escape is! NothingToStop) zoneStopHint,
    ],
    BrowsingJobs() => const [browseJobsHint, backToAgentsHint, zoneStopHint],
  };
}

/// [hints] that fit in [room] cells, the rightmost given up first.
List<KeyHint> fitHints(List<KeyHint> hints, int room) {
  final layout = DropOrder<int>(
    parts: [
      for (var index = 0; index < hints.length; index++)
        DropPart(
          index,
          ideal: hints[index].width + (index == 0 ? 0 : readingGap),
        ),
    ],
    steps: [
      for (var index = hints.length - 1; index >= 0; index--)
        DropStep.remove(index),
    ],
  ).fit(room);
  return [
    for (var index = 0; index < hints.length; index++)
      if (layout.shows(index)) hints[index],
  ];
}

/// How many jobs a zone row has running, as its trailing count reads.
extension JobCountReading on int {
  String get jobCountReading => this == 1 ? '1 job' : '$this jobs';
}
