import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/details/row_fact.dart';

/// `path  +lines`, the one line that sums a new file up.
String createdSummary(CreatedFileSection section) =>
    '${section.path}  ${ChangeFact(section.lines).text}';

/// `path  +added −removed`, the one line that sums a change up.
String diffSummary(DiffSection section) =>
    '${section.path}  ${ChangeFact(section.added, section.removed).text}';
