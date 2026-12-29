---
name: kaizen-init-project
description: >-
  Initial setup for a Kaizen-CLI project.
  Creates knowledge/, skills/, commands/, and agents/ symlinks, generates CLAUDE.md and PROJECT_SUMMARY.md,
  and registers the project in the registry (details/ mirror + regenerated INDEX.md).
  In a project that is already initialized, it asks nothing and only syncs the links to the
  distributed skills, commands, and agents (run it after updating Kaizen-CLI), and reports
  links that .gitignore does not cover.
  Usage: "/kaizen-init-project"
disable-model-invocation: true
---

# kaizen-init-project

プロジェクト初期化スキル。初期化済みのプロジェクトで実行したときは、配布物へのリンクの同期だけを行う（Step 1.5）。

## 前提条件

- [ ] `$KAIZEN_CLI_DIR` が設定されている
- [ ] `$KAIZEN_KNOWLEDGE_DIR` が設定されている
- [ ] 上記が未設定の場合、`bash $KAIZEN_CLI_DIR/setup.sh` の実行を案内して終了

## 実行フロー

### 1. 環境検証

ヘルパースクリプトを実行して環境を検証する:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" verify
```

出力の `[kaizen-verify]` ブロックを解析:
- `status=error` → `error` の内容をユーザーに表示して終了
- `status=ok` → 以下の値を後続ステップで使用:
  - `registries` と `registry:` の行 — Step 3 のレジストリの選択肢と、それぞれの言語（`lang=`）
  - `kaizen_cli_dir` — テンプレートパスの基点
  - `template_dir` — テンプレートの存在確認
  - `initialized` — 次の Step 1.5 の分岐

### 1.5 初期化済みなら、リンクの同期だけを行う

Step 1 の `initialized` の値で分岐する（判定はスクリプトが行う。自分で `ls` などで判定し直さない）:

| 値 | 条件 | 対応 |
|---|---|---|
| `yes` | `knowledge/` と `docs/PROJECT_SUMMARY.md` の両方がある | この節の手順だけを行って終了する。**Step 1.6 以降には進まない** |
| `no` | どちらかが無い（clone した直後で `docs/` だけがある場合、`knowledge` のリンク先が無い場合を含む） | Step 1.6 に進む |

`yes` の回は、ユーザーに質問しない。書き込むのは `.claude/` の配布物へのリンクだけで、`CLAUDE.md`・`docs/`・`knowledge/`・レジストリには書き込まない。

1. リンクの差分を確認する:

   ```bash
   bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" check-links
   ```

   | 終了コード | `status` | 対応 |
   |---|---|---|
   | `0` | `clean` | 同期は不要。手順 3 へ |
   | `1` | `drift` | 手順 2 へ |
   | `3` | `error` | `error` の内容をユーザーに表示して終了 |

2. 同期する:

   ```bash
   bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" sync-links
   ```

   出力の読み方は、Step 5 の表と同じ。`error` なら、その内容を表示して終了する（同期できたと報告しない）。

3. リンクが `.gitignore` で除外されているかを確認する（読み取りだけ。この節では書き込まない）:

   ```bash
   bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" check-ignore
   ```

   出力の読み方は、Step 5.5 の表と同じ。ただし、追記はせず、手順 4 で報告する。

4. ユーザーに報告して終了する:
   - 初期化済みのプロジェクトなので、リンクの同期だけを行ったこと
   - `linked:` / `removed:` の項目（`clean` だった回は「リンクは最新で、変更なし」）
   - リンクを変更した回は、**新しいセッションから**一覧に反映されること
   - `foreign:` の行があれば、その項目（スクリプトは触れない。意図した複製なら、そのままでよい。配布版に戻すなら、ユーザーが削除したあとで、もう一度このスキルを実行する）
   - 手順 3 が `drift` の回は、`missing:`・`keep:`・`tracked:` の行と、足りない行を追記するコマンド（`bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" add-ignore`）。`error` の回は、確認できなかったこと（`clean` の回は、何も書かなくてよい）

**初期化からやり直したいと言われたとき**（レジストリを替えるなど）: `knowledge` がシンボリックリンクなら、ユーザーがそのリンクだけを外して（`rm knowledge`。リンク先の中身は消えない）このスキルを再実行すると、`initialized=no` になり、質問から始まる。既存の `docs/` は上書きされない。元のレジストリの登録も消すなら、リンクを外す前に `/kaizen-unregister-project` を実行する。リンクを外す操作は、このスキルからは行わない。

### 1.6 レジストリに写しだけが残っていれば、復元するかを確認する

`docs/PROJECT_SUMMARY.md` を失ったプロジェクトでは、レジストリの写し（`knowledge/projects/details/{id}.md`）が、概要の唯一の残りである。このまま初期化すると、Step 7 がテンプレートから作ったファイルを、Step 9 が写しに上書きする（コミット済みの写しでは、`register` は止まらない）。`docs/LEARNINGS.md` も無ければ、教訓の写しも、空のテンプレートで上書きされる。質問とファイルの生成より前に、ここで確かめる。

1. 写しだけが残っているかを調べる（読み取りだけ。判定はスクリプトが行う）:

   ```bash
   bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh" status knowledge
   ```

   見るのは `source_lost=` の行だけである。まだ初期化していないプロジェクトでは `status=error`（終了コード `3`）になるが、`source_lost=unknown` の回を除いて、異常ではないので、ユーザーに表示しない。

   - `source_lost=` の行が無い → Step 2 へ
   - `source_lost=projects/details/<id>.md` がある → 手順 2 へ
   - `source_lost=unknown` がある → 写しが残っているかを判定できていない。`error=` の内容をユーザーに表示して終了する（レジストリか `docs/` に、読めない場所がある。写しが無いと読んで先へ進まない）

2. `knowledge/projects/details/<id>.md` と、あれば `knowledge/projects/learnings/<id>.md` を Read し、ユーザーに次を示して、2 択を提示する。**答えを得るまで、何も書き込まない**:
   - `docs/PROJECT_SUMMARY.md` が無く、レジストリに写しが残っていること。写しの `project.name` と目的（同じディレクトリ名の、別のプロジェクトのものでないかを、ユーザーが判断できるように）
   - 写しは、最後に同期した時点の内容であること（プロジェクトの git の履歴にもっと新しい版があるなら、ユーザーがそちらから戻してから、このスキルを再実行してもよい）

   1. **写しから復元する**（推奨） — 手順 3 へ
   2. **新しく作る** — Step 2 へ進み、質問から始める。写しは Step 9 で上書きされる。`docs/LEARNINGS.md` が無ければ、教訓の写しも空になる（`knowledge/` が git の管理下でなければ、どちらも戻せない）

3. 復元する（`$PROJECT_ID` は、`source_lost=` のファイル名から `.md` を除いたもの）:

   ```bash
   mkdir -p docs
   cp "knowledge/projects/details/$PROJECT_ID.md" docs/PROJECT_SUMMARY.md
   if [ ! -f docs/LEARNINGS.md ] && [ -f "knowledge/projects/learnings/$PROJECT_ID.md" ]; then
     cp "knowledge/projects/learnings/$PROJECT_ID.md" docs/LEARNINGS.md
   fi
   ```

4. Step 2 → 5 → 5.5 → 6 → 8 → 9 → 10 → 11 の順に進む。**Step 3（質問）・Step 4（リンクは既にある）・Step 7（復元した）は行わない**。Step 3 で決めるはずの値は、次から取る:

   | 値 | 取り方 |
   |---|---|
   | `$PROJECT_ID` | 手順 3 と同じ |
   | プロジェクト名 | 復元した `docs/PROJECT_SUMMARY.md` の `project.name` |
   | 概要（1行） | 同じファイルの目的・概要の節から 1 行にまとめる（Step 6 で `CLAUDE.md` を作る・追記する回だけ使う） |
   | `$REGISTRY_NAME` | `basename "$(readlink knowledge)"` |
   | `$LANG` | Step 1 の `registry:` の行のうち、`$REGISTRY_NAME` のものの `lang=`。`unknown` の回は、理由を示して終了する |

   Step 9 の `register` は `details=unchanged` を返すはずである。Step 10 では、生成ではなく、写しから復元したと報告する（どのファイルを復元したかも書く）。

### 2. 既存ファイルの確認

上書き防止のため、以下が既に存在しないか確認:

- `knowledge/` — 既にsymlinkまたはディレクトリが存在する場合はスキップ
- `.claude/skills/`・`.claude/commands/`・`.claude/agents/` の `kaizen-*` — ここでは判定しない。Step 5 の `sync-links` が項目単位で判定する（既存の正しいリンクはそのまま、欠落は追加、宙吊りは除去、リンクでない実体は触れずに報告）
- `CLAUDE.md` — 既に存在する場合は、下の「既存の CLAUDE.md」で決める
- `docs/PROJECT_SUMMARY.md` — 既に存在する場合はスキップ
- `docs/LEARNINGS.md` — 既に存在する場合はスキップ

**既存の CLAUDE.md**: 追記する 2 節が既にあるかを、見出しの一覧で確かめる（コードフェンスの中の行は、一覧に出ない）:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" --list CLAUDE.md
```

| 追記する節 | 英語テンプレートの見出し | 日本語テンプレートの見出し |
|---|---|---|
| リファレンス | `## Reference Documentation` | `## リファレンスドキュメント` |
| ワークフロー | `### Kaizen-CLI Workflow` | `### Kaizen-CLI ワークフロー` |

見出しは、どちらの言語のものでも「ある」と数える（既存のファイルの言語は、レジストリの言語と同じとは限らない）。

- **2 節とも揃っている** → 追記するものが無い。**質問せずにスキップし、ファイルを変更しない**。Step 10 で、そのことを報告する
- **1 つでも欠けている**（一覧を取れなかった場合を含む） → ユーザーに以下の3択を提示:
  1. **追記** — 上の 2 節のうち、欠けている節を既存ファイルの末尾に追記
  2. **上書き** — テンプレートから新規生成（既存内容は失われる）
  3. **スキップ** — 何もしない

### 3. ユーザーへの質問

以下の情報をユーザーに質問して取得する。**レジストリを最初に決める**（文書の言語が、ここで決まる）。残りの項目は、既存の資料から作った案を添えて聞く（下の「既存の資料から案を作る」）:

| 項目 | 用途 | 必須 | デフォルト |
|------|------|------|----------|
| レジストリ | knowledge/ symlink 先の選択 | 必須 | `default`（Enterでそのまま採用） |
| 言語 | テンプレートの言語選択（新規レジストリ作成時のみ質問） | 条件付き | `en` |
| プロジェクト名 | PROJECT_SUMMARY.md, LEARNINGS.md | 必須 | 資料からの案。無ければ「—」（質問する） |
| プロジェクトID | レジストリ登録用（英数字・ハイフン） | 必須 | カレントディレクトリ名（`basename "$PWD"`） |
| プロジェクトの目的 | PROJECT_SUMMARY.md | 必須 | 資料からの案。無ければ「—」（質問する） |
| 概要（1行） | CLAUDE.md | 必須 | 資料からの案。無ければ「—」（質問する） |
| 概要の節・技術スタック・キーワード | PROJECT_SUMMARY.md（キーワードは、レジストリの一覧にも載る） | 任意 | 資料からの案。無ければ、質問せずに空けておく |

**レジストリ選択**: `$KAIZEN_KNOWLEDGE_DIR` 直下のサブディレクトリを一覧し、常にユーザーに選択を求める（レジストリが1つでもスキップしない）。デフォルトは `default`（Enterでそのまま採用可能）。

選択肢には、`registry:` の行の言語を並べて示し、`docs/` の文書と `CLAUDE.md` に足す節がその言語で作られることを、選ぶ前に伝える（例: `default`（en）、`work`（ja））。`lang=` の後ろに括弧の理由があれば、それも示す。

入力されたレジストリ名のバリデーション（ヘルパースクリプトで検証）:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" validate-registry-name "$REGISTRY_NAME"
```

- 終了コード `0` → 有効な名前（`^[a-z0-9][a-z0-9-]*$`）
- 終了コード `1` → 不正な名前。stderr のエラーメッセージをユーザーに表示し再入力を求める
- 終了コード `2` → 名前が未指定（使用法エラー）

**言語**: `$LANG` に格納し、テンプレートのパスを決めるのに使う。既存のレジストリでは、質問しない。Step 1 の `registry:` の行の `lang=` の値を使う（`.lang` を自分で読み直さない）。新しいレジストリを作るときだけ質問する（`en`/`ja`、デフォルト: `en`）。

- `lang=unknown` のレジストリが選ばれたら、括弧の理由をユーザーに示して終了する（`en` とみなして進まない）
- 選択肢に無い言語で作りたいと言われたら、次の 2 つを案内する。**このスキルから `.lang` を書き換えない**（同じレジストリで、これから初期化するほかのプロジェクトにも効く）:
  1. その言語の、別のレジストリを選ぶか、新しく作る（知識は、レジストリごとに分かれる）
  2. ユーザーが `$KAIZEN_KNOWLEDGE_DIR/<レジストリ名>/.lang` を `en` か `ja` に書き換えてから、このスキルを再実行する（既にあるファイルは、訳されない）

存在しないレジストリ名が入力された場合:

1. 新しいレジストリとして作成するかユーザーに確認する
2. 承認された場合、言語を質問し（`en`/`ja`、デフォルト: `en`）、ディレクトリを作成しテンプレートを展開する:
   ```bash
   REGISTRY_DIR="$KAIZEN_KNOWLEDGE_DIR/$REGISTRY_NAME"
   TEMPLATE_DIR="$KAIZEN_CLI_DIR/framework/templates/$LANG"
   mkdir -p "$REGISTRY_DIR/meta" "$REGISTRY_DIR/projects"
   echo "$LANG" > "$REGISTRY_DIR/.lang"
   # 以下のテンプレートをコピー（存在しない場合のみ）
   # $TEMPLATE_DIR/knowledge/meta/INDEX.md.template → $REGISTRY_DIR/meta/INDEX.md
   # $TEMPLATE_DIR/knowledge/meta/GETTING_STARTED.md → $REGISTRY_DIR/meta/GETTING_STARTED.md
   # $TEMPLATE_DIR/knowledge/meta/DOCUMENTATION_GUIDELINES.md → $REGISTRY_DIR/meta/DOCUMENTATION_GUIDELINES.md
   # $TEMPLATE_DIR/knowledge/projects/INDEX.md.template → $REGISTRY_DIR/projects/INDEX.md
   ```
3. 拒否された場合、レジストリ選択に戻る

**既存の資料から案を作る**（レジストリと言語が決まったあと、残りの項目を聞く前に行う）:

1. **資料を読む**: プロジェクト直下の `README` と `CLAUDE.md`、`docs/` 直下の文書（企画書、引き継ぎ書など）。`docs/` の文書が多ければ、名前から、目的や概要が書かれていそうなものに絞る。ツールが生成した雛形のままの `README` は、資料に数えない。`docs/PROJECT_SUMMARY.md` が既にあれば、それを第一の資料にする
2. **項目ごとに案を作る**: 書いてあることだけを使う。**読み取れない項目を、推測で埋めない** — 必須の項目は、案なしで質問する。任意の項目は、質問の一覧に載せず、空けておく。資料どうしが食い違う項目は、両方を示して選んでもらう。`docs/PROJECT_SUMMARY.md` が既にある回は、任意の項目の案を作らない（Step 7 で作らないので、使う場所が無い）
3. **案は、文書の言語（`$LANG`）で書く**: 資料がほかの言語なら、訳したものを案として示す。ただし、プロジェクト名は訳さず、資料の表記のまま示す。訳すのはここだけで、承認のあとには訳さない
4. **まとめて確認する**: 項目・案・出所のファイルを 1 つの一覧で示し、このまま使うか、どこを直すかを聞く。読んだ資料を 1 行で添える（無かった回は「読んだ資料: なし」）。**答えを得るまで、何も書き込まない**。承認された案も、ユーザーが入力した答えも、そのままの文で書く（言い換えない。入力された答えの言語が文書の言語と違っても、訳さない）

資料が無ければ、案は作らず、必須の項目だけを質問する（任意の項目は聞かず、空けたことを Step 10 で伝える）。

**プロジェクトID ガード**: プロジェクトIDは、デフォルトでカレントディレクトリ名（`basename "$PWD"`）を採用し、ユーザーが変更したい場合は上書き可能。レジストリと ID が確定したら、採用する前に以下のガードを実施する（デフォルト値を採用する場合も必ず実施）。

1. **文字種・汎用語チェック**（ヘルパースクリプト）:

   ```bash
   bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" validate-project-id "$PROJECT_ID"
   ```

   - 終了コード `0` → 有効。手順2の衝突チェックへ進む
   - 終了コード `1` → 不正な文字。stderr のエラーメッセージをユーザーに表示し、再入力を求めて手順1から再検証
   - 終了コード `2` → ID未指定（使用法エラー）
   - 終了コード `3` → 汎用的すぎる名前（`tmp`/`work`/`app` 等）。stderr の警告をユーザーに表示し、以下の2択を提示:
     1. **この ID で続行** — 警告を承知のうえ採用
     2. **別名を入力** — 新しい ID を入力させ、手順1から再検証

2. **レジストリ衝突チェック**（読み取りだけ。判定はスクリプトが行う。`INDEX.md` の行を自分で検索しない）:

   ```bash
   bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh" lookup "$KAIZEN_KNOWLEDGE_DIR/$REGISTRY_NAME" "$PROJECT_ID"
   ```

   | 出力 | 対応 |
   |---|---|
   | `details=none` と `row=none` | 衝突なし。質問せずにチェック完了 |
   | `details=exists` | 下の「写しがある」 |
   | `details=none` と `row=exists` | 下の「一覧に手書きの行だけがある」 |
   | `status=error`（終了コード `3`） | `error` の内容をユーザーに表示して終了する。一覧の表を読めないとき、レジストリに読めない場所があるときは、Step 9 も同じ理由で止まるので、表か権限を直してから再実行してもらう |

   **写しがある**（`projects/details/$PROJECT_ID.md` が存在する）:

   - **Step 1.6 で「新しく作る」が選ばれ、レジストリと ID がそこで示した写しのもの** → 上書きは承認済み。もう一度は聞かずに続行する。
   - **それ以外** → 別プロジェクトのデータ、またはこのプロジェクトの唯一の写しを、上書きする恐れがある。**「再実行だから」と判断して、質問を省かない**。ユーザーに以下を提示:
     1. **上書きして続行** — 既存の概要が Step 9 で上書きされることを承知のうえ採用（`docs/LEARNINGS.md` が無く、`projects/learnings/$PROJECT_ID.md` があれば、その教訓の写しも空のテンプレートで上書きされる。あるときは、そのことも示す）
     2. **別の ID を入力** — 新しい ID を入力させ、手順1から再検証（ループ）
     3. **写しから復元する**（`docs/PROJECT_SUMMARY.md` が無いときだけ示す） — 写しがこのプロジェクト自身のものである場合。Step 7 の代わりに、Step 1.6 の手順 3 のコマンドを実行する（Step 4 でリンクを作ったあとになる）。`docs/LEARNINGS.md` が復元されていれば、Step 8 もスキップする

   **一覧に手書きの行だけがある**: 手で保守してきたレジストリに残る行で、写しが無い。このまま登録すると、Step 9 の `sync-index` が、この行を `docs/PROJECT_SUMMARY.md` の frontmatter から作り直す。テンプレートのままの frontmatter なら、状態は `planning`、キーワードは空になり、消えた値はどの出力にも出ない。

   - `frontmatter:` の行が 1 つも無い（名前・状態・キーワードが空の行） → 消えるものが無い。質問せずにチェック完了
   - それ以外 → `row_text:` の行の値（名前・状態・キーワード・更新日）と、あれば `warning:` の行をユーザーに示し、以下を提示する。**答えを得るまで、何も書き込まない**:
     1. **引き継ぐ**（行がこのプロジェクトのものなら推奨） — `frontmatter:` の行を、Step 7 で `docs/PROJECT_SUMMARY.md` に入れる。プロジェクト名は、上の質問の答えではなく、行の名前になる（行の名前が空なら、質問の答えのまま）
     2. **引き継がない** — 行は、Step 9 で今回の値に置き換わる（`knowledge/` が git の管理下でなければ、元の行は戻せない）
     3. **別の ID を入力** — 行が、同じ ID の別のプロジェクトのものである場合。新しい ID を入力させ、手順1から再検証（ループ）
   - **`docs/PROJECT_SUMMARY.md` が既にある回**は、行を置き換えるのは、テンプレートの値ではなく、そのファイルの frontmatter の値である。3 つの値が行と同じなら、質問せずにチェック完了。違うなら、両方の値を並べて示し、同じ 3 択を提示する（どちらが新しいかは、ユーザーが判断する。推奨は付けない）

両ガードを通過するまで繰り返す。

### 4. knowledge/ symlinkの作成

```bash
# $REGISTRY_NAME は Step 3 で選択されたレジストリ名
ln -s "$KAIZEN_KNOWLEDGE_DIR/$REGISTRY_NAME" knowledge
```

### 5. skills / commands / agents の symlink 同期

配布物（スキル・コマンド・エージェント）へのリンクは、ヘルパースクリプトで同期する。リンクの作成ロジックはこのスクリプトだけが持つ（手で `ln -s` しない）:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" sync-links
```

- 個別の項目ごとに symlink を作る（ユーザー独自のスキル・コマンド・エージェントと共存するため）。`kaizen-` 接頭辞の無い項目には触れない
- べき等: 配布側に増えた項目だけを張り、配布側から消えた項目の宙吊りリンクを外す
- `kaizen-init-project` はグローバルリンク済みのため、プロジェクトには張らない

出力の `[kaizen-links]` ブロックを解析:

| 終了コード | `status` | 対応 |
|---|---|---|
| `0` | `synced` | `linked:` / `removed:` の行を Step 10 の完了確認で報告する |
| `0` | `unchanged` | 変更なし。そのまま続行 |
| `1` | `error` | `failed:` の行と `error` をユーザーに表示して終了（権限・ファイルシステムの問題） |
| `3` | `error` | `error` の内容をユーザーに表示して終了（配布側か、プロジェクトの `.claude/` を読めていない） |

`foreign:` の行がある場合（配布名と同じ場所に、配布物へのリンクでない実体や別の場所へのリンクがある）: スクリプトは触れない。該当項目をユーザーに示し、意図した複製かどうかを確認する。意図しないものなら、ユーザーが削除したあとで `sync-links` を再実行すると配布版に戻る。

### 5.5 リンクを `.gitignore` で除外する

`knowledge` と `.claude/` の `kaizen-*` のリンクは、手元の絶対パスと、私有のナレッジを指す。プロジェクトのリポジトリにはコミットしない。除外されているかは、スクリプトが git に問い合わせて判定する（`.gitignore` の文字列を見て判定しない。`/knowledge/` のように末尾が `/` の行は、リンクに当たらない）:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" check-ignore
```

| 終了コード | `status` | 対応 |
|---|---|---|
| `0` | `clean` | 質問せずに Step 6 へ |
| `1` | `drift` | 下の行ごとの対応 |
| `3` | `error` | 確認できなかったこと（`error` の内容）を伝えて、Step 6 へ進む |

- `missing:`（足りない行）と `keep:`（配布物の名前で置いた手直しのコピーを、これまでどおりコミットできるようにする行）があれば、行をユーザーに示し、`.gitignore` の末尾に追記してよいかを聞く。承認されたら、次を実行する（手で書かない）:

  ```bash
  bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" add-ignore
  ```

  `added:` の行を Step 10 で報告する。`status=error` なら、`error` の内容を伝えて続行する。断られたら書かず、`git add -A` などでリンクがコミットに入りうることを伝える
- `tracked:`（既にコミットかステージされているリンク）は、`.gitignore` に書いても外れない。項目と、追跡だけを外すコマンド（`git rm --cached -- <パス>`。手元のリンクは消えない）を示す。このスキルからは実行しない
- `hidden:`（既に無視されている手直しのコピー）は、そのままではコミットされないことを伝える。コミットしたいなら、除外の行より後に `!/.claude/<種類>/<名前>` を足す
- `repo=no` は、まだ git のリポジトリでないことを表す。最初の `git add` より前に要る行なので、対応は変えない

### 6. CLAUDE.md の生成

Step 2 でスキップになった回は、この Step を行わない。

`$KAIZEN_CLI_DIR/framework/templates/$LANG/CLAUDE.md.template` を読み取り、プレースホルダを置換してCLAUDE.mdを生成。

**置換対象**:
- `{{PROJECT_DESCRIPTION}}`: Step 3で取得した概要

**追記モード**（Step 2 で「追記」が選択された場合）:

1. 既存の CLAUDE.md を読み取る
2. Step 2 の表の 2 節のうち、既存のファイルに欠けている節を、テンプレートから抽出する。リファレンスの節は、配下の小見出しを含む。ワークフローの節はその小見出しの 1 つなので、両方が欠けていれば、リファレンスの節だけで足りる。リファレンスの節だけが欠けていれば、その中のワークフローの節を除く
3. 抽出した節を、既存ファイルの末尾に追記する。既にある節は、追記も書き換えもしない
4. プレースホルダ（`{{PROJECT_DESCRIPTION}}` 等）は追記内容にも適用する

### 7. docs/PROJECT_SUMMARY.md の生成

`$KAIZEN_CLI_DIR/framework/templates/$LANG/docs/PROJECT_SUMMARY.md.template` を読み取り、プレースホルダを置換。

```bash
mkdir -p docs
```

**置換対象**:
- `{{PROJECT_ID}}`: Step 3で取得したID
- `{{PROJECT_NAME}}`: Step 3で取得したプロジェクト名
- `{{PROJECT_PURPOSE}}`: Step 3で取得した目的
- `{{DATE}}`: 今日の日付

**資料からの案が承認された項目**（Step 3）: テンプレートの次の場所を置き換える。承認された案の無い項目は、テンプレートのまま残す。

| 項目 | 置き換える場所 |
|---|---|
| 概要の節 | `## Overview` / `## 概要` の、括弧書きの案内文 |
| 技術スタック | `## Tech Stack` / `## 技術スタック` の、括弧書きの項目（1 件 1 行の箇条書きにする） |
| キーワード | frontmatter の `keywords: []` の `[]`（`["語", "語"]` の形。1 語ずつ引用符で囲む） |

**手書きの行を引き継ぐ場合**（Step 3 の衝突チェックで「引き継ぐ」が選ばれた回だけ）: frontmatter の `name:`・`status:`・`keywords:` の行を、`lookup` が出した `frontmatter:` の行に置き換える。行頭の `frontmatter: ` を除いた残りを、字下げと引用符ごと、そのまま写す。出力に無い項目の行は、変えない。資料からの案と両方ある項目は、引き継ぐ行の値を使う。`docs/PROJECT_SUMMARY.md` が既にある回も、この 3 項目だけは書き換える（ほかの行と本文には触れない。`keywords:` の値が下の行に `- ` で並んでいれば、その行ごと置き換える。frontmatter が無いファイルでは、Step 9 で足すときに、この値で書く）。一覧の行（`INDEX.md`）は、手で直さない。

### 8. docs/LEARNINGS.md の生成

`$KAIZEN_CLI_DIR/framework/templates/$LANG/docs/LEARNINGS.md.template` を読み取り、プレースホルダを置換。

**置換対象**:
- `{{PROJECT_NAME}}`: Step 3で取得したプロジェクト名

> **NEXT_STEPS.md は scaffold しない**: `docs/NEXT_STEPS.md` は任意・必要時作成のため init では生成しない（空ファイルの量産を避ける）。`$LANG/docs/NEXT_STEPS.md.template` は `/kaizen-update-docs` や手動での新規作成時に参照するスケルトン。`docs/decisions/` も作らない（最初の決定を書くときに、`/kaizen-update-docs` が作る）。詳細は `knowledge/meta/DOCUMENTATION_GUIDELINES.md` § Document Role Boundaries。

### 9. プロジェクトレジストリへの登録

レジストリ（`knowledge/projects/`）への登録は、ヘルパースクリプトで行う。`INDEX.md` の行もミラーも手で書かない（どちらも `docs/PROJECT_SUMMARY.md` から作られる派生物で、手で書いた内容は次の同期で上書きされる）。

1. ミラーの作成（`details/{id}.md`。`details/`・`learnings/` ディレクトリもここで作られる）:

   ```bash
   bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh" register knowledge --expect-id "$PROJECT_ID"
   ```

   プロジェクト ID は `docs/PROJECT_SUMMARY.md` の frontmatter（`project.id`）から読まれる。`--expect-id` は、それが Step 3 の ID と一致することの確認。`[kaizen-registry-register]` ブロックを解析:

   | `status` | 対応 |
   |---|---|
   | `ok` | `details=`（`created` / `updated` / `unchanged`）を Step 10 で報告する。`learnings=not-synced` は登録時点では正常（`docs/LEARNINGS.md` にエントリができたあとの `/kaizen-update-docs` で同期される） |
   | `skipped` | frontmatter に `registry: false` がある。登録しない（手順 2・3 もスキップ） |
   | `needs-confirmation`（終了コード `4`） | 再実行したプロジェクトで、既存のミラーに、`docs/` の側に無い未コミットの文がある。何も書き込まれていない。`confirm:` の行をユーザーに示し、`docs/` に移すか消すかを確認する。`--overwrite-mirror` は、消すことをユーザーが承認したあとにだけ付ける |
   | `error`: `id mismatch` | Step 7 をスキップした既存の `docs/PROJECT_SUMMARY.md` の `project.id` が、Step 3 の ID と違う。どちらを採るかユーザーに確認し、frontmatter を直すか Step 3 の ID を改めて、再実行する（何も書き込まれていない）。ID を改めるなら、再実行の前に、新しい ID で Step 3 の衝突チェックを行う |
   | `error`: frontmatter が無い | 既存の `docs/PROJECT_SUMMARY.md` に `project:` の frontmatter が無い。テンプレート（`$KAIZEN_CLI_DIR/framework/templates/$LANG/docs/PROJECT_SUMMARY.md.template`）の frontmatter を先頭に足す案をユーザーに示し、承認後に再実行する |
   | `error`: その他 | `error=` の内容をユーザーに表示する |

2. INDEX の再生成:

   ```bash
   bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh" sync-index knowledge
   ```

   `details/*.md` の frontmatter から `projects/INDEX.md` の一覧表を作り直す（`INDEX.md` が無ければテンプレートから作る）。べき等: 新規登録なら `added=1`（一覧に手書きの行があった ID では `updated=1`）、初期化済みプロジェクトの再実行なら `index=unchanged` か `updated=1` になる。手書きの行を引き継いだ回は、`knowledge/projects/INDEX.md` を Read し、その ID の行に、`row_text:` の名前・状態・キーワードが残っていることを確かめる。`warning:`・`kept:` の行があれば、そのままユーザーに伝える。

3. knowledge/ のコミット（今回作ったファイルだけ）:

   ```bash
   bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-knowledge-commit.sh" \
     -m "kaizen init: register $PROJECT_ID" \
     -- knowledge/projects/INDEX.md "knowledge/projects/details/$PROJECT_ID.md"
   ```

   - Step 3 で新しいレジストリを作った場合は、展開したファイル（`knowledge/.lang`・`knowledge/meta/INDEX.md`・`knowledge/meta/GETTING_STARTED.md`・`knowledge/meta/DOCUMENTATION_GUIDELINES.md`）も同じコマンドのパスに足す
   - `git add -A` やパスを付けない `git commit` は使わない（knowledge/ は全プロジェクト・全セッションの共有物で、他セッションが編集途中のファイルまで自分のコミットに入る）
   - `status=committed` / `nothing` / `skipped`（git リポジトリでない）はそのまま続行。`status=error` は内容を警告として表示して続行する（詳細: `.claude/skills/kaizen-editing-knowledge/FILE_OPERATIONS.md § knowledge/ のコミット`）

### 10. 完了確認

```bash
# プロジェクト構造を表示
ls -la knowledge
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" check-links
ls docs/PROJECT_SUMMARY.md
ls docs/LEARNINGS.md
```

`check-links` が `status=clean`（終了コード `0`）であることを確認する。`foreign:` の行は Step 5 で確認済みの項目で、差分には数えられない。

ユーザーに以下を案内:
- `knowledge/` が `$KAIZEN_KNOWLEDGE_DIR/$REGISTRY_NAME` へのsymlinkであること
- `.claude/skills/`・`.claude/commands/`・`.claude/agents/` に Kaizen-CLI の配布物への symlink が同期されたこと（Step 5 の `linked:` / `removed:` の項目。`unchanged` なら「変更なし」）
- 追加されたコマンド・スキル・エージェントは、**新しいセッションから**一覧に反映されること
- `.gitignore` に追記した行（Step 5.5 の `added:`。断られた回・確認できなかった回は、その旨。`tracked:` があれば、その項目も）
- `CLAUDE.md` が生成されたこと（追記・スキップした回は、その旨。追記する節が揃っていたので質問せずにスキップした回は、その理由も）
- `docs/PROJECT_SUMMARY.md` が生成されたこと。資料から埋めた項目とその出所と、空けてある項目（質問せずに空けた項目は、ここで伝える）
- 文書を作った言語（`$LANG`）
- `docs/LEARNINGS.md` が生成されたこと
- プロジェクトレジストリに登録されたこと（Step 9 の `details=` と `added=` / `index=` の値。手書きの行を引き継いだ回は、引き継いだ値も）
- `knowledge/projects/details/{id}.md` にプロジェクト概要のコピーが配置されたこと。正本は `docs/PROJECT_SUMMARY.md` で、レジストリ側は、`/kaizen-update-docs` と、`docs/` のその 2 ファイルを含むコミットのときに `kaizen-committing-project` スキルが同期する（手で編集しない）
- Step 9 のコミット結果（`status=committed` ならコミット済み。git リポジトリでなければその旨）

### 11. 次のステップの案内

1. `docs/PROJECT_SUMMARY.md` の、まだ空いているセクションを埋める
2. `CLAUDE.md` をカスタマイズ
3. `knowledge/` の関連ファイルを確認
4. `/kaizen-suggest-next` で次のアクションを取得

---

## 禁止事項

| 禁止 | 理由 |
|------|------|
| 既存ファイルの上書き | ユーザーの作業内容を破壊する（`.gitignore` への追記は、承認のあとに `add-ignore` だけが行う） |
| テンプレートファイルの直接編集 | 全ユーザーに影響 |
| `$KAIZEN_CLI_DIR` 配下のファイル変更 | 配布元リポジトリを汚染 |
| `$KAIZEN_KNOWLEDGE_DIR` の構造変更 | 他プロジェクトに影響（レジストリ登録・新規レジストリ作成を除く） |
| `knowledge/projects/` 配下の手編集 | `INDEX.md`・`details/`・`learnings/` は派生物。`kaizen-registry.sh` だけが書く |
