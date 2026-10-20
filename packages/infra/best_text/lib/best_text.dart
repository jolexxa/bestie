/// A text editor for nocterm with a pure core.
library;

export 'src/collab/anchors.dart';
export 'src/collab/authority.dart';
export 'src/collab/peers.dart';
export 'src/collab/remote_cursor.dart';
export 'src/core/atomic_ranges.dart';
export 'src/core/change_set.dart';
export 'src/core/editing_ops.dart' show Direction;
export 'src/core/editor_cell.dart';
export 'src/core/editor_document.dart';
export 'src/core/history.dart'
    show Actor, EditKind, NothingToUndo, UndoResult, Undone;
export 'src/core/indent.dart';
export 'src/core/selection.dart';
export 'src/core/span.dart';
export 'src/core/word_rules.dart' show WordJump;
export 'src/decorations/decoration.dart';
export 'src/decorations/detection.dart';
export 'src/decorations/highlight_source.dart';
export 'src/decorations/map_resolver.dart';
export 'src/decorations/popup_state.dart';
export 'src/decorations/regions.dart';
export 'src/decorations/resolver.dart';
export 'src/decorations/scope_map.dart';
export 'src/decorations/token_state.dart';
export 'src/decorations/tokenizer.dart';
export 'src/display/chip_map.dart';
export 'src/view/editor.dart';
export 'src/view/editor_controller.dart';
export 'src/view/editor_decoration.dart';
export 'src/view/editor_theme.dart';
export 'src/view/popup_host.dart';
export 'src/view/render_editor.dart';
