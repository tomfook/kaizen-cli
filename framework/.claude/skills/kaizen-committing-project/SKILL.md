---
name: kaizen-committing-project
description: >-
  Applied when committing project code with git.
  Must auto-activate on commit-related requests ("commit", "git commit", "/commit", "コミットして"),
  every time, even when it is already loaded in this session.
  Also on requests to merge a branch or a pull request ("merge this PR", "マージして").
  Ensures Conventional Commits messages, secret scanning, symlink-safe staging,
  registry sync before commit, and a commit that names its paths.
  Scope is the project's own repository; in knowledge/ it only syncs this
  project's registry copies.
---

# kaizen-committing-project

プロジェクト内コードを git commit するときに毎回チェックすべき項目。

**コミットの依頼のたびに、発動し直す**（Skill ツール。マージの依頼でも同じ）。同じセッションで読み込み済みでも、覚えている内容で済ませない — 確認の飛ばしは、発動し直さなかった回に集まっていた。引数を付けずに発動し直せば、ほとんどの回は、読み込み済みという 1 行の通知だけが返る（引数が前回と違うと、本文がもう一度載る）。引数を付けるなら、その回に行う作業だけを書き、前の回の引数を使い回さない。

## このSkillの範囲

**含まれる情報**: コミットのたびに毎回チェックすべき項目（チェックリスト）

**含まれない情報**: 特定の変更のときだけ要る確認と手順、コミットメッセージの詳細フォーマット。次の分冊にあり、条件が成立したら読む:

| 分冊 | 読む条件 |
|---|---|
| [COMMIT_CASES.md](COMMIT_CASES.md) | 「コミット前チェックリスト」の「条件つきの確認」の表の、どれかに当たる |
| [COMMIT_FORMAT.md](COMMIT_FORMAT.md) | type か scope を 1 つに決められない（変更が 2 つ以上に当たる、どれに当たるかを言えない） |

### 情報追加の判断基準

新しい学びをこのSkillに追加すべきか？

→ **「次回から毎回チェックすべきか？」**
- Yes → このSkillに追加
- No（特定の変更のときだけ要る） → [COMMIT_CASES.md](COMMIT_CASES.md) に節を足し、読む条件を「条件つきの確認」の表に 1 行足す（条件がこのファイルに無い節は、読まれない）
- メッセージの書式 → [COMMIT_FORMAT.md](COMMIT_FORMAT.md) に追加

---

## 適用範囲の判定

| 変更対象 | 扱い |
|---------|------|
| プロジェクト内コード（`docs/`、ソース、設定ファイル等） | **このスキル** |
| `knowledge/`（`$KAIZEN_KNOWLEDGE_DIR` への symlink 配下） | kaizen コマンド（`/kaizen-reflect-learning`、`/kaizen-update-docs` 等）が自動コミット。手動コミットが必要な場合は `kaizen-knowledge-commit.sh` に編集したファイルを渡す（→ `kaizen-editing-knowledge/FILE_OPERATIONS.md` の「knowledge/ のコミット」）。このスキルが `knowledge/` に書くのは、下の「コミットの依頼が覆う範囲」にある同期だけである |
| マージコミット（`git merge` が作るコミット。衝突を解消したあとの確定を含む） | **下のチェックリストと、メッセージの書式（type・body）は当てない**。チェックリストは、取り込まれるコミットを作るときに当てるものである。レジストリのずれだけは、マージのあとに見る。手順は `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § マージコミット` |

**判定方法**: ステージ対象が `knowledge/` 配下のみなら、このスキルではなく上記の kaizen コマンドまたは `kaizen-knowledge-commit.sh` を案内する。

---

## コミットの依頼が覆う範囲

「コミットして」という依頼に何が含まれるかは、ここで決まっている。実行しながら広げない。

| 行うこと | 依頼に含むか |
|---|---|
| プロジェクト内の変更のコミット | 含む |
| レジストリの同期（自分のプロジェクトの写しと INDEX の更新と、その `knowledge/` のリポジトリへのコミット） | 含む。`docs/PROJECT_SUMMARY.md` か `docs/LEARNINGS.md` を含むコミットの回に、`kaizen-registry.sh sync` で行う。事前の確認は取らず、行ったことを最後の報告に書く |
| 上の同期が `needs-confirmation` で止まったときの、その先 | 含まない。ユーザーに確認する |
| `knowledge/` の、それ以外のファイルの編集とコミット | 含まない |
| `docs/`・`CLAUDE.md` の本文の更新と棚卸し（`/kaizen-update-docs`） | 含まない。コミットの依頼から、同コマンドを始めない |
| push（プロジェクトと `knowledge/` の、どちらのリポジトリも） | 含まない |

- 同期に確認を取らないのは、写しが、コミットを頼まれたファイルの複製だからである。ユーザーが新しく決めることは無く、書き換えた写しは `knowledge/` の履歴から戻せる。決めることがある場合（写しにしか無い文が消える、レジストリに無い id が増える）は、スクリプトが書き込む前に止まる
- **頼まれたマージ（`git pull` を含む）も、同じ範囲で同期を含む**: 取り込んだ結果、写しが古くなった回に、マージのあとで同期する（手順は `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § マージコミット`）。理由も、止まる場合も、コミットの回と同じである。コミットの依頼は、マージを含まない
- ユーザーが `knowledge/` に触らないよう求めた回は、同期しない。写しが古いままであることを、報告に書く

---

## コミット前チェックリスト

- [ ] `git status --short` で変更対象を確認。**1 列目に印のあるファイル（既にステージされている変更）が、自分でステージしたものかを見る**。覚えの無いものは、ほかのセッションがステージした変更である。触らない（ステージから外すこともしない）。下のスクリプトは、渡したパスだけをコミットするので、自分のコミットには入らない
- [ ] **機密情報（ファイルの名前で）**: 名前から中身が鍵・認証情報と分かるファイル（`.env`、`*.pem`、`*.key`、`id_rsa`、`credentials.json` 等）を、ステージするパスに入れない。中身は、「ステージと確認」の `secret:` の行と、差分で見る
- [ ] **symlink ガード**: `knowledge/` および `.claude/skills/` `.claude/commands/` `.claude/agents/` 配下のパスを、ステージするパスに入れない。これらは kaizen 側リポジトリの管理対象であり、下のスクリプトも拒否する（`refused:` の行に `is beyond a symbolic link`）
- [ ] **棚卸しの有無を報告に書く**: `docs/` か `CLAUDE.md` の変更を含むコミットで、このセッションで `/kaizen-update-docs` を通していないなら、コミットの報告に 1 行書く: `棚卸し: していない（教訓の重複・卒業の判定は /kaizen-update-docs で行う）`。コミットは止めない。同コマンドの Step 7 から来たときは、この項目は済んでいる（次の「レジストリのずれ確認」で確かめる）
- [ ] **レジストリのずれ確認**: `docs/PROJECT_SUMMARY.md` か `docs/LEARNINGS.md` を含むコミットでは、同期済みかを機械的に確かめる（同期のあとに docs/ を編集し直すと、ミラーは古いまま残る。エラーは出ない）:

  ```bash
  bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh" status knowledge
  ```

  | 終了コード | `status` | 対応 |
  |---|---|---|
  | `0` | `clean` | 同期済み。そのまま進む |
  | `1` | `drift` | `details=` / `learnings=` が `stale`・`missing`、`index=outdated`、または `uncommitted:` の行がある。下のコマンドで同期してからコミットする（同コマンドの Step 7 から来たときは、Step 5〜6 をやり直す）。`knowledge/` が git の管理外だと `note=` が出る: 写しにしか無い文が消えるかを、スクリプトは判定できない。同期の前に docs/ と写しを `diff` する |
  | `3` | `error` | 判定できない（`docs/PROJECT_SUMMARY.md` が無い・frontmatter に `project.id` が無い・`docs/` かレジストリに読めない場所がある・`knowledge/` に `.git` があるのに、git が開けない・git コマンドが無い・`GIT_DIR` が別のリポジトリを指している等）。`error=` をユーザーに伝える。`knowledge/` の無いプロジェクトでは、この確認自体を省く |

  `drift` の回の同期（`docs/` の編集を終えてから実行する。次の「参照陳腐化スキャン」で `docs/` を直したら、もう一度）:

  ```bash
  bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh" sync knowledge
  ```

  写し・INDEX・`knowledge/` へのコミットを、続けて行う。`register`・`sync-index`・`kaizen-knowledge-commit.sh` を自分で並べて代えない（レジストリに無い id のときに止まらない）。出力の最後の `[kaizen-registry-sync]` ブロックで分岐:

  | 終了コード | `status` | 対応 |
  |---|---|---|
  | `0` | `synced` / `unchanged` / `skipped` | コミットへ進む。報告に 1 行書く: `レジストリ: 写しを同期した（details=<値> / learnings=<値> / index=<値>、knowledge/ のコミット: <commit= の値>。push はしていない。未 push: <unpushed= の値>）`。`unpushed=` は、`synced` の回の `[kaizen-knowledge-commit]` ブロックに出る（ほかのセッションのコミットも入る。行が無い回は、書かない） |
  | `4` | `needs-confirmation` | **何も書き込まれていない**。`confirm:` の行をユーザーに示し、どうするかを確認する。`--overwrite-mirror`（写しにしか無い文を消す）と `--new-mirror`（レジストリに無い id を足す）は、その行についてユーザーが承認したあとにだけ付ける。同期しないと決まった回と、ユーザーに確認できないセッションでは、付けずにコミットへ進み、同期していないことと `confirm:` の行を報告に書く |
  | `3` | `not-committed` | 写しは書き込まれたが、`knowledge/` にコミットされていない。`error=` と、`[kaizen-knowledge-commit]` ブロックの内容を報告に書き、コミットへ進む |
  | `1` | `error` | 同期していない。`error=` を報告に書き、コミットへ進む |

  `warning:` の行、`uncommitted:` の行のうち自分のプロジェクト以外のもの、`other:` の行（ほかのセッションの変更）は、触らず、あることを伝える
- [ ] **参照陳腐化スキャン**: 参照側ドキュメントの更新漏れがないか **コミット前に必ず** 確かめる。次を 1 回実行する（まだコミットしていない変更を起点に、消えた見出し・ファイル・関数に言及している行、今回書いた参照の実在、行番号での参照を洗い出す）。変更の種類を見て、実行するかどうかを決めない — 何を探すかは、スクリプトが差分から決める（`docs/` を編集していなくても、ソースコードの行が増減すれば、`ファイル名:行番号` の形の参照がずれる）:

  ```bash
  python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-ref-grep.py" --project .
  ```

  - **省けるのは 1 つの場合だけ**: `/kaizen-update-docs` の Step 4 でこの確認を済ませ、そのあと作業ツリーを編集していない（`docs/` もソースも、1 ファイルも）回。Step 4 のあとに 1 か所でも直したなら、ここで実行する
  - `fired=` に方向（`d1`〜`d7`）が出たら、ヒットを分類してから直す。分類の規則は `.claude/skills/kaizen-update-docs/REF_CHECK.md § 参照チェックの読み方`（張り替える行と据え置く行、MISS の読み方）
  - **`fired=none` を読む前に、`refs_total=` を見る**: その行の `scanned N file(s)` が、今回編集した `docs/` 配下と `CLAUDE.md` の数と合っているか。`refs_total=` の行が無い回と、`d4=not-run`・`changed=0` の回は「問題なし」ではなく、参照を判定していない。`status=incomplete` で `error=` の行がある回も同じである（`.git` があるのに git が開けない、など。git の管理外とは別で、原因を解消してやり直す）。数が足りないなら、同じセッションでコミット済みの編集が範囲の外にある（`--base <セッションを始めたときのコミット>` を足す）
  - **`rewritten:` と `other_changed:` の行を読む**（ヒットではないので、`fired=none` の回にも出る）: `rewritten:` は既存の行を書き換えた節で、コミットの前に節全体を読み返す。`other_changed:` は、差分を読むファイルである（`untracked:` は、今回作ったものだけを Read する）。全文を読んだと数える条件と、長い節の読み方は `.claude/skills/kaizen-update-docs/SKILL.md § Step 4: 承認後に更新実行` の「節を書き換えたら、節全体を読み返す（必須）」。1 語を一律に置きかえた回は、`.claude/skills/kaizen-update-docs/CASES.md § 節全体を読まずに済ませる条件` の「1 語の一律の置きかえ」の条件を満たせば、`--replaced '<旧>' '<新>'` を足して読む節を減らせる。コミットの報告に、そこにある `読み返した節:` の 1 行を書く。**書き換えた節が 0 件の回も書く**（`rewritten 0 件`。行の無い報告は、読み返さなかった回と見分けられない）
  - 参照を判定するのは、`docs/` 配下と `CLAUDE.md` に書いたものだけである。それ以外の `.md` は、参照する側として検索されるが、そこに書いた参照が実在するかは判定されない（自分で開いて確かめる）
  - **既存の記述を訂正・撤回・限定した変更**なら、`--term <旧い記述の語>` を足す（複数可）。渡すのは、消した側の値・名前である。文を 1 行も消していなくても、新しく書いた記述が既存の記述を否定していれば当たる（「〜は誤りだった」「実は〜だった」と書いた回）
  - **保留・先送り・検討中だった論点が決着した変更**（先送りを解いた回も）なら、`--pending` を足す。待ち状態の語が残っている行が `d6` に出る
  - 走査するのは Markdown だけである。ソースコードのコメントや設定ファイルが旧い名前を指していないかは、下の表の `grep` で確かめる
  - `python3` が無い環境と、git の管理外（`status=skipped`）では実行できない。その場合も下の表で確かめる。`docs/`・`CLAUDE.md`・`knowledge/` に残った語を 1 回で探すコマンドは、`.claude/skills/kaizen-update-docs/REF_CHECK.md § 実行できない回は、語で探す` にある

  | トリガー種別 | grep 確認パターン |
  |---|---|
  | 新規追加・リネーム（ファイル/ディレクトリ） | `grep -rn '<旧名>' .` / `grep -rn '<新名>' .`（旧名・新名の両方） |
  | 既存セクションの集約・圧縮・統合・移動（見出しの統廃合） | `grep -rn '<旧見出し名>' .` / `grep -rn '<集約対象キーワード>' .` |

  **行番号付き参照を持つドキュメントは特に陳腐化しやすい**。集約・圧縮コミットでは「`ファイル名 L123` のような行番号参照」が他ファイルに残っていないか必ず確認する。編集の時点での確認の手順は `.claude/skills/kaizen-editing-knowledge/DELETION_MOVE.md § セクション集約・圧縮時の追加チェック`。

  **複数のスキル・コマンドを協調して改修した**コミットでは、互いを指す参照（手順の番号、見出し名、分冊のファイル名、出力の行の名前）が、改修後の相手と合っているかを確かめる。片方の見出しや Step の番号を変えたら、もう片方の本文をその語で検索する（上のスクリプトは、消えた見出しに言及している行は挙げるが、スキル・コマンドの本文に最初から誤って書いた参照は判定しない）。
- [ ] **最後の編集のあとで、検証を流したか**: プロジェクトの定める検証（テスト、lint、ビルドなど。`CLAUDE.md`、README、CI の設定にあるもの）の対象になるファイルを含むコミットでは、最後に流したのが、最後の編集よりあとかを見る。あとでなければ、流し直す
  - 文言だけの直しも、上の確認で直した 1 か所も、生成物の作り直しも、編集に数える
  - コミットの報告に 1 行書く: `検証: <コマンド> — 最後の編集のあとに流した（<結果>） / 一部だけ流した（<流したもの>、<理由>） / 流していない（<理由>）`。時間がかかるなどで全部は流さない回も、コミットは止めずに、この行に書く
  - 検証を定めていないプロジェクトでは、省く
- [ ] **条件つきの確認**: 今回の変更が次のどれかに当たるなら、その節を読んでから進む（当たらない行は読まなくてよい）

  | 今回の変更 | 読む節 |
  |---|---|
  | 追記だけのはずの変更（既存の行を消していないはず） | `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § 追記だけのはずの変更` |
  | 挙動を変えないはずの変更（リファクタ・共通化）で、テストも編集した | `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § 挙動を変えないはずの変更` |
  | `docs/`・`CLAUDE.md` に、手順のコマンド（コードブロック）を足した | `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § docs に足したコマンド` |
  | ツールが生成したファイル（ビルドの出力、ロックファイルなど）を含み、その差分を全部は読まない。リポジトリに入っている生成物の、生成元を変えた | `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § 全部は読まない生成物` |
  | ファイルのリネーム・移動・削除（`git mv` / `git rm`）を含む | `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § リネーム・移動・削除を含むコミット` |
  | `git rm --cached` で追跡を外した。同じファイルに、自分のものでない未コミットの変更がある | `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § ステージした版と作業ツリーの版が違うファイル` |
  | 1 回の作業を、複数のコミットに分けたい | `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § コミットを分ける` |
  | どのブランチにコミットするかが決まっていない（既定のブランチに直接コミットしてよいか） | `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § ブランチ` |
  | マージする（`git merge`・`git pull`、プルリクエストの `gh pr merge`。衝突を解消したあとの確定を含む） | `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § マージコミット` |
  | 下の「ステージと確認」のスクリプト（`kaizen-project-commit.sh`）を実行できない | `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § スクリプトを使えない回` |

---

## ステージと確認

コミットは、スクリプトを 2 回呼び出して行う。1 回目（`stage`）は、ステージして差分を出すだけで、コミットしない。2 回目（`commit`。下の「コミット実行」）は、1 回目の最後の行に出た値を渡したときだけ、コミットする。`git add` と `git commit` を自分で並べて代えない。

**同じ応答に並べてよいもの**: 上のチェックリストの確認（参照、レジストリ、検証）と `stage` は、同じ応答の中で並べて呼び出してよい（`stage` はコミットしない）。`commit` は、何とも並べない。並べたものすべての結果を読んだあとの、次の応答で呼び出す。結果を受けて 1 か所でも編集したら、`stage` からやり直す。ファイルを書き換えるもの（生成物の作り直し、整形など）は、並べずに、先に済ませる。

- [ ] **ステージして、差分を出す**: 編集・作成・削除したファイルを、1 つずつ名前で渡す（リネームは、旧い名前と新しい名前の両方。ディレクトリは拒否される）

  ```bash
  bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-project-commit.sh" stage -- <paths>
  ```

  | 行 | 見ること |
  |---|---|
  | `file:` | コミットに入るファイル。**今回編集したファイルがすべてあるか**。無ければ渡し忘れである（`not_given:` は、渡していない未コミットの変更。`unchanged:` は、渡したが変更の無いファイル） |
  | `other_staged:` | 渡していないのに、ステージされている変更。このコミットには入らない。自分のもの（`git mv` の旧い名前など）なら、そのパスも渡してやり直す。覚えが無ければ、ほかのセッションの変更なので、触らない |
  | `secret:` | 足した行のうち、機密情報のそばによくある語を含むもの。値が本物か（例・プレースホルダ・変数名だけか）を見て、本物なら、そのファイルはコミットせず、ユーザーに伝える。0 件でも、差分を読む代わりにはならない — 決まった名前や形を持たない値（`db_pass: ...` のように略した名前、URL に埋め込んだ認証情報、個人の情報）は当たらない |
  | `binary:` | 差分に中身が出ないファイル。名前と、そのファイルを入れる理由で決める |
  | `refused:` | 渡せないパスと、その理由（終了コード `3`）。何もステージされていない。パスを直してやり直す |

- [ ] **差分を、最後の行まで読む**: 見るのは、編集したときの記憶ではなく、ステージした結果である。最後の行に、`staged=<値>` が出る
  - `diff_file=` の行が出た回は、差分が長いので、ファイルに書かれている。そのファイルを Read で、最後の行まで読む（`staged=` も、そこにしか出ない）
  - **ステージの前に作業ツリーの差分を読んでいても、省かない**。コミットの前の見直しを、作業ツリーの差分ではなくこの出力で行えば、読むのは 1 回で済む
  - 編集のたびに見た結果とは、別のものが出る — 同じファイルに前から残っていた未コミットの変更（以前の作業の残り、ほかのセッションが書いた行）は、ここにしか出ない。自分のものでない行があれば、そのファイルはコミットせず、ユーザーに伝える
  - **1 行が長くて、どこが変わったかを読み取れないファイル**（日本語の長い段落、表の行）は、`stage --chars -- <paths>` で、同じ内容を文字単位の差分で読む（`staged=` の値は同じ）。節の全文を読むことでは代えない — 全文からは、前から残っていた変更がどれかが分からない
    - `-` の行が消した文字、`+` の行が足した文字、空白で始まる行が変わっていない文字、`~` が行の終わりである
    - **改行だけの変更には、`+` も `-` も付かない**（1 行を 2 行に分けた、2 行をつないだ、空行を足した）。どちらも無いハンクは、`--chars` を付けない差分で読む
  - 全部は読まないファイル（ロックファイルなど、ツールが生成したもの）がある回は、その名前と理由を、コミットの報告に書く。残りの差分の読み方と、いまのソースから作ったものかの確かめ方は `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § 全部は読まない生成物`
- [ ] **このあとで編集したら、`stage` からやり直す**: ステージしたあとで変わったファイルがあると、`commit` は拒否する（`status=changed`）

---

## コミットメッセージ生成チェック

- [ ] type を選ぶ。1 つに決められないとき（変更が 2 つ以上の type に当たる、どれに当たるかを言えない）だけ、[COMMIT_FORMAT.md](COMMIT_FORMAT.md) の「type 一覧」を開く。決められたら開かない
- [ ] scope で変更対象を明示（決められないときだけ、同じファイルの「scope 例」を開く）
- [ ] subject で「何を」変更したか端的に記述
- [ ] body で「なぜ」変更したかを記述（ユーザーの意図・背景）
- [ ] 差分を読み終えてから書く。body に書くファイル名・件数と「含めた」「除いた」は、`stage` の `file:` の行から写す。行数・サイズは、実行したコマンドの出力から写す（「約」で丸めた推定を書かない）
- [ ] Co-Authored-By はプロジェクト規約に従う（推奨。規約があれば従い、なければ付与を推奨）

---

## コミット実行

- [ ] **`staged=` の値を渡して、コミットする**: `stage` とは別の呼び出しで行う（下の例。同じ応答に並べた 2 つの呼び出しは、別の呼び出しに数えない）。コミットに入るのは、`file:` の行のファイルだけで、ほかにステージされているものは入らない
  - **`stage` と `commit` を、1 回の呼び出しにまとめない**（値をコマンドで取り出して続けて渡す、間に `sleep` を置く、など）。差分を見て止まる所が無くなり、確認をしなかったのと同じになる
- [ ] **メッセージは、標準入力（HEREDOC）かファイルで渡す**（下の例）。長い本文、バッククォートや `$` を含む本文、本文の中にコマンド例（HEREDOC を含む）がある場合は、ファイルに書いて渡す — 本文の中に終端語と同じ行があると、メッセージはそこで切れ、残りの行はコマンドとして実行される
- [ ] **コミットの出力を確認する**:

  | 終了コード | `status` | 読み方 |
  |---|---|---|
  | `0` | `committed` | `message:` の 1 行目が件名で、本文が最後の行まであるか。`committed:` が、`stage` の `file:` と同じか。`remaining:` に、今回のファイルが残っていないか（残っていれば、渡し忘れ） |
  | `0` | `committed-differs` | コミットされたが、`stage` で見た内容と違う（リポジトリのフックが書き換えた、など）。`git show HEAD` を読み、違いを報告に書く |
  | `1` | `changed` / `too-soon` / `unknown` | コミットされていない。`error=` と `fix=` の行に従う（`changed` は、`stage` のあとでファイルが変わった回で、`stage` からやり直して差分を読む） |
  | `2` / `3` | `error` | コミットされていない。`error=` と `git:` の行を読み、原因を直す。リポジトリのフックが止めた回も、`2` に入る（フックを飛ばしてやり直さない） |

- [ ] **push しない**: コミットの依頼・承認は、push を含まない。push は、ユーザーが求めたときだけ行う

### `/kaizen-update-docs` の Step 7 から来たとき

コミットの範囲は、同コマンドの Step 3 で承認されている（`.claude/skills/kaizen-update-docs/SKILL.md § Step 3: 更新提案を一括表示` の「この承認に含まれる実行範囲」）。ここで決め直さない。

- `stage` に渡すのは、Step 3 に列挙したファイルと、選ばれた別枠の項目の「コミットに加わるファイル」だけ。ほかの未コミットの変更が見えても、足さない
- コミットの分け方は、Step 3 で決めたとおりにする
- コミット先のブランチも、Step 3 で決めたとおりにする（「条件つきの確認」の表のブランチの行は、Step 3 の範囲にブランチが書かれていない回だけ当たる）。`stage` の前に、いまのブランチが同じかを確かめる
- 「コミットは見送り」が選ばれた回は、コミットしない

### HEREDOC形式の例

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-project-commit.sh" commit --staged <値> -F - <<'EOF'
feat(api): ユーザー検索エンドポイントを追加

検索機能の要件に対応するため、名前・メールでの部分一致検索を
返す GET /users/search を実装。

Co-Authored-By: Claude <noreply@anthropic.com>
EOF
```

- `-F -` は、メッセージを標準入力から読む。終端語は引用符で囲む（`<<'EOF'`）。囲まないと、本文の `$VAR` とバッククォートが展開・実行される
- パスは渡さない（`stage` で見せたファイルを、パスを付けてコミットする）

### ファイルで渡す例

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-project-commit.sh" commit --staged <値> -F <message-file>
```

メッセージのファイルは、プロジェクトの外（一時ディレクトリ）に書く。プロジェクトの中に書くと、次の `git status` に出て、コミットの対象と紛れる。

---

## 禁止事項

| 禁止 | 理由 |
|------|------|
| **body なしのコミット** | 変更の背景が不明になる。マージコミットには当てない（→ `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § マージコミット`） |
| **`git add -A` / `git add .`**（`git add -A <dir>` のように、パスで絞った形も含む） | 機密情報や不要ファイルが混入する。加えて、他セッション・他端末が並行作業中に `git mv` のステージが残っていると、別セッションの `git add -A` で意図せずリネームが巻き込まれる |
| **差分を読む前にコミットする**（`stage` と `commit` を 1 回の呼び出しにまとめる、`git add` と `git commit` を直接つなげる） | 差分を見て止まる所が無い。前から残っていた変更や、渡し忘れたファイルに気づくのが、コミットのあとになる |
| **パスを付けない `git commit`** | ステージされているものをすべて確定する。個別に `git add` していても、ほかのセッションがステージした変更が自分のコミットに入る。例外は 2 つだけである: `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § ステージした版と作業ツリーの版が違うファイル` の手順と、衝突を解消したマージの確定（`.claude/skills/kaizen-committing-project/COMMIT_CASES.md § マージコミット`） |
| **`git mv` / `git rm` 直後の宙ぶらりん放置** | 上記と同根。ステージしたまま放置すると、次に誰かがパスを付けずにコミットしたときに巻き込まれる。`stage` に、旧い名前と新しい名前の両方を渡す（→ `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § リネーム・移動・削除を含むコミット`） |
| **symlink 配下（`knowledge/` 等）のステージ** | kaizen 側リポジトリの管理対象。kaizen コマンドか `kaizen-knowledge-commit.sh`（編集したファイルだけを渡す）を使う。knowledge/ のリポジトリで `git add -A` やパスなしの `git commit` を使わない — 他セッションが編集途中のファイルまで自分のコミットに入る |
| **確認の前に、`--overwrite-mirror`・`--new-mirror` を付けて同期する** | スクリプトが止まったのは、ユーザーが決めることがあるからである。コミットの依頼は、その答えを含まない（→ 「コミットの依頼が覆う範囲」） |
| **type の誤選択** | 変更履歴の分類が崩れる |

---

## 詳細ガイド

読む条件は、冒頭の分冊の表にある：

- **場合別の確認とコミット手順**（追記だけの変更、リファクタ、リネーム・削除、追跡の解除、コミットの分割、ブランチ、マージコミット） → [COMMIT_CASES.md](COMMIT_CASES.md)
- **コミットメッセージフォーマット** → [COMMIT_FORMAT.md](COMMIT_FORMAT.md)

---

## 関連スキル

| スキル/コマンド | 用途 |
|---------------|------|
| `kaizen-editing-knowledge` | `knowledge/` や `.claude/skills/` 編集時のガードレール（symlink 環境の git 操作は同スキルの `FILE_OPERATIONS.md`） |
| `/kaizen-update-docs` | プロジェクトドキュメント更新時に発動。Step 5〜6 でレジストリを同期し、knowledge/ にコミットする。コミットの依頼からは始めない。承認の範囲にコミットがあれば、Step 7 がこのスキルを発動して、プロジェクト内の変更をコミットする |
