import 'package:bestie_chat_view/src/view/details/item_details.dart';

/// `path  +lines`, the one line that sums a new file up.
String createdSummary(CreatedFileSection section) =>
    '${section.path}  +${section.lines}';

/// `path  +added −removed`, the one line that sums a change up.
String diffSummary(DiffSection section) =>
    '${section.path}  +${section.added} −${section.removed}';
