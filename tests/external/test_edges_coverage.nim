## External tests of spec_coverage at the boundaries that mutation testing
## pointed at (ADR-SPC-0001, section on the boundaries mutation testing found).

import std/[unittest, os, strutils, osproc]
import spec_coverage

# The marker, put together here so that the fixtures below are not read as
# tags of this file: the tool reads every line under tests/, strings too.
const tag = "# " & "SPEC:"

let root = getTempDir() / "nim_spec_coverage_edges"
let exe = getAppDir() / "spec_coverage"
const noTests = newSeq[string]()

proc repo(adrs: openArray[(string, string)]; tests: openArray[(string, string)]): string =
  ## A repository with these ADRs and test files (names relative to tests/).
  removeDir(root)
  createDir(root / "docs" / "adr")
  createDir(root / "tests")
  for (name, text) in adrs: writeFile(root / "docs" / "adr" / name, text)
  for (name, text) in tests:
    createDir(parentDir(root / "tests" / name))
    writeFile(root / "tests" / name, text)
  root

proc repoAt(adrs: openArray[(string, string)]; files: openArray[(string, string)]): string =
  ## A repository with these ADRs and files (names relative to the root).
  removeDir(root)
  createDir(root / "docs" / "adr")
  for (name, text) in adrs: writeFile(root / "docs" / "adr" / name, text)
  for (name, text) in files:
    createDir(parentDir(root / name))
    writeFile(root / name, text)
  root

proc tableRepo(adrs, files: openArray[(string, string)]): string =
  ## A repository whose specifications are rows of tables; docs/adr exists
  ## only when `adrs` is not empty.
  removeDir(root)
  createDir(root)
  if adrs.len > 0: createDir(root / "docs" / "adr")
  for (name, text) in adrs: writeFile(root / "docs" / "adr" / name, text)
  for (name, text) in files:
    createDir(parentDir(root / name))
    writeFile(root / name, text)
  root

proc scenarioRepo(features: openArray[(string, string)]; map: string;
                  tests: openArray[(string, string)]): string =
  ## A repository whose specifications are Scenarios in specs/, joined to
  ## tests by specs/tests.map. No docs/adr.
  removeDir(root)
  createDir(root / "specs")
  createDir(root / "tests")
  for (name, text) in features: writeFile(root / "specs" / name, text)
  if map.len > 0: writeFile(root / "specs" / "tests.map", map)
  for (name, text) in tests: writeFile(root / "tests" / name, text)
  root

const threeRules = "- **ABC-01** a\n- **ABC-02** b\n- **ABC-03** c\n"

proc packageRepo(tests: openArray[(string, string)]): string =
  ## One ADR and a package: the entry src/pkg.nim exports `api` and `types`
  ## whole and one name of `grants`; `api` exports `deep`; `wire` is imported
  ## by the entry and not exported; nothing exports `hidden`.
  repoAt({"ADR-1.md": threeRules}, @{
    "src/pkg.nim": "import pkg/api\nimport pkg/[types, wire as w]\nimport pkg/grants\n" &
                   "export api, types\nexport grants.Method\n",
    "src/pkg/api.nim": "import ./deep\nexport deep\n",
    "src/pkg/deep.nim": "",
    "src/pkg/types.nim": "",
    "src/pkg/wire.nim": "",
    "src/pkg/grants.nim": "",
    "src/pkg/hidden.nim": ""} & @tests)

proc pastEntries(tests: openArray[(string, string)]): seq[string] =
  measure(packageRepo(tests), noTests, noTests, ["tests/external"], ["src/pkg.nim"], noTests).pastEntries

proc lintText(text: string): seq[string] =
  lint(repo({"ADR-1.md": text}, []))

proc lintTable(text: string): seq[string] =
  lint(tableRepo([], {"docs/spec.md": text}), @["docs/spec.md"])

proc tableMeasure(where: string): SpecCoverage =
  measure(where, noTests, noTests, noTests, noTests, noTests, @["docs/spec.md"])

proc taggedAb(tests: string): string =
  repo({"ADR-1.md": "- **AB-01** x\n"}, {"t.nim": tests})

suite "where an identifier in a tag ends":
  # SPEC: SEG-02
  test "Given a tag whose capital run is not an ID (MUST) after an ID, When measured, Then the run is skipped and the ID counts":
    let measured = measure(taggedAb(tag & " AB-01 MUST hold\n"))
    check measured.uncovered == newSeq[string]()
    check measured.undeclared == newSeq[string]()
    check "| AB-01 | tests/t.nim (1) |" in measured.report

  # SPEC: SEG-02
  test "Given tags that end in a dash, the second at the very end of the text, When measured, Then no ID is read from them and the file is read to its end":
    let measured = measure(taggedAb(tag & " AB-01 XY-\n" & tag & " AB-01 XY-Z"))
    check measured.uncovered == newSeq[string]()
    check measured.undeclared == newSeq[string]()
    check "| AB-01 | tests/t.nim (2) |" in measured.report

  # SPEC: SEG-02
  test "Given a tag with AB-x1 (a non-digit before the last digit) beside AB-01, When measured, Then AB-x1 is not an ID":
    let measured = measure(taggedAb(tag & " AB-01, AB-x1,\n"))
    check measured.undeclared == newSeq[string]()
    check "| AB-01 | tests/t.nim (1) |" in measured.report

  # SPEC: SEG-02
  test "Given a tag that ends in three digits at the very end of the text, When measured, Then no part of it is an ID":
    let measured = measure(taggedAb(tag & " AB-01\n" & tag & " AB-012"))
    check measured.undeclared == newSeq[string]()
    check "| AB-01 | tests/t.nim (1) |" in measured.report

  # SPEC: SEG-04
  test "Given a tag AB-01CD-02 with a capital glued to the ID, When measured, Then it is two IDs":
    let where = repo({"ADR-1.md": "- **AB-01** x\n- **CD-02** y\n"}, {"t.nim": tag & " AB-01CD-02\n"})
    let measured = measure(where)
    check measured.uncovered == newSeq[string]()
    check measured.undeclared == newSeq[string]()

  # SPEC: TAG-01
  test "Given an ID written right after the marker with no space, When measured, Then it is a tag":
    let measured = measure(taggedAb(tag & "AB-01\n"))
    check measured.uncovered == newSeq[string]()
    check measured.undeclared == newSeq[string]()
    check "| AB-01 | tests/t.nim (1) |" in measured.report

  # SPEC: SEG-03
  test "Given a tag X4-B-26 whose middle part has one character, When measured, Then it is read as one ID and listed as undeclared":
    let measured = measure(taggedAb(tag & " AB-01\n" & tag & " X4-B-26\n"))
    check measured.undeclared == @["X4-B-26"]
    check measured.uncovered == newSeq[string]()

suite "what a declaration may be":
  # SPEC: DEC-02
  test "Given bold bullets that are empty or begin with a digit beside a real one, When measured, Then only the real one is declared":
    let where = repo({"ADR-1.md": "- **AB-01** x\n- ****\n- **4B-26** y\n"}, {"t.nim": tag & " AB-01\n"})
    let measured = measure(where)
    check measured.declared == @["AB-01"]
    check measured.uncovered == newSeq[string]()
    check measured.undeclared == newSeq[string]()

  # SPEC: DEC-03
  test "Given twelve ADR files created in a scrambled order, When measured, Then the IDs and the ADR paths are in the order of the file names":
    var adrs: seq[(string, string)]
    for n in ["07", "03", "11", "01", "09", "05", "12", "02", "08", "04", "10", "06"]:
      adrs.add ("ADR-" & n & ".md", "- **AB-" & n & "** x\n")
    var all = ""
    for n in 1 .. 12: all.add tag & " AB-" & align($n, 2, '0') & "\n"
    let measured = measure(repo(adrs, {"t.nim": all}))
    var expected: seq[string]
    var paths = ""
    for n in 1 .. 12:
      let nn = align($n, 2, '0')
      expected.add "AB-" & nn
      paths.add "`" & root / "docs" / "adr" / ("ADR-" & nn & ".md") & "`\n"
    check measured.declared == expected
    check paths.replace(root & "/", "") in measured.report

  # SPEC: DEC-04
  test "Given one ID declared twice, When measured, Then the report has the section on duplicates, after a blank line, and the command ends with 1":
    let where = repo({"ADR-1.md": "- **AA-01** x\n- **AA-01** again\n"}, {"t.nim": tag & " AA-01\n"})
    let measured = measure(where)
    check "## Tagged but undeclared IDs (typos)\n\nNone.\n\n## IDs declared more than once\n\n- AA-01 (ADR-1.md:1, ADR-1.md:2)\n" in measured.report
    check execCmdEx(quoteShell(exe) & " " & quoteShell(where)).exitCode == 1

suite "table rows that declare":
  # SPEC: TBL-01
  test "Given first cells with no space after the bar or with no closing bar, When measured with --spec-table, Then each is declared":
    let where = tableRepo([], {"docs/spec.md": "|AB-01|x|\n| AB-02\n|AB-03\n",
                               "tests/t.nim": tag & " AB-01, AB-02, AB-03\n"})
    let measured = tableMeasure(where)
    check measured.declared == @["AB-01", "AB-02", "AB-03"]
    check measured.uncovered == newSeq[string]()

  # SPEC: TBL-02
  test "Given a line that is only a pipe before a row, When measured with --spec-table, Then the line declares nothing and the run goes on":
    let where = tableRepo([], {"docs/spec.md": "|\n| AB-01 | x |\n", "tests/t.nim": tag & " AB-01\n"})
    let measured = tableMeasure(where)
    check measured.declared == @["AB-01"]
    check measured.uncovered == newSeq[string]()

  # SPEC: TBL-06
  test "Given two tables after a heading, the first with a 確かめ方 column, When measured, Then each table keeps its own column":
    let where = tableRepo([], {"docs/spec.md": "# Rules\n\n| ID | 文 | 確かめ方 |\n|---|---|---|\n| MS-01 | x | 測定 |\n\n" &
                                               "| ID | 文 | 備考 |\n|---|---|---|\n| MS-02 | y | 測定 |\n",
                               "tests/t.nim": ""})
    let measured = tableMeasure(where)
    check measured.measured == @["MS-01"]
    check measured.uncovered == @["MS-02"]

  # SPEC: TBL-06
  test "Given a row shorter than the header that ends before the 確かめ方 column, When measured, Then it is not measured and stays uncovered":
    let where = tableRepo([], {"docs/spec.md": "| ID | 文 | 確かめ方 |\n|---|---|---|\n| MS-01 | short row |\n",
                               "tests/t.nim": ""})
    let measured = tableMeasure(where)
    check measured.measured == newSeq[string]()
    check measured.uncovered == @["MS-01"]
    check "Declared: 1  Covered: 0  Uncovered: 1" in measured.report

  # SPEC: TBL-06
  test "Given the table of the measured-section test, When measured, Then the section stands after a blank line and before the typos section":
    const table = "| ID | 文 | 確かめ方 |\n|---|---|---|\n| MS-01 | tested | 機械: E テスト |\n" &
                  "| MS-02 | measured | 測定: `nimble bench` |\n|  MS-03  | measured and tagged |  測定  |\n" &
                  "| MS-04 | reviewed | 人: レビュー |\n| MS-06 | both | 機械: E テスト。測定も |\n\n" &
                  "| ID | 測定 |\n|---|---|\n| MS-05 | 測定 |\n"
    let measured = tableMeasure(tableRepo([], {"docs/spec.md": table, "tests/t.nim": tag & " MS-01, MS-03\n"}))
    check "- MS-05\n\n## Measured, not tested\n\n- MS-02 (docs/spec.md:4)\n\n## Tagged but undeclared IDs (typos)\n\nNone.\n" in measured.report

suite "specifications written as Scenarios (edges)":
  # SPEC: SCN-01
  test "Given eight feature files created in a scrambled order, When measured with --scenarios, Then the IDs are declared in the order of the file names":
    var features: seq[(string, string)]
    var map = ""
    for letter in ["e", "h", "c", "g", "a", "f", "b", "d"]:
      features.add (letter & ".feature", "@spec:S-" & letter & "\nScenario: x\n")
      map.add "S-" & letter & " | tests/t.nim | n\n"
    let measured = measure(scenarioRepo(features, map, {"t.nim": ""}), noTests, @["specs"])
    check measured.declared == @["S-a", "S-b", "S-c", "S-d", "S-e", "S-f", "S-g", "S-h"]
    var listed: seq[string]
    for line in measured.report.splitLines:
      if line.startsWith("`specs/") and line.endsWith(".feature`"): listed.add line
    check listed == @["`specs/a.feature`", "`specs/b.feature`", "`specs/c.feature`", "`specs/d.feature`",
                      "`specs/e.feature`", "`specs/f.feature`", "`specs/g.feature`", "`specs/h.feature`"]

  # SPEC: SCN-08
  test "Given a Scenario whose only tag is a bare @spec:, When measured, Then no ID is declared for it and it is listed without an identifier":
    let where = scenarioRepo({"a.feature": "@spec:OK-1\nScenario: fine\n\n@spec:\nScenario: bare\n"},
                             "OK-1 | tests/t.nim | a\n", {"t.nim": ""})
    let measured = measure(where, noTests, @["specs"])
    check measured.declared == @["OK-1"]
    check measured.unnumbered == @["specs/a.feature: bare"]

  # SPEC: SCN-04
  test "Given a Scenario line with no space after the colon, When measured, Then the title is named whole":
    let where = scenarioRepo({"a.feature": "Scenario:bare\n"}, "OK-1 | tests/t.nim | a\n", {"t.nim": ""})
    let measured = measure(where, noTests, @["specs"])
    check measured.unnumbered == @["specs/a.feature: bare"]
    check "- specs/a.feature: bare" in measured.report

  # SPEC: SCN-09
  test "Given tags and a content line of one character or a longer one before a Scenario, When measured, Then the tags are detached":
    let where = scenarioRepo({"a.feature": "@spec:Z-1\nx\nScenario: s\n\n@spec:Z-2\nGiven y\nScenario: t\n"},
                             "OK-1 | tests/t.nim | a\n", {"t.nim": ""})
    let measured = measure(where, noTests, @["specs"])
    check measured.declared == newSeq[string]()
    check measured.unnumbered == @["specs/a.feature: s", "specs/a.feature: t"]

  # SPEC: SCN-09
  test "Given a blank line or a # comment between the tags and the Scenario, When measured, Then the tags still belong to it":
    let where = scenarioRepo({"a.feature": "@spec:B-1\n\nScenario: one\n\n@spec:B-2\n# a comment\nScenario: two\n"},
                             "B-1 | tests/t.nim | a\nB-2 | tests/t.nim | b\n", {"t.nim": ""})
    let measured = measure(where, noTests, @["specs"])
    check measured.declared == @["B-1", "B-2"]
    check measured.unnumbered == newSeq[string]()

  # SPEC: SCN-10
  test "Given map rows with an empty file cell or an empty ID cell, When the command is run, Then each ends with 2 naming the row":
    let feature = "@spec:OK-1\nScenario: fine\n"
    let emptyFile = scenarioRepo({"a.feature": feature}, "OK-1 |  | n\n", {"t.nim": ""})
    var message = ""
    try: discard measure(emptyFile, noTests, @["specs"])
    except SpecCoverageError as e: message = e.msg
    check "tests.map:1" in message
    let (fileOut, fileCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(emptyFile) & " --scenarios specs")
    check fileCode == 2
    check "tests.map:1" in fileOut
    let emptyId = scenarioRepo({"a.feature": feature}, " | tests/t.nim | n\n", {"t.nim": ""})
    let (idOut, idCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(emptyId) & " --scenarios specs")
    check idCode == 2
    check "tests.map:1" in idOut

  # SPEC: SCN-10
  test "Given a map row with an empty test name, When measured, Then the row is accepted":
    let where = scenarioRepo({"a.feature": "@spec:OK-1\nScenario: fine\n"}, "OK-1 | tests/t.nim | \n", {"t.nim": ""})
    let measured = measure(where, noTests, @["specs"])
    check measured.uncovered == newSeq[string]()
    check measured.declared == @["OK-1"]

  # SPEC: SCN-01
  test "Given a Scenario tag and a map row whose ID has one character, When measured, Then the row is accepted":
    let where = scenarioRepo({"a.feature": "@spec:Z\nScenario: s\n"}, "Z | tests/t.nim | n\n", {"t.nim": ""})
    let measured = measure(where, noTests, @["specs"])
    check measured.uncovered == newSeq[string]()
    check measured.declared == @["Z"]

  # SPEC: SCN-04
  test "Given a map row whose file name has one character and no such file, When measured, Then it is a row naming a missing file, not a malformed row":
    let where = scenarioRepo({"a.feature": "@spec:OK-1\nScenario: s\n"}, "OK-1 | x | n\n", {"t.nim": ""})
    let measured = measure(where, noTests, @["specs"])
    check measured.missingFiles == @["OK-1 | x"]

suite "the order and the layout of the report":
  # SPEC: COV-04
  test "Given an undeclared ID tagged in eight files created in a scrambled order, When measured, Then the files are listed in the order of their names":
    var tests: seq[(string, string)]
    for letter in ["e", "h", "c", "g", "a", "f", "b", "d"]:
      tests.add (letter & ".nim", tag & " ZZ-99\n")
    let measured = measure(repo({"ADR-1.md": "- **AB-01** x\n"}, tests))
    check "- ZZ-99 (tagged in: tests/a.nim, tests/b.nim, tests/c.nim, tests/d.nim, tests/e.nim, tests/f.nim, tests/g.nim, tests/h.nim)" in measured.report

  # SPEC: COV-04
  test "Given ten undeclared IDs tagged in a scrambled order, When measured, Then they are listed in the order of their characters":
    let ids = ["QQ-07", "AA-03", "MM-11", "ZZ-99", "BB-02", "KK-05", "TT-08", "CC-04", "XX-10", "DD-06"]
    let measured = measure(taggedAb(tag & " AB-01, " & ids.join(", ") & "\n"))
    var listed: seq[string]
    for line in measured.report.splitLines:
      if line.startsWith("- ") and "(tagged in:" in line: listed.add line[2 .. 6]
    check listed == @["AA-03", "BB-02", "CC-04", "DD-06", "KK-05", "MM-11", "QQ-07", "TT-08", "XX-10", "ZZ-99"]
    check measured.undeclared == listed

  # SPEC: EXT-02
  test "Given one external place, When measured, Then the report names it and counts the IDs with and without an external test":
    let where = repoAt({"ADR-1.md": "- **ABC-01** a\n"}, {"tests/external/a.nim": tag & " ABC-01\n"})
    let measured = measure(where, noTests, noTests, ["tests/external"], noTests, noTests)
    check "External tests are the files under `tests/external/**`." in measured.report
    let two = repoAt({"ADR-1.md": "- **ABC-01** a\n- **ABC-02** b\n"}, {
      "tests/external/a.nim": tag & " ABC-01\n", "tests/internal/b.nim": tag & " ABC-01\n" & tag & " ABC-02\n"})
    check "Declared: 2  Covered: 2  Uncovered: 0\nWith an external test: 1  Without: 1\n" in
      measure(two, ["tests"], noTests, ["tests/external"], noTests, noTests).report

  # SPEC: EXT-01
  test "Given every ID tagged under the external place, When measured, Then the section on IDs without an external test says None.":
    let where = repoAt({"ADR-1.md": "- **ABC-01** a\n"}, {"tests/external/a.nim": tag & " ABC-01\n"})
    let measured = measure(where, noTests, noTests, ["tests/external"], noTests, noTests)
    check measured.report.endsWith("## Declared IDs without an external test\n\nNone.\n")

  # SPEC: ENT-06
  test "Given one --entry, When measured, Then the report says which entries the external tests may read":
    let measured = measure(packageRepo({"tests/external/t.nim": ""}), noTests, noTests, ["tests/external"], ["src/pkg.nim"], noTests)
    check "External tests are the files under `tests/external/**`.\nOf the sources, they may read the entries\n`src/pkg.nim`\nand the modules those export whole.\n" in measured.report

suite "what an external test may read (edges)":
  # SPEC: ENT-05
  test "Given an import followed by a comment, When measured, Then the module is still named":
    check pastEntries({"tests/external/t.nim": "import pkg/hidden # a remark\n"}) ==
      @["tests/external/t.nim: src/pkg/hidden.nim"]

  # SPEC: ENT-05
  test "Given a bracket group followed by another item, When measured, Then the item after the group is read":
    check pastEntries({"tests/external/t.nim": "import pkg/[api, types], pkg/hidden\n"}) ==
      @["tests/external/t.nim: src/pkg/hidden.nim"]

  # SPEC: ENT-05
  test "Given a bracket group that is a single name, When measured, Then the module is named without the bracket":
    check pastEntries({"tests/external/t.nim": "import pkg/[hidden]\n"}) ==
      @["tests/external/t.nim: src/pkg/hidden.nim"]

  # SPEC: ENT-05
  test "Given an import with except after a module nothing exports, When measured, Then the module is named whole":
    check pastEntries({"tests/external/t.nim": "import pkg/hidden except Thing\n"}) ==
      @["tests/external/t.nim: src/pkg/hidden.nim"]

  # SPEC: ENT-05
  test "Given an import after a blank line, When measured, Then it is read":
    check pastEntries({"tests/external/t.nim": "import pkg\n\nimport pkg/hidden\n"}) ==
      @["tests/external/t.nim: src/pkg/hidden.nim"]

  # SPEC: ENT-05
  test "Given a file that ends in an import line with a trailing comma and no newline, When measured, Then it is read to its end":
    check pastEntries({"tests/external/t.nim": "import pkg/hidden,"}) ==
      @["tests/external/t.nim: src/pkg/hidden.nim"]

  # SPEC: ENT-05
  test "Given modules whose names have one letter, read with import, from and a bracket group, When measured, Then each is listed":
    check pastEntries({"src/h.nim": "", "src/pkg/a.nim": "",
                       "tests/external/t_a.nim": "import h\n",
                       "tests/external/t_b.nim": "from h import x\n",
                       "tests/external/t_c.nim": "import pkg/[a]\n"}) ==
      @["tests/external/t_a.nim: src/h.nim", "tests/external/t_b.nim: src/h.nim", "tests/external/t_c.nim: src/pkg/a.nim"]

  # SPEC: ENT-01
  test "Given an entry that imports a module under a one-letter alias and exports the alias, When an external test reads the module, Then it is public":
    let where = repoAt({"ADR-1.md": threeRules}, {
      "src/pkg.nim": "import pkg/api as a\nexport a\n", "src/pkg/api.nim": "",
      "tests/external/t.nim": "import pkg/api\n"})
    check measure(where, noTests, noTests, ["tests/external"], ["src/pkg.nim"], noTests).pastEntries == newSeq[string]()

  # SPEC: ENT-02
  test "Given an external test that imports a source module and no --entry, When measured, Then nothing is judged":
    let where = repoAt({"ADR-1.md": threeRules}, {"src/hidden.nim": "", "tests/external/t.nim": "import hidden\n"})
    let measured = measure(where, noTests, noTests, ["tests/external"], noTests, noTests)
    check measured.pastEntries == newSeq[string]()
    check "reach past" notin measured.report

  # SPEC: ENT-02
  test "Given an external test that includes a helper under the external place, When measured, Then the include is not listed, unless the helper reads a hidden module":
    check pastEntries({"tests/external/t.nim": "include ./helper\n", "tests/external/helper.nim": ""}) == newSeq[string]()
    check pastEntries({"tests/external/t.nim": "include ./helper\n",
                       "tests/external/helper.nim": "include ../../src/pkg/hidden\n"}) ==
      @["tests/external/helper.nim: src/pkg/hidden.nim", "tests/external/t.nim: src/pkg/hidden.nim"]

  # SPEC: ENT-03
  test "Given an entry that re-exports a standard-library module whole, When measured, Then nothing is read from outside the root and nothing is listed":
    let where = repoAt({"ADR-1.md": threeRules}, {
      "src/pkg.nim": "import std/tables\nexport tables\n", "tests/external/t.nim": "import pkg\n"})
    check measure(where, noTests, noTests, ["tests/external"], ["src/pkg.nim"], noTests).pastEntries == newSeq[string]()

  # SPEC: OUT-01
  test "Given an external test that reaches past the entries, When the command is run, Then the section stands after a blank line and lists the file, and with one finding the command ends with 1":
    let where = packageRepo({"tests/external/t.nim": "import pkg/hidden\n" & tag & " ABC-01, ABC-02, ABC-03\n"})
    let (output, code) = execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --external tests/external --entry src/pkg.nim")
    check code == 1
    check "\n\n## External tests that reach past the entries\n\n- tests/external/t.nim: src/pkg/hidden.nim\n" in output
    check "None." notin output.split("## External tests that reach past the entries")[1]

  # SPEC: OUT-01
  test "Given external tests that read only what the entry exports, When the command is run, Then the section says None. and the command ends with 0":
    let where = packageRepo({"tests/external/t.nim": "import pkg\n" & tag & " ABC-01, ABC-02, ABC-03\n"})
    let (output, code) = execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --external tests/external --entry src/pkg.nim")
    check code == 0
    check output.endsWith("## External tests that reach past the entries\n\nNone.\n")

suite "the command (edges)":
  # SPEC: DEC-04
  test "Given one ID declared twice and nothing else wrong, When the command is run, Then it ends with 1":
    let where = repo({"ADR-1.md": "- **AA-01** x\n- **AA-01** y\n"}, {"t.nim": tag & " AA-01\n"})
    check execCmdEx(quoteShell(exe) & " " & quoteShell(where)).exitCode == 1

  # SPEC: CLI-01
  test "Given a root with no ADR, When the command is run with --lint, Then it ends with 2 and says why":
    removeDir(root)
    createDir(root)
    let (output, code) = execCmdEx(quoteShell(exe) & " " & quoteShell(root) & " --lint")
    check code == 2
    check "no ADR found under" in output

  # SPEC: CLI-03
  test "Given an ADR that exists and cannot be read, When the command is run with and without --lint, Then it ends with 2 and the reason has the prefix":
    let where = repo({"ADR-1.md": "- **AB-01** x\n"}, {"t.nim": tag & " AB-01\n"})
    let adrPath = where / "docs" / "adr" / "ADR-1.md"
    setFilePermissions(adrPath, {})
    defer: setFilePermissions(adrPath, {fpUserRead, fpUserWrite})
    var readable = true
    try: discard readFile(adrPath)
    except IOError: readable = false
    if not readable:
      let (measureOut, measureCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(where))
      check measureCode == 2
      check measureOut.startsWith("spec_coverage: ")
      let (lintOut, lintCode) = execCmdEx(quoteShell(exe) & " " & quoteShell(where) & " --lint")
      check lintCode == 2
      check lintOut.startsWith("spec_coverage: ")
    else:
      skip()

suite "the shape of a statement (edges of --lint)":
  # SPEC: LNT-04
  test "Given a statement that begins right after the ID with no space, When linted, Then its first letters count":
    check lintText("- **AB-01**MUST read X and MAY skip Y.\n") == @["ADR-1.md:1: AB-01: levels MUST+MAY"]

  # SPEC: LNT-04
  test "Given a statement that ends in a level word with no full stop, When linted, Then the last letters count":
    check lintText("- **AB-01** MUST read X and MAY\n") == @["ADR-1.md:1: AB-01: levels MUST+MAY"]

  # SPEC: LNT-04
  test "Given a statement with a lone bold mark, When linted, Then the ID's own marks do not join it":
    check lintText("- **AB-01** One. ** two\n") == @["ADR-1.md:1: AB-01: sentences 2"]

  # SPEC: LNT-04
  test "Given a nested bullet whose ID begins with a level word, When linted, Then the ID is not part of the statement":
    check lintText("  - **MAY-01** The tool MUST read X.\n").len == 0

  # SPEC: LNT-04
  test "Given a continuation indented by one space, When linted, Then it belongs to the statement":
    check lintText("- **AB-01** One part\n One more. Another.\n") == @["ADR-1.md:1: AB-01: sentences 2"]

  # SPEC: LNT-04
  test "Given a line that is not indented after a declaration, When linted, Then it is not part of the statement":
    check lintText("- **AB-01** One rule.\nSecond. Third.\n").len == 0

  # SPEC: LNT-01
  test "Given a declaration on the last line of a file with no final newline, When linted, Then it is checked":
    check lintText("- **AB-01** One. Two.") == @["ADR-1.md:1: AB-01: sentences 2"]

  # SPEC: LNT-04
  test "Given an indented continuation of one character, When linted, Then it belongs to the statement":
    check lintText("- **AB-01** One.\n  B\n") == @["ADR-1.md:1: AB-01: sentences 2"]

  # SPEC: LNT-11
  test "Given an indented line of only white space after a declaration, When linted, Then it ends the statement":
    check lintText("- **AB-01** One.\n  \n  Two. Three.\n").len == 0

  # SPEC: LNT-09
  test "Given a level word between two code spans, When linted, Then the word outside the spans counts":
    check lintText("- **AB-01** `ab` MUST x `cd` MAY y\n") == @["ADR-1.md:1: AB-01: levels MUST+MAY"]

  # SPEC: LNT-09
  test "Given a code span that begins a sentence, When linted, Then the next sentence is counted":
    check lintText("- **AB-01** One. `x` two.\n") == @["ADR-1.md:1: AB-01: sentences 2"]

  # SPEC: LNT-09
  test "Given a full stop right after a code span, When linted, Then it cuts a sentence":
    check lintText("- **AB-01** Use `x`. Then stop.\n") == @["ADR-1.md:1: AB-01: sentences 2"]

  # SPEC: LNT-06
  test "Given a 。 with one character on each side, When linted, Then it is two sentences":
    check lintText("- **AB-01** A。b\n") == @["ADR-1.md:1: AB-01: sentences 2"]

  # SPEC: LNT-06
  test "Given a run of two 。 between two characters, When linted, Then the lone 。 is a sentence of its own":
    check lintText("- **AB-01** 一。。二\n") == @["ADR-1.md:1: AB-01: sentences 3"]

  # SPEC: LNT-10
  test "Given nine ADRs created in a scrambled order that each hold a finding, When linted, Then the lines follow the order of the file names":
    var adrs: seq[(string, string)]
    for n in ["7", "3", "9", "1", "5", "2", "8", "4", "6"]:
      adrs.add ("ADR-" & n & ".md", "- **AB-0" & n & "** One. Two.\n")
    var expected: seq[string]
    for n in 1 .. 9: expected.add "ADR-" & $n & ".md:1: AB-0" & $n & ": sentences 2"
    check lint(repo(adrs, [])) == expected

suite "the shape of a table row's statement (edges of --lint)":
  # SPEC: LNT-05
  test "Given an indented table, When linted with --spec-table, Then its rows are linted":
    check lintTable("  | ID | concept | rule |\n  |---|---|---|\n  | TB-01 | thing | One. Two. |\n") ==
      @["docs/spec.md:3: TB-01: sentences 2"]

  # SPEC: LNT-05
  test "Given a table after a line of text, When linted, Then its own 確かめ方 column is left out":
    check lintTable("Intro.\n\n| ID | concept | rule | 確かめ方 |\n|---|---|---|---|\n| TB-01 | thing | One. | 測定. Again. |\n").len == 0

  # SPEC: LNT-05
  test "Given a row whose first cell is not an ID, When linted, Then it is not a declaration and is not reported":
    check lintTable("| ID | concept | rule |\n|---|---|---|\n| TB-01 | thing | Only one. |\n| 補足 | One. Two. | Three. |\n").len == 0

  # SPEC: LNT-05
  test "Given a row whose second cell holds two sentences, When linted, Then the concept column counts":
    check lintTable("| ID | concept | rule |\n|---|---|---|\n| TB-01 | One. Two. | x |\n") ==
      @["docs/spec.md:3: TB-01: sentences 2"]

  # SPEC: LNT-05
  test "Given a row whose ID begins with a level word, When linted, Then the ID is not part of the statement":
    check lintTable("| ID | concept | rule |\n|---|---|---|\n| MAY-01 | thing | The tool MUST read. |\n").len == 0

removeDir(root)
