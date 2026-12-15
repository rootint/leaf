# Markdown test document

Use this note to check source highlighting and the preview. Open it in Leaf Metal and switch between the source editor, reading view (⇧⌘V) and split view (⌥⌘V). Some sections note what to look for.

## 1. Headings

# Heading level 1
## Heading level 2
### Heading level 3
#### Heading level 4
##### Heading level 5
###### Heading level 6

## Closed ATX heading ##

Setext heading level 1
======================

Setext heading level 2
----------------------

#This is not a heading, because there is no space after the hash.

## 2. Emphasis

Plain text, then **bold with asterisks** and __bold with underscores__.

*Italic with asterisks* and _italic with underscores_.

***Bold italic*** and ___bold italic with underscores___.

**Bold with *italic* inside** and *italic with **bold** inside*.

~~Strikethrough~~ and ~~strike with **bold** inside~~.

Underscores inside words stay plain: snake_case_name, __init__ is bold, file_name_here.

Arithmetic is not emphasis: 2 * 3 * 4 = 24.

## 3. Inline code

Run `swift build` and then `./build-metal.sh --check`.

Code hides markup: `**not bold**`, `[not a link](x)`, `<kbd>`.

Backticks inside code: ``a ` tick`` and ```double `` ticks```.

## 4. Code blocks

```swift
// Swift with a language tag
struct Note {
    let title: String
    var words: Int { title.split(separator: " ").count }
}
```

```
Fence without a language. **Not bold**, `not code`, # not a heading.
```

~~~python
# Tilde fence
def greet(name: str) -> str:
    return f"Hello, {name}"
~~~

````markdown
A four-backtick fence can contain a three-backtick fence:
```js
console.log("inner")
```
````

    Indented code block, four spaces.
    The preview shows it as code; the source editor shows it as plain text.

## 5. Links

Inline link: [Apple Developer](https://developer.apple.com).

Link with title: [Swift](https://swift.org "The Swift language").

Reference links: [CommonMark spec][spec] and [GFM][].

Autolink: <https://commonmark.org> and mail: <mailto:someone@example.com>.

Bare URL (GFM autolink extension): https://github.github.com/gfm/ and www.example.com.

Relative link to a note: [First draft](First%20draft.md).

[spec]: https://spec.commonmark.org "CommonMark"
[GFM]: https://github.github.com/gfm/

## 6. Images

Local image next to this note:

![Leaf icon](leaf-icon.png)

Missing image, shows a placeholder: ![Missing picture](does-not-exist.png)

Remote image, not downloaded, shows a placeholder: ![Remote](https://example.com/image.png)

Drag a PNG or JPEG onto the source editor to test link insertion.

## 7. Lists

- Unordered item with a dash
- Second item
  - Nested item, two spaces
    - Third level
- Back to the first level

* Asterisk bullet
+ Plus bullet

1. First
2. Second
   1. Nested ordered
   2. Another
3. Third

7. A list that starts at seven
8. Continues at eight

1) Parenthesis style
2) Second

- Item with a paragraph.

  A second paragraph inside the same item.

- Item with code:

  ```sh
  ls -la
  ```

## 8. Task lists

- [x] Finished task
- [ ] Open task
- [X] Finished with a capital X
- [ ] Task with **bold**, `code` and a [link](https://example.com)

## 9. Blockquotes

> A single-line quote.

> A multi-line quote with **bold**, *italic* and `code`.
> It continues on a second line.
>
> And has a second paragraph.

> Outer quote
>> Nested quote
>>> Third level

> - A list inside a quote
> - Second item

> [!NOTE]
> GitHub alert syntax. The source editor colours the label. The preview shows it as a plain quote.

> [!TIP]
> Helpful tip.

> [!IMPORTANT]
> Important information.

> [!WARNING]
> Warning text.

> [!CAUTION]
> Caution text.

## 10. Tables

| Feature | Source | Preview |
| :------ | :----: | ------: |
| Left aligned | Centered | Right aligned |
| **Bold** | *Italic* | `code` |
| [Link](https://example.com) | ~~Strike~~ | Escaped \| pipe |
| Long cell text that should wrap in narrow windows to test the table layout | x | 42 |

Table without outer pipes:

Name | Value
--- | ---
alpha | 1
beta | 2

## 11. Horizontal rules

Three dashes:

---

Three asterisks:

***

Three underscores:

___

Spaced: * * *

## 12. Escapes and entities

\*Not italic\*, \_not italic\_, \# not a heading, \[not a link\](x), \`not code\`.

Backslash at end of line makes a hard break\
like this.

Two trailing spaces also make a hard break  
like this.

Entities: &copy; &amp; &lt;tag&gt; &mdash; &#8364; &nbsp;(non-breaking space).

## 13. HTML

Inline HTML is shown as text: <kbd>⌘</kbd> + <kbd>S</kbd>, <mark>highlight</mark>, <br>.

<div align="center">
  Block HTML is also shown as text.
</div>

<!-- An HTML comment -->

## 14. Footnotes and math

Footnote reference[^1] and another[^note]. cmark-gfm footnotes are not enabled in the preview, so these show as plain text.

[^1]: First footnote.
[^note]: Named footnote.

Inline math is highlighted in the source only: $E = mc^2$ and $\sum_{i=1}^{n} i$. A price like $5 or $10 is not math.

## 15. Text and Unicode

Emoji: 🍃 📝 ✅ 🚀 👩‍💻 🇯🇵 (the last two are multi-codepoint sequences).

Accents: café, naïve, Zürich, São Paulo.

Cyrillic: Съешь же ещё этих мягких французских булок.

CJK: 日本語のテキスト、中文文本、한국어 텍스트.

Right to left: שלום עולם and مرحبا بالعالم inside left-to-right text.

Ligatures with Comic Code Ligatures: -> => != === <= >= :: ... |> <|

Tabs:	one	two	three.

A very long unbroken line: https://example.com/a/very/long/path/that/keeps/going/and/going/without/any/spaces/to/test/wrapping/behaviour/in/the/editor/and/the/preview/0123456789

A long paragraph to test wrapping and line numbers. Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat. Duis aute irure dolor in reprehenderit in voluptate velit esse cillum dolore eu fugiat nulla pariatur.

## 16. Editing checks

- Type at the end of this line:
- Undo and redo with ⌘Z and ⇧⌘Z.
- Select across the code block above and copy it.
- Use ⌘F to find "ligatures", then ⌘G for the next match.
- Toggle line numbers with ⌥⌘L, then check that wrapped rows have no number.
- Try the Japanese or Chinese input method in the line below:

The end.
