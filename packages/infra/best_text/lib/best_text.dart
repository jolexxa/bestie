/// A text editor for nocterm with a pure core.
library;

export 'src/core/change_set.dart';
export 'src/core/editing_ops.dart' show Direction;
export 'src/core/editor_cell.dart';
export 'src/core/editor_document.dart';
export 'src/core/history.dart'
    show Actor, EditKind, NothingToUndo, UndoResult, Undone;
export 'src/core/indent.dart';
export 'src/core/selection.dart';
export 'src/core/word_rules.dart' show WordJump;
export 'src/view/editor.dart';
export 'src/view/editor_controller.dart';
export 'src/view/editor_decoration.dart';
export 'src/view/render_editor.dart';
