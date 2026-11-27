## The normative sentences of specification prose (ADR-SPC-0001 SRC-01..05).
##
## Written by hand instead of with `std/re`: a regular expression library
## would make the verdict of a quality gate depend on a shared library that
## the machine may not have. The rules are those of the Python program that
## made the first traceability table (SRC-08 holds the two to each other).
import std/[os, strutils, algorithm, unicode]

type
  TraceError* = object of CatchableError
    ## A misuse of the tools: a missing place, table or column.

  Sentence* = object
    version*: string   ## the first directory of the document's name; "" for a file directly in the place
    file*: string      ## the rest of the name, `/` separated
    section*: string
    line*: int
    level*: string     ## the normative words, `+` joined; `lower:` first for small letters
    how*: string       ## "keyword", "inherited" or "lowercase"
    text*: string

  UnitKind = enum ukParagraph, ukItem, ukRow

  Unit = object
    section: string
    line: int
    text: string
    kind: UnitKind

const
  upperWords = ["MUST NOT", "SHALL NOT", "SHOULD NOT", "NOT RECOMMENDED", "MUST", "SHALL",
                "SHOULD", "REQUIRED", "RECOMMENDED", "MAY", "OPTIONAL"]
  lowerWords = ["must not", "must", "should not", "should", "cannot", "can not", "is required",
                "are required", "is not allowed", "are not allowed", "not permitted",
                "prohibited", "forbidden", "needs to", "need to", "has to", "have to", "shall"]
  abbreviations = ["e.g.", "i.e.", "vs.", "etc."]
  asciiLetters = {'a'..'z', 'A'..'Z'}

# --- characters ---------------------------------------------------------------

proc isSpaceRune(r: Rune): bool {.raises: [].} =
  ## What a Python `str` calls white space (`\s`, `strip()`).
  let c = int(r)
  c in 0x09 .. 0x0D or c in 0x1C .. 0x20 or c == 0x85 or c == 0xA0 or c == 0x1680 or
    c in 0x2000 .. 0x200A or c == 0x2028 or c == 0x2029 or c == 0x202F or c == 0x205F or c == 0x3000

proc spaceRun(s: string; at: int): int {.raises: [].} =
  ## The bytes of the white space that starts at `at`.
  var i = at
  while i < s.len:
    var r: Rune
    var next = i
    fastRuneAt(s, next, r)
    if not isSpaceRune(r): break
    i = next
  i - at

proc stripSpace(s: string): string {.raises: [].} =
  var i = 0
  var first = -1
  var lastEnd = 0
  while i < s.len:
    let start = i
    var r: Rune
    fastRuneAt(s, i, r)
    if not isSpaceRune(r):
      if first < 0: first = start
      lastEnd = i
  if first < 0: "" else: s[first ..< lastEnd]

proc collapseSpace*(s: string): string {.raises: [].} =
  ## Each run of white space becomes one space; none at either end. This is
  ## what makes two spellings of a sentence the same sentence (SRC-06).
  var i = 0
  var pending = false
  while i < s.len:
    let run = spaceRun(s, i)
    if run > 0:
      pending = true
      i += run
    else:
      if pending and result.len > 0: result.add ' '
      pending = false
      var r: Rune
      let start = i
      fastRuneAt(s, i, r)
      result.add s[start ..< i]

proc isWordAt(s: string; at: int): bool {.raises: [].} =
  ## `\w` for the character that starts at `at`; false past the end.
  if at >= s.len: return false
  var r: Rune
  var i = at
  fastRuneAt(s, i, r)
  r.isAlpha or r == Rune('_') or int(r) in int('0') .. int('9')

proc isWordBefore(s: string; at: int): bool {.raises: [].} =
  if at <= 0: return false
  let (r, _) = lastRune(s, at - 1)
  r.isAlpha or r == Rune('_') or int(r) in int('0') .. int('9')

# --- the normative words --------------------------------------------------------

proc addOnce(words: var seq[string]; word: string) {.raises: [].} =
  if word notin words: words.add word

proc upperWordsIn*(s: string): seq[string] {.raises: [].} =
  ## The capitalised words of RFC 2119 in `s`, in order, each once.
  var i = 0
  while i < s.len:
    if i == 0 or s[i - 1] notin asciiLetters:
      var hit = ""
      for word in upperWords:
        if s.continuesWith(word, i) and (i + word.len >= s.len or s[i + word.len] notin asciiLetters):
          hit = word
          break
      if hit.len > 0:
        result.addOnce hit
        i += hit.len
        continue
    inc i

proc lowerWordsIn(s: string): seq[string] {.raises: [].} =
  var i = 0
  while i < s.len:
    if not isWordBefore(s, i):
      var hit = ""
      for word in lowerWords:
        if s.continuesWith(word, i) and not isWordAt(s, i + word.len):
          hit = word
          break
      if hit.len > 0:
        result.addOnce hit
        i += hit.len
        continue
    inc i

# --- units of a Markdown document ------------------------------------------------

proc listMarkerLen(s: string): int {.raises: [].} =
  ## The length of `- `, `* `, `+ `, `1. ` or `1) ` at the start; 0 for none.
  var i = 0
  if s.len > 0 and s[0] in {'-', '*', '+'}:
    i = 1
  else:
    while i < s.len and s[i] in {'0'..'9'}: inc i
    if i == 0 or i >= s.len or s[i] notin {'.', ')'}: return 0
    inc i
  let run = spaceRun(s, i)
  if run == 0: 0 else: i + run

proc isMarkupLine(s: string): bool {.raises: [].} =
  ## `import …`, `export …`, or a line that is nothing but one HTML tag.
  if s.startsWith("import ") or s.startsWith("export "): return true
  if s.len < 3 or s[0] != '<' or s[^1] != '>': return false
  var i = 1
  if s[i] in {'/', '!'}: inc i
  i < s.len and s[i] in asciiLetters and s.find('>') == s.len - 1

proc isSeparatorRow(s: string): bool {.raises: [].} =
  ## `|---|:--:|`: a table's line under its header.
  if s.len < 2 or s[0] != '|': return false
  var i = 1
  while i < s.len:
    var r: Rune
    fastRuneAt(s, i, r)
    if not (r == Rune(':') or r == Rune('|') or r == Rune('-') or isSpaceRune(r)): return false
  true

proc withoutQuoteMark(s: string): string {.raises: [].} =
  ## `> text` is `text`: the mark and one space.
  if s.len == 0 or s[0] != '>': return s
  var i = 1
  if i < s.len:
    var r: Rune
    var next = i
    fastRuneAt(s, next, r)
    if isSpaceRune(r): i = next
  s[i .. ^1]

proc markdownUnits(text: string): seq[Unit] {.raises: [].} =
  let lines = text.split('\n')
  var section = ""
  var inFence = false
  var buffer: seq[string] = @[]
  var start = 0
  var kind = ukParagraph
  var i = 0
  if lines.len > 0 and stripSpace(lines[0]) == "---":
    i = 1
    while i < lines.len and stripSpace(lines[i]) != "---": inc i
    inc i
  template flush() =
    if buffer.len > 0:
      var parts: seq[string] = @[]
      for part in buffer: parts.add stripSpace(part)
      result.add Unit(section: section, line: start, text: parts.join(" "), kind: kind)
      buffer = @[]
  while i < lines.len:
    let s = stripSpace(lines[i])
    if s.startsWith("```") or s.startsWith("~~~"):
      flush()
      inFence = not inFence
      inc i
      continue
    if inFence:
      inc i
      continue
    if s.len == 0:
      flush()
      inc i
      continue
    var hashes = 0
    while hashes < s.len and s[hashes] == '#': inc hashes
    if hashes in 1 .. 6 and spaceRun(s, hashes) > 0:
      flush()
      section = stripSpace(s[hashes ..< s.len])
      inc i
      continue
    if isMarkupLine(s):
      flush()
      inc i
      continue
    if s.startsWith("|"):
      flush()
      if not isSeparatorRow(s): result.add Unit(section: section, line: i + 1, text: s, kind: ukRow)
      inc i
      continue
    let marker = listMarkerLen(s)
    if marker > 0:
      flush()
      buffer = @[s[marker .. ^1]]
      start = i + 1
      kind = ukItem
      inc i
      continue
    if buffer.len == 0:
      start = i + 1
      kind = ukParagraph
    buffer.add withoutQuoteMark(s)
    inc i
  flush()

# --- the typedoc page ---------------------------------------------------------------

proc unescapeHtml(s: string): string {.raises: [].} =
  ## The character references that `html.unescape` would turn back, for the
  ## names typedoc writes into prose (others stay as written: SRC-05).
  var i = 0
  while i < s.len:
    if s[i] == '&':
      let semicolon = s.find(';', i + 1)
      if semicolon > i + 1 and semicolon - i <= 10:
        let name = s[i + 1 ..< semicolon]
        var replaced = ""
        case name
        of "quot": replaced = "\""
        of "amp": replaced = "&"
        of "lt": replaced = "<"
        of "gt": replaced = ">"
        of "apos": replaced = "'"
        of "nbsp": replaced = " "
        else:
          if name.len > 1 and name[0] == '#':
            var code = -1
            try:
              code = if name[1] in {'x', 'X'}: parseHexInt(name[2 .. ^1]) else: parseInt(name[1 .. ^1])
            except ValueError:
              code = -1
            if code > 0 and code <= 0x10FFFF: replaced = $Rune(code)
        if replaced.len > 0:
          result.add replaced
          i = semicolon + 1
          continue
    result.add s[i]
    inc i

proc withoutTags(s: string): string {.raises: [].} =
  var i = 0
  while i < s.len:
    if s[i] == '<':
      let close = s.find('>', i + 1)
      if close > i + 1:
        i = close + 1
        continue
    result.add s[i]
    inc i

proc schemaUnits(text: string): seq[Unit] {.raises: [].} =
  ## The prose of a typedoc page: the `<p>` and `<li>` of each type and field.
  var section = ""
  var member = ""
  var lineNo = 1
  var counted = 0
  proc lineAt(pos: int): int =
    # `pos` only grows, so the newlines are counted once.
    while counted < pos:
      if text[counted] == '\n': inc lineNo
      inc counted
    lineNo
  var i = 0
  while i < text.len:
    if (i == 0 or text[i - 1] == '\n') and text.continuesWith("### `", i):
      let close = text.find('`', i + 5)
      if close > i + 5:
        let afterName = close + 1
        let reach = afterName + spaceRun(text, afterName)
        var endAt = -1
        for k in countdown(reach, afterName):
          if k == text.len or text[k] == '\n':
            endAt = k
            break
        if endAt >= 0:
          section = text[i + 5 ..< close]
          member = ""
          i = endAt
          continue
    const anchor = "class=\"tsd-anchor-link\" id=\""
    if text.continuesWith(anchor, i):
      let close = text.find('"', i + anchor.len)
      if close > i + anchor.len:
        member = text[i + anchor.len ..< close]
        i = close + 1
        continue
    var tag = ""
    if text.continuesWith("<p>", i): tag = "p"
    elif text.continuesWith("<li>", i): tag = "li"
    if tag.len > 0:
      let opened = i + tag.len + 2
      let close = text.find("</" & tag & ">", opened)
      if close >= 0:
        let inner = text[opened ..< close]
        let at = i
        if tag == "li" and "<p>" in inner:
          # The paragraph inside is read when the scan gets to it.
          i = opened
          continue
        i = close + tag.len + 3
        let prose = collapseSpace(unescapeHtml(withoutTags(inner)))
        if prose.len > 0:
          result.add Unit(section: section & (if member.len > 0: " / " & member else: ""),
                          line: lineAt(at), text: prose, kind: ukParagraph)
        continue
    inc i

# --- sentences --------------------------------------------------------------------------

proc withoutBold*(s: string): string {.raises: [].} =
  ## `**word**` is `word`; a `*` that does not close a bold run stays.
  var i = 0
  while i < s.len:
    if s.continuesWith("**", i):
      var j = i + 2
      while j < s.len and s[j] != '*': inc j
      if j > i + 2 and s.continuesWith("**", j):
        result.add s[i + 2 ..< j]
        i = j + 2
        continue
    result.add s[i]
    inc i

proc cutSentences*(text: string): seq[string] {.raises: [].} =
  ## SRC-03. The cut takes the one closing quote or bracket after the full
  ## stop with it, as the Python program did, so that the sentences of the
  ## table already made are the sentences cut here.
  var from0 = 0
  var p = 1
  while p <= text.len:
    if text[p - 1] in {'.', '!', '?'}:
      var blocked = false
      for abbreviation in abbreviations:
        if text[0 ..< p].endsWith(abbreviation): blocked = true
      if not blocked:
        var j = p
        if j < text.len:
          if text[j] in {'"', ')'}: inc j
          elif text.continuesWith("”", j): j += 3
        let run = spaceRun(text, j)
        let next = j + run
        if run > 0 and next < text.len and
           (text[next] in {'A'..'Z', '`', '*', '[', '(', '"'} or text.continuesWith("“", next)):
          result.add text[from0 ..< p]
          from0 = next
          p = next
          continue
    inc p
  result.add text[from0 .. ^1]

proc sentencesOf*(text, version, file: string): seq[Sentence] {.raises: [].} =
  ## The normative sentences of one document, in reading order. A document
  ## called `schema.mdx` is read as a typedoc page (SRC-05).
  let units = if file.extractFilename == "schema.mdx": schemaUnits(text) else: markdownUnits(text)
  var lead = ""   ## the level an introduction ending in `:` hands to its items
  for unit in units:
    let cleaned = collapseSpace(withoutBold(unit.text))
    if unit.kind != ukItem: lead = ""
    var sentences: seq[string] = @[]
    if unit.kind == ukRow:
      sentences.add cleaned
    else:
      for piece in cutSentences(cleaned):
        if stripSpace(piece).len > 0: sentences.add piece
    for index, sentence in sentences:
      var level = ""
      var how = ""
      let upper = upperWordsIn(sentence)
      if upper.len > 0:
        level = upper.join("+")
        how = "keyword"
      elif unit.kind == ukItem and lead.len > 0 and index == 0:
        level = lead
        how = "inherited"
      else:
        let lower = lowerWordsIn(sentence)
        if lower.len > 0:
          level = "lower:" & lower.join("+")
          how = "lowercase"
      if level.len > 0:
        result.add Sentence(version: version, file: file, section: unit.section, line: unit.line,
                            level: level, how: how, text: sentence.replace('\t', ' '))
    if unit.kind == ukParagraph:
      let last = if sentences.len > 0: sentences[^1] else: ""
      let words = upperWordsIn(last)
      lead = if last.strip(leading = false).endsWith(":") and words.len > 0: words.join("+") else: ""

proc extractSentences*(place: string; skip: openArray[string] = []): seq[Sentence]
                      {.raises: [TraceError, IOError, OSError, ValueError].} =
  ## The sentences of every `.md` and `.mdx` file under `place`, version by
  ## version (SRC-01). Within a version the directories come in the order of
  ## their names, and the files of a directory in the order of theirs.
  if not dirExists(place):
    raise newException(TraceError, "source directory not found: " & place)
  var documents: seq[(string, string, string, string)] = @[]   ## version, directory, name, path
  var found = 0
  for path in walkDirRec(place, yieldFilter = {pcFile}):
    let ext = path.splitFile.ext
    if ext != ".md" and ext != ".mdx": continue
    inc found
    let relative = path.relativePath(place).replace(DirSep, '/')
    let slash = relative.find('/')
    let version = if slash < 0: "" else: relative[0 ..< slash]
    if version in skip: continue
    let inside = if slash < 0: relative else: relative[slash + 1 .. ^1]
    let directory = if inside.contains('/'): inside.rsplit('/', maxsplit = 1)[0] else: ""
    documents.add (version, directory, inside, path)
  if found == 0:
    raise newException(TraceError, "no .md or .mdx file under " & place)
  documents.sort(proc (a, b: (string, string, string, string)): int =
    result = cmp(a[0], b[0])
    if result == 0: result = cmp(a[1], b[1])
    if result == 0: result = cmp(a[2], b[2]))
  for (version, _, inside, path) in documents:
    result.add sentencesOf(readFile(path), version, inside)
