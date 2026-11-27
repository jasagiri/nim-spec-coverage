## G0 source traceability (ADR-SPC-0001 TRC, SRC).
##
##     spec_trace <repo-root> [--scenarios <dir>]... [--source <dir>]... [--skip <version>]...
##
## Reads `<repo-root>/docs/quality/spec-traceability.tsv`, a table that ties
## each normative sentence of the document the specification came from (a
## standard, a contract) to the spec IDs that state it, or to the reason it
## is out of scope. Reports the rows tied to nothing and without a reason,
## and the IDs a row names that no ADR (or `--scenarios` feature) declares.
## With `--source <dir>` it also reads the normative sentences out of the
## document's `.md` and `.mdx` files and reports those the table lacks and
## the rows whose sentence the document no longer has.
##
## Its stdout IS `<repo-root>/docs/quality/g0-spec-traceability.md`
## (generated, not hand-typed). Exits 1 when it reports anything, 2 on a
## misuse.
import std/[os, strutils, sets, tables]
import spec_coverage
import spec_sentences
export spec_sentences

const
  tablePath = "docs/quality/spec-traceability.tsv"
  requiredColumns = ["version", "file", "line", "sentence", "status", "spec_ids"]
  linkedStatuses = ["linked", "partial"]
  excludedStatuses = ["application", "other-party", "not-normative"]

type
  Trace* = object
    report*: string               ## the Markdown that is docs/quality/g0-spec-traceability.md
    withoutReason*: seq[string]   ## as "document:line", the rows tied to nothing and left unexplained
    undeclared*: seq[string]      ## spec IDs a row names that nothing declares
    added*: seq[string]           ## as "document:line", the source sentences the table lacks
    removed*: seq[string]         ## as "document:line", the rows whose sentence the source lacks

  Row = object
    version, file, line, text, status: string
    ids: seq[string]

proc documentName(version, file: string): string {.raises: [].} =
  (if version.len > 0: version & "/" else: "") & file

proc identity(version, file, text: string): string {.raises: [].} =
  ## SRC-06: the document and the sentence with its white space made plain.
  documentName(version, file) & "\x1F" & collapseSpace(text)

proc readTable(path: string): seq[Row] {.raises: [TraceError, IOError, OSError].} =
  if not fileExists(path):
    raise newException(TraceError, tablePath & " not found")
  var header: seq[string] = @[]
  var column: Table[string, int]
  var number = 0
  for rawLine in readFile(path).splitLines():
    inc number
    let line = rawLine.strip(leading = false, chars = {'\r'})
    if line.len == 0: continue
    let cells = line.split('\t')
    if header.len == 0:
      header = cells
      for index, name in header: column[name] = index
      for name in requiredColumns:
        if not column.hasKey(name):
          raise newException(TraceError, tablePath & ": no column '" & name & "'")
      continue
    if cells.len != header.len:
      raise newException(TraceError, tablePath & ":" & $number & ": " & $cells.len &
        " columns, the header has " & $header.len)
    proc cell(name: string): string {.raises: [].} = cells[column.getOrDefault(name)]
    var ids: seq[string] = @[]
    for id in cell("spec_ids").split(','):
      if id.strip().len > 0: ids.add id.strip()
    result.add Row(version: cell("version"), file: cell("file"), line: cell("line"),
                   text: cell("sentence"), status: cell("status"), ids: ids)

proc whyNoReason(row: Row): string {.raises: [].} =
  ## "" when the row is tied or excused; else what is missing (TRC-02).
  if row.status in linkedStatuses:
    if row.ids.len == 0: row.status & ": no spec ID" else: ""
  elif row.status in excludedStatuses: ""
  elif row.status == "sdk": "sdk"
  else: "unknown status: " & row.status

proc section(lines: var seq[string]; title: string; items: seq[string]) {.raises: [].} =
  lines.add ""
  lines.add "## " & title
  lines.add ""
  if items.len == 0:
    lines.add "None."
  else:
    for item in items: lines.add "- " & item

proc trace*(root: string; scenarioDirs, sources, skips: openArray[string];
            specTables: openArray[string] = []): Trace
           {.raises: [TraceError, SpecCoverageError, IOError, OSError, ValueError].} =
  ## Checks the table under `root` (TRC-01..08) and, given `sources`, the
  ## table against the documents there (SRC-01..08). The directories and
  ## `specTables` are relative to `root`.
  let repoRoot = root.absolutePath.normalizedPath
  if sources.len == 0 and skips.len > 0:
    raise newException(TraceError, "--skip needs --source: it leaves versions out of the comparison")
  for place in sources:
    if not dirExists(repoRoot / place):
      raise newException(TraceError, "source directory not found: " & place)
  let rows = readTable(repoRoot / tablePath)
  let declared = measure(root, newSeq[string](), scenarioDirs, newSeq[string](), newSeq[string](),
                         newSeq[string](), specTables).declared
  let declaredSet = declared.toHashSet

  var tied, excused = 0
  var withoutReason: seq[string] = @[]
  var undeclaredIds: seq[string] = @[]
  var namedBy: Table[string, seq[string]]
  for row in rows:
    let where = documentName(row.version, row.file) & ":" & row.line
    let missing = whyNoReason(row)
    if missing.len > 0:
      withoutReason.add where & " [" & missing & "] " & row.text
    elif row.status in linkedStatuses: inc tied
    else: inc excused
    for id in row.ids:
      if id notin declaredSet:
        if not namedBy.hasKey(id): undeclaredIds.add id
        namedBy.mgetOrPut(id, @[]).add where
  var undeclaredLines: seq[string] = @[]
  for id in undeclaredIds: undeclaredLines.add id & " (rows: " & namedBy[id].join(", ") & ")"

  var found: seq[Sentence] = @[]
  var added, removed: seq[string] = @[]
  var addedLines, removedLines: seq[string] = @[]
  if sources.len > 0:
    for place in sources: found.add extractSentences(repoRoot / place, skips)
    var inTable, inSource: HashSet[string]
    for row in rows:
      if row.version notin skips: inTable.incl identity(row.version, row.file, row.text)
    for sentence in found: inSource.incl identity(sentence.version, sentence.file, sentence.text)
    var listed: HashSet[string]
    for sentence in found:
      let key = identity(sentence.version, sentence.file, sentence.text)
      if key in inTable or key in listed: continue
      listed.incl key
      let where = documentName(sentence.version, sentence.file) & ":" & $sentence.line
      added.add where
      addedLines.add where & " " & sentence.text
    for row in rows:
      if row.version in skips: continue
      let key = identity(row.version, row.file, row.text)
      if key in inSource or key in listed: continue
      listed.incl key
      let where = documentName(row.version, row.file) & ":" & row.line
      removed.add where
      removedLines.add where & " [" & row.status & "] " & row.text

  var lines: seq[string] = @[]
  lines.add "# G0 spec traceability"
  lines.add ""
  lines.add "Generated by `spec_trace` from the rows of `" & tablePath & "`"
  lines.add "and the spec IDs declared for this repository. Do not hand-edit -- re-run"
  lines.add "`spec_trace` and commit its output instead."
  if sources.len > 0:
    lines.add ""
    lines.add "Compared with the normative sentences of"
    for place in sources: lines.add "`" & place & "`"
    if skips.len > 0:
      var left: seq[string] = @[]
      for version in skips: left.add "`" & version & "`"
      lines.add "leaving out the versions " & left.join(", ") & "."
  if specTables.len > 0:
    lines.add ""
    lines.add "Also from the IDs in the first cell of the table rows of"
    for table in specTables: lines.add "`" & table & "`"
  lines.add ""
  lines.add "Sentences: " & $rows.len & "  Linked: " & $tied & "  Excluded with a reason: " & $excused &
    "  Without a reason: " & $withoutReason.len
  lines.add "Declared IDs: " & $declared.len & "  Undeclared IDs: " & $undeclaredIds.len
  if sources.len > 0:
    lines.add "Source sentences: " & $found.len & "  Added: " & $added.len & "  Removed: " & $removed.len
  lines.section "Rows without a reason", withoutReason
  lines.section "Undeclared IDs", undeclaredLines
  if sources.len > 0:
    lines.section "Sentences added in the source", addedLines
    lines.section "Sentences removed from the source", removedLines

  result.report = lines.join("\n") & "\n"
  result.withoutReason = withoutReason
  result.undeclared = undeclaredIds
  result.added = added
  result.removed = removed

when isMainModule:
  const usage = "usage: spec_trace <repo-root> [--scenarios <dir>]... [--source <dir>]... [--skip <version>]... [--spec-table <file>]..."
  const options = ["--scenarios", "--source", "--skip", "--spec-table"]

  proc parseArgs(args: seq[string]; roots: var seq[string]; values: var array[4, seq[string]]): bool {.raises: [].} =
    ## false on a misuse: an option without a value, an unknown option.
    var i = 0
    while i < args.len:
      let option = options.find(args[i])
      if option >= 0:
        if i + 1 >= args.len: return false
        values[option].add args[i + 1]
        i += 2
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
    var values: array[4, seq[string]]
    if not parseArgs(args, roots, values) or roots.len != 1:
      stderr.writeLine usage
      return 2
    var traced: Trace
    try:
      traced = trace(roots[0], values[0], values[1], values[2], values[3])
    except TraceError as e:
      stderr.writeLine e.msg
      return 2
    except SpecCoverageError as e:
      stderr.writeLine e.msg
      return 2
    except CatchableError as e:
      stderr.writeLine "spec_trace: " & e.msg
      return 2
    stdout.write traced.report
    if traced.withoutReason.len > 0 or traced.undeclared.len > 0 or
       traced.added.len > 0 or traced.removed.len > 0: 1 else: 0
  quit(main())
