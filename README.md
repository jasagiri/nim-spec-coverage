# nim-spec-coverage

仕様網羅 (G1) を測る。ADR (と、渡せば Scenario) が宣言した仕様 ID すべてに、それを指すタグの付いたテストがあるか、すべてのタグが宣言された ID を指しているかを確かめる。

```
$ spec_coverage .  > docs/quality/g1-spec-coverage.md
```

- 宣言: `docs/adr/*.md` の `- **ABC-01** …` の形の箇条書き (英大文字で始まり英大文字か数字が続く 2 字以上の段を `-` でつなぎ、数字はちょうど 2 桁。`ABC-01`、`STO-RS-01`、`X402-20`)。
- 取り下げた規則: 宣言の行を `- ~~**ABC-01**~~ (取り下げ <日付>、<理由か、それを書いた節>)` にする。行が `- **` で始まらないので宣言に数えず、ADR の本文は残る。散文で取り下げを書くだけでは、宣言のまま数える。
- タグ: テストの置き場の下の、拡張子ごとの目印 (1 行にいくつでも)。`.nim` は `# SPEC: ABC-01`、`.gleam`・`.js`・`.mjs`・`.ts`・`.tsx` は `// SPEC: ABC-01`。ほかの拡張子は読まない。置き場は既定で `tests/` (下の「Gleam・JavaScript・TypeScript」)。行を文字として読むので、文字列リテラルの中に書いた同じ並びもタグに数える。テストの見本にタグの文面が要るときは、目印を分けて組み立てる (このパッケージ自身のテストがそうしている。Nim は `"# " & "SPEC:"`、Gleam は `"// " <> "SPEC:"`、JavaScript・TypeScript は `"// " + "SPEC:"`)。
- タグの無い宣言、宣言の無いタグがあれば、終了コード 1。使い方の誤りは 2。
- 標準出力が、そのまま各リポジトリの `docs/quality/g1-spec-coverage.md` になる。

## Gleam・JavaScript・TypeScript

`spec_coverage <repo-root>` は `<repo-root>/tests` だけを読む (Nim のリポジトリの呼び方。出力は変わらない)。テストが別の場所にあるときは `--tests <dir>` で置き場を渡す。何度でも渡せる。渡したら既定の `tests` は読まなくなり、渡したものが読むものの全部になる。`<dir>` は根からの相対で、無ければ終了コード 2。

```sh
# 一つのパッケージ (test/ に *_test.gleam や *.test.ts)
spec_coverage . --tests test > docs/quality/g1-spec-coverage.md

# 一つのリポジトリに複数のパッケージ
spec_coverage . --tests control/test --tests platform/port/test > docs/quality/g1-spec-coverage.md
```

テストには、仕様 ID を言うテストの上に目印を書く。

```gleam
// SPEC: ABC-01
pub fn given_x_when_y_then_z_test() { ... }
```

```ts
// SPEC: ABC-01
test("given x, when y, then z", () => { ... })
```

## Scenario で書いた仕様

仕様を `specs/*.feature` の Scenario に `@spec:ID` で書き、テストとの対応を `specs/tests.map` (`ID | テストのファイル | テストの名前`) に持つリポジトリは、置き場を `--scenarios` で渡す。ADR が無くてもよい。ADR の宣言と `# SPEC:` のタグも一緒に読む。

```sh
spec_coverage . --scenarios specs > docs/quality/g1-spec-coverage.md
```

`tests.map` に行の無い Scenario、宣言の無い ID を指す行、無いファイルを指す行、`@spec:` の無い Scenario があれば、終了コード 1。`@unimplemented` の Scenario も、行が無ければテストの無い宣言として数える。行の名前のテストがそのファイルに実在するかは確かめない。

ADR 側は `- **ABC-01** …` の形のまま。この形で宣言した ID が 0 件でも、道具は 0 で終わる (表の行などで宣言しているリポジトリは、宣言の件数を報告で確かめる)。

## 表で宣言した仕様

仕様 ID を Markdown の表の 1 列目に書いているリポジトリは、そのファイルを `--spec-table` で渡す。最初のセルがちょうど 1 つの ID の行が宣言になる。ADR が無くてもよい。ID は段をつないでもよい (`STO-RS-01`。タグの `# SPEC: STO-RS-01` も 1 つの ID として読む)。

```sh
spec_coverage . --spec-table docs/quality/spec-fragmented-vault.md --external tests/external > docs/quality/g1-spec-coverage.md
```

渡したファイルが無いとき、ID を 1 つも宣言していないときは、終了コード 2。

表の最初の行に `確かめ方` の列があり、宣言の行のその列が `測定` で始まるとき、その ID は測定で確かめる仕様 (性能の特性など) である。タグが無くても Uncovered に数えず、終了コードにも効かない。報告の表の行は `measured (not tested)` になり、`## Measured, not tested` の節に ID と宣言の場所が出る (ADR-SPC-0001 の TBL-06)。測った値の置き場は、使う側の文書で指す。

```markdown
| ID | 文 | 確かめ方 |
|---|---|---|
| MYR-26 | 編集文脈を作る時間は、店の件数によらない | 測定: `nimble benchIndex` |
```

100% を求める唯一の指標を測る道具である。以前は組版のリポジトリのテスト用ディレクトリにあり、テストが無かった。振る舞いは変えずに移し、外部仕様テストを付けた。

タグの付いたテストが仕様を本当に確かめているかは、この道具では分からない。それは変異検査と人が見る。

## 外部仕様テストのある ID を数える

G1 が求めるのは、仕様 ID ごとに**外部仕様テスト**があることである。外部仕様テストの置き場 (`tests/external/`) を `--external` で渡すと、置き場の外にしかタグ (対応表の行) の無い ID は「Declared IDs without an external test」に挙がり、終了コードは 1 になる。

```sh
spec_coverage . --external tests/external > docs/quality/g1-spec-coverage.md
```

Nim のパッケージでは、入口のモジュールを `--entry` で渡すと、置き場のテストが入口の外へ手を伸ばしていないかも確かめる。テストが読んでよいのは、入口と、入口が丸ごと `export` するモジュールだけである。それ以外のソースを `import` (または `include`) しているテストは「External tests that reach past the entries」に挙がる。ソースの置き場が `src` でなければ `--src` で渡す。

```sh
spec_coverage . --external tests/external --entry src/mypkg.nim > docs/quality/g1-spec-coverage.md
```

- 分類は置き場で決まる。1 つのファイルに外部仕様テストと内部実装テストを混ぜない。
- 変異検査に流すテストも、この置き場のものだけにする。置き場の外のテストで消した生き残りは、仕様から見れば生き残ったままである。
- import は行を文字として読む。読める形と、見ていないこと (文書が「テスト用」と言う名前、名前を選んで出すモジュール、Nim 以外の言語) は ADR-SPC-0001 の ENT-05 とその下に書いてある。

## 仕様の出どころ (G0): `spec_trace`

G1 が測るのは宣言した仕様 ID にテストがあるかで、元になった文書 (規格・契約) の言うことを仕様 ID が全部拾っているかは測らない。それを確かめるのが G0 で、各リポジトリの `docs/quality/spec-traceability.tsv` に、文書の規範的な文を 1 文ごとに、仕様 ID か「対象外」の理由に結んで置く。`spec_trace` は、その表を確かめる。

```sh
spec_trace . --scenarios specs > docs/quality/g0-spec-traceability.md
spec_trace . --scenarios specs --source ../upstream/docs/specification --skip draft > docs/quality/g0-spec-traceability.md
```

- 表の列は `version file section line level how sentence status spec_ids who checked note`。読むのは `version`・`file`・`line`・`sentence`・`status`・`spec_ids` で、ヘッダの名前で見つける。`status` は `linked`・`partial` (仕様 ID が要る)、`application`・`other-party`・`not-normative` (理由つきの対象外)、`sdk` (仕様の漏れの候補で、理由ではない)。
- 理由なしの行 (`sdk`、仕様 ID の無い `linked`・`partial`、知らない status) と、宣言の無い仕様 ID を挙げる。宣言は `spec_coverage` と同じ読み方 (ADR の `- **ABC-01**`、`--scenarios`)。どちらかがあれば終了コード 1。
- `--source <置き場>` (根からの相対。何度でも渡せる) を渡すと、置き場の `.md`・`.mdx` から規範的な文 (大文字の MUST など。`inherited` と小文字の must も、手で拾った表に合わせて拾う) を拾って表と比べ、表に無い文 (増えた文) と、置き場に無い行 (消えた文) を挙げる。文は、文書の名前 (置き場の最初のディレクトリが版) と、空白を畳んだ文面で同定するので、行がずれても同じ文は同じ。`--skip <版>` はその版を比べない。増減があれば終了コード 1。宣言を表で書くリポジトリは、`spec_coverage` と同じく `--spec-table <ファイル>` を渡す。
- 表が無い、列が足りない、置き場が無い、使い方の誤りは終了コード 2。
- 標準出力 (Markdown) が、そのまま `docs/quality/g0-spec-traceability.md` になる。

拾えないもの (図、表のセルが決めていること、叙述の形の求め、小文字の may、スキーマの型そのもの) と、採らなかった案は ADR-SPC-0001 の「仕様の出どころ (G0)」にある。結んだ仕様 ID がその文を本当に述べているかは、道具では分からない。人が表を読んで決める。

## 宣言の文の形: `--lint`

仕様の文は、ID と 1 文の義務だけにする (値や例はテストに置く)。`--lint` は、文が 2 つ以上ある宣言と、大文字の水準語 (`MUST`・`MAY` など) が 2 種以上ある宣言を 1 行ずつ出す。G1 の報告は出さない。

```sh
spec_coverage . --lint
spec_coverage . --spec-table docs/specification.md --lint
```

```
docs/specification.md:7: FBC-01: sentences 4
ADR-1.md:12: ABC-03: levels MUST+MAY
```

指摘があれば終了コード 1、無ければ 0。表では 2 列目から後のセル (「確かめ方」の列を除く) を文として読む。コードの囲みの中は数えない (ADR-SPC-0001 の LNT)。

## 開発

```bash
nim test           # ツール 2 本のコンパイルと tests/external の E テスト
nim specCoverage   # 自分自身の G1 の表 (標準出力が docs/quality/g1-spec-coverage.md)
nim clean
```

どれもリポジトリのルートで実行する NimScript の task (`config.nims`。一覧は `nim help` の末尾)。make は使わない。

テストは隣に置いた 2 つのリポジトリを使う: [nim-golden](https://github.com/jasagiri/nim-golden) (報告をゴールデンファイルと比べる) と [nim-propcheck](https://github.com/jasagiri/nim-propcheck) (性質のテスト)。道具そのものは標準ライブラリだけで動く。

```bash
git clone https://github.com/jasagiri/nim-golden ../nim-golden
git clone https://github.com/jasagiri/nim-propcheck ../nim-propcheck
```
