## External tests of the edges of spec_sentences that the G2 survivors pointed at
## (ADR-SPC-0001 SRC-02..SRC-07, SRC-09..SRC-20). Read through spec_trace,
## which exports spec_sentences whole.

import std/[unittest, os, strutils, unicode]
import spec_trace

let root = getTempDir() / "nim_spec_trace_edges"

const header = "version\tfile\tsection\tline\tlevel\thow\tsentence\tstatus\tspec_ids\twho\tchecked\tnote"

proc tableRow(version, file, line, sentence, status, ids: string): string =
  [version, file, "", line, "MUST", "keyword", sentence, status, ids, "", "", ""].join("\t")

proc writeAt(path, text: string) =
  createDir(parentDir(path))
  writeFile(path, text)

proc repo(rows: openArray[string]): string =
  ## A repository with one ADR and a table of these rows.
  removeDir(root)
  writeAt(root / "docs" / "adr" / "ADR-1.md", "- **AA-01** one\n- **AA-02** two\n")
  writeAt(root / "docs" / "quality" / "spec-traceability.tsv", header & "\n" & rows.join("\n") & "\n")
  root

proc texts(doc: string; file = "a.md"): seq[string] =
  for s in sentencesOf(doc, "v", file): result.add s.text

proc located(doc: string; file = "a.md"): seq[(string, int, string)] =
  ## (section, line, text) of each sentence.
  for s in sentencesOf(doc, "v", file): result.add (s.section, s.line, s.text)

proc kinds(doc: string; file = "a.md"): seq[(string, string)] =
  ## (how, text) of each sentence.
  for s in sentencesOf(doc, "v", file): result.add (s.how, s.text)

proc prose(inner: string): seq[string] =
  ## The sentences of one typedoc paragraph.
  texts("<p>" & inner & "</p>\n", "schema.mdx")

proc order(files: openArray[string]): seq[(string, string)] =
  ## Lay out the named files of one place and list (version, file) in reading order.
  removeDir(root)
  for name in files: writeAt(root / "spec" / name, "Word MUST go.\n")
  for s in extractSentences(root / "spec"): result.add (s.version, s.file)

suite "white space and its edges":
  # SPEC: SRC-09
  test "Given every character Python isspace() accepts and its non-space neighbours, When a doubled character sits between two words, Then exactly the white space collapses to one space":
    var spaces: seq[int]
    # U+000A is left out: inside a document it ends the line, it cannot sit between two words.
    for c in 0x09 .. 0x0D:
      if c != 0x0A: spaces.add c
    for c in 0x1C .. 0x20: spaces.add c
    for c in [0x85, 0xA0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000]: spaces.add c
    for c in 0x2000 .. 0x200A: spaces.add c
    let others = [0x08, 0x0E, 0x1B, 0x84, 0x86, 0xA1, 0x167F, 0x1681, 0x2027, 0x200B, 0x202A,
                  0x202E, 0x2060, 0x205E, 0x3001]
    for c in spaces:
      checkpoint "space U+" & toHex(c, 4)
      check texts("A" & $Rune(c) & $Rune(c) & "B MUST go.\n") == @["A B MUST go."]
    for c in others:
      checkpoint "not space U+" & toHex(c, 4)
      check texts("A" & $Rune(c) & $Rune(c) & "B MUST go.\n") == @["A" & $Rune(c) & $Rune(c) & "B MUST go."]

  # SPEC: SRC-02
  test "Given two tabs in a row and a line that ends with a carriage return, When extracted, Then the tabs are one space and the carriage return is dropped":
    check texts("The server\t\tMUST answer.\n") == @["The server MUST answer."]
    check texts("The server MUST answer.\r\n") == @["The server MUST answer."]

  # SPEC: SRC-06
  test "Given white space at both ends of a string, When collapsed, Then none is left at either end":
    check collapseSpace(" a  b ") == "a b"
    check collapseSpace("\t\n a") == "a"
    check collapseSpace("   ") == ""

  # SPEC: SRC-06
  test "Given a table cell that starts with a space, When compared with the document, Then the sentence is the same":
    discard repo([tableRow("v1", "a.mdx", "1", " The server MUST answer.", "linked", "AA-01")])
    writeAt(root / "spec" / "v1" / "a.mdx", "The server MUST answer.\n")
    let traced = trace(root, newSeq[string](), @["spec"], newSeq[string]())
    check traced.added.len == 0
    check traced.removed.len == 0

suite "lowercase words":
  # SPEC: SRC-04
  test "Given a sentence that ends with a lowercase phrase, When extracted, Then the phrase counts":
    var found: seq[(string, string, string)]
    for s in sentencesOf("Clients must\n", "v", "a.md"): found.add (s.level, s.how, s.text)
    check found == @[("lower:must", "lowercase", "Clients must")]

  # SPEC: SRC-10
  test "Given a phrase next to a digit 9, a digit 0 or a one-letter prefix, When extracted, Then it is not a whole word and nothing is kept":
    check texts("A thing must9 happen.\n\nB 9must happen.\n\nXmust go.\n\nC must0 go.\n\nD 0must go.\n").len == 0
    check texts("E x_must go.\n\nF must_x go.\n").len == 0
    check texts("G (must) go.\n") == @["G (must) go."]

suite "markdown units":
  # SPEC: SRC-11
  test "Given lines that start like a list item but are not one, When extracted, Then they are paragraphs with their first characters":
    check texts("x. text MUST go.\n\na) text MUST go.\n\n. text MUST go.\n\n) text MUST go.\n") ==
      @["x. text MUST go.", "a) text MUST go.", ". text MUST go.", ") text MUST go."]
    check texts("5  x MUST go.\n\n12x  y MUST go.\n") == @["5 x MUST go.", "12x y MUST go."]
    check kinds("**Note** The server MUST answer.\n") == @[("keyword", "Note The server MUST answer.")]

  # SPEC: SRC-11
  test "Given a line made only of digits, When extracted, Then it is read as a paragraph and the next one is found":
    check located("2024\n\nThe server MUST answer.\n") == @[("", 3, "The server MUST answer.")]

  # SPEC: SRC-02
  test "Given import and export lines that hold normative words, When extracted, Then they are not read":
    check located("import Thing MUST from \"x\"\n\nexport const y = SHOULD\n\nThe server MUST answer.\n") ==
      @[("", 5, "The server MUST answer.")]

  # SPEC: SRC-12
  test "Given tag lines of three characters and closing tags between paragraphs, When extracted, Then each tag line is skipped and ends its paragraph":
    check located("A MUST\n<b>\nB MAY\n</b>\nC SHOULD\n") ==
      @[("", 1, "A MUST"), ("", 3, "B MAY"), ("", 5, "C SHOULD")]

  # SPEC: SRC-12
  test "Given lines that are not one tag, When extracted, Then they are read as text":
    check texts("The server MUST answer>\n") == @["The server MUST answer>"]
    check texts("<!-- The server MUST answer. -->\n") == @["<!-- The server MUST answer. -->"]
    check texts("<b>The server MUST answer.</b>\n") == @["<b>The server MUST answer.</b>"]

  # SPEC: SRC-02
  test "Given table rows, separator rows and a one-cell row after an introduction with a colon, When extracted, Then only a separator leaves the level for the items":
    check kinds("Servers MUST:\n\n|:-:|\n\n- send a reply.\n") ==
      @[("keyword", "Servers MUST:"), ("inherited", "send a reply.")]
    check kinds("Servers MUST:\n\n| - | :--: |\n\n- send a reply.\n") ==
      @[("keyword", "Servers MUST:"), ("inherited", "send a reply.")]
    check kinds("Servers MUST:\n\n|x|\n\n- send a reply.\n") == @[("keyword", "Servers MUST:")]

  # SPEC: SRC-13
  test "Given a quote mark alone, with no space after it, and with a space, When extracted, Then the mark and one space are dropped":
    check texts("A MUST\n>\nB go.\n") == @["A MUST B go."]
    check texts("A MUST\n>text go.\n") == @["A MUST text go."]
    check texts("A MUST\n> text go.\n") == @["A MUST text go."]

  # SPEC: SRC-13
  test "Given a paragraph that is a lone quote mark, When extracted, Then it is empty and the others are found":
    check texts("A MUST go.\n\n>\n\nB MUST go.\n") == @["A MUST go.", "B MUST go."]

  # SPEC: SRC-14
  test "Given front matter that is empty, long, followed directly by text, or never closed, When extracted, Then it is skipped up to its closing line and the rest is read":
    check located("---\n---\nThe server MUST answer.\n") == @[("", 3, "The server MUST answer.")]
    check located("---\ntitle: T\nnote: x MUST not be read\n---\n\nThe server MUST answer.\n") ==
      @[("", 6, "The server MUST answer.")]
    check located("---\ntitle: T\n---\nThe server MUST answer.\n") == @[("", 4, "The server MUST answer.")]
    check texts("---\nThe server MUST answer.\n").len == 0

  # SPEC: SRC-02
  test "Given paragraphs that touch a fence, a heading, a tag line and a table row, When extracted, Then each block ends the paragraph before it":
    let doc = "A1 MUST go\n```\nx\n```\nB1 MUST go\n\nA2 MUST go\n# H\nB2 MUST go\n\nA3 MUST go\n<Note>\nB3 MUST go\n\n" &
              "A4 MUST go\n| r MUST | x |\nB4 MUST go\n"
    check located(doc) == @[("", 1, "A1 MUST go"), ("", 5, "B1 MUST go"), ("", 7, "A2 MUST go"),
                            ("H", 9, "B2 MUST go"), ("H", 11, "A3 MUST go"), ("H", 13, "B3 MUST go"),
                            ("H", 15, "A4 MUST go"), ("H", 16, "| r MUST | x |"), ("H", 17, "B4 MUST go")]

  # SPEC: SRC-15
  test "Given a line of only hashes, seven hashes, six hashes and a hash without a space, When extracted, Then only the six-hash line is a heading":
    check located("#\n\nThe server MUST answer.\n") == @[("", 3, "The server MUST answer.")]
    check located("#\nA MUST go.\n") == @[("", 1, "# A MUST go.")]
    check located("####### x MUST go.\n") == @[("", 1, "####### x MUST go.")]
    check located("###### Deep\n\nIt MUST go.\n") == @[("Deep", 3, "It MUST go.")]
    check located("#tag MUST go\n") == @[("", 1, "#tag MUST go")]

suite "typedoc character references and tags":
  # SPEC: SRC-05
  test "Given a semicolon before a reference and a reference at the start, When extracted, Then the reference is turned back":
    check prose("x;&amp;y MUST go.") == @["x;&y MUST go."]
    check prose("&amp; MUST go.") == @["& MUST go."]

  # SPEC: SRC-05
  test "Given decimal references of one and two digits, When extracted, Then each is turned back to its character":
    check prose("a&#9;b MUST go.") == @["a b MUST go."]
    check prose("a&#65;b MUST go.") == @["aAb MUST go."]
    check prose("a&#1;b MUST go.") == @["a\x01b MUST go."]

  # SPEC: SRC-16
  test "Given references of nine and ten characters and longer ones with leading zeros, When extracted, Then only up to ten characters are turned back":
    check prose("a&#00000065;b MUST go.") == @["aAb MUST go."]
    check prose("a&#000000065;b MUST go.") == @["a&#000000065;b MUST go."]
    check prose("a&#x00000041;b MUST go.") == @["a&#x00000041;b MUST go."]
    check prose("a&#0000000000065;b MUST go.") == @["a&#0000000000065;b MUST go."]
    check prose("R&D MUST go.") == @["R&D MUST go."]

  # SPEC: SRC-16
  test "Given numeric references at and past the ends of the range, When extracted, Then only 1 to U+10FFFF are turned back":
    check prose("a&#0;b MUST go.") == @["a&#0;b MUST go."]
    check prose("a&#1114112;b MUST go.") == @["a&#1114112;b MUST go."]
    check prose("a&#x10FFFF;b MUST go.") == @["a\xF4\x8F\xBF\xBFb MUST go."]
    check prose("a&#x110000;b MUST go.") == @["a&#x110000;b MUST go."]

  # SPEC: SRC-05
  test "Given a name that is not listed, a name that ends in digits and bad numeric references, When extracted, Then they stay as written":
    check prose("x&copy;y&a65;z&#zz;w&#; MUST go.") == @["x&copy;y&a65;z&#zz;w&#; MUST go."]

  # SPEC: SRC-05
  test "Given adjacent tags and one-letter tags, When extracted, Then every tag is removed":
    check prose("a<b>c</b><i>d</i> MUST go.") == @["acd MUST go."]

  # SPEC: SRC-18
  test "Given an empty tag and a later closing bracket, When extracted, Then the empty tag stays as written":
    check prose("a<>b MUST go. c>d") == @["a<>b MUST go. c>d"]

suite "typedoc pages":
  # SPEC: SRC-07
  test "Given a page that begins with a newline, When extracted, Then the line numbers count that newline":
    check located("\n<p>A MUST go.</p>\n", "schema.mdx") == @[("", 2, "A MUST go.")]

  # SPEC: SRC-05
  test "Given a heading with a one-character name at the start of the page and a paragraph on the next line, When extracted, Then the section is the name alone":
    check located("### `T`\n<p>A MUST.</p>\n", "schema.mdx") == @[("T", 2, "A MUST.")]

  # SPEC: SRC-05
  test "Given a backtick that ends a later line, When extracted, Then only a heading line sets the section":
    check located("### `T`\n<p>One MUST end with a tick `\nmore.</p>\n", "schema.mdx") ==
      @[("T", 2, "One MUST end with a tick ` more.")]

  # SPEC: SRC-17
  test "Given a heading with an empty name and a backtick later, When extracted, Then the section stays as it was":
    check located("### `T`\n### ``\n<p>B MUST.</p>\nstray `\n<p>C MUST.</p>\n", "schema.mdx") ==
      @[("T", 3, "B MUST."), ("T", 5, "C MUST.")]

  # SPEC: SRC-05
  test "Given a heading line with text after the name, When extracted, Then it is not a heading":
    check located("### `T` x\n<p>A MUST.</p>\n", "schema.mdx") == @[("", 2, "A MUST.")]

  # SPEC: SRC-17
  test "Given an anchor with an empty id after one with an id, When extracted, Then the earlier id stays":
    let page = "### `T`\n<div class=\"tsd-anchor-link\" id=\"a\">z</div>\n" &
               "<div class=\"tsd-anchor-link\" id=\"\">z</div>\n<p>A MUST.</p>\n"
    check located(page, "schema.mdx") == @[("T / a", 4, "A MUST.")]

  # SPEC: SRC-05
  test "Given an anchor with a one-character id, When extracted, Then the section is the name and the id":
    let page = "### `T`\n<div class=\"tsd-anchor-link\" id=\"x\">z</div>\n<p>A MUST.</p>\n"
    check located(page, "schema.mdx") == @[("T / x", 3, "A MUST.")]

  # SPEC: SRC-05
  test "Given text outside p and li and a stray end tag, When extracted, Then only the paragraph is read":
    check located("A MUST. </>\n<p>B MUST.</p>\n", "schema.mdx") == @[("", 2, "B MUST.")]

  # SPEC: SRC-05
  test "Given a list item that holds two paragraphs after some text, When extracted, Then the paragraphs are read, not the item":
    check texts("<ul><li>Lead MUST: <p>Item SHOULD.</p><p>Other MAY.</p></li></ul>\n", "schema.mdx") ==
      @["Item SHOULD.", "Other MAY."]

  # SPEC: SRC-05
  test "Given two paragraphs with nothing between them, When extracted, Then both are read":
    check texts("<p>A MUST.</p><p>B MUST.</p>\n", "schema.mdx") == @["A MUST.", "B MUST."]

suite "bold, sentences and levels":
  # SPEC: SRC-19
  test "Given runs of stars, an unclosed pair, an empty pair and one-letter bold, When the bold marks are taken off, Then only a pair around a star-free run goes":
    check withoutBold("A **B** MUST work.") == "A B MUST work."
    check withoutBold("a ***** MUST go.") == "a ***** MUST go."
    check withoutBold("An **unclosed MUST go.") == "An **unclosed MUST go."
    check withoutBold("**abc") == "**abc"
    check withoutBold("x **a*b** MUST go.") == "x **a*b** MUST go."
    check withoutBold("A **** MUST go.") == "A **** MUST go."
    check withoutBold("**") == "**"

  # SPEC: SRC-02
  test "Given a one-letter bold word in a document, When extracted, Then the marks are dropped":
    check texts("A **B** MUST work.\n") == @["A B MUST work."]

  # SPEC: SRC-03
  test "Given a paragraph that starts with a full stop, one that starts with an abbreviation, and a full stop followed by a capital, When extracted, Then the cuts follow SRC-03":
    check texts(". The server MUST go.\n") == @["The server MUST go."]
    check texts("e.g. The server MUST go.\n") == @["e.g. The server MUST go."]
    check texts("The call a.B MUST work.\n") == @["The call a.B MUST work."]

  # SPEC: SRC-03
  test "Given a curly closing quote after a full stop, When extracted, Then the quote stays out of the sentence and the next one is cut":
    check texts("He wrote \xE2\x80\x9Cit MUST work.\xE2\x80\x9D Then it MAY go.\n") ==
      @["He wrote \xE2\x80\x9Cit MUST work.", "Then it MAY go."]

  # SPEC: SRC-04
  test "Given an item of one character after an introduction with a colon, When extracted, Then it inherits the level":
    check kinds("Servers MUST:\n\n- x\n") == @[("keyword", "Servers MUST:"), ("inherited", "x")]

  # SPEC: SRC-04
  test "Given a paragraph with a keyword that does not end with a colon, When an item follows, Then the item does not inherit":
    check kinds("Servers MUST work.\n\n- send a reply\n") == @[("keyword", "Servers MUST work.")]

suite "the order of documents":
  # SPEC: SRC-20
  test "Given documents in two directories whose file names run the other way, When extracted, Then the directories decide":
    check order(["v/a/z.md", "v/b/y.md"]) == @[("v", "a/z.md"), ("v", "b/y.md")]

  # SPEC: SRC-20
  test "Given a nested directory and a file of its parent, When extracted, Then the parent's directory comes first":
    check order(["v/a/b/x.md", "v/a/c.md"]) == @[("v", "a/c.md"), ("v", "a/b/x.md")]

  # SPEC: SRC-20
  test "Given eight files of one directory created out of order, When extracted, Then they come in the order of their names":
    check order(["v/d/f3.md", "v/d/f8.md", "v/d/f1.md", "v/d/f6.md", "v/d/f2.md", "v/d/f7.md",
                 "v/d/f5.md", "v/d/f4.md"]) ==
      @[("v", "d/f1.md"), ("v", "d/f2.md"), ("v", "d/f3.md"), ("v", "d/f4.md"), ("v", "d/f5.md"),
        ("v", "d/f6.md"), ("v", "d/f7.md"), ("v", "d/f8.md")]
