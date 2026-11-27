## G1 spec coverage (ADR-SPC-0001).
##
##     spec_coverage <repo-root> [--tests <dir>]... [--scenarios <dir>]...
##                   [--external <dir>]... [--entry <file>]... [--src <dir>]...
##                   [--spec-table <file>]...
##
## Extracts every spec ID the ADRs declare (`- **XXX-NN** ...` bullets; an
## ID may join several parts, `XXX-YY-NN`) and
## every tag under the test directories (`<repo-root>/tests` unless `--tests`
## names others, relative to the root): `# SPEC: XXX-NN` in `.nim` files,
## `// SPEC: XXX-NN` in `.gleam`, `.js`, `.mjs`, `.ts`, `.tsx` and `.sol` files. Prints a table
## ID -> test files (count), and exits non-zero if either side disagrees with
## the other: a declared ID with no tag (G1 is not 100%), or a tag naming an
## ID no ADR declared (a typo in the tag).
##
## `--scenarios <dir>` also reads specifications written as Gherkin
## Scenarios: `@spec:ID` on the tag lines before a `Scenario` in
## `<dir>/*.feature` declares an ID, and `<dir>/tests.map` (`ID | test file |
## test name` per line) joins it to tests. With it the ADRs may be absent.
##
## `--external <dir>` names where the external tests are: an
## ID tagged only outside them fails. `--entry <file>` names the entry
## modules of a Nim package: an external test may then read, of the sources
## (`--src <dir>`, `src` by default), only what an entry exports whole.
##
## `--spec-table <file>` also reads specifications declared as Markdown
## table rows whose first cell is an ID. With it the ADRs may be absent.
##
## Its stdout IS `<repo-root>/docs/quality/g1-spec-coverage.md` (generated,
## not hand-typed). Run via each package's own task (`nim specCoverage`,
## or `nimble specCoverage` where the tasks are nimble's): the report names
## the tool, not the task, since the task's name is each package's choice.
import std/[os, strutils, algorithm, tables, sets, sequtils]
import spec_sentences

const
  hashMarker = "# SPEC:"
  slashMarker = "// SPEC:"

proc markerFor(path: string): string {.raises: [].} =
  ## The comment marker the file's extension is read with; "" for a file
  ## that is not read at all (ADR-SPC-0001 LNG-01).
  case path.splitFile.ext
  of ".nim": hashMarker
  of ".gleam", ".js", ".mjs", ".ts", ".tsx", ".sol": slashMarker
  else: ""

proc isUpperLetter(c: char): bool {.raises: [].} = c in {'A'..'Z'}
proc isDigit(c: char): bool {.raises: [].} = c in {'0'..'9'}

proc idAt(text: string; start, minChars: int): (string, int) {.raises: [].} =
  ## The ID that begins at `start` (ADR-SPC-0001 SEG-01, SEG-02, SEG-03):
  ## parts of at least `minChars` capitals or digits, each beginning with a
  ## capital, joined by `-`, then `-` and exactly 2 digits. Returns it ("" if the run there is not one) and where the run
  ## ends, so the caller never reads a later part (`RS-01` of `STO-RS-012`)
  ## as an ID of its own.
  let n = text.len
  var i = start
  while true:
    var j = i
    while j < n and (isUpperLetter(text[j]) or isDigit(text[j])): inc j
    if j - i < minChars or j >= n or text[j] != '-': return ("", j)
    if j + 1 < n and isUpperLetter(text[j + 1]):
      i = j + 1
      continue
    if j + 2 < n and isDigit(text[j + 1]) and isDigit(text[j + 2]) and
       (j + 3 >= n or not isDigit(text[j + 3])):
      return (text[start .. j + 2], j + 3)
    return ("", j)

proc isDeclarableId(candidate: string): bool {.raises: [].} =
  ## `candidate` is exactly one ID whose every part has 2 characters or more.
  candidate.len > 0 and isUpperLetter(candidate[0]) and idAt(candidate, 0, 2)[0] == candidate

proc declaredIdOnLine(line: string): string {.raises: [].} =
  ## `- **XXX-NN** ...` at the start of a (left-trimmed) line. "" if this
  ## line is not such a bullet. The shape (exactly 2 digits) is checked so
  ## another bold bullet cannot pass as a spec ID.
  let s = line.strip(leading = true, trailing = false)
  if not s.startsWith("- **"): return ""
  let closeIdx = s.find("**", 4)
  if closeIdx < 0: return ""
  let candidate = s[4 ..< closeIdx]
  if isDeclarableId(candidate): candidate else: ""

proc tableIdOnLine(line: string): string {.raises: [].} =
  ## The ID that is the whole first cell of a Markdown table row (TBL-01,
  ## TBL-02). "" if this line is not such a row.
  let s = line.strip(leading = true, trailing = false)
  if not s.startsWith("|"): return ""
  let closeIdx = s.find('|', 1)
  let cell = (if closeIdx < 0: s[1 .. ^1] else: s[1 ..< closeIdx]).strip()
  if isDeclarableId(cell): cell else: ""

const measuredColumn = "確かめ方"
const measuredMark = "測定"

proc cellsOf(line: string): seq[string] {.raises: [].} =
  ## The cells of a table row, split at every `|`, without the spaces around
  ## them. The text before the first `|` and after the last one is no cell.
  let s = line.strip()
  var parts = s.split('|')
  if parts.len < 2: return @[]
  parts = parts[1 ..< parts.len]
  if s.endsWith("|"): parts.setLen(parts.len - 1)
  for p in parts: result.add p.strip()

proc extractIds(text: string): seq[string] {.raises: [].} =
  ## Every ID in `text`, a joined one as a whole, with exactly 2 digits, so
  ## a reference like "ADR-XYZ-0001" (4 digits) is never taken for one.
  var i = 0
  let n = text.len
  while i < n:
    if isUpperLetter(text[i]):
      let (id, next) = idAt(text, i, 1)
      if id.len > 0: result.add id
      i = next
    else:
      inc i

const
  scenarioTag = "@spec:"
  scenarioKeywords = ["Scenario", "シナリオ", "テンプレ"]
    ## How a Scenario line begins in English and Japanese Gherkin (SCN-01, SCN-07):
    ## Scenario, Scenario Outline, Scenario Template; シナリオ, シナリオアウトライン,
    ## シナリオテンプレート, シナリオテンプレ, テンプレ. "Example" is left out: it would
    ## also match the "Examples:" of an outline.
  mapName = "tests.map"
  mapSeparator = " | "

type
  SpecCoverageError* = object of CatchableError

  SpecCoverage* = object
    report*: string       ## the Markdown that is docs/quality/g1-spec-coverage.md
    declared*: seq[string]  ## every declared ID, in the order of the report's table
    uncovered*: seq[string]
    measured*: seq[string]  ## declared to be measured, not tested (TBL-06), and tagged by no test
    undeclared*: seq[string]
    missingFiles*: seq[string]  ## map rows, as "ID | file", whose file is absent
    unnumbered*: seq[string]    ## Scenarios, as "feature file: title", without an ID
    withoutExternal*: seq[string]  ## declared and tagged, but nowhere under an external place
    pastEntries*: seq[string]   ## as "test file: file it reads", what no entry exports
    duplicated*: seq[string]    ## as "ID (ADR file:line, ...)", IDs more than one ADR bullet declares

  Reading = object
    ## One module named by an `import`, `from`, `include` or `export`.
    keyword: string  ## "import" (also for `from`), "include" or "export"
    path: string     ## as written, without quotes and without `.nim`
    name: string     ## what the importing module calls it: the alias, or the last part

proc withoutComment(line: string): string {.raises: [].} =
  ## `line` up to a `#` that is not inside a string literal.
  var quoted = false
  for i, c in line:
    if c == '"': quoted = not quoted
    elif c == '#' and not quoted: return line[0 ..< i]
  line

proc topLevelParts(text: string): seq[string] {.raises: [].} =
  ## `text` cut at the commas that are outside brackets.
  var depth = 0
  var part = ""
  for c in text:
    if c == '[': inc depth
    elif c == ']': dec depth
    if c == ',' and depth == 0:
      result.add part
      part = ""
    else:
      part.add c
  result.add part

proc reading(keyword, item: string): Reading {.raises: [].} =
  var text = item.strip()
  let exceptIdx = text.find(" except ")
  if exceptIdx >= 0: text = text[0 ..< exceptIdx].strip()
  var alias = ""
  let asIdx = text.find(" as ")
  if asIdx >= 0:
    alias = text[asIdx + 4 .. ^1].strip()
    text = text[0 ..< asIdx].strip()
  text = text.strip(chars = {'"'})
  if text.endsWith(".nim"): text = text[0 ..< text.len - 4]
  Reading(keyword: keyword, path: text, name: if alias.len > 0: alias else: text.rsplit('/', maxsplit = 1)[^1])

proc readings(text: string): seq[Reading] {.raises: [].} =
  ## The modules the `import`, `from … import`, `include` and `export`
  ## statements of a Nim file name (ADR-SPC-0001 ENT-05). Read line by
  ## line: a statement goes on while a bracket is open or a line ends with a
  ## comma, and a `when` around it is not looked at.
  let lines = text.splitLines()
  var i = 0
  while i < lines.len:
    let first = withoutComment(lines[i]).strip()
    inc i
    var keyword = ""
    for candidate in ["import", "include", "export", "from"]:
      if first == candidate or first.startsWith(candidate & " "): keyword = candidate
    if keyword.len == 0: continue
    var body = first[keyword.len .. ^1].strip()
    while i < lines.len and (body.len == 0 or body.endsWith(",") or body.count('[') > body.count(']')):
      body.add " " & withoutComment(lines[i]).strip()
      inc i
    if keyword == "from":
      let importIdx = body.find(" import")
      if importIdx > 0: result.add reading("import", body[0 ..< importIdx])
      continue
    for part in topLevelParts(body):
      let item = part.strip()
      if item.len == 0: continue
      let open = item.find('[')
      if open < 0:
        result.add reading(keyword, item)
      else:
        let close = item.rfind(']')
        if close < open: continue
        let prefix = item[0 ..< open]
        for inner in item[open + 1 ..< close].split(','):
          if inner.strip().len > 0: result.add reading(keyword, prefix & inner.strip())

proc isUnder(path, dir: string): bool {.raises: [].} =
  path.startsWith(dir & DirSep)

proc resolved(path, fromDir, repoRoot: string; srcRoots: openArray[string]): string {.raises: [].} =
  ## The file under the repository that `path` names for a module in
  ## `fromDir`: next to it first, then under a source root. "" for anything
  ## else (the standard library, another package).
  for base in @[fromDir] & @srcRoots:
    let candidate = (base / path & ".nim").normalizedPath
    if fileExists(candidate) and candidate.isUnder(repoRoot): return candidate
  ""
proc measure*(root: string; testDirs, scenarioDirs, externalDirs, entries, srcDirs: openArray[string];
              specTables: openArray[string] = []): SpecCoverage {.raises: [SpecCoverageError, IOError, OSError, ValueError].} =
  ## Reads the ADRs and the tests under `root` and reports which declared
  ## IDs have a tagged test and which tags name no declared ID. `testDirs`
  ## are relative to `root`; none means `tests`, which may be absent. A
  ## named directory that is absent is an error: a typo must not read as
  ## "no tags". `scenarioDirs`, relative to `root` too, hold the feature
  ## files and the map of ADR-SPC-0001 SCN-01..06. `externalDirs` are where
  ## the external tests are, `entries` the entry modules they may read and
  ## `srcDirs` (none: `src`) where modules are looked for (EXT-01..04,
  ## ENT-01..05); all relative to `root`. `specTables` are Markdown files,
  ## relative to `root`, whose table rows declare IDs (TBL-01..07).
  let repoRoot = root.absolutePath.normalizedPath
  if entries.len > 0 and externalDirs.len == 0:
    raise newException(SpecCoverageError, "--entry needs --external: the tests it judges are the external ones")
  for dir in externalDirs:
    if not dirExists(repoRoot / dir):
      raise newException(SpecCoverageError, "external test directory not found: " & dir)
  for entry in entries:
    if not fileExists(repoRoot / entry):
      raise newException(SpecCoverageError, "entry not found: " & entry)
  for dir in srcDirs:
    if not dirExists(repoRoot / dir):
      raise newException(SpecCoverageError, "source directory not found: " & dir)
  for table in specTables:
    if not fileExists(repoRoot / table):
      raise newException(SpecCoverageError, "spec table not found: " & table)
  let adrDir = repoRoot / "docs" / "adr"
  let dirs = if testDirs.len == 0: @["tests"] else: @testDirs
  for dir in testDirs:
    if not dirExists(repoRoot / dir):
      raise newException(SpecCoverageError, "test directory not found: " & dir)

  var adrFiles: seq[string] = @[]
  for path in walkFiles(adrDir / "*.md"): adrFiles.add path
  adrFiles.sort()
  if adrFiles.len == 0 and scenarioDirs.len == 0 and specTables.len == 0:
    raise newException(SpecCoverageError, "no ADR found under " & adrDir)

  var declaredOrder: seq[string] = @[]
  var declaredSeen: Table[string, bool]
  var declaredAt: Table[string, seq[string]]  # ADR bullets only: Scenarios share IDs on purpose
  for adr in adrFiles:
    let adrLines = readFile(adr).splitLines()
    for number, line in adrLines:
      let id = declaredIdOnLine(line)
      if id.len == 0: continue
      declaredAt.mgetOrPut(id, @[]).add extractFilename(adr) & ":" & $(number + 1)
      if not declaredSeen.hasKey(id):
        declaredSeen[id] = true
        declaredOrder.add id
  var tableFiles: seq[string] = @[]
  var measuredAt: Table[string, string]  # IDs to be measured, not tested (TBL-06), and where
  for table in specTables:
    let tablePath = (repoRoot / table).normalizedPath
    let name = tablePath.relativePath(repoRoot)
    var declaresAny = false
    let tableLines = readFile(tablePath).splitLines()
    var inTable = false
    var column = -1   # the 確かめ方 column of the table this line is in, -1 for none
    for number, line in tableLines:
      let isRow = line.strip(leading = true, trailing = false).startsWith("|")
      if not isRow:
        inTable = false
        continue
      if not inTable:
        inTable = true
        column = cellsOf(line).find(measuredColumn)
      let id = tableIdOnLine(line)
      if id.len == 0: continue
      declaresAny = true
      if column >= 0:
        let cells = cellsOf(line)
        if column < cells.len and cells[column].startsWith(measuredMark) and not measuredAt.hasKey(id):
          measuredAt[id] = name & ":" & $(number + 1)
      declaredAt.mgetOrPut(id, @[]).add name & ":" & $(number + 1)
      if not declaredSeen.hasKey(id):
        declaredSeen[id] = true
        declaredOrder.add id
    if not declaresAny:
      raise newException(SpecCoverageError, "no specification ID declared in " & table)
    tableFiles.add name
  var duplicated: seq[string] = @[]
  for id in declaredOrder:
    if declaredAt.getOrDefault(id).len > 1:
      duplicated.add id & " (" & declaredAt[id].join(", ") & ")"

  # Scenarios: the declarations, and the rows of the map as (id, file).
  var featureFiles: seq[string] = @[]
  var mapFiles: seq[string] = @[]
  var mapRows: seq[(string, string)] = @[]
  var unnumbered: seq[string] = @[]
  for dir in scenarioDirs:
    let scenarioDir = repoRoot / dir
    if not dirExists(scenarioDir):
      raise newException(SpecCoverageError, "scenario directory not found: " & dir)
    var features: seq[string] = @[]
    for path in walkFiles(scenarioDir / "*.feature"): features.add path
    features.sort()
    if features.len == 0:
      raise newException(SpecCoverageError, "no .feature file under " & dir)
    let mapPath = scenarioDir / mapName
    if not fileExists(mapPath):
      raise newException(SpecCoverageError, "no " & mapName & " under " & dir)
    for feature in features:
      featureFiles.add feature.relativePath(repoRoot)
      var tags: seq[string] = @[]
      for rawLine in readFile(feature).splitLines():
        let line = rawLine.strip()
        if line.startsWith("@"):
          tags.add line.splitWhitespace()
        elif scenarioKeywords.anyIt(line.startsWith(it)):
          var numbered = false
          for tag in tags:
            if tag.startsWith(scenarioTag) and tag.len > scenarioTag.len:
              numbered = true
              let id = tag[scenarioTag.len .. ^1]
              if not declaredSeen.hasKey(id):
                declaredSeen[id] = true
                declaredOrder.add id
          if not numbered:
            let colon = line.find(':')
            let title = if colon < 0: line else: line[colon + 1 .. ^1].strip()
            unnumbered.add feature.relativePath(repoRoot) & ": " & title
          tags = @[]
        elif line.len > 0 and not line.startsWith("#"):
          # Tags belong to the Scenario they stand right before.
          tags = @[]
    mapFiles.add mapPath.relativePath(repoRoot)
    var lineNumber = 0
    for rawLine in readFile(mapPath).splitLines():
      inc lineNumber
      if rawLine.strip().len == 0: continue
      let cells = rawLine.split(mapSeparator, maxsplit = 2)
      if cells.len != 3 or cells[0].strip().len == 0 or cells[1].strip().len == 0:
        raise newException(SpecCoverageError, mapPath.relativePath(repoRoot) & ":" & $lineNumber &
          ": not 'ID | test file | test name'")
      mapRows.add (cells[0].strip(), cells[1].strip())

  var files: seq[string] = @[]
  var fileSeen: Table[string, bool]
  for dir in dirs:
    for path in walkDirRec(repoRoot / dir, yieldFilter = {pcFile}):
      let normal = path.normalizedPath
      if markerFor(normal).len > 0 and not fileSeen.hasKey(normal):
        fileSeen[normal] = true
        files.add normal
  files.sort()

  var taggedBy: Table[string, seq[string]] # id -> files, one entry per tag
  for path in files:
    # This file's own doc comment shows the tag syntax; it is not a tag.
    if path.extractFilename == "spec_coverage.nim": continue
    let relPath = path.relativePath(repoRoot)
    let marker = markerFor(path)
    for line in readFile(path).splitLines():
      let markerIdx = line.find(marker)
      if markerIdx < 0: continue
      for id in extractIds(line[markerIdx + marker.len .. ^1]):
        taggedBy.mgetOrPut(id, @[]).add relPath

  var missingFiles: seq[string] = @[]
  for (id, file) in mapRows:
    taggedBy.mgetOrPut(id, @[]).add file
    if not fileExists(repoRoot / file): missingFiles.add id & mapSeparator & file

  var externalRoots: seq[string] = @[]
  for dir in externalDirs: externalRoots.add (repoRoot / dir).normalizedPath
  proc isExternal(file: string): bool =
    ## `file`, relative to the root, is under an external place.
    for base in externalRoots:
      if (repoRoot / file).normalizedPath.isUnder(base): return true
    false

  # What the external tests read that no entry exports (ENT-01..05).
  var pastEntries: seq[string] = @[]
  if entries.len > 0:
    var srcRoots: seq[string] = @[]
    for dir in (if srcDirs.len == 0: @["src"] else: @srcDirs): srcRoots.add (repoRoot / dir).normalizedPath
    proc underSources(path: string): bool =
      for base in srcRoots:
        if path.isUnder(base): return true
      false
    var publicModules: HashSet[string]
    var pending: seq[string] = @[]
    for entry in entries: pending.add (repoRoot / entry).normalizedPath
    while pending.len > 0:
      let module = pending.pop()
      if module in publicModules: continue
      publicModules.incl module
      var imported: Table[string, string]
      let named = readings(readFile(module))
      for item in named:
        if item.keyword == "import":
          let target = resolved(item.path, module.parentDir, repoRoot, srcRoots)
          if target.len > 0: imported[item.name] = target
      for item in named:
        if item.keyword == "export" and '.' notin item.path and imported.hasKey(item.name):
          pending.add imported[item.name]
    var found: HashSet[string]
    proc judge(test, file: string; visited: var HashSet[string]) =
      if file in visited: return
      visited.incl file
      for item in readings(readFile(file)):
        if item.keyword == "export": continue
        let target = resolved(item.path, file.parentDir, repoRoot, srcRoots)
        if target.len == 0: continue
        if item.keyword == "include" and target.underSources:
          found.incl test & ": " & target.relativePath(repoRoot)
        elif target in publicModules:
          discard
        elif isExternal(target.relativePath(repoRoot)):
          judge(test, target, visited)
        else:
          found.incl test & ": " & target.relativePath(repoRoot)
    for dir in externalDirs:
      for path in walkDirRec(repoRoot / dir, yieldFilter = {pcFile}):
        if path.splitFile.ext != ".nim": continue
        var visited: HashSet[string]
        judge(path.normalizedPath.relativePath(repoRoot), path.normalizedPath, visited)
    for entry in found: pastEntries.add entry
    pastEntries.sort()

  var uncovered: seq[string] = @[]
  var measured: seq[string] = @[]
  var withoutExternal: seq[string] = @[]
  var lines: seq[string] = @[]
  lines.add "# G1 spec coverage"
  lines.add ""
  lines.add "Generated by `spec_coverage` from the `- **ID**` bullets declared in"
  for adr in adrFiles:
    lines.add "`" & adr.relativePath(repoRoot) & "`"
  if dirs == @["tests"]:
    lines.add "and every `# SPEC: ID` tag under `tests/**`. Do not hand-edit -- re-run"
  else:
    var places: seq[string] = @[]
    for dir in dirs: places.add "`" & dir & "/**`"
    lines.add "and every `" & hashMarker & " ID` (Nim) or `" & slashMarker &
      " ID` (Gleam, JavaScript, TypeScript) tag under " & places.join(", ") &
      ". Do not hand-edit -- re-run"
  lines.add "`spec_coverage` and commit its output instead."
  if tableFiles.len > 0:
    lines.add ""
    lines.add "Also from the IDs in the first cell of the table rows of"
    for table in tableFiles: lines.add "`" & table & "`"
  if scenarioDirs.len > 0:
    lines.add ""
    lines.add "Also from the `" & scenarioTag & "ID` tags of the Scenarios in"
    for feature in featureFiles: lines.add "`" & feature & "`"
    lines.add "joined to tests by the rows of"
    for map in mapFiles: lines.add "`" & map & "`"
  if externalDirs.len > 0:
    var places: seq[string] = @[]
    for dir in externalDirs: places.add "`" & dir & "/**`"
    lines.add ""
    lines.add "External tests are the files under " & places.join(", ") & "."
    if entries.len > 0:
      lines.add "Of the sources, they may read the entries"
      for entry in entries: lines.add "`" & entry & "`"
      lines.add "and the modules those export whole."
  lines.add ""
  lines.add "| ID | test files (count) |"
  lines.add "|---|---|"
  for id in declaredOrder:
    if taggedBy.hasKey(id):
      var counts: Table[string, int]
      for f in taggedBy[id]:
        counts[f] = counts.getOrDefault(f, 0) + 1
      var fileNames: seq[string] = @[]
      for f in counts.keys: fileNames.add f
      fileNames.sort()
      var cell: seq[string] = @[]
      for f in fileNames: cell.add f & " (" & $counts[f] & ")"
      lines.add "| " & id & " | " & cell.join(", ") & " |"
      if externalDirs.len > 0:
        var external = false
        for f in fileNames:
          if isExternal(f): external = true
        if not external: withoutExternal.add id
    elif measuredAt.hasKey(id):
      measured.add id
      lines.add "| " & id & " | measured (not tested) |"
    else:
      uncovered.add id
      lines.add "| " & id & " | **NONE** |"

  var undeclared: seq[string] = @[]
  for id in taggedBy.keys:
    if not declaredSeen.hasKey(id): undeclared.add id
  undeclared.sort()

  lines.add ""
  let tested = declaredOrder.len - uncovered.len - measured.len
  lines.add "Declared: " & $declaredOrder.len & "  " &
    "Covered: " & $tested & "  " &
    "Uncovered: " & $uncovered.len &
    (if measured.len > 0: "  Measured: " & $measured.len else: "")
  if externalDirs.len > 0:
    lines.add "With an external test: " & $(tested - withoutExternal.len) &
      "  Without: " & $withoutExternal.len
  lines.add ""
  lines.add "## Uncovered declared IDs"
  lines.add ""
  if uncovered.len == 0:
    lines.add "None."
  else:
    for id in uncovered: lines.add "- " & id
  if measured.len > 0:
    lines.add ""
    lines.add "## Measured, not tested"
    lines.add ""
    for id in measured: lines.add "- " & id & " (" & measuredAt.getOrDefault(id) & ")"
  lines.add ""
  lines.add "## Tagged but undeclared IDs (typos)"
  lines.add ""
  if undeclared.len == 0:
    lines.add "None."
  else:
    for id in undeclared:
      lines.add "- " & id & " (tagged in: " & taggedBy[id].join(", ") & ")"
  if duplicated.len > 0:
    lines.add ""
    lines.add "## IDs declared more than once"
    lines.add ""
    for entry in duplicated: lines.add "- " & entry

  if scenarioDirs.len > 0:
    lines.add ""
    lines.add "## Map rows that name a missing file"
    lines.add ""
    if missingFiles.len == 0:
      lines.add "None."
    else:
      for row in missingFiles: lines.add "- " & row
    lines.add ""
    lines.add "## Scenarios without an identifier"
    lines.add ""
    if unnumbered.len == 0:
      lines.add "None."
    else:
      for scenario in unnumbered: lines.add "- " & scenario

  if externalDirs.len > 0:
    lines.add ""
    lines.add "## Declared IDs without an external test"
    lines.add ""
    if withoutExternal.len == 0:
      lines.add "None."
    else:
      for id in withoutExternal: lines.add "- " & id
  if entries.len > 0:
    lines.add ""
    lines.add "## External tests that reach past the entries"
    lines.add ""
    if pastEntries.len == 0:
      lines.add "None."
    else:
      for entry in pastEntries: lines.add "- " & entry

  result.report = lines.join("\n") & "\n"
  result.declared = declaredOrder
  result.withoutExternal = withoutExternal
  result.pastEntries = pastEntries
  result.missingFiles = missingFiles
  result.unnumbered = unnumbered
  result.uncovered = uncovered
  result.measured = measured
  result.undeclared = undeclared
  result.duplicated = duplicated

proc measure*(root: string; testDirs, scenarioDirs: openArray[string]): SpecCoverage {.raises: [SpecCoverageError, IOError, OSError, ValueError].} =
  ## Every tagged test counts, wherever it is.
  measure(root, testDirs, scenarioDirs, newSeq[string](), newSeq[string](), newSeq[string]())

proc measure*(root: string; testDirs: openArray[string]): SpecCoverage {.raises: [SpecCoverageError, IOError, OSError, ValueError].} =
  ## The ADRs only.
  measure(root, testDirs, newSeq[string]())

proc measure*(root: string): SpecCoverage {.raises: [SpecCoverageError, IOError, OSError, ValueError].} =
  ## The default places: `<root>/tests`.
  measure(root, newSeq[string]())

proc withoutCode(statement: string): string {.raises: [].} =
  ## LNT-09: each code span (`` `…` ``) becomes one capital letter, so that what it
  ## quotes is neither a full stop nor a level word, and a sentence may still begin with it.
  var i = 0
  while i < statement.len:
    if statement[i] == '`':
      let close = statement.find('`', i + 1)
      if close > i:
        result.add 'C'
        i = close + 1
        continue
    result.add statement[i]
    inc i

proc sentenceCount(statement: string): int {.raises: [].} =
  ## LNT-06: the sentences of SRC-03, each cut again at a `。` that text follows.
  for piece in cutSentences(collapseSpace(withoutBold(statement))):
    var rest = piece
    while true:
      let at = rest.find("。")
      if at < 0 or rest[at + "。".len .. ^1].strip().len == 0:
        if rest.strip().len > 0: inc result
        break
      inc result
      rest = rest[at + "。".len .. ^1]

proc lintLine(place, id, statement: string): seq[string] {.raises: [].} =
  ## LNT-01, LNT-02: the findings for one declaration.
  let prose = withoutCode(statement)
  let sentences = sentenceCount(prose)
  if sentences > 1: result.add place & ": " & id & ": sentences " & $sentences
  let levels = upperWordsIn(prose)
  if levels.len > 1: result.add place & ": " & id & ": levels " & levels.join("+")

proc lint*(root: string; specTables: openArray[string] = []): seq[string]
          {.raises: [SpecCoverageError, IOError, OSError, ValueError].} =
  ## The declarations under `root` (ADR bullets, and rows of `specTables`)
  ## whose statement holds more than one sentence or level word (LNT-01..08).
  let repoRoot = root.absolutePath.normalizedPath
  for table in specTables:
    if not fileExists(repoRoot / table):
      raise newException(SpecCoverageError, "spec table not found: " & table)
  var adrFiles: seq[string] = @[]
  for path in walkFiles(repoRoot / "docs" / "adr" / "*.md"): adrFiles.add path
  adrFiles.sort()
  if adrFiles.len == 0 and specTables.len == 0:
    raise newException(SpecCoverageError, "no ADR found under " & repoRoot / "docs" / "adr")
  for adr in adrFiles:
    let lines = readFile(adr).splitLines()
    for number, line in lines:
      let id = declaredIdOnLine(line)
      if id.len == 0: continue
      let s = line.strip(leading = true, trailing = false)
      var statement = s[s.find("**", 4) + 2 .. ^1]
      var next = number + 1
      while next < lines.len and lines[next].len > 0 and lines[next][0] in Whitespace and
            lines[next].strip().len > 0 and not lines[next].strip().startsWith("- "):
        statement.add " " & lines[next].strip()
        inc next
      result.add lintLine(extractFilename(adr) & ":" & $(number + 1), id, statement)
  for table in specTables:
    let tablePath = (repoRoot / table).normalizedPath
    let name = tablePath.relativePath(repoRoot)
    var inTable = false
    var column = -1
    let tableLines = readFile(tablePath).splitLines()
    for number, line in tableLines:
      if not line.strip(leading = true, trailing = false).startsWith("|"):
        inTable = false
        continue
      if not inTable:
        inTable = true
        column = cellsOf(line).find(measuredColumn)
      let id = tableIdOnLine(line)
      if id.len == 0: continue
      var parts: seq[string] = @[]
      for index, cell in cellsOf(line):
        if index > 0 and index != column: parts.add cell
      result.add lintLine(name & ":" & $(number + 1), id, parts.join(" "))

when isMainModule:
  const usage = "usage: spec_coverage <repo-root> [--tests <dir>]... [--scenarios <dir>]... " &
                "[--external <dir>]... [--entry <file>]... [--src <dir>]... [--spec-table <file>]... [--lint]"
  const options = ["--tests", "--scenarios", "--external", "--entry", "--src", "--spec-table"]

  proc parseArgs(args: seq[string]; roots: var seq[string]; values: var array[6, seq[string]];
                 lintMode: var bool): bool {.raises: [].} =
    ## false on a misuse: an option without a value, an unknown option.
    var i = 0
    while i < args.len:
      let option = options.find(args[i])
      if option >= 0:
        if i + 1 >= args.len: return false
        values[option].add args[i + 1]
        i += 2
      elif args[i] == "--lint":
        lintMode = true
        inc i
      elif args[i].startsWith("--"):
        return false
      else:
        roots.add args[i]
        inc i
    true

  proc main(): int =
    var args: seq[string] = @[]
    for i in 1 .. paramCount(): args.add paramStr(i)
    var roots: seq[string] = @[]
    var values: array[6, seq[string]]
    var lintMode = false
    if not parseArgs(args, roots, values, lintMode) or roots.len != 1:
      stderr.writeLine usage
      return 2
    if lintMode:
      var findings: seq[string]
      try:
        findings = lint(roots[0], values[5])
      except SpecCoverageError as e:
        stderr.writeLine e.msg
        return 2
      except CatchableError as e:
        stderr.writeLine "spec_coverage: " & e.msg
        return 2
      for finding in findings: stdout.writeLine finding
      return (if findings.len > 0: 1 else: 0)
    var measured: SpecCoverage
    try:
      measured = measure(roots[0], values[0], values[1], values[2], values[3], values[4], values[5])
    except SpecCoverageError as e:
      stderr.writeLine e.msg
      return 2
    except CatchableError as e:
      stderr.writeLine "spec_coverage: " & e.msg
      return 2
    stdout.write measured.report
    if measured.uncovered.len > 0 or measured.undeclared.len > 0 or
       measured.missingFiles.len > 0 or measured.unnumbered.len > 0 or
       measured.withoutExternal.len > 0 or measured.pastEntries.len > 0 or
       measured.duplicated.len > 0: 1 else: 0
  quit(main())
