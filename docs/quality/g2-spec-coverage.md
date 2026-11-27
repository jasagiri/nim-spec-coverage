# G2 変異検出の記録 — spec_coverage と spec_trace

**通っている。** `nim-muter-ledger check docs/quality/survivors-spec-coverage.json` は終了コード 0 を返す。生き残りはすべて分類してあり、test_owed と spec_question は 0 件である。

測ったのは nim-muter 0.2.18 で、変異の種類は AOR ROR LOR BLR SDL RVR LBR CVR である。設定は `tests/mutation/` の 3 つのファイルにある。測った場所は、VCS を外したリポジトリの写しである。

## 1 回目 (2026-11-26)

| モジュール | 変異ごとに走らせたテスト | 変異 (コンパイルの誤りを除く) | 殺した | 時間切れ | 生き残り |
|---|---|---|---|---|---|
| `spec_coverage.nim` | `tests/external` の E テストすべて | 596 | 434 | 14 | 148 |
| `spec_sentences.nim` | 同じ | 453 | 256 | 28 | 169 |
| `spec_trace.nim` | `test_spec_trace.nim` | 137 | 119 | 1 | 17 |

`spec_trace.nim` の生き残り 17 件のうち 15 件は、どの E テストも確かめていない境目だった。`75ef2729` でその境目の E テストを足し、測り直すと 15 件は殺され、等価の 2 件が残った。

`spec_coverage.nim` と `spec_sentences.nim` の生き残り 317 件を仕分けると、次のようになった。
- 215 件は、E テストが無いか、どの仕様 ID も決めていない境目を指していた。
  - 決めていない境目は、ADR-SPC-0001 の「変異検査が指した境目」で 20 個の ID (SEG-04、SCN-08〜10、COV-04、ENT-06、CLI-03、LNT-10・11、SRC-09〜20) として決めた。どれも、その時点の実装の振る舞いを文にしたものである。
  - 全部に E テストを足した (`tests/external/test_edges_coverage.nim`、`tests/external/test_edges_sentences.nim`)。
- 残りは等価か、残してよい差 (accepted) だった。

仕分けの途中で、「Nim の文字列は `s[s.len]` を読める」を前提にした等価の判定が 3 件見つかった。実際には IndexDefect になる。この 3 件は分類を改め、test_owed か仕様の問いにした。

## 2 回目 (2026-11-27、`50b30258` のテスト)

測ったのは、1 回目で test_owed が残った行 (`spec_coverage.nim` の 72 行、`spec_sentences.nim` の 66 行) の変異だけである (`--lines`)。テストを足しても、1 回目に殺された変異が生き返ることはない。

| モジュール | 変異 (コンパイルの誤りを除く) | 殺した | 時間切れ | 生き残り |
|---|---|---|---|---|
| `spec_coverage.nim` | 210 | 184 | 4 | 22 |
| `spec_sentences.nim` | 237 | 214 | 7 | 16 |

生き残った 38 件のうち 35 件は、1 回目に等価か accepted と決めた変異だった。残りの 3 件は、`walkFiles` の結果の `sort()` を消す変異 (ADR、feature、`--lint` の ADR) である。POSIX の `glob()` は名前の順に並べて返すので、POSIX では等価になる。`sort()` は、ディレクトリの順に返す Windows のために残している。

## 生き残りの内訳

| モジュール | 等価 | accepted |
|---|---|---|
| `spec_coverage.nim` | 51 | 3 |
| `spec_sentences.nim` | 45 | 5 |
| `spec_trace.nim` | 2 | 0 |

それぞれの理由は `survivors-spec-coverage.json` にある。accepted の 8 件は次の 3 種類である。
- `|` だけの短い行を区切りの行と見るか表の行と見るか (`spec_sentences.nim`)。
- `schema.mdx` の id の後ろの 1 字を飛ばす変異 (`spec_sentences.nim`)。
- 使い手の書かない入力 (`spec_coverage.nim`)。Nim の文法に無い、前置きの無い角括弧の import (2 件) と、Markdown でコードの印にならない、隣り合った 2 つのバッククォート (`--lint`、1 件) である。

どれも、決めると偶然を固めることになる。
