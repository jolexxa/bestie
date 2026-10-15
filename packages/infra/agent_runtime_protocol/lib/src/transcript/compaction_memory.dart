/// What the model reads in place of the history folded into [summary].
String composeCompactionMemoryText(String summary) =>
    'The conversation history before this point was compacted into the '
    'following summary:\n\n<summary>\n$summary\n</summary>';
