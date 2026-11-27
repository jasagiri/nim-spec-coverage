# 開発の作業 (`nim <task>`)。make を使わない。一覧は `nim help` の末尾。
#
#   nim test           ツール 2 本のコンパイルと、tests/external の E テスト
#   nim specCoverage   自分自身の G1 の表 (docs/quality/g1-spec-coverage.md の中身を出す)
#   nim clean
#
# nimble の task にしないのは、build・test・install が nimble の組み込みのコマンドと重なり、
# 依存の解決も走るため。

import std/[os, strutils, algorithm]

task test, "compile both tools and run the E tests":
  mkDir("bin/tests")
  exec "nim c --hints:off -o:bin/tests/spec_coverage src/spec_coverage.nim"
  exec "nim c --hints:off -o:bin/tests/spec_trace src/spec_trace.nim"
  var files: seq[string]
  for f in listFiles("tests/external"):
    let name = f.extractFilename
    if name.startsWith("test_") and name.endsWith(".nim"): files.add f
  files.sort()
  for t in files:
    echo "== " & t
    exec "nim c -r --hints:off -o:bin/tests/" & t.extractFilename.changeFileExt("") & " " & t

# 標準出力が docs/quality/g1-spec-coverage.md になる
task specCoverage, "write docs/quality/g1-spec-coverage.md":
  mkDir("bin/tools")
  exec "nim c --hints:off -o:bin/tools/spec_coverage src/spec_coverage.nim"
  exec "./bin/tools/spec_coverage . --external tests/external --entry src/spec_coverage.nim --entry src/spec_trace.nim > docs/quality/g1-spec-coverage.md"

task clean, "remove build outputs":
  rmDir("bin")
  rmDir("nimcache")
