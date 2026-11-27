## External tests of spec_trace (ADR-SPC-0001 TRC, SRC).

import std/[unittest, os, strutils, osproc]
import golden
import propcheck
import spec_trace

# The marker, put together here so that the fixtures below are not read as
# tags of this file: spec_coverage reads every line under tests/, strings too.
const tag = "# " & "SPEC:"

let root = getTempDir() / "nim_spec_trace_test"
let goldens = newGoldenSet(currentSourcePath().parentDir.parentDir / "golden", modeFromEnv())
let exe = getAppDir() / "spec_trace"

const header = "version\tfile\tsection\tline\tlevel\thow\tsentence\tstatus\tspec_ids\twho\tchecked\tnote"

proc tableRow(version, file, line, sentence, status, ids: string): string =
  [version, file, "", line, "MUST", "keyword", sentence, status, ids, "", "", ""].join("\t")

proc writeAt(path, text: string) =
  createDir(parentDir(path))
  writeFile(path, text)

proc repo(rows: openArray[string]; adr = "- **AA-01** one\n- **AA-02** two\n"): string =
  ## A repository with this ADR and a table of these rows.
  removeDir(root)
  writeAt(root / "docs" / "adr" / "ADR-1.md", adr)
  writeAt(root / "docs" / "quality" / "spec-traceability.tsv", header & "\n" & rows.join("\n") & "\n")
  root

proc put(files: openArray[(string, string)]) =
  ## Documents under the root, their names relative to it.
  for (name, text) in files: writeAt(root / name, text)

proc run(args: string): (string, int) =
  execCmdEx(quoteShell(exe) & " " & args, options = {poStdErrToStdOut})

const sentence = "The server MUST answer."

suite "the table":
  # SPEC: TRC-01
  test "Given a repository without the table, When the command is run, Then it ends with 2 and names the table":
    removeDir(root)
    writeAt(root / "docs" / "adr" / "ADR-1.md", "- **AA-01** one\n")
    let (output, code) = run(quoteShell(root))
    check code == 2
    check "docs/quality/spec-traceability.tsv not found" in output

  # SPEC: TRC-01
  test "Given a table without the status column, When the command is run, Then it ends with 2 and names the column":
    discard repo([])
    writeAt(root / "docs" / "quality" / "spec-traceability.tsv", "version\tfile\tline\tsentence\tspec_ids\n")
    let (output, code) = run(quoteShell(root))
    check code == 2
    check "no column 'status'" in output

  # SPEC: TRC-01
  test "Given a row with fewer cells than the header, When the command is run, Then it ends with 2 and names the line":
    discard repo([tableRow("v1", "a.mdx", "3", sentence, "linked", "AA-01"), "v1\ta.mdx\t4"])
    let (output, code) = run(quoteShell(root))
    check code == 2
    check "spec-traceability.tsv:3: 3 columns, the header has 12" in output

  # SPEC: TRC-01
  test "Given a table with its columns in another order, extra columns and blank lines, When traced, Then the columns are found by their names":
    discard repo([])
    writeAt(root / "docs" / "quality" / "spec-traceability.tsv",
            "note\tstatus\tspec_ids\tsentence\tline\tfile\tversion\textra\n" &
            "\nn\tlinked\tAA-01\tThe server MUST answer.\t7\ta.mdx\tv1\tx\n\n")
    let traced = trace(root, newSeq[string](), newSeq[string](), newSeq[string]())
    check traced.withoutReason.len == 0
    check traced.undeclared.len == 0
    check "Sentences: 1  Linked: 1" in traced.report

suite "what a row says":
  # SPEC: TRC-02
  test "Given linked and partial rows with spec IDs, When traced, Then both are linked and nothing is reported":
    let traced = trace(repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "AA-01"),
                             tableRow("v1", "a.mdx", "2", "B MUST.", "partial", "AA-01,AA-02")]),
                       newSeq[string](), newSeq[string](), newSeq[string]())
    check "Sentences: 2  Linked: 2  Excluded with a reason: 0  Without a reason: 0" in traced.report
    check traced.withoutReason.len == 0

  # SPEC: TRC-02
  test "Given rows that are application, other-party or not-normative and have no note, When traced, Then they are excused":
    let traced = trace(repo([tableRow("v1", "a.mdx", "1", "A MUST.", "application", ""),
                             tableRow("v1", "a.mdx", "2", "B MUST.", "other-party", ""),
                             tableRow("v1", "a.mdx", "3", "C MUST.", "not-normative", "")]),
                       newSeq[string](), newSeq[string](), newSeq[string]())
    check "Sentences: 3  Linked: 0  Excluded with a reason: 3  Without a reason: 0" in traced.report
    check traced.withoutReason.len == 0

  # SPEC: TRC-02
  test "Given an sdk row, a linked row and a partial row without a spec ID, and a row of an unknown status, When traced, Then each is listed with what is missing":
    let traced = trace(repo([tableRow("v1", "a.mdx", "1", "A MUST.", "sdk", ""),
                             tableRow("v1", "a.mdx", "2", "B MUST.", "linked", ""),
                             tableRow("v1", "a.mdx", "3", "C MUST.", "partial", " , "),
                             tableRow("v1", "a.mdx", "4", "D MUST.", "pending", "AA-01")]),
                       newSeq[string](), newSeq[string](), newSeq[string]())
    check traced.withoutReason == @["v1/a.mdx:1 [sdk] A MUST.", "v1/a.mdx:2 [linked: no spec ID] B MUST.",
                                    "v1/a.mdx:3 [partial: no spec ID] C MUST.",
                                    "v1/a.mdx:4 [unknown status: pending] D MUST."]
    check "Sentences: 4  Linked: 0  Excluded with a reason: 0  Without a reason: 4" in traced.report

  # SPEC: TRC-03
  test "Given rows naming IDs, some spaced, one undeclared, one on an excused row, When traced, Then each undeclared ID is listed once with every row that names it":
    let traced = trace(repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "AA-01, ZZ-09"),
                             tableRow("v1", "b.mdx", "2", "B MUST.", "application", "ZZ-09"),
                             tableRow("v1", "b.mdx", "3", "C MUST.", "linked", "QQ-01 ,AA-02")]),
                       newSeq[string](), newSeq[string](), newSeq[string]())
    check traced.undeclared == @["ZZ-09", "QQ-01"]
    check "- ZZ-09 (rows: v1/a.mdx:1, v1/b.mdx:2)" in traced.report
    check "- QQ-01 (rows: v1/b.mdx:3)" in traced.report
    check "Declared IDs: 2  Undeclared IDs: 2" in traced.report

suite "what is declared":
  # SPEC: TRC-04
  test "Given IDs declared only by Scenarios, When traced with --scenarios, Then a row may name them and the ADR may be absent":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "MCP-LIFE-1")])
    removeDir(root / "docs" / "adr")
    put({"specs/a.feature": "Feature: f\n\n  @spec:MCP-LIFE-1\n  Scenario: first\n    Given x\n",
         "specs/tests.map": "MCP-LIFE-1 | tests/t.nim | a\n"})
    let traced = trace(root, @["specs"], newSeq[string](), newSeq[string]())
    check traced.undeclared.len == 0
    check "Declared IDs: 1  Undeclared IDs: 0" in traced.report

  # SPEC: TRC-04
  test "Given neither an ADR nor a Scenario, When the command is run, Then it ends with 2 and says what spec_coverage says":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "AA-01")])
    removeDir(root / "docs" / "adr")
    let (output, code) = run(quoteShell(root))
    check code == 2
    check "no ADR found under" in output

  # SPEC: TRC-08
  test "Given IDs declared only by a table, When the command is run with --spec-table, Then a row may name them, the ADR may be absent, and the report names the table":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "X402-20")])
    removeDir(root / "docs" / "adr")
    put({"docs/quality/spec.md": "| ID | spec |\n|---|---|\n| X402-20 | the authorization was used |\n"})
    let (output, code) = run(quoteShell(root) & " --spec-table docs/quality/spec.md")
    check code == 0
    check "Declared IDs: 1  Undeclared IDs: 0" in output
    check "`docs/quality/spec.md`" in output

  # SPEC: TRC-08
  test "Given a --spec-table that is absent, or one without a value, When the command is run, Then it ends with 2":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "AA-01")])
    let (missing, missingCode) = run(quoteShell(root) & " --spec-table docs/quality/none.md")
    check missingCode == 2
    check "docs/quality/none.md" in missing
    let (usage, usageCode) = run(quoteShell(root) & " --spec-table")
    check usageCode == 2
    check "usage:" in usage

suite "the verdict and the report":
  # SPEC: TRC-05
  test "Given every row tied or excused and every ID declared, When the command is run, Then it ends with 0":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "AA-01"),
                  tableRow("v1", "a.mdx", "2", "B MUST.", "not-normative", "")])
    check run(quoteShell(root))[1] == 0

  # SPEC: TRC-05
  test "Given a row without a reason, When the command is run, Then it ends with 1":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "sdk", "")])
    check run(quoteShell(root))[1] == 1

  # SPEC: TRC-05
  test "Given a row naming an undeclared ID, When the command is run, Then it ends with 1":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "ZZ-01")])
    check run(quoteShell(root))[1] == 1

  # SPEC: TRC-06
  test "Given a table with a linked row, an excused one, one without a reason and an undeclared ID, When traced, Then the report is the golden file, byte for byte":
    let traced = trace(repo([tableRow("2025-06-18", "basic/index.mdx", "12", sentence, "linked", "AA-01,ZZ-09"),
                             tableRow("2025-06-18", "basic/index.mdx", "20", "Users MUST consent.", "application", ""),
                             tableRow("2025-06-18", "basic/index.mdx", "31", "Servers SHOULD log.", "sdk", "")]),
                       newSeq[string](), newSeq[string](), newSeq[string]())
    let outcome = goldens.compare("trace_report.md", traced.report)
    checkpoint outcome.difference
    check outcome.matched

  # SPEC: TRC-06
  test "Given a table with nothing to report, When traced, Then both sections say None.":
    let traced = trace(repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "AA-01")]),
                       newSeq[string](), newSeq[string](), newSeq[string]())
    check "## Rows without a reason\n\nNone.\n\n## Undeclared IDs\n\nNone.\n" in traced.report

  # SPEC: TRC-07
  test "Given two roots, an unknown option, and options without a value, When the command is run, Then each ends with 2 and prints the usage":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "AA-01")])
    for args in [quoteShell(root) & " " & quoteShell(root), quoteShell(root) & " --nope",
                 quoteShell(root) & " --scenarios", quoteShell(root) & " --source", quoteShell(root) & " --skip", ""]:
      let (output, code) = run(args)
      check code == 2
      check "usage: spec_trace" in output

  # SPEC: TRC-07
  test "Given --skip without --source, When the command is run, Then it ends with 2 and says --source is needed":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "AA-01")])
    let (output, code) = run(quoteShell(root) & " --skip draft")
    check code == 2
    check "--skip needs --source" in output

suite "the documents":
  # SPEC: SRC-01
  test "Given .md and .mdx files in version directories and one directly in the place, and a file of another kind, When the sentences are extracted, Then each is read with its version and name, and the other kind is not":
    discard repo([])
    put({"spec/v1/a.mdx": "A MUST.\n", "spec/v1/sub/b.md": "B SHOULD.\n", "spec/top.md": "T MAY.\n",
         "spec/v1/c.txt": "C MUST.\n", "spec/v1/d.png": "D MUST.\n"})
    var found: seq[(string, string, string)]
    for s in extractSentences(root / "spec"): found.add (s.version, s.file, s.text)
    check found == @[("", "top.md", "T MAY."), ("v1", "a.mdx", "A MUST."), ("v1", "sub/b.md", "B SHOULD.")]

  # SPEC: SRC-01
  test "Given a place that is absent, and a place with no document, When the command is run with --source, Then each ends with 2 and names the place":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "AA-01")])
    let (absent, absentCode) = run(quoteShell(root) & " --source nowhere")
    check absentCode == 2
    check "nowhere" in absent
    put({"empty/readme.txt": "A MUST.\n"})
    let (bare, bareCode) = run(quoteShell(root) & " --source empty")
    check bareCode == 2
    check "empty" in bare

  # SPEC: SRC-01
  test "Given a version that is skipped, When traced, Then neither its documents nor its rows count in the comparison":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "AA-01"),
                  tableRow("draft", "a.mdx", "1", "Old MUST.", "linked", "AA-01")])
    put({"spec/v1/a.mdx": "A MUST.\n", "spec/draft/a.mdx": "New MUST.\n"})
    let traced = trace(root, newSeq[string](), @["spec"], @["draft"])
    check traced.added.len == 0
    check traced.removed.len == 0
    check "leaving out the versions `draft`." in traced.report
    let unskipped = trace(root, newSeq[string](), @["spec"], newSeq[string]())
    check unskipped.added == @["draft/a.mdx:1"]
    check unskipped.removed == @["draft/a.mdx:1"]

  # SPEC: SRC-02
  test "Given a document with front matter, a fence, an import, a tag line, a table, a list item that goes on and a quotation, When extracted, Then only paragraphs, items and rows are read, with their section and line":
    let lines = ["---", "title: T MUST not be read", "---", "", "import Thing from \"x\"", "", "# First `part`", "",
                 "Intro text. The server MUST do a thing.", "", "<Note>", "", "```", "A fenced line that MUST not be read.",
                 "```", "", "| a | b |", "|---|:--:|", "| The client MUST send | ok |", "",
                 "- an item that MUST", "  go on here", "", "> quoted MAY line", "", "## Second", "", "Last SHOULD line."]
    let doc = lines.join("\n") & "\n"
    var found: seq[(string, int, string)]
    for s in sentencesOf(doc, "v1", "a.mdx"): found.add (s.section, s.line, s.text)
    check found == @[("First `part`", 9, "The server MUST do a thing."),
                     ("First `part`", 19, "| The client MUST send | ok |"),
                     ("First `part`", 21, "an item that MUST go on here"),
                     ("First `part`", 24, "quoted MAY line"),
                     ("Second", 28, "Last SHOULD line.")]

  # SPEC: SRC-03
  test "Given sentences after full stops, exclamation marks and question marks, abbreviations, and a closing quote, and a table row, When extracted, Then it is cut as SRC-03 says":
    var texts: seq[string]
    for s in sentencesOf("First MUST work! Second MUST work? Third MUST work.\n\nUse e.g. Foo and i.e. Bar and vs. Baz and etc. Qux it MUST work. Next MAY follow.\n\n" &
                         "He wrote \"it MUST work.\" Then it MAY (or not). Done MUST be.\n\n| One MUST. Two MUST. | x |\n", "v", "a.md"):
      texts.add s.text
    check texts == @["First MUST work!", "Second MUST work?", "Third MUST work.",
                     "Use e.g. Foo and i.e. Bar and vs. Baz and etc. Qux it MUST work.", "Next MAY follow.",
                     "He wrote \"it MUST work.", "Then it MAY (or not).", "Done MUST be.",
                     "| One MUST. Two MUST. | x |"]

  # SPEC: SRC-04
  test "Given capitalised words, words inside other words, and NOT RECOMMENDED, When extracted, Then only whole words count and the level lists each once in order":
    var found: seq[(string, string, string)]
    for s in sentencesOf("It MUST and MUST NOT and MAY.\n\nA MUSTARD and an UNREQUIRED thing.\n\nThis is NOT RECOMMENDED.\n\nBoth SHALL NOT and SHALL.\n", "v", "a.md"):
      found.add (s.level, s.how, s.text)
    check found == @[("MUST+MUST NOT+MAY", "keyword", "It MUST and MUST NOT and MAY."),
                     ("NOT RECOMMENDED", "keyword", "This is NOT RECOMMENDED."),
                     ("SHALL NOT+SHALL", "keyword", "Both SHALL NOT and SHALL.")]

  # SPEC: SRC-04
  test "Given an introduction ending in a colon that holds MUST, When extracted, Then the first sentence of each item inherits its level, and a later paragraph does not":
    var found: seq[(string, string)]
    for s in sentencesOf("Servers MUST:\n\n- send a reply. And then wait\n- close it\n\nOther text.\n\n- stray item\n", "v", "a.md"):
      found.add (s.how, s.text)
    check found == @[("keyword", "Servers MUST:"), ("inherited", "send a reply."), ("inherited", "close it")]

  # SPEC: SRC-04
  test "Given small-letter phrases, When extracted, Then those of SRC-04 are kept as lowercase with the level lower:, whole words only":
    var found: seq[(string, string, string)]
    for s in sentencesOf("Users must agree and should not leave.\n\nThe mustard is fine. It needs to wait.\n\nAn unshall thing.\n", "v", "a.md"):
      found.add (s.level, s.how, s.text)
    check found == @[("lower:must+should not", "lowercase", "Users must agree and should not leave."),
                     ("lower:needs to", "lowercase", "It needs to wait.")]

  # SPEC: SRC-04
  test "Given any run of words, some capitalised normative ones, When extracted, Then every keyword sentence holds a capitalised normative word and every lowercase one holds none":
    let words = @["MUST", "must", "MAY", "may", "SHOULD", "NOT", "RECOMMENDED", "the", "server", "e.g.", "x.", "y!",
                  "z?", "(a)", "client", "\"quoted\"", "shall", "REQUIRED", "is", "required", "**bold**"]
    let outcome = check(seqOf(pick(words), 1, 14),
      proc(drawn: seq[string]): bool {.raises: [CatchableError].} =
        for s in sentencesOf(drawn.join(" "), "v", "a.md"):
          var upper = false
          for word in ["MUST", "SHALL", "SHOULD", "REQUIRED", "RECOMMENDED", "MAY", "OPTIONAL"]:
            if word in s.text: upper = true
          if s.how == "keyword" and not upper: return false
          if s.how == "lowercase" and upper: return false
        true)
    checkpoint describe(outcome)
    check outcome.passed

  # SPEC: SRC-05
  test "Given a typedoc page, When extracted, Then the text of paragraphs and items is read with references turned back, an item holding a paragraph is not read twice, and the section names the type and the field":
    let page = "---\ntitle: Schema\n---\n\n### `Thing`\n\n<div class=\"tsd-anchor-link\" id=\"thing-name\" data-x=\"1\">x</div>\n" &
               "<p>The name MUST be &quot;a&quot; &amp; &#x5F;b &lt;c&gt;.</p>\n<ul><li><p>An inner MUST.</p></li>\n" &
               "<li>An <code>outer</code>\n SHOULD hold.</li></ul>\n<p>Plain text.</p>\n"
    var found: seq[(string, int, string)]
    for s in sentencesOf(page, "v", "schema.mdx"): found.add (s.section, s.line, s.text)
    check found == @[("Thing / thing-name", 8, "The name MUST be \"a\" & _b <c>."),
                     ("Thing / thing-name", 9, "An inner MUST."),
                     ("Thing / thing-name", 10, "An outer SHOULD hold.")]

  # SPEC: SRC-08
  test "Given five documents of the MCP specification, When extracted, Then the sentences are those the hand extraction found, in its order":
    let place = currentSourcePath().parentDir.parentDir / "fixtures" / "spec"
    var expected: seq[string]
    for line in readFile(currentSourcePath().parentDir.parentDir / "fixtures" / "expected.tsv").splitLines():
      if line.len > 0: expected.add line
    var found: seq[string]
    for s in extractSentences(place):
      found.add [s.version, s.file, s.section, $s.line, s.level, s.how, s.text].join("\t")
    check found.len == expected.len
    for index in 0 ..< min(found.len, expected.len):
      checkpoint "row " & $(index + 1)
      check found[index] == expected[index]

suite "the comparison":
  proc source(rows: openArray[string]; doc: string): Trace =
    discard repo(rows)
    put({"spec/v1/a.mdx": doc})
    trace(root, newSeq[string](), @["spec"], newSeq[string]())

  # SPEC: SRC-06
  test "Given a sentence at another line and spelled with other white space, When compared, Then it is the same sentence":
    let traced = source([tableRow("v1", "a.mdx", "40", "The server   MUST answer. ", "linked", "AA-01")],
                        "\n\n\nintro\n\nThe server\nMUST\tanswer.\n")
    check traced.added.len == 0
    check traced.removed.len == 0

  # SPEC: SRC-06
  test "Given a sentence in another document, When compared, Then it is another sentence":
    let traced = source([tableRow("v2", "a.mdx", "1", sentence, "linked", "AA-01")], sentence & "\n")
    check traced.added == @["v1/a.mdx:1"]
    check traced.removed == @["v2/a.mdx:1"]

  # SPEC: SRC-06
  test "Given a document that says the same sentence twice, When compared with a table that has it once, Then nothing is added":
    let traced = source([tableRow("v1", "a.mdx", "1", sentence, "linked", "AA-01")], sentence & "\n\n" & sentence & "\n")
    check traced.added.len == 0

  # SPEC: SRC-06
  test "Given paragraphs and any number of blank lines before them, When compared with a table of the same sentences, Then none is added or removed":
    let words = @["MUST", "must", "MAY", "the", "server", "e.g.", "x.", "y!", "client", "SHOULD"]
    let outcome = check(pair(seqOf(pick(words), 1, 10), intIn(0, 30)),
      proc(drawn: (seq[string], int)): bool {.raises: [CatchableError].} =
        let text = drawn[0].join(" ")
        var rows: seq[string] = @[]
        for s in sentencesOf(text, "v1", "a.mdx"): rows.add tableRow("v1", "a.mdx", $s.line, s.text, "linked", "AA-01")
        discard repo(rows)
        put({"spec/v1/a.mdx": repeat("\n", drawn[1]) & text & "\n"})
        let traced = trace(root, newSeq[string](), @["spec"], newSeq[string]())
        traced.added.len == 0 and traced.removed.len == 0,
      CheckConfig(runs: 40, seed: 0, maxShrinks: 200))
    checkpoint describe(outcome)
    check outcome.passed

  # SPEC: SRC-07
  test "Given a document that gained a sentence and lost one, When the command is run, Then both are reported and it ends with 1":
    discard repo([tableRow("v1", "a.mdx", "1", sentence, "linked", "AA-01"),
                  tableRow("v1", "a.mdx", "2", "The client MUST wait.", "linked", "AA-01")])
    put({"spec/v1/a.mdx": sentence & "\n\nThe client MUST retry.\n"})
    let (output, code) = run(quoteShell(root) & " --source spec")
    check code == 1
    check "Source sentences: 2  Added: 1  Removed: 1" in output
    check "- v1/a.mdx:3 The client MUST retry." in output
    check "- v1/a.mdx:2 [linked] The client MUST wait." in output

  # SPEC: SRC-07
  test "Given a document and a table that agree, When the command is run with --source, Then it ends with 0":
    discard repo([tableRow("v1", "a.mdx", "1", sentence, "linked", "AA-01")])
    put({"spec/v1/a.mdx": sentence & "\n"})
    check run(quoteShell(root) & " --source spec")[1] == 0

  # SPEC: SRC-07
  test "Given a document that gained a sentence and lost one, When traced, Then the report is the golden file, byte for byte":
    let traced = source([tableRow("v1", "a.mdx", "1", sentence, "linked", "AA-01"),
                         tableRow("v1", "a.mdx", "2", "The client MUST wait.", "application", "")],
                        sentence & "\n\nThe client MUST retry.\n")
    let outcome = goldens.compare("trace_source.md", traced.report)
    checkpoint outcome.difference
    check outcome.matched

suite "edges the survivors of G2 pointed at":
  # SPEC: SRC-01
  # SPEC: SRC-07
  test "Given a document directly in the place and one under a one-letter version, When compared with an empty table, Then each is named by its path from the place":
    discard repo([])
    put({"spec/top.md": "T MUST go.\n", "spec/x/a.md": "A MUST go.\n"})
    let traced = trace(root, newSeq[string](), @["spec"], newSeq[string]())
    check traced.added == @["top.md:1", "x/a.md:1"]

  # SPEC: TRC-03
  test "Given a row naming a one-letter ID, When traced, Then it is an undeclared ID":
    let traced = trace(repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "X")]),
                       newSeq[string](), newSeq[string](), newSeq[string]())
    check traced.undeclared == @["X"]

  # SPEC: SRC-06
  test "Given a new sentence said twice in a document, When compared, Then it is added once":
    discard repo([])
    put({"spec/v1/a.mdx": "The client MUST retry.\n\nThe client MUST retry.\n"})
    let traced = trace(root, newSeq[string](), @["spec"], newSeq[string]())
    check traced.added == @["v1/a.mdx:1"]

  # SPEC: SRC-06
  test "Given a table that has a sentence twice and a document that lost it, When compared, Then it is removed once":
    discard repo([tableRow("v1", "a.mdx", "1", "The client MUST wait.", "linked", "AA-01"),
                  tableRow("v1", "a.mdx", "5", "The client MUST wait.", "linked", "AA-01"),
                  tableRow("v1", "a.mdx", "9", sentence, "linked", "AA-01")])
    put({"spec/v1/a.mdx": sentence & "\n"})
    let traced = trace(root, newSeq[string](), @["spec"], newSeq[string]())
    check traced.removed == @["v1/a.mdx:1"]

  # SPEC: TRC-08
  test "Given --spec-table, When the command is run, Then the report names the table in its own paragraph after the provenance":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "AB-01")])
    put({"docs/quality/spec.md": "| AB-01 | x |\n"})
    let (output, code) = run(quoteShell(root) & " --spec-table docs/quality/spec.md")
    check code == 0
    check ("its output instead.\n\nAlso from the IDs in the first cell of the table rows of\n" &
           "`docs/quality/spec.md`\n\nSentences:") in output

  # SPEC: TRC-07
  test "Given options before the root, --scenarios first, When the command is run, Then they are read as options and the root as the root":
    discard repo([tableRow("v1", "a.mdx", "1", "A MUST.", "linked", "MCP-LIFE-1")])
    put({"specs/a.feature": "Feature: f\n\n  @spec:MCP-LIFE-1\n  Scenario: first\n    Given x\n",
         "specs/tests.map": "MCP-LIFE-1 | tests/t.nim | a\n"})
    let (output, code) = run("--scenarios specs " & quoteShell(root))
    check code == 0
    check "Undeclared IDs: 0" in output

  # SPEC: TRC-05
  test "Given exactly one added sentence and nothing else, or exactly one removed, When the command is run, Then it ends with 1":
    discard repo([tableRow("v1", "a.mdx", "1", sentence, "linked", "AA-01")])
    put({"spec/v1/a.mdx": sentence & "\n\nThe client MUST retry.\n"})
    check run(quoteShell(root) & " --source spec")[1] == 1
    discard repo([tableRow("v1", "a.mdx", "1", sentence, "linked", "AA-01"),
                  tableRow("v1", "a.mdx", "2", "The client MUST wait.", "linked", "AA-01")])
    put({"spec/v1/a.mdx": sentence & "\n"})
    check run(quoteShell(root) & " --source spec")[1] == 1

  # SPEC: TRC-01
  test "Given a document that cannot be read, When the command is run with --source, Then it ends with 2 and says why on the standard error":
    discard repo([tableRow("v1", "a.mdx", "1", sentence, "linked", "AA-01")])
    put({"spec/v1/a.mdx": sentence & "\n"})
    setFilePermissions(root / "spec" / "v1" / "a.mdx", {})
    let (output, code) = run(quoteShell(root) & " --source spec")
    setFilePermissions(root / "spec" / "v1" / "a.mdx", {fpUserRead, fpUserWrite})
    check code == 2
    check "spec_trace: " in output
