# クイックスタート

5分でKaizen-CLIをセットアップし、最初のKaizenサイクルを体験するガイドです。

## 前提条件

- [Claude Code](https://docs.anthropic.com/en/docs/claude-code) がインストール済み
- git がインストール済み
- bash が利用可能（macOS / Linux）

---

## Step 1: Kaizen-CLI のセットアップ（初回のみ）

```bash
# クローン
git clone https://github.com/tomfook/kaizen-cli.git

# セットアップ実行
bash kaizen-cli/setup.sh
```

> リポジトリが非公開の間は、`git clone` に、アクセス権のあるアカウントが必要です。

setup.sh が以下を行います:

1. `$KAIZEN_CLI_DIR` を自動検出して `~/.bashrc` に設定
2. 共有ナレッジディレクトリ（`$KAIZEN_KNOWLEDGE_DIR`）のパスを確認・作成
3. ナレッジレジストリを選択・作成（デフォルト: `default`）
4. テンプレート言語を選択（`en` または `ja`、デフォルト: `en`）— `$REGISTRY_DIR/.lang` に保存
5. テンプレートファイルを選択した言語で選択したレジストリ内に展開
6. `$KAIZEN_KNOWLEDGE_DIR` を git リポジトリとして初期化（初期化済みの場合はスキップ）
7. `kaizen-init-project` スキルをグローバルにリンク

```bash
# 環境変数を反映
source ~/.bashrc
```

---

## アップグレード（既存ユーザー向け）

kaizen-cli を新しいバージョンに更新した後は、`setup.sh --force` を実行して最新の変更を適用します。

```bash
cd kaizen-cli
git pull
bash setup.sh --force
source ~/.bashrc   # または: source ~/.zshrc
```

### `--force` が行うこと

| 操作 | 詳細 |
|---|---|
| 環境変数の更新 | シェルRCファイル内の `$KAIZEN_CLI_DIR` と `$KAIZEN_KNOWLEDGE_DIR` を再設定 |
| シンボリックリンクの再リンク | `kaizen-init-project` スキルのシンボリックリンクを最新版に再作成 |
| レガシーコマンドのクリーンアップ | プロジェクトローカルに移行済みの旧グローバルkaizenコマンドを削除 |
| ナレッジ構造の自動マイグレーション | 旧フラットレイアウトのknowledgeを検出し、レジストリベースのレイアウトに移行 |

### 保持されるもの

- **knowledgeファイルは上書きされません** — 蓄積されたユーザーデータはすべてそのまま残ります
- レジストリの選択と言語設定（`.lang`）は維持されます
- 既存のプロジェクト設定は影響を受けません

> **いつ `--force` を実行すべき？** `git pull` で kaizen-cli を更新するたびに実行してください。繰り返し実行しても安全です。

> **既存プロジェクトに新コマンドを反映するには？** コマンド・スキル・エージェントはプロジェクトごとに個別の symlink で届くため、`git pull` で増えた項目は既存プロジェクトには自動では届きません。プロジェクトのディレクトリでリンクを同期してください:
>
> ```bash
> bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" sync-links
> ```
>
> べき等です。新しい項目のリンクを追加し、改名・削除された項目への宙吊りリンクを外します。ユーザー独自のスキル・コマンド・エージェント（`kaizen-` 接頭辞の無いもの）には触れません。コマンドの一覧はセッション開始時に読み込まれるので、同期後は Claude Code の新しいセッションを開始してください。`/kaizen-init-project` を再実行しても、フローの中で同じ同期が行われます。
>
> **プロジェクトのリンクが古いことに気づくには？** `/kaizen-suggest-next` と `/kaizen-audit-knowledge` が最初にリンクを確認し、欠落・宙吊りの項目と同期コマンドを表示します。手動で確認する場合は `kaizen-init.sh check-links` を実行してください（終了コード `0` = 同期済み、`1` = 差分あり）。

> **更新後に `/kaizen-reflect-learning` が見つからない。** 単一のコマンドファイルから、スキルディレクトリへ移りました。2 つのサブエージェントが、メインのフローを読まずに判定基準だけを読めるようにするためです。移行前にリンクしたプロジェクトには旧ファイルへのリンクが残っていて、その先はもうありません。各プロジェクトで上の `sync-links` を実行し、新しいセッションを開始してください。古いリンクを外し、新しいリンクを追加します。実行の仕方は変わりません（`/kaizen-reflect-learning`）。コマンドを自分のコピーに差し替えていた場合（`.claude/commands/kaizen-reflect-learning.md` がリンクでなくファイル）、`sync-links` はそのコピーを残しますが、実行されるのはコピーではなくなります。Claude Code は、同名のコマンドよりスキルを優先するためです。変更した内容はスキルディレクトリ（`.claude/skills/kaizen-reflect-learning/`）のコピーへ移し、古いファイルは削除してください。

> **新しい `knowledge/projects/learnings/` ディレクトリはどうなる？** アップグレード後、各登録プロジェクトで `/kaizen-update-docs` を初回実行した時に自動生成されます。手動操作は不要 — 既存の `docs/LEARNINGS.md` は次回以降の `/kaizen-audit-knowledge` クロスプロジェクトパスへの入力になります。

> **`knowledge/projects/INDEX.md` の一覧表はどうなる？** 行ごとに編集する方式をやめ、`knowledge/projects/details/*.md`（各プロジェクトの `docs/PROJECT_SUMMARY.md` のコピー）の frontmatter から生成する方式になりました。アップグレード後に最初に実行した `/kaizen-update-docs` が、表を作り直します。行は作成日の順に並びます。details ファイルの無いプロジェクトの行は、そのまま残してその旨を報告します。表の前後の文章には触れません。以後、行を変えたいときは、そのプロジェクトの `docs/PROJECT_SUMMARY.md` を編集し、そのプロジェクトで `/kaizen-update-docs` を実行してください。表を直接直しても上書きされます。

> **`knowledge/` を手で編集した分は、自動ではコミットされなくなりました。** 各コマンドは、自分が変更したファイルだけをコミットします。以前は knowledge のリポジトリにある未コミットの変更をすべてコミットしていたため、他のセッションが編集途中の変更まで入っていました。knowledge のファイルを手で編集したときは、自分でコミットしてください:
>
> ```bash
> bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-knowledge-commit.sh" -m "kaizen: <変更内容>" -- knowledge/<path/to/file.md>
> ```
>
> 指定したファイルだけをコミットします。追加した行が、存在しない見出しやファイルを指している場合は、コミットせずに止まります。

---

## Step 2: プロジェクトの初期化

既存のプロジェクトディレクトリで Claude Code を起動し、`/kaizen-init-project` を実行します。

```bash
cd ~/my-python-project
claude
```

Claude Code 内で:

```
/kaizen-init-project
```

いくつかの質問に答えます:

- **レジストリ**: `default`（Enterでそのまま採用。別のレジストリ名を入力して切り替え可能）
- **プロジェクト名**: My Python Project
- **プロジェクトID**: `my-python-project`（ディレクトリ名から自動提案。Enterでそのまま採用）
- **プロジェクトの目的**: 日常業務を自動化するPythonスクリプト集
- **概要（1行）**: Pythonユーティリティスクリプトのコレクション

完了すると、以下が作成されます:

```
my-python-project/
├── CLAUDE.md              ← プロジェクト固有の設定
├── knowledge/             ← $KAIZEN_KNOWLEDGE_DIR/default へのsymlink
├── .claude/skills/        ← Kaizen-CLIスキルへのsymlink
└── docs/
    ├── PROJECT_SUMMARY.md ← プロジェクト概要
    └── LEARNINGS.md       ← プロジェクト固有の教訓
```

`knowledge/` が共有ディレクトリへのsymlinkになっていることがポイントです。他のプロジェクトで蓄積された知識が、ここからすぐに参照できます。

---

## Step 3: 最初のKaizenサイクルを回す

ここからは架空のシナリオで、Kaizenサイクルの一連の流れを体験します。

### 3-1: Suggest — 次のアクションの提案

```
/kaizen-suggest-next
```

初期化直後なので、以下のような提案が出ます:

```markdown
## 次のステップ提案

**今回の作業**: プロジェクトの初期セットアップ

### 発展的なアクション

1. [ ] **docs/PROJECT_SUMMARY.md の各セクションを埋める**: 技術スタックや
   設計判断を記録しておくと、将来のセッションで文脈の再説明が不要になる
   → 理由: プロジェクトの目的と制約が明文化されていると作業効率が上がる

2. [ ] **CLAUDE.md をカスタマイズ**: プロジェクト固有のコーディング規約や
   重要なルールを追記する
   → 理由: Claude Code が最初に読むファイルなので、ここに書くと即座に反映される

どの提案を実行しますか？
```

### 3-2: Execute — 実行（= あなたの実務）

提案の中から「1. PROJECT_SUMMARY.md を埋める」を選びます。

Claude Code と一緒に PROJECT_SUMMARY.md を編集します。

```
技術スタックのセクションを埋めてください。
Python 3.11を使っています。依存管理はpipです。
```

Claude Code が編集を進めますが、あなたが修正を入れたとします:

```
待って、venvじゃなくてuvを使っています。修正して。
```

この「修正」が、Reflect で知識として捉えられるシグナルです。作業中に自然と生じる引っかかり — これが知識の材料になります。

### 3-3: Reflect — 引っかかりが知識に変わる

作業が終わったら、知見を反映します。

```
/kaizen-reflect-learning
```

Claude Code がセッションを分析し、以下のような提案を出します:

```markdown
## 知見の分析

### 抽出した知見

1. **暗黙のルールの明文化**: ユーザーはPythonの依存管理にuvを使用している。
   venvを前提とした提案は修正が必要だった。
   - 一般化: 「Pythonプロジェクトの依存管理ツールはプロジェクトごとに異なる。
     推測せず確認すること」
   - 残す理由: この記述が無ければ、次のPythonプロジェクトでも同じ推測から始めて、
     同じ修正を受けることになる
   - 確度: このセッションでユーザーが明言した（1 回だけの観測）
   - 反映先: knowledge/ に追加

承認しますか？
```

承認すると、knowledge/ に知見が書き込まれます。この知見は **symlink を通じて、今後すべてのプロジェクトで即座に利用可能** になります。

次にPythonプロジェクトを初期化したとき、Claude Code は knowledge/ からこの知見を読み取り、依存管理ツールを推測せずに確認するようになります。

### 3-4: Update Docs — プロジェクトドキュメントとレジストリの同期

knowledge/ が更新されたら、プロジェクト側のドキュメントも最新化します。

```
/kaizen-update-docs
```

Claude Code が CLAUDE.md と docs/ を分析し、更新を提案します:

```markdown
## ドキュメント更新提案

### docs/ の更新

#### PROJECT_SUMMARY.md
- 技術スタック: 依存管理ツールに uv を追加
- status: planning → developing

承認しますか？
```

承認すると、PROJECT_SUMMARY.md が更新されます。変更はプロジェクトレジストリ（`knowledge/projects/INDEX.md`）にも自動同期されます。これにより、別プロジェクトで `/kaizen-suggest-next` を実行した際に、このプロジェクトの最新状況が参照可能になります。

---

## これが Kaizen サイクルです

1. **Suggest**: 次にやることの提案を受ける
2. **Execute**: 実務をこなす（= 普段の作業）
3. **Update Docs**: プロジェクトドキュメントとレジストリを同期する
4. **Reflect**: 引っかかりを知識に変える

サイクルを回すたびに knowledge/ が育ち、同じ説明の繰り返し・手戻り・既知の落とし穴が減っていきます。

---

## Tips

- **knowledge/ のgit管理**: `setup.sh` が `$KAIZEN_KNOWLEDGE_DIR` に git リポジトリを自動初期化します。リモートバックアップには `git -C $KAIZEN_KNOWLEDGE_DIR remote add origin <url> && git -C $KAIZEN_KNOWLEDGE_DIR push -u origin HEAD` でリモートを追加してください（`HEAD` は、`git init` が作ったブランチを、名前が何であっても push します）
- **作業が一段落ついたら**: `/kaizen-update-docs` → `/kaizen-reflect-learning` を習慣にすると、ドキュメントが常に最新に保たれ、知識が着実に蓄積されます
- **プロジェクトのレジストリ登録解除**: `/kaizen-unregister-project <project-id>` でレジストリのエントリを削除できます。symlinkやプロジェクトファイルは削除されません — 必要に応じて手動で削除してください
- **knowledge/ の品質監査**: `/kaizen-audit-knowledge` を定期的に実行してください。2 パスで動作します — 1 つは `knowledge/` 内の冗長情報・SSOT違反・陳腐化を検出、もう 1 つは各プロジェクトの `docs/LEARNINGS.md` を横断スキャンして共有 `knowledge/` への昇格候補を提示。どちらもユーザー承認後に反映されます。大きくなった 1 ファイルだけを見直すときは、ファイルを指定します: `/kaizen-audit-knowledge meta/GETTING_STARTED.md`。持ち越した提案は、`docs/NEXT_STEPS.md` への起票文として `/kaizen-update-docs` に渡されるので、監査のあとに同コマンドを実行してください。ほかのプロジェクトの教訓への訂正が出たときは、そのプロジェクトで `/kaizen-update-docs` を実行すると、監査ログの依頼がプロジェクトの id で拾われます。`knowledge/` が git リポジトリなら、ファイルの日付と「前回の監査以降に変わったもの」は履歴から取られます（`knowledge/` をこまめにコミットしてください）。git が無い場合は、各ファイル末尾の `**最終更新**:` の行にフォールバックします。大きなファイルの分割を承認したとき、または監査ログが 100KB を超えたときは、移設はスクリプト（`kaizen-split-section.py`・`kaizen-rotate-ledger.py`）が行います。先に dry-run を見せ、元のファイルを復元できることを確かめてから書きます。監査ログの古いエントリは `meta/archive/` に移ります。どちらも python3 が必要で、無い環境では手作業の手順が案内されます
- **昇格済みエントリのマーキング**: `docs/LEARNINGS.md` の教訓を `knowledge/` に昇格させた後は、元のエントリ末尾に `- **昇格先**: → knowledge/<path>.md § <セクション名>` bullet を追加してください。クロスプロジェクト監査がこのマーカーを読み取り、次回以降の候補から除外します（マーカーがないと同じ教訓が監査のたびに再浮上します）
- **昇格待ちの教訓**: `/kaizen-update-docs` は、`knowledge/` に入れるべきなのにまだ入っていない教訓を見つけると、エントリに `- **昇格候補**: <理由>` の bullet を追加します。次の `/kaizen-reflect-learning` がこの行をすべて受け取るので、reflect を別のセッションで実行しても、見つけた結果は失われません。候補を先送りするときは、行末に `（先送り: <再検出条件>）` を足します。条件の無い候補が残っている間、棚卸しは完了になりません
- **更新提案の「実施の証跡」**: `/kaizen-update-docs` の提案の末尾には、全文を読んだファイルと行数、教訓ごとの「検索した語・読んだ節・判定」の表、本文を読んだ memory の件数が載ります。件数と行数は `kaizen-docs-inventory.sh` の出力から写したものです。全文で読まれるのは `CLAUDE.md` と `docs/` 直下のファイルで、サブディレクトリは、作業が触れたものだけが読まれます。同じセッションの 2 回目で読み直さなかったファイルは、本文が会話に残っているものに限られ、「読まなかったもの」に名前が出ます。棚卸しの範囲を絞った回は、変わった knowledge のファイルのうち差分を読んだ件数も表に出ます。「読まなかったもの」に名前が挙がっているファイルや、表に行が無い教訓は、その回には確認されていません。承認の前に、そこを見てください
- **見出しを改名した・ファイルを動かしたあと**: `python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-ref-grep.py" --project .` は、まだコミットしていない変更を起点に、消えた見出し・ファイル・関数に言及している行と、今回書いた参照のうち参照先が無いものを一覧します。`/kaizen-update-docs` は更新のあとにこれを実行し、最後の報告に `参照チェック:` の 1 行を書きます。同じ実行で、既存の行を書き換えた節（`rewritten:`）と、そのほかの変更したファイル（`other_changed:`）も一覧に出ます。コマンドはその節を全体で読み返し、`読み返した節:` の行に、一覧のうち何件を読んだかと、読み返さなかった節を書きます。一覧に出た行を直すか据え置くかは、行ごとに決めます（日付つきの過去の記録は、書き換えません）。python3 と git が必要です。まだ git リポジトリになっていないプロジェクトでは、このスクリプトは何も判定せず、`status=skipped` を返します。その回の `/kaizen-update-docs` は、編集で消えた名前を `kaizen-search-knowledge.sh --also .` で探し（プロジェクトの中のファイル（`CLAUDE.md` を含みます）と `knowledge/` を見ます）、`参照チェック:` の行には、実行できなかったことを書きます
- **`CLAUDE.md` が大きくなったら**: `CLAUDE.md` はセッションの開始時に毎回全文が読まれるので、`/kaizen-update-docs` は行数とバイトの両方で測ります。200 行か 12,000 バイトに達した回は、規則を 1 件ずつ見直し、縮める（違反をテストが検出している。規則と参照を残し、細目を `docs/` に移す）、外す（前提が無くなった）、残す、のどれかを提案します。規則を外すのは、記号を挙げて選んだときだけです。目安は見直しのきっかけで、上限ではありません。サイズを理由に消すことはありません
- **「はい」が覆う範囲**: `/kaizen-update-docs` の提案の最後には、承認に含まれる実行範囲が載ります（更新、レジストリ同期、プロジェクト内の変更のコミット。コミットするファイルは名前で列挙されます）。push は含まれません。コミットしたくない回は「はい（コミットは見送り）」を選びます。auto memory の削除、`CLAUDE.md` の規則を外すこと、一括の書き換えは、記号つきの別枠に並び、記号を挙げたものだけが実行されます。毎回の作業に効かせる規則・指示の memory は、規則の 1 行が `CLAUDE.md` に入るまで、削除の候補に出ません（`docs/` に写しただけでは、次のセッションで読まれないためです）。選ばなかった項目は、破棄と言わない限り `docs/NEXT_STEPS.md` に起票されます。`status` を `completed` に変える回は、完了時チェックリスト（昇格する教訓、一時ドキュメント、不要になった `CLAUDE.md` の指示）の結果も提案に載ります
- **判断をどこに記録するか**: `/kaizen-update-docs` が `docs/PROJECT_SUMMARY.md` の設計判断と `CLAUDE.md` に書くのは、理由と範囲（どこに、いつまで効くか）を書ける判断だけです。どちらも、あとから規則として読まれ、前者はほかのプロジェクトからも読まれるためです。どちらかをまだ書けない判断は、暫定の判断です。コードのコメント・PR・issue に残すか、先送りした作業なら `docs/NEXT_STEPS.md` の `## Deferred` に、見直すきっかけを添えて書きます。既にある記録は書き換えません
- **`/kaizen-suggest-next` が見送ったもの**: 出力には「あえて提案しないもの」の欄があり、見送った候補が 1 行ずつ、抑止した規律と解除条件つきで載ります。該当が無い回も「なし」と書かれるので、提案に無い項目が「検討して見送った」のか「検討しなかった」のかが分かります。「棄却済み」とされるのは、記録（`docs/NEXT_STEPS.md`、`docs/LEARNINGS.md`、`docs/PROJECT_SUMMARY.md` の設計判断、issue）に実在するものだけです。選ばなかっただけの項目は、また提案されることがあります。棄却とされるには、理由が書かれていることも必要です。先送りしただけの項目は、見直すきっかけが成立するまで見送られます。きっかけが書かれていなければ、前回の記録を添えて、また提案されることがあります。決着させるには、理由かきっかけを `/kaizen-update-docs` で記録してください。プロジェクトが GitHub の issue を使っていて `gh` があれば、open の issue が「着手を決めた作業」として読まれます。無ければ、その旨を注記して先へ進みます

---

## 関連ドキュメント

- Kaizen-CLI の思想を深く理解する → [CONCEPT.ja.md](./CONCEPT.ja.md)
- 設計原則を知る → [DESIGN_PRINCIPLES.ja.md](./DESIGN_PRINCIPLES.ja.md)
- 自分のドメインに合わせてカスタマイズする → [CUSTOMIZATION.ja.md](./CUSTOMIZATION.ja.md)
