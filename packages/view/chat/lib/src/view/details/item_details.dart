import 'package:intentions/intentions.dart';

/// How prominently a value reads. The mapping is a pure function dealing in
/// meaning, not color — so the chat stub and this pane agree without coupling.
@model
enum DetailAccent {
  /// Ordinary content.
  normal,

  /// Present but secondary — timings, ids, prose the user is skimming.
  muted,

  /// Went wrong.
  error,

  /// Finished, and finished well.
  success,

  /// In flight.
  running,

  /// Worth the eye landing on it first.
  emphasis,
}

/// The two faces of a selected item, each its own pinned tab in the workspace.
@model
enum DetailsTab {
  /// Inputs behind the row — arguments, stats, model facts. The `{ }` tab.
  properties,

  /// What the row output — text, reasoning, links, a terminal. The Details tab.
  details,
}

/// How the details pane shows a row: rendered for reading, or raw for
/// debugging.
@model
enum DetailsView {
  /// Everything kept with the row — output, records, links, a terminal.
  normal,

  /// The raw text behind the row, never reconstructed: what the model was
  /// sent, or what it wrote before rendering.
  debug,
}

/// One fact on the summary card. [value] is null until known, but the fact
/// is still drawn as `— tok/s` so a later number fills a hole, not shifts.
@model
final class Measurement {
  const Measurement({required this.value, this.unit = '', this.label})
    : runningSince = null,
      elapsed = false;

  /// How long something took, or a hole until it is known.
  const Measurement.elapsed(this.value)
    : unit = '',
      label = null,
      runningSince = null,
      elapsed = true;

  /// How long something has been going: it counts whole seconds since
  /// [runningSince], one tick a second.
  const Measurement.running(DateTime this.runningSince)
    : value = null,
      unit = '',
      label = null,
      elapsed = true;

  final String? value;
  final String unit;

  /// Drawn before the value, as in `at 2:02 PM`.
  final String? label;
  final DateTime? runningSince;

  /// Whether this is a duration.
  final bool elapsed;

  /// What the card draws for this fact as of [now].
  String displayAt(DateTime now) {
    final since = runningSince;
    final shown = since != null
        ? '${now.difference(since).inSeconds}s'
        : (value ?? '—');
    return [?label, shown, if (unit.isNotEmpty) unit].join(' ');
  }
}

/// The solid pill that leads the summary card's title.
@model
sealed class SummaryPill {
  const SummaryPill();
}

/// A tool call or job: its status [glyph] and the tool's [name].
@model
final class ToolPill extends SummaryPill {
  const ToolPill({required this.glyph, required this.name});

  final String glyph;
  final String name;
}

/// Something the model is still writing, and the word for what it is
/// doing.
@model
final class RunningPill extends SummaryPill {
  const RunningPill(this.label);

  final String label;
}

/// One label/value pair in a facts table.
@model
final class DetailFact {
  const DetailFact(this.label, this.value);

  final String label;
  final String value;
}

/// A link out of the app.
@model
final class DetailLink {
  const DetailLink({required this.url, this.title});

  final String url;
  final String? title;
}

/// One block of a details pane, named for how it reads, not what produced it —
/// so the pane lays out sections while something else fills the live ones.
@model
sealed class DetailSection {
  const DetailSection();
}

/// A table of label/value pairs.
@model
final class FactsSection extends DetailSection {
  const FactsSection(this.facts);

  final List<DetailFact> facts;
}

/// How a text body is drawn.
@model
enum TextForm {
  /// Markdown the model or the harness wrote to be read.
  prose,

  /// Text drawn exactly as it came.
  verbatim,

  /// The markdown behind prose.
  source,
}

/// A run of text under an optional heading.
@model
final class TextSection extends DetailSection {
  const TextSection(
    this.text, {
    this.label,
    this.accent = DetailAccent.normal,
    this.streaming = false,
    this.form = TextForm.prose,
  });

  final String text;
  final String? label;
  final DetailAccent accent;
  final TextForm form;

  /// True while the text is still being appended to.
  final bool streaming;
}

/// A list of links.
@model
final class LinksSection extends DetailSection {
  const LinksSection(this.links, {this.label = 'Sources'});

  final List<DetailLink> links;
  final String label;
}

/// A text body the call [callId] left on disk, drawn by reading it back;
/// what is known of it without reading is here.
@model
sealed class RecordSection extends DetailSection {
  const RecordSection({required this.callId});

  final String callId;
}

/// The file a call made at [path], kept whole.
@model
final class CreatedFileSection extends RecordSection {
  const CreatedFileSection({
    required super.callId,
    required this.path,
    required this.lines,
    required this.chars,
  });

  final String path;
  final int lines;
  final int chars;
}

/// A change to the file at [path], kept as a unified diff of [lines].
@model
final class DiffSection extends RecordSection {
  const DiffSection({
    required super.callId,
    required this.path,
    required this.lines,
    required this.added,
    required this.removed,
  });

  final String path;
  final int lines;
  final int added;
  final int removed;
}

/// The whole of what a call answered with, where the model saw only the
/// head of it.
@model
final class StoredOutputSection extends RecordSection {
  const StoredOutputSection({
    required super.callId,
    required this.summary,
    required this.lines,
    required this.chars,
  });

  /// The one line that stands for the body, or empty when none does.
  final String summary;
  final int lines;
  final int chars;
}

/// Everything the details pane draws for one selected timeline item.
@model
final class ItemDetails {
  const ItemDetails({
    required this.title,
    required this.accent,
    this.pill,
    this.measurements = const [],
    this.properties = const [],
    this.content = const [],
    this.raw,
    this.shellCallId,
  });

  /// What this is — the call, the sender, the kind of event.
  final String title;

  /// How [title] and [pill] read.
  final DetailAccent accent;

  /// Leads the title, or null for items that carry no status.
  final SummaryPill? pill;

  /// The facts under the title, most telling first, so the narrowest card
  /// keeps the ones that matter.
  final List<Measurement> measurements;

  /// True while a fact is still counting.
  bool get live =>
      measurements.any((measurement) => measurement.runningSince != null);

  /// The inputs behind the row — arguments, stats, model facts. The `{}` tab.
  final List<DetailSection> properties;

  /// What the row output.
  final List<DetailSection> content;

  /// The call whose shell is drawn over [content], or null when there is
  /// none to draw.
  final String? shellCallId;

  /// What the debug view draws in place of [content], or null when the row
  /// reads the same either way.
  final List<DetailSection>? raw;

  /// Whether the debug view draws anything different.
  bool get debuggable => raw != null;

  /// The same row with [raw] as its debug form.
  ItemDetails withRaw(List<DetailSection>? raw) =>
      _copy(content: content, raw: raw, shellCallId: shellCallId);

  /// What [view] draws of this row: its own content, or its raw text with no
  /// shell over it.
  ItemDetails seenIn(DetailsView view) => switch (raw) {
    final raw? when view == DetailsView.debug => _copy(
      content: raw,
      raw: raw,
      shellCallId: null,
    ),
    _ => this,
  };

  ItemDetails _copy({
    required List<DetailSection> content,
    required List<DetailSection>? raw,
    required String? shellCallId,
  }) => ItemDetails(
    title: title,
    accent: accent,
    pill: pill,
    measurements: measurements,
    properties: properties,
    content: content,
    raw: raw,
    shellCallId: shellCallId,
  );
}
