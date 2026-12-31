---
name: kaizen-editing-knowledge
description: >-
  Applied when editing files under knowledge/ or .claude/skills/.
  Must auto-activate whenever these directory paths are part of the operation,
  every time, even when it is already loaded in this session.
  Provides guardrails for safe operations in symlinked environments: checks before and after an edit,
  SSOT verification, and supporting files for delete/move/merge/split, file operations, and skill development.
---

# kaizen-editing-knowledge

knowledge/ディレクトリやskills/編集時のチェックリスト。

## このSkillの範囲

**含まれる情報**: knowledge/やskills/のファイルを編集するたびに確認するチェック項目

**含まれない情報**: 特定の作業のときだけ要る手順と、各チェックの理由。次の分冊にあり、条件が成立したら読む:

| 分冊 | 読む条件（成立したら、作業の前に Read する） |
|---|---|
| [DELETION_MOVE.md](DELETION_MOVE.md) | ファイル・節を削除／移動／改名する。節を集約・圧縮・分割・再分類する。監査ログの古いエントリを切り出す |
| [FILE_OPERATIONS.md](FILE_OPERATIONS.md) | knowledge/ を手動でコミットする・push する。`git rm` / `git mv` を使う。Edit が拒否された。長い文・表・見出しを Edit で書き換える。スクリプトや Bash でファイルを書き換える。バックアップを取る |
| [SKILL_DEVELOPMENT.md](SKILL_DEVELOPMENT.md) | スキルを新しく作る・分冊に分ける。分冊構成のスキルへ追記する。サブエージェントへ委譲する構成にする |
| [RATIONALE.md](RATIONALE.md) | チェックの理由・実例を確かめたい（チェックの作業中は読まなくてよい） |

**作業の冒頭で、上の表を上から順に判定し**、当たった分冊を読んでから作業に入る。条件つきの手順は、読まれなければ無いのと同じである。

---

## 編集前チェック

knowledge/は`$KAIZEN_KNOWLEDGE_DIR`へのシンボリックリンク。編集すると全プロジェクトに即座に反映。
Glob ツールはシンボリンク先を辿れないため、knowledge/ 配下のファイルには Read または Grep を使用すること。

- [ ] プロジェクト固有情報を含めていないか？（一般化すること）
  - **注意**: 技術やサービス名で一般化できそうに見えても、特定プロジェクトのワークフロー内でしか使わないなら、それはプロジェクト固有情報。プロジェクトの`docs/`に配置すること。
- [ ] 個人固有情報（メールアドレス、個人のフォルダ名、端末固有の絶対パス）を含めていないか？ 誰が使っても成り立つ内容だけを書く
- [ ] 編集するファイルに、編集規約・同期構造が無いか？ `knowledge/projects/` は派生物で、書くのは `kaizen-registry.sh` だけである（手で直した内容は、次の同期で上書きされる。直すのはプロジェクト側の `docs/`）
- [ ] 既存の記述を別のファイルへ転記・要約する前に、その記述自体を確かめたか？（転記は誤りの複製で、元を訂正しても複製先は追随しない。参照で済むなら転記しない）対策・推奨は再現して確かめてから書く。検証の正解は、検証される側と別の手段で出す。合計・件数は手で足さず、機械で出す → なぜ: RATIONALE.md §3
- [ ] 検証中の暫定情報を書いていないか？（反映するのは、検証が済んだ安定した状態）
- [ ] バックアップファイルをknowledge/内に作成していないか？（プロジェクトローカルの`backups/`に配置）
- [ ] ファイル末尾に `**Last updated**:` 行がある場合、日付を今日に更新したか？
- [ ] 追記先のスキルが分冊構成（冒頭に「分冊｜読む条件」の表がある）なら、骨格ではなく、該当する分冊へ追記したか？
- [ ] Edit の `old_string` は、打ち直さず実ファイルからコピーしたか？（`new_string` の誤りは拒否されない。書いたあとで読み返す）

---

## 編集後チェック

### Edit・スクリプト・Bash で既存の節を書き換えたら、節全体を抽出して読み返す

節の一部だけを置換すると、**置換範囲の外に旧本文が残る**。見出しの grep では見つからず、`git diff` に出るのも、変えた行とその前後だけである。

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" <file> '<見出し名>'
```

- [ ] 書き込み後に、節全体を上のコマンドで抽出して読み返したか？（残した文が、変えた文と食い違っていないこと。重複した段落が無いこと）

- オプション: `--subtree`（下位見出しも含める）、`--list <file>`（見出しの一覧）、`--bytes <file>`（節ごとのバイト数）
- 見出し名は `#` なしで渡す（固定文字列の**全体一致**。`§` 参照の文字列をそのまま渡せる）。終了コード `1`〜`3`（見出しなし・複数一致・引数の誤り）のときは抽出結果が無い — **空の出力を「節が空だった」と読まない**
- knowledge/ 以外のファイル（プロジェクトの `docs/`、`CLAUDE.md`）でも使う

**禁止**: 読み返しを、行範囲の表示（`sed -n`、その場の `awk`、行を指定した Read）で代えること（範囲の外に残った本文は見えない。例外は、抽出できない、最初の見出しより前の行）。

### スクリプトで書き換えたら、差分を読む

- [ ] スクリプト（`sed` / `python`）で一括置換したら、書き込み後に `git diff` を読む（Edit と違い、0 件の置換も打ち間違いもエラーなしで通る）。上の抽出の代わりにはならない → なぜ: RATIONALE.md §2
- [ ] Bash やスクリプトで書いた直後に同じファイルを Edit するなら、先に Read し直す（手元の内容は、書き換える前のものである）

---

## 参照の書き方

節を指す参照は `` `パス/ファイル名.md § 見出し名` `` の形で、**ファイル名を省かず、見出し名は全体を**書く（「同 § X」は機械照合に載らず、誤っていても検出されない）。規約の全体は `knowledge/meta/DOCUMENTATION_GUIDELINES.md` の「Checkable References」。

---

## 調査結果の実体確認

サブエージェント（Explore等）や Bash 出力を後段の判断材料（記録・コミット・昇格・分類）に使う場合:

- [ ] 要約だけでなく**本文を自分で Read** してから使ったか？（要約のみだと報告書に明記された情報を見落とす）
- [ ] サブエージェントの**否定的事実報告**（「knowledge/ に記載が無い」等）を根拠に記録・コミット・昇格する前に、自分で検索・Read して**実体確認**したか？ `knowledge/` の検索は `bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh" -- <kw>...` で行う（素の再帰 grep は symlink を黙って取りこぼす。0 件の読み方: `.claude/skills/kaizen-reflect-learning/CRITERIA.md § knowledge/ の検索方法`） → なぜ: RATIONALE.md §4

---

## ユーザー指摘への対応原則

同種の指摘を 2 回受けたら、個別の修正で済ませず、共通する根本原因を特定してから次の修正に進む（1 回目で原因まで戻っていれば、2 回目は起きない） → なぜ: RATIONALE.md §5

---

## SSOT確認

- [ ] 追加する情報は既に他ファイルに存在しないか？
- [ ] 存在する場合、参照リンクで誘導する形にしたか？
- [ ] **スキル間の重複**: skills/ に新しいファイルを作るとき、ほかのスキルに同名・同テーマのファイルが無いか？（上の検索スクリプトで引く）共通の内容は `knowledge/` に置き、各スキルからは参照する
- [ ] **スキル本体とテンプレートの二重定義**: 書き方の仕様は説明文書に一本化し、テンプレートは見出しと記入欄だけにする → なぜ: RATIONALE.md §6

---

## 禁止事項

| 禁止 | 理由 |
|------|------|
| 読む条件に当たるのに、分冊を読まずに作業する | 条件つきのチェックが素通りになる（分冊に分けたことの代償が出る） |
| 参照確認なしの削除・移動 | リンク切れが全プロジェクトに影響 |
| 転記確認なしの情報削除 | 情報損失 |
| knowledge/内へのバックアップ配置 | 全プロジェクトにsymlink経由で影響 |
| プロジェクト固有情報の追加 | 横断ファイルの汚染 |

---

> **追記規約**: 今後の知見は、該当する分冊へ追記する（置き場所の決め方は SKILL_DEVELOPMENT.md）。長い説明は RATIONALE.md に置き、このファイルには、毎回確認するチェックと理由の一句、「→ なぜ: RATIONALE.md §n」だけを置く（発動のたびに全文が読まれる）。

## 関連スキル

| スキル/コマンド | 用途 |
|---------------|------|
| `kaizen-committing-project` | プロジェクトコードを git commit する際のガードレール |
