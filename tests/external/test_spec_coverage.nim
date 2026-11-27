## External tests of spec_coverage (ADR-SPC-0001).

import std/[unittest, os, strutils, osproc]
import golden
import propcheck
import spec_coverage

# The marker, put together here so that the fixtures below are not read as
# tags of this file: the tool reads every line under tests/, strings too.
const tag = "# " & "SPEC:"
const slashTag = "// " & "SPEC:"

let root = getTempDir() / "nim_spec_coverage_test"
let goldens = newGoldenSet(currentSourcePath().parentDir.parentDir / "golden", modeFromEnv())

proc repo(adrs: openArray[(string, string)]; tests: openArray[(string, string)]): string =
  ## A repository with these ADRs and test files.
  removeDir(root)
  createDir(root / "docs" / "adr")
  createDir(root / "tests")
  for (name, text) in adrs: writeFile(root / "docs" / "adr" / name, text)
  for (name, text) in tests:
    createDir(parentDir(root / "tests" / name))
    writeFile(root / "tests" / name, text)
  root

proc repoAt(adrs: openArray[(string, string)]; files: openArray[(string, string)]): string =
  ## A repository with these ADRs and these files, the files' names being
  ## relative to the root (not to tests/): the layout of a Gleam or
  ## JavaScript repository whose tests are in <package>/test/.
  removeDir(root)
  createDir(root / "docs" / "adr")
  for (name, text) in adrs: writeFile(root / "docs" / "adr" / name, text)
  for (name, text) in files:
    createDir(parentDir(root / name))
    writeFile(root / name, text)
  root

const adr = """
# ADR

- **ABC-01** the first rule
- **ABC-02** the second rule
  - **XY-10** an indented one
"""

suite "what an ADR declares":
  # SPEC: DEC-01
  test "Given bullets that begin with a bold ID of capitals and two digits, When measured, Then each is declared, the indented one too":
    let measured = measure(repo({"ADR-1.md": adr}, {"t.nim": "" & tag & " ABC-01\n" & tag & " ABC-02\n" & tag & " XY-10\n"}))
    check measured.uncovered.len == 0
    check measured.undeclared.len == 0
    for id in ["| ABC-01 |", "| ABC-02 |", "| XY-10 |"]: check id in measured.report
    check "Declared: 3  Covered: 3  Uncovered: 0" in measured.report

  # SPEC: DEC-02
  test "Given bold bullets that are not IDs: one digit, three digits, four digits, a small letter, one capital, no dash, bold not at the start, When measured, Then none is declared":
    let lookalikes = """
- **ABC-1** one digit
- **ABC-123** three digits
- **ADR-XYZ-0001** a reference
- **Abc-01** a small letter
- **A-01** one capital
- **ABC01** no dash
- **Status**: Accepted
text - **ABC-09** not at the start of the line
* **ABC-08** another kind of bullet
- **OK-01** the only real one
"""
    let measured = measure(repo({"ADR-1.md": lookalikes}, {"t.nim": "" & tag & " OK-01\n"}))
    check "Declared: 1  Covered: 1" in measured.report
    check measured.undeclared.len == 0

  # SPEC: DEC-03
  test "Given two ADRs, When measured, Then the IDs are in the order of the files' names and then of their lines":
    let measured = measure(repo({"ADR-2.md": "- **BB-01** x\n- **AA-03** x\n", "ADR-1.md": "- **AA-02** x\n- **AA-01** x\n"},
                                {"t.nim": "" & tag & " AA-01, AA-02, AA-03, BB-01\n"}))
    var order: seq[string]
    for row in measured.report.splitLines:
      if row.startsWith("| ") and row[2] in {'A', 'B'}: order.add row[2 .. 6]
    check order == @["AA-02", "AA-01", "BB-01", "AA-03"]

  # SPEC: DEC-03
  # SPEC: DEC-04
  test "Given an ID declared in two ADRs and another declared twice in one, When measured, Then each has one row where it was first declared, both are listed with every place, and the command ends with 1":
    let where = repo({"ADR-2.md": "- **BB-01** x\n- **AA-01** another rule\n",
                      "ADR-1.md": "# ADR\n\n- **AA-02** x\n- **AA-01** x\n- **AA-02** again\n"},
                     {"t.nim": "" & tag & " AA-01, AA-02, BB-01\n"})
    let measured = measure(where)
    var order: seq[string]
    for row in measured.report.splitLines:
      if row.startsWith("| ") and row[2] in {'A', 'B'}: order.add row[2 .. 6]
    check order == @["AA-02", "AA-01", "BB-01"]
    check measured.duplicated == @["AA-02 (ADR-1.md:3, ADR-1.md:5)", "AA-01 (ADR-1.md:4, ADR-2.md:2)"]
    check "## IDs declared more than once\n\n- AA-02 (ADR-1.md:3, ADR-1.md:5)\n- AA-01 (ADR-1.md:4, ADR-2.md:2)" in measured.report
    check "Declared: 3  Covered: 3  Uncovered: 0" in measured.report
    check execCmdEx(quoteShell(getAppDir() / "spec_coverage") & " " & quoteShell(where)).exitCode == 1

  # SPEC: DEC-04
  test "Given no ID declared twice, When measured, Then the report has no section on them":
    let measured = measure(repo({"ADR-1.md": adr}, {"t.nim": "" & tag & " ABC-01, ABC-02, XY-10\n"}))
    check measured.duplicated.len == 0
    check "declared more than once" notin measured.report

  # SPEC: DEC-04
  test "Given an ID on the tags of two Scenarios, When measured with --scenarios, Then it is not listed as declared twice":
    let where = repoAt({"ADR-1.md": "- **ABC-01** x\n"}, {
      "specs/a.feature": "Feature: f\n  @spec:R-1\n  Scenario: one\n  @spec:R-1\n  Scenario: two\n",
      "specs/tests.map": "R-1 | t.nim | one\n",
      "t.nim": "" & tag & " ABC-01\n"})
    let measured = measure(where, @["."], @["specs"])
    check measured.duplicated.len == 0

suite "what a test is tagged with":
  # SPEC: TAG-01
  test "Given tags with one ID, with several, after code on the line, and a four-digit reference beside an ID, When measured, Then each ID is counted and the reference is not":
    let tests = "" & tag & " ABC-01\n  check x " & tag & " ABC-02, XY-10\n" & tag & " ABC-01 (see ADR-XYZ-0001)\n"
    let measured = measure(repo({"ADR-1.md": adr}, {"deep/er/t.nim": tests}))
    check measured.undeclared.len == 0
    check "| ABC-01 | tests/deep/er/t.nim (2) |" in measured.report
    check "| XY-10 | tests/deep/er/t.nim (1) |" in measured.report

  # SPEC: TAG-01
  test "Given a tag in a file that is not Nim, and an ID in a comment without the marker, When measured, Then neither counts":
    let measured = measure(repo({"ADR-1.md": "- **ABC-01** x\n"},
                                {"notes.md": "" & tag & " ABC-01\n", "t.nim": "# ABC-01 is tested below\n"}))
    check measured.uncovered == @["ABC-01"]

  # SPEC: TAG-02
  test "Given an ID tagged in two files, When measured, Then both are named with their counts, in the order of their names":
    let measured = measure(repo({"ADR-1.md": "- **ABC-01** x\n"},
                                {"z.nim": "" & tag & " ABC-01\n", "a.nim": "" & tag & " ABC-01\n" & tag & " ABC-01\n"}))
    check "| ABC-01 | tests/a.nim (2), tests/z.nim (1) |" in measured.report

  # SPEC: TAG-03
  test "Given a file named spec_coverage.nim under tests, When measured, Then its tags are not read":
    let measured = measure(repo({"ADR-1.md": "- **ABC-01** x\n"},
                                {"tools/spec_coverage.nim": "" & tag & " ABC-01\n" & tag & " NO-99\n"}))
    check measured.uncovered == @["ABC-01"]
    check measured.undeclared.len == 0

suite "the verdict":
  let exe = getAppDir() / "spec_coverage"

  # SPEC: COV-01
  test "Given every declared ID tagged and every tag declared, When the command is run, Then it ends with 0":
    check execCmdEx(quoteShell(exe) & " " & quoteShell(repo({"ADR-1.md": "- **ABC-01** x\n"}, {"t.nim": "" & tag & " ABC-01\n"}))).exitCode == 0

  # SPEC: COV-02
  test "Given a declared ID with no tag, When measured, Then its row says NONE, it is listed as uncovered, and the command ends with 1":
    let where = repo({"ADR-1.md": adr}, {"t.nim": "" & tag & " ABC-01\n" & tag & " XY-10\n"})
    let measured = measure(where)
    check measured.uncovered == @["ABC-02"]
    check "| ABC-02 | **NONE** |" in measured.report
    check "## Uncovered declared IDs\n\n- ABC-02" in measured.report
    check "Declared: 3  Covered: 2  Uncovered: 1" in measured.report
    check execCmdEx(quoteShell(exe) & " " & quoteShell(where)).exitCode == 1

  # SPEC: COV-03
  test "Given a tag naming an ID no ADR declares, When measured, Then it is listed with the file that tags it, and the command ends with 1":
    let where = repo({"ADR-1.md": "- **ABC-01** x\n"}, {"t.nim": "" & tag & " ABC-01\n" & tag & " ABD-01\n"})
    let measured = measure(where)
    check measured.undeclared == @["ABD-01"]
    check "- ABD-01 (tagged in: tests/t.nim)" in measured.report
    check execCmdEx(quoteShell(exe) & " " & quoteShell(where)).exitCode == 1

suite "which languages are read":
  # SPEC: LNG-01
  test "Given a tag in a .nim, .gleam, .js, .mjs, .ts and .tsx file and in a .md, .py and .json file, When measured, Then the first six count and the last three do not":
    let where = repoAt({"ADR-1.md": "- **AB-01** a\n- **AB-02** b\n- **AB-03** c\n- **AB-04** d\n- **AB-05** e\n- **AB-06** f\n- **AB-07** g\n"},
                       {"tests/a.nim": "" & tag & " AB-01\n",
                        "tests/b.gleam": "" & slashTag & " AB-02\n",
                        "tests/c.js": "" & slashTag & " AB-03\n",
                        "tests/d.mjs": "" & slashTag & " AB-04\n",
                        "tests/e.ts": "" & slashTag & " AB-05\n",
                        "tests/f.tsx": "" & slashTag & " AB-06\n",
                        "tests/g.md": "" & slashTag & " AB-07\n" & tag & " AB-07\n",
                        "tests/h.py": "" & tag & " AB-07\n",
                        "tests/i.json": "" & slashTag & " AB-07\n"})
    let measured = measure(where)
    check measured.uncovered == @["AB-07"]
    check measured.undeclared.len == 0
    check "| AB-02 | tests/b.gleam (1) |" in measured.report
    check "| AB-06 | tests/f.tsx (1) |" in measured.report

  # SPEC: LNG-01
  test "Given a // tag in a Foundry test (.t.sol) and in a .sol helper, When measured, Then both count; a # tag there does not":
    let where = repoAt({"ADR-1.md": "- **CH-01** a\n- **CH-02** b\n- **CH-03** c\n"},
                       {"test/external/Channel.t.sol": "    " & slashTag & " CH-01\n" & tag & " CH-03\n",
                        "test/external/Base.sol": "" & slashTag & " CH-02\n"})
    let measured = measure(where, @["test"])
    check measured.uncovered == @["CH-03"]
    check "| CH-01 | test/external/Channel.t.sol (1) |" in measured.report

  # SPEC: LNG-02
  test "Given a // tag in a .nim file and a # tag in .gleam and .ts files, When measured, Then none is counted":
    let where = repoAt({"ADR-1.md": "- **AB-01** a\n"},
                       {"tests/a.nim": "" & slashTag & " AB-01\n",
                        "tests/b.gleam": "" & tag & " AB-01\n",
                        "tests/c.ts": "" & tag & " AB-01\n"})
    check measure(where).uncovered == @["AB-01"]

  # SPEC: LNG-03
  test "Given a Gleam file with the marker written whole inside a string and one with it put together from two strings, When measured, Then only the whole one counts":
    let where = repoAt({"ADR-1.md": "- **AB-01** a\n- **AB-02** b\n"},
                       {"tests/whole.gleam": "let fixture = \"" & slashTag & " AB-01\"\n",
                        "tests/split.gleam": "let fixture = \"// \" <> \"SPEC: AB-02\"\n"})
    check measure(where).uncovered == @["AB-02"]

suite "where the tests are":
  let exe = getAppDir() / "spec_coverage"
  let adrOne = {"ADR-1.md": "- **AB-01** a\n- **AB-02** b\n- **AB-03** c\n"}

  # SPEC: DIR-01
  test "Given tests under tests/ and under test/ and no --tests, When the command is run, Then only tests/ is read and the report is what measure(root) gives":
    let where = repoAt(adrOne, {"tests/a.nim": "" & tag & " AB-01\n", "test/b.gleam": "" & slashTag & " AB-02\n"})
    let (output, code) = execCmdEx(quoteShell(exe) & " " & quoteShell(where))
    check code == 1
    check "| AB-01 | tests/a.nim (1) |" in output
    check "| AB-02 | **NONE** |" in output
    check output == measure(where).report

  # SPEC: DIR-01
  test "Given a root with no tests/ directory, When measured, Then it is not an error and every declared ID is NONE":
    let measured = measure(repoAt(adrOne, {"test/b.gleam": "" & slashTag & " AB-02\n"}))
    check measured.uncovered == @["AB-01", "AB-02", "AB-03"]

  # SPEC: DIR-02
  test "Given two packages with their own test/ directories, When --tests names both, Then both are read, the file names are relative to the root, and tests/ is not added":
    let where = repoAt(adrOne, {"control/test/a_test.gleam": "" & slashTag & " AB-01\n",
                                "platform/port/test/b_test.gleam": "" & slashTag & " AB-02\n",
                                "tests/c.nim": "" & tag & " AB-03\n"})
    let (output, code) = execCmdEx(quoteShell(exe) & " " & quoteShell(where) &
      " --tests control/test --tests platform/port/test")
    check code == 1
    check "| AB-01 | control/test/a_test.gleam (1) |" in output
    check "| AB-02 | platform/port/test/b_test.gleam (1) |" in output
    check "| AB-03 | **NONE** |" in output

  # SPEC: DIR-02
  test "Given --tests before the root and tests also named, When the command is run, Then the order of the arguments does not matter and tests/ is read":
    let where = repoAt(adrOne, {"control/test/a_test.gleam": "" & slashTag & " AB-01\n",
                                "tests/c.nim": "" & tag & " AB-03\n"})
    let (output, _) = execCmdEx(quoteShell(exe) & " --tests tests --tests control/test " & quoteShell(where))
    check "| AB-01 | control/test/a_test.gleam (1) |" in output
    check "| AB-03 | tests/c.nim (1) |" in output

  # SPEC: DIR-02
  test "Given one directory inside another and both named, When measured, Then each file is read once":
    let where = repoAt(adrOne, {"control/test/a_test.gleam": "" & slashTag & " AB-01\n"})
    let measured = measure(where, ["control", "control/test"])
    check "| AB-01 | control/test/a_test.gleam (1) |" in measured.report

  # SPEC: DIR-03
  test "Given a --tests directory that does not exist, When the command is run, Then it ends with 2 and names the directory":
    let where = repoAt(adrOne, {"tests/a.nim": "" & tag & " AB-01\n"})
    let (output, code) = execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --tests tests --tests contrl/test")
    check code == 2
    check "contrl/test" in output
    expect SpecCoverageError: discard measure(where, ["contrl/test"])

  # SPEC: DIR-04
  test "Given no --tests, When measured, Then the opening sentence is the one it always was":
    let measured = measure(repoAt(adrOne, {"tests/a.nim": "" & tag & " AB-01\n"}))
    check "and every `# SPEC: ID` tag under `tests/**`. Do not hand-edit -- re-run\n" in measured.report

  # SPEC: DIR-04
  test "Given --tests directories, When measured, Then the opening sentence names every directory and both markers":
    let where = repoAt(adrOne, {"control/test/a.gleam": "", "platform/port/test/b.gleam": ""})
    let marks = "`# SPEC: ID` (Nim) or `" & slashTag & " ID` (Gleam, JavaScript, TypeScript) tag under "
    check marks & "`control/test/**`. Do not hand-edit" in measure(where, ["control/test"]).report
    check marks & "`control/test/**`, `platform/port/test/**`. Do not hand-edit" in measure(where, ["control/test", "platform/port/test"]).report

  # SPEC: CLI-02
  test "Given --tests with no value, an unknown option, or an option and a second root, When the command is run, Then it ends with 2 and prints the usage":
    let where = repoAt(adrOne, {"tests/a.nim": "" & tag & " AB-01\n"})
    for args in [" --tests", " --bogus", " --tests tests other"]:
      let (output, code) = execCmdEx(quoteShell(exe) & " " & quoteShell(where) & args)
      check code == 2
      check "usage:" in output

# Joined IDs of two or three parts, written on a tag line after a prefix glued
# to them and between words that hold no ID of their own.
# A part is a capital and then capitals or digits (SEG-03): `STO`, `X402`.
let part = map(pair(stringOf("ABQXZ", 1, 1), stringOf("ABQXZ049", 1, 2)),
               proc(drawn: (string, string)): string {.raises: [].} = drawn[0] & drawn[1])
let joinedIds = pair(pair(seqOf(part, 2, 3), intIn(0, 99)),
                     pair(pick(@["", "(", "`"]),
                          pair(seqOf(pick(@["see", "(x)", ",", "—", "note:", "ADR-XYZ-0001", "12", "a-b"]), 0, 3),
                               seqOf(pick(@["see", "(x)", ",", "—", "note:", "ADR-XYZ-0001", "12", "a-b"]), 0, 3))))

type Drawn = ((seq[string], int), (string, (seq[string], seq[string])))

proc idOf(drawn: (seq[string], int)): string =
  drawn[0].join("-") & "-" & align($drawn[1], 2, '0')

suite "identifiers made of several parts":
  # SPEC: SEG-01
  test "Given bullets whose bold ID joins several parts of two or more capitals, When measured, Then each is declared; a part of one capital or a small letter is not":
    let where = repo({"ADR-1.md": "- **STO-RS-01** two parts\n- **STR-UTF-AB-02** three parts\n" &
                                  "- **STO-R-03** a part of one capital\n- **STO-Rs-04** a small letter\n"},
                     {"t.nim": "" & tag & " STO-RS-01, STR-UTF-AB-02\n"})
    let measured = measure(where)
    check measured.declared == @["STO-RS-01", "STR-UTF-AB-02"]
    check measured.uncovered.len == 0
    check measured.undeclared.len == 0

  # SPEC: SEG-02
  test "Given tags with joined IDs and joined runs whose digits are not two, When measured, Then a joined ID is one ID, never its last part, and the runs give none":
    let where = repo({"ADR-1.md": "- **STO-RS-01** x\n- **RS-01** another rule\n"},
                     {"t.nim": "" & tag & " STO-RS-01\n" & tag & " STO-RS-012, ADR-XYZ-0001\n"})
    let measured = measure(where)
    check "| STO-RS-01 | tests/t.nim (1) |" in measured.report
    check measured.uncovered == @["RS-01"]
    check measured.undeclared.len == 0

  # SPEC: SEG-02, SEG-03
  test "Given any joined ID amid any words on a tag line, When measured, Then that one ID is counted, never a part of it":
    let outcome = check(joinedIds,
      proc(drawn: Drawn): bool {.raises: [CatchableError].} =
        let id = idOf(drawn[0])
        let line = tag & " " & drawn[1][1][0].join(" ") & " " & drawn[1][0] & id & " " & drawn[1][1][1].join(" ") & "\n"
        let measured = measure(repo({"ADR-1.md": "- **" & id & "** x\n"}, {"t.nim": line}))
        measured.uncovered.len == 0 and measured.undeclared.len == 0)
    checkpoint describe(outcome)
    check outcome.passed

  # SPEC: SEG-02, SEG-03
  test "Given any joined run whose digits are three, amid any words on a tag line, When measured, Then no ID is counted":
    let outcome = check(joinedIds,
      proc(drawn: Drawn): bool {.raises: [CatchableError].} =
        let id = idOf(drawn[0])
        let line = tag & " " & drawn[1][1][0].join(" ") & " " & drawn[1][0] & id & "7 " & drawn[1][1][1].join(" ") & "\n"
        let measured = measure(repo({"ADR-1.md": "- **" & id & "** x\n"}, {"t.nim": line}))
        measured.uncovered == @[id] and measured.undeclared.len == 0)
    checkpoint describe(outcome)
    check outcome.passed

suite "parts that hold digits":
  # SPEC: SEG-03
  test "Given bullets whose bold ID has a part of a capital and digits, When measured, Then each is declared; a part that begins with a digit, or of one character, is not":
    let where = repo({"ADR-1.md": "- **X402-20** digits in the only part\n- **PAY-X402-24** digits in the second part\n" &
                                  "- **PAY-402-25** a part that begins with a digit\n- **X4-B-26** a part of one character\n"},
                     {"t.nim": "" & tag & " X402-20, PAY-X402-24\n"})
    let measured = measure(where)
    check measured.declared == @["X402-20", "PAY-X402-24"]
    check measured.uncovered.len == 0
    check measured.undeclared.len == 0

  # SPEC: SEG-03
  test "Given a tag of a joined ID whose second part holds digits, When measured, Then it is one ID, and its last part is not counted":
    let where = repo({"ADR-1.md": "- **PAY-X402-24** x\n- **X402-24** another rule\n"},
                     {"t.nim": "" & tag & " PAY-X402-24\n"})
    let measured = measure(where)
    check "| PAY-X402-24 | tests/t.nim (1) |" in measured.report
    check measured.uncovered == @["X402-24"]
    check measured.undeclared.len == 0

proc tableRepo(adrs, files: openArray[(string, string)]): string =
  ## A repository whose specifications are rows of Markdown tables, under
  ## the root; docs/adr exists only when `adrs` is not empty.
  removeDir(root)
  createDir(root)
  if adrs.len > 0: createDir(root / "docs" / "adr")
  for (name, text) in adrs: writeFile(root / "docs" / "adr" / name, text)
  for (name, text) in files:
    createDir(parentDir(root / name))
    writeFile(root / name, text)
  root

const specTable = """
# Specifications

| ID | rule | test |
|---|---|---|
| STO-RS-01 | any k shards give the bytes back | rs_spec.nim |
  |  STO-RS-02  | fewer than k fail | same |
| STO-RS-03 note | text after the ID | same |
| **STO-RS-04** | a bold ID | same |
| text | STO-RS-05 in the second cell | same |
- STO-RS-06 not a table row
"""

suite "specifications declared in tables":
  # SPEC: TBL-01
  # SPEC: TBL-02
  test "Given tables whose rows begin with an ID cell, and rows that do not, When measured with --spec-table, Then only the ID cells declare, after the ADR bullets, in the order of the files passed and their rows":
    let where = tableRepo({"ADR-1.md": "- **AB-01** a bullet\n"}, {
      "docs/b.md": "| ZZ-TOP-01 | later |\n",
      "docs/a.md": specTable,
      "tests/t.nim": "" & tag & " AB-01, STO-RS-01, STO-RS-02, ZZ-TOP-01\n"})
    let measured = measure(where, newSeq[string](), newSeq[string](), newSeq[string](), newSeq[string](),
                           newSeq[string](), @["docs/a.md", "docs/b.md"])
    check measured.declared == @["AB-01", "STO-RS-01", "STO-RS-02", "ZZ-TOP-01"]
    check measured.uncovered.len == 0
    check measured.undeclared.len == 0

  # SPEC: TBL-03
  test "Given --spec-table and no ADR, When everything is tagged, Then it ends with 0; Given a table file that is absent or declares nothing, or no value, Then it ends with 2 and names the file":
    let exe = getAppDir() / "spec_coverage"
    let good = tableRepo([], {"docs/spec.md": "| STO-RS-01 | x |\n", "tests/t.nim": "" & tag & " STO-RS-01\n"})
    check execCmdEx(quoteShell(exe) & " " & quoteShell(good) & " --spec-table docs/spec.md").exitCode == 0
    let (absent, absentCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(good) & " --spec-table docs/nowhere.md")
    check absentCode == 2
    check "docs/nowhere.md" in absent
    writeFile(good / "docs" / "empty.md", "| ID | rule |\n|---|---|\n")
    let (empty, emptyCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(good) & " --spec-table docs/empty.md")
    check emptyCode == 2
    check "docs/empty.md" in empty
    let (usage, usageCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(good) & " --spec-table")
    check usageCode == 2
    check "usage:" in usage

  # SPEC: TBL-04
  test "Given an ID declared by a bullet and a table row, and another by two rows, When measured with --spec-table, Then both are listed with every place and the command ends with 1":
    let where = tableRepo({"ADR-1.md": "- **STO-RS-01** x\n"}, {
      "docs/spec.md": "| STO-RS-01 | x |\n| STO-RS-02 | y |\n| STO-RS-02 | again |\n",
      "tests/t.nim": "" & tag & " STO-RS-01, STO-RS-02\n"})
    let measured = measure(where, newSeq[string](), newSeq[string](), newSeq[string](), newSeq[string](),
                           newSeq[string](), @["docs/spec.md"])
    check measured.duplicated == @["STO-RS-01 (ADR-1.md:1, docs/spec.md:1)", "STO-RS-02 (docs/spec.md:2, docs/spec.md:3)"]
    let exe = getAppDir() / "spec_coverage"
    check execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --spec-table docs/spec.md").exitCode == 1

  # SPEC: TBL-05
  test "Given a table and an ADR, When measured with --spec-table, Then the report names the table and is the golden file":
    let where = tableRepo({"ADR-1.md": "- **AB-01** a bullet\n"}, {
      "docs/spec.md": specTable,
      "tests/t.nim": "" & tag & " AB-01, STO-RS-01\n"})
    let measured = measure(where, newSeq[string](), newSeq[string](), newSeq[string](), newSeq[string](),
                           newSeq[string](), @["docs/spec.md"])
    let outcome = goldens.compare("report_tables.md", measured.report)
    checkpoint outcome.difference
    check outcome.matched

  # SPEC: TBL-06
  test "Given a table with a 確かめ方 column, When a row's cell there begins with 測定 and no test tags it, Then it is measured, not uncovered, and the command ends with 0":
    const measuredTable = """
| ID | 文 | 確かめ方 |
|---|---|---|
| MS-01 | tested | 機械: E テスト |
| MS-02 | measured | 測定: `nimble bench` |
|  MS-03  | measured and tagged |  測定  |
| MS-04 | reviewed | 人: レビュー |
| MS-06 | both | 機械: E テスト。測定も |

| ID | 測定 |
|---|---|
| MS-05 | 測定 |
"""
    let where = tableRepo([], {"docs/spec.md": measuredTable,
                               "tests/t.nim": "" & tag & " MS-01, MS-03\n"})
    let measured = measure(where, newSeq[string](), newSeq[string](), newSeq[string](), newSeq[string](),
                           newSeq[string](), @["docs/spec.md"])
    check measured.measured == @["MS-02"]
    check measured.uncovered == @["MS-04", "MS-06", "MS-05"]
    check "| MS-02 | measured (not tested) |" in measured.report
    check "| MS-03 | tests/t.nim (1) |" in measured.report
    check "Declared: 6  Covered: 2  Uncovered: 3  Measured: 1" in measured.report
    check "## Measured, not tested\n\n- MS-02 (docs/spec.md:4)\n" in measured.report
    let exe = getAppDir() / "spec_coverage"
    let onlyMeasured = tableRepo([], {"docs/spec.md": measuredTable.split("| MS-04")[0],
                                      "tests/t.nim": "" & tag & " MS-01, MS-03\n"})
    check execCmdEx(quoteShell(exe) & " " & quoteShell(onlyMeasured) & " --spec-table docs/spec.md").exitCode == 0

  # SPEC: TBL-07
  test "Given a table with a 確かめ方 column whose untagged rows are not measured, When measured, Then the report says nothing of measuring":
    let where = tableRepo([], {"docs/spec.md": "| ID | 確かめ方 |\n|---|---|\n| MS-01 | 測定 |\n| MS-02 | 機械 |\n",
                               "tests/t.nim": "" & tag & " MS-01\n"})
    let measured = measure(where, newSeq[string](), newSeq[string](), newSeq[string](), newSeq[string](),
                           newSeq[string](), @["docs/spec.md"])
    check measured.measured.len == 0
    check "easured" notin measured.report
    check measured.report.endsWith("Declared: 2  Covered: 1  Uncovered: 1\n\n## Uncovered declared IDs\n\n- MS-02\n\n## Tagged but undeclared IDs (typos)\n\nNone.\n")

proc scenarioRepo(features: openArray[(string, string)]; map: string;
                  tests: openArray[(string, string)]): string =
  ## A repository whose specifications are tagged Scenarios in specs/ and
  ## whose tests are joined to them by specs/tests.map. No docs/adr.
  removeDir(root)
  createDir(root / "specs")
  createDir(root / "tests")
  for (name, text) in features: writeFile(root / "specs" / name, text)
  if map.len > 0: writeFile(root / "specs" / "tests.map", map)
  for (name, text) in tests: writeFile(root / "tests" / name, text)
  root

const feature = """
Feature: lifecycle

  @spec:MCP-LIFE-1 @feature:ftX
  Scenario: the first
    Given x

  @other
  @spec:MCP-DRAFT-EVENTS-38 @unimplemented
  Scenario Outline: the second
    Given y
"""

suite "specifications written as Scenarios":
  # SPEC: SCN-01
  test "Given feature files whose Scenarios carry a spec tag, on the tag line or among several tag lines, When measured with --scenarios, Then each identifier is declared, whatever its shape, in the order of the files and their lines":
    let where = scenarioRepo({"b.feature": "@spec:ZED-9\nScenario: last\n", "a.feature": feature},
      "MCP-LIFE-1 | tests/t.nim | a\nMCP-DRAFT-EVENTS-38 | tests/t.nim | b\nZED-9 | tests/t.nim | c\n", {"t.nim": ""})
    let measured = measure(where, newSeq[string](), @["specs"])
    check measured.uncovered.len == 0
    check measured.undeclared.len == 0
    check "Declared: 3  Covered: 3  Uncovered: 0" in measured.report
    var order: seq[string]
    for row in measured.report.splitLines:
      if row.startsWith("| ") and "tests/t.nim" in row: order.add row.split(" | ")[0][2 .. ^1]
    check order == @["MCP-LIFE-1", "MCP-DRAFT-EVENTS-38", "ZED-9"]

  # SPEC: SCN-02
  test "Given a map with several rows for one identifier, blank lines, and names that contain bars, When measured, Then the report gives each file with its number of rows":
    let where = scenarioRepo({"a.feature": feature},
      "MCP-LIFE-1 | tests/t.nim | Given a | b, then c\n\nMCP-LIFE-1 | tests/t.nim | another\nMCP-LIFE-1 | tests/u.nim | third\nMCP-DRAFT-EVENTS-38 | tests/u.nim | x\n",
      {"t.nim": "", "u.nim": ""})
    let measured = measure(where, newSeq[string](), @["specs"])
    check "| MCP-LIFE-1 | tests/t.nim (2), tests/u.nim (1) |" in measured.report
    check "| MCP-DRAFT-EVENTS-38 | tests/u.nim (1) |" in measured.report
    check measured.uncovered.len == 0

  # SPEC: SCN-03
  test "Given a Scenario with no row in the map, one marked unimplemented among them, When the command is run, Then each is NONE and uncovered and it ends with 1":
    let where = scenarioRepo({"a.feature": feature}, "MCP-LIFE-1 | tests/t.nim | a\n", {"t.nim": ""})
    let measured = measure(where, newSeq[string](), @["specs"])
    check measured.uncovered == @["MCP-DRAFT-EVENTS-38"]
    check "| MCP-DRAFT-EVENTS-38 | **NONE** |" in measured.report
    let exe = getAppDir() / "spec_coverage"
    check execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --scenarios specs").exitCode == 1

  # SPEC: SCN-04
  test "Given a map row for an identifier no Scenario declares, a row whose file does not exist, and a Scenario without a spec tag, When measured, Then the report names each and the command ends with 1":
    let where = scenarioRepo({"a.feature": "@spec:OK-1\nScenario: fine\n\n@feature:ftX\nScenario: nobody numbered this\n"},
      "OK-1 | tests/t.nim | a\nTYPO-1 | tests/t.nim | b\nOK-1 | tests/gone.nim | c\n", {"t.nim": ""})
    let measured = measure(where, newSeq[string](), @["specs"])
    check measured.undeclared == @["TYPO-1"]
    check "- TYPO-1 (tagged in: tests/t.nim)" in measured.report
    check "## Map rows that name a missing file" in measured.report
    check "- OK-1 | tests/gone.nim" in measured.report
    check "## Scenarios without an identifier" in measured.report
    check "- specs/a.feature: nobody numbered this" in measured.report
    let exe = getAppDir() / "spec_coverage"
    check execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --scenarios specs").exitCode == 1
    # Each alone is enough for 1.
    let onlyMissing = scenarioRepo({"a.feature": "@spec:OK-1\nScenario: fine\n"}, "OK-1 | tests/gone.nim | c\nOK-1 | tests/t.nim | a\n", {"t.nim": ""})
    check execCmdEx(quoteShell(exe) & " " & quoteShell(onlyMissing) & " --scenarios specs").exitCode == 1
    let onlyUnnumbered = scenarioRepo({"a.feature": "@spec:OK-1\nScenario: fine\nScenario: bare\n"}, "OK-1 | tests/t.nim | a\n", {"t.nim": ""})
    check execCmdEx(quoteShell(exe) & " " & quoteShell(onlyUnnumbered) & " --scenarios specs").exitCode == 1

  # SPEC: SCN-05
  test "Given --scenarios and no ADR, When everything is joined, Then it ends with 0; Given a directory that is absent, has no feature file, has no map, or has a map row that is not three cells, Then it ends with 2 and says which":
    let exe = getAppDir() / "spec_coverage"
    let good = scenarioRepo({"a.feature": "@spec:OK-1\nScenario: fine\n"}, "OK-1 | tests/t.nim | a\n", {"t.nim": ""})
    check execCmdEx(quoteShell(exe) & " " & quoteShell(good) & " --scenarios specs").exitCode == 0
    let (absent, absentCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(good) & " --scenarios nowhere")
    check absentCode == 2
    check "nowhere" in absent
    let noFeature = scenarioRepo([], "OK-1 | tests/t.nim | a\n", {"t.nim": ""})
    let (noFeatureOut, noFeatureCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(noFeature) & " --scenarios specs")
    check noFeatureCode == 2
    check "no .feature file" in noFeatureOut
    let noMap = scenarioRepo({"a.feature": "@spec:OK-1\nScenario: fine\n"}, "", {"t.nim": ""})
    let (noMapOut, noMapCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(noMap) & " --scenarios specs")
    check noMapCode == 2
    check "tests.map" in noMapOut
    let badRow = scenarioRepo({"a.feature": "@spec:OK-1\nScenario: fine\n"}, "OK-1 | tests/t.nim | a\nOK-1 tests/t.nim\n", {"t.nim": ""})
    let (badRowOut, badRowCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(badRow) & " --scenarios specs")
    check badRowCode == 2
    check "tests.map:2" in badRowOut
    let (usageOut, usageCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(good) & " --scenarios")
    check usageCode == 2
    check "usage:" in usageOut

  # SPEC: SCN-06
  test "Given a repository with ADR rules and Scenarios, When measured with --scenarios, Then both are declared, the rules first, the tags join the rules and the map joins the Scenarios, and the report is the golden file":
    let where = scenarioRepo({"a.feature": feature}, "MCP-LIFE-1 | tests/t.nim | a\n", {"t.nim": "" & tag & " AB-01\n" & tag & " AB-02\n"})
    createDir(where / "docs" / "adr")
    writeFile(where / "docs" / "adr" / "ADR-1.md", "- **AB-01** a rule\n- **AB-02** another\n")
    let measured = measure(where, newSeq[string](), @["specs"])
    check measured.uncovered == @["MCP-DRAFT-EVENTS-38"]
    check "| AB-01 | tests/t.nim (1) |" in measured.report
    check "| MCP-LIFE-1 | tests/t.nim (1) |" in measured.report
    let outcome = goldens.compare("report_scenarios.md", measured.report)
    checkpoint outcome.difference
    check outcome.matched

  # SPEC: SCN-07
  test "Given a Japanese feature whose Scenarios begin with シナリオ, シナリオアウトライン and テンプレ, When measured with --scenarios, Then each tag declares its identifier and a Japanese Scenario without one is reported":
    let ja = "# language: ja\n機能: 日本語の仕様\n\n  @spec:JA-1\n  シナリオ: 一つ目\n    前提 x\n\n  @spec:JA-2\n  シナリオアウトライン: 二つ目\n    前提 <y>\n\n    例:\n      | y |\n      | 1 |\n\n  @spec:JA-3\n  テンプレ: 三つ目\n    前提 z\n\n  @other\n  シナリオ: 番号の無いもの\n    前提 w\n"
    let where = scenarioRepo({"ja.feature": ja}, "JA-1 | tests/t.nim | a\nJA-2 | tests/t.nim | b\nJA-3 | tests/t.nim | c\n", {"t.nim": ""})
    let measured = measure(where, newSeq[string](), @["specs"])
    check measured.uncovered.len == 0
    check "Declared: 3  Covered: 3  Uncovered: 0" in measured.report
    check "- specs/ja.feature: 番号の無いもの" in measured.report

suite "the report and the command":
  # SPEC: OUT-01
  test "Given a repository with a covered ID, an uncovered one and an undeclared tag, When measured, Then the report is the golden file, byte for byte":
    let measured = measure(repo({"ADR-AAA-0001-first.md": adr, "ADR-AAA-0002-second.md": "- **ZZ-07** later\n"},
                                {"external/test_a.nim": "" & tag & " ABC-01\n" & tag & " ABC-01, XY-10\n",
                                 "external/test_b.nim": "" & tag & " ABC-01\n" & tag & " QQ-01\n"}))
    let outcome = goldens.compare("report.md", measured.report)
    checkpoint outcome.difference
    check outcome.matched

  # SPEC: CLI-01
  test "Given no argument, two arguments, or a root with no ADR, When the command is run, Then it ends with 2 and says why":
    let exe = getAppDir() / "spec_coverage"
    check execCmdEx(quoteShell(exe)).exitCode == 2
    check execCmdEx(quoteShell(exe) & " a b").exitCode == 2
    removeDir(root)
    createDir(root / "tests")
    let (output, code) = execCmdEx(quoteShell(exe) & " " & quoteShell(root))
    check code == 2
    check "no ADR found" in output
    expect SpecCoverageError: discard measure(root)

const threeRules = "- **ABC-01** a\n- **ABC-02** b\n- **ABC-03** c\n"
const noTests = newSeq[string]()

proc packageRepo(tests: openArray[(string, string)]): string =
  ## A repository with one ADR and a package: the entry `src/pkg.nim`
  ## exports `api` and `types` whole and one name of `grants`; `api` exports
  ## `deep`; `wire` is imported by the entry and not exported; nothing
  ## exports `hidden`.
  repoAt({"ADR-1.md": threeRules}, @{
    "src/pkg.nim": "import pkg/api\nimport pkg/[types, wire as w]\nimport pkg/grants\n" &
                   "export api, types\nexport grants.Method\n",
    "src/pkg/api.nim": "import ./deep\nexport deep\n",
    "src/pkg/deep.nim": "",
    "src/pkg/types.nim": "",
    "src/pkg/wire.nim": "",
    "src/pkg/grants.nim": "",
    "src/pkg/hidden.nim": ""} & @tests)

suite "which identifiers have an external test":
  let exe = getAppDir() / "spec_coverage"

  # SPEC: EXT-01
  test "Given an ID tagged under the external place, one tagged only elsewhere and one not tagged, When measured with --external, Then the second is without an external test and the third is uncovered":
    let where = repoAt({"ADR-1.md": threeRules}, {
      "tests/external/a.nim": "" & tag & " ABC-01\n",
      "tests/internal/b.nim": "" & tag & " ABC-01\n" & tag & " ABC-02\n"})
    let measured = measure(where, noTests, noTests, ["tests/external"], noTests, noTests)
    check measured.withoutExternal == @["ABC-02"]
    check measured.uncovered == @["ABC-03"]
    check "## Declared IDs without an external test\n\n- ABC-02\n" in measured.report

  # SPEC: EXT-01
  test "Given every ID tagged and one of them only outside the external place, When the command is run with --external, Then it ends with 1, and with 0 once that test is under it":
    let outside = repoAt({"ADR-1.md": "- **ABC-01** a\n"}, {"tests/internal/b.nim": "" & tag & " ABC-01\n", "tests/external/a.nim": ""})
    check execCmdEx(quoteShell(exe) & " " & quoteShell(outside)).exitCode == 0
    check execCmdEx(quoteShell(exe) & " " & quoteShell(outside) & " --external tests/external").exitCode == 1
    let inside = repoAt({"ADR-1.md": "- **ABC-01** a\n"}, {"tests/external/a.nim": "" & tag & " ABC-01\n"})
    check execCmdEx(quoteShell(exe) & " " & quoteShell(inside) & " --external tests/external").exitCode == 0

  # SPEC: EXT-01
  test "Given Scenario IDs whose map rows name a file under the external place and a file outside it, When measured with --external, Then only the second is without an external test":
    discard scenarioRepo({"a.feature": feature},
      "MCP-LIFE-1 | tests/external/test_a.nim | one\nMCP-DRAFT-EVENTS-38 | tests/test_b.nim | two\n",
      {"test_b.nim": ""})
    createDir(root / "tests" / "external")
    writeFile(root / "tests" / "external" / "test_a.nim", "")
    let measured = measure(root, noTests, ["specs"], ["tests/external"], noTests, noTests)
    check measured.withoutExternal == @["MCP-DRAFT-EVENTS-38"]
    check measured.uncovered.len == 0

  # SPEC: EXT-02
  test "Given two external places, When measured, Then the report names them, counts the identifiers with and without an external test, and is the golden file":
    let where = repoAt({"ADR-1.md": threeRules}, {
      "tests/external/a.nim": "" & tag & " ABC-01\n",
      "pkg/test/external/c.nim": "" & tag & " ABC-03\n",
      "tests/internal/b.nim": "" & tag & " ABC-01\n" & tag & " ABC-02\n"})
    let measured = measure(where, ["tests", "pkg/test"], noTests, ["tests/external", "pkg/test/external"], noTests, noTests)
    check "External tests are the files under `tests/external/**`, `pkg/test/external/**`." in measured.report
    check "With an external test: 2  Without: 1" in measured.report
    let outcome = goldens.compare("report_external.md", measured.report)
    checkpoint outcome.difference
    check outcome.matched

  # SPEC: EXT-03
  test "Given an external place that does not exist, or an option without its value, When the command is run, Then it ends with 2 and names the place or the usage":
    let where = repoAt({"ADR-1.md": "- **ABC-01** a\n"}, {"tests/external/a.nim": "" & tag & " ABC-01\n"})
    let (absent, absentCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --external tests/externl")
    check absentCode == 2
    check "tests/externl" in absent
    for option in [" --external", " --external tests/external --entry", " --external tests/external --src"]:
      let (output, code) = execCmdEx(quoteShell(exe) & " " & quoteShell(where) & option)
      checkpoint option
      check code == 2
      check "usage:" in output

  # SPEC: EXT-04
  test "Given no external place, When measured, Then the report is what it was before external places existed":
    let where = repo({"ADR-AAA-0001-first.md": adr}, {"external/test_a.nim": "" & tag & " ABC-01\n", "t.nim": "" & tag & " ABC-02\n"})
    let plain = measure(where)
    let withEmpty = measure(where, noTests, noTests, noTests, noTests, noTests)
    check withEmpty.report == plain.report
    check "external test" notin plain.report
    check plain.withoutExternal.len == 0

suite "what an external test may read":
  let exe = getAppDir() / "spec_coverage"

  proc pastEntries(tests: openArray[(string, string)]): seq[string] =
    measure(packageRepo(tests), noTests, noTests, ["tests/external"], ["src/pkg.nim"], noTests).pastEntries

  # SPEC: ENT-01
  test "Given an entry that exports two modules whole, one of which exports a third, When an external test reads the entry and those three, Then nothing reaches past the entries":
    check pastEntries({"tests/external/t.nim": "import std/unittest\nimport pkg\nimport pkg/api, pkg/types\nimport pkg/deep\n"}).len == 0

  # SPEC: ENT-01
  test "Given a module the entry imports without exporting it, and one it exports a single name of, When an external test reads them, Then both reach past the entries":
    check pastEntries({"tests/external/t.nim": "import pkg/wire\nimport pkg/grants\n"}) ==
      @["tests/external/t.nim: src/pkg/grants.nim", "tests/external/t.nim: src/pkg/wire.nim"]

  # SPEC: ENT-02
  test "Given external tests that read a module nothing exports, with import and with from, and a file outside both the sources and the external place, When measured, Then each is listed under its test file and the command ends with 1":
    let tests = {"tests/external/t_a.nim": "import pkg/hidden\n",
                 "tests/external/t_b.nim": "from pkg/hidden import nothing\n" & tag & " ABC-01, ABC-02, ABC-03\n",
                 "tests/external/t_c.nim": "import ../internal/tool\n",
                 "tests/internal/tool.nim": ""}
    check pastEntries(tests) == @["tests/external/t_a.nim: src/pkg/hidden.nim",
                                  "tests/external/t_b.nim: src/pkg/hidden.nim",
                                  "tests/external/t_c.nim: tests/internal/tool.nim"]
    let (output, code) = execCmdEx(quoteShell(exe) & " " & quoteShell(root) & " --external tests/external --entry src/pkg.nim")
    check code == 1
    check "## External tests that reach past the entries\n\n- tests/external/t_a.nim: src/pkg/hidden.nim\n" in output

  # SPEC: ENT-02
  test "Given a helper under the external place that reads a hidden module, When a test reads the helper, Then the hidden module is listed under the test and under the helper, and a clean helper lists nothing":
    check pastEntries({"tests/external/t.nim": "import ./helper\n", "tests/external/helper.nim": "import pkg/hidden\n"}) ==
      @["tests/external/helper.nim: src/pkg/hidden.nim", "tests/external/t.nim: src/pkg/hidden.nim"]
    check pastEntries({"tests/external/t.nim": "import ./helper\n", "tests/external/helper.nim": "import pkg\nimport ./t\n"}).len == 0

  # SPEC: ENT-02
  test "Given sources in another place than src, When measured with --src, Then imports are resolved from there":
    let where = repoAt({"ADR-1.md": threeRules}, {
      "lib/pkg.nim": "import pkg/api\nexport api\n", "lib/pkg/api.nim": "", "lib/pkg/hidden.nim": "",
      "tests/external/t.nim": "import pkg/api\nimport pkg/hidden\n"})
    check measure(where, noTests, noTests, ["tests/external"], ["lib/pkg.nim"], ["lib"]).pastEntries ==
      @["tests/external/t.nim: lib/pkg/hidden.nim"]

  # SPEC: ENT-03
  test "Given an external test that includes a public module, and one that reads the standard library and another package, When measured, Then only the include is listed":
    check pastEntries({"tests/external/t_a.nim": "include pkg/api\n",
                       "tests/external/t_b.nim": "import std/[os, strutils]\nimport json\nimport otherpkg/thing\n"}) ==
      @["tests/external/t_a.nim: src/pkg/api.nim"]

  # SPEC: ENT-04
  test "Given --entry without --external, an entry that does not exist, or a source place that does not exist, When the command is run, Then it ends with 2 and says which":
    let where = packageRepo({"tests/external/t.nim": "" & tag & " ABC-01, ABC-02, ABC-03\n"})
    let (alone, aloneCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --entry src/pkg.nim")
    check aloneCode == 2
    check "--external" in alone
    let (noEntry, noEntryCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --external tests/external --entry src/pkgg.nim")
    check noEntryCode == 2
    check "src/pkgg.nim" in noEntry
    let (noSrc, noSrcCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --external tests/external --entry src/pkg.nim --src sources")
    check noSrcCode == 2
    check "sources" in noSrc
    check execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --external tests/external --entry src/pkg.nim").exitCode == 0

  # SPEC: ENT-05
  test "Given imports over several lines, in brackets, quoted, with as and except, and inside a when, When measured, Then each module is read and only the ones no entry exports are listed":
    let text = "import\n  pkg/api,\n  pkg/[\n    types,\n    wire as w\n  ]\n" &
               "import \"pkg/hidden.nim\"\n" &
               "import pkg/types except Thing\n" &
               "when defined(never):\n  import pkg/grants as g  # a remark, with a comma\n" &
               "let exported = \"import pkg/deep\"\n"
    check pastEntries({"tests/external/t.nim": text}) ==
      @["tests/external/t.nim: src/pkg/grants.nim", "tests/external/t.nim: src/pkg/hidden.nim",
        "tests/external/t.nim: src/pkg/wire.nim"]

  # SPEC: ENT-05
  test "Given an entry that exports under an alias and over several lines, When an external test reads those modules, Then they are public":
    let where = repoAt({"ADR-1.md": threeRules}, {
      "src/pkg.nim": "import pkg/api as theApi\nimport\n  pkg/types,\n  pkg/wire\nexport theApi,\n  types\n",
      "src/pkg/api.nim": "", "src/pkg/types.nim": "", "src/pkg/wire.nim": "",
      "tests/external/t.nim": "import pkg/api\nimport pkg/types\nimport pkg/wire\n"})
    check measure(where, noTests, noTests, ["tests/external"], ["src/pkg.nim"], noTests).pastEntries ==
      @["tests/external/t.nim: src/pkg/wire.nim"]


suite "the shape of a declaration's statement (--lint)":
  # SPEC: LNT-01
  # SPEC: LNT-08
  test "Given a bullet with two sentences and one with one, When linted, Then only the first is reported with its place and count":
    let where = repo({"ADR-1.md": "- **AB-01** The tool reads X. It also writes Y.\n- **AB-02** The tool reads X and writes Y.\n"}, [])
    check lint(where) == @["ADR-1.md:1: AB-01: sentences 2"]

  # SPEC: LNT-02
  # SPEC: LNT-07
  test "Given a bullet with MUST and MAY, and one with only MUST NOT, When linted, Then only the first is reported with its levels":
    let where = repo({"ADR-1.md": "- **AB-01** The tool MUST read X and MAY skip Y.\n- **AB-02** The tool MUST NOT write X.\n"}, [])
    check lint(where) == @["ADR-1.md:1: AB-01: levels MUST+MAY"]

  # SPEC: LNT-03
  test "Given --lint, When a declaration is reported, Then no G1 report is printed and it ends with 1; When none is, Then nothing is printed and it ends with 0":
    let exe = getAppDir() / "spec_coverage"
    let bad = repo({"ADR-1.md": "- **AB-01** One. Two.\n"}, [])
    let (badOut, badCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(bad) & " --lint")
    check badCode == 1
    check badOut == "ADR-1.md:1: AB-01: sentences 2\n"
    let good = repo({"ADR-1.md": "- **AB-01** One rule only.\n"}, [])
    let (goodOut, goodCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(good) & " --lint")
    check goodCode == 0
    check goodOut == ""

  # SPEC: LNT-04
  test "Given a bullet whose statement goes on in indented lines, and a nested bullet, When linted, Then the continuation counts and the nested bullet is its own declaration":
    let where = repo({"ADR-1.md": "- **AB-01** The first part\n  goes on here. A second sentence.\n  - **AB-02** A nested rule.\n"}, [])
    check lint(where) == @["ADR-1.md:1: AB-01: sentences 2"]

  # SPEC: LNT-05
  # SPEC: LNT-08
  test "Given a table with a concept column and a 確かめ方 column, When linted with --spec-table, Then the statement is the cells after the first, without 確かめ方":
    let where = tableRepo([], {"docs/spec.md": "| ID | concept | rule | 確かめ方 |\n|---|---|---|---|\n| TB-01 | thing | One. Two. | 測定. Again. |\n| TB-02 | thing | Only one. | E テスト。メモ |\n"})
    check lint(where, @["docs/spec.md"]) == @["docs/spec.md:3: TB-01: sentences 2"]

  # SPEC: LNT-06
  test "Given Japanese full stops and an abbreviation, When linted, Then a 。 followed by text cuts and e.g. does not":
    let where = repo({"ADR-1.md": "- **AB-01** 一つ目の規則。二つ目の規則。\n- **AB-02** 一つだけの規則。\n- **AB-03** See e.g. The list.\n"}, [])
    check lint(where) == @["ADR-1.md:1: AB-01: sentences 2"]

  # SPEC: LNT-09
  test "Given a full stop and level words only inside code spans, When linted, Then nothing is reported":
    let where = repo({"ADR-1.md": "- **AB-01** The cut is at `. A`, at `。x` and never at `MUST` or `MAY`.\n"}, [])
    check lint(where).len == 0

removeDir(root)
