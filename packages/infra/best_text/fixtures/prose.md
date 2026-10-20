Hey, quick one before I forget. I spent the morning poking at the composer and I think the wrap logic is close, but there's one thing I keep tripping over: when a paragraph ends in a long run of spaces the cursor seems to sit one column past where I'd expect it. Not a blocker, just noting it so we remember to write a test for it.

The second thing is **bold** text. We never render markdown in the input, we only colour it, so `**bold**` should stay exactly as typed, every byte visible, and the cursor should land between the asterisks when I arrow through them. Same for `code` spans and for links like [the plan](https://example.com/plan) where the brackets and parens are all real characters the user can edit.

Here is a longer paragraph so the fixture actually scrolls at twenty-four rows. The composer is the one piece of the app that everyone touches on every message, so it has to feel right: typing must never lag, the cursor must never vanish, and pasting a wall of text must land in one piece with the viewport following the cursor to the end. When the text grows past the row budget the field should scroll rather than grow, and the scrollbar should show up on the right so there's a hint that more is hiding above.

Short line.

Another short one, then a blank, then a list:

- first thing to check is undo grouping, typing should join into one group
- second is that a pause longer than half a second starts a new group
- third, moving the cursor closes the open group even if you type right after

And a numbered one:

1. open the fixture
2. page down twice
3. triple-click the third paragraph
4. cut it, then undo, then redo

Some unicode for good measure: café, naïve, 日本語のテキスト, and a couple of emoji 🎉🐩 so the width math gets exercised in prose rather than only in the unicode fixture. Combining marks too: é (an e followed by a combining acute).

Finally a paragraph that is one very long sentence without any particularly natural break points so the wrapper has to make its own choices about where lines end and the cursor has to be able to walk across every single wrap boundary with the arrow keys without ever getting stuck or jumping a row it should not jump, which is exactly the kind of thing that only ever breaks on a Tuesday afternoon right before a release.

Thanks for reading all of this. Ship it.
