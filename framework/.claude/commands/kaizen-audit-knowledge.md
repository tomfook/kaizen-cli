# Audit knowledge files

knowledge/ファイルの品質監査と、プロジェクト横断教訓の昇格候補レビューを実施する。

**実行内容**:
1. `kaizen-knowledge-auditor`: knowledge/ 内部の冗長性・SSOT 違反・鮮度を精査
2. `kaizen-learning-auditor`: `knowledge/projects/learnings/` を横断スキャンし、`knowledge/` への昇格候補を提案
3. 両レポートを提示し、承認された候補を反映

**使い方**:
```
/kaizen-audit-knowledge [directory] [--scope=knowledge|learnings|all]
```

- `directory` を指定すると、その配下のみを knowledge-auditor の対象とする（例: `/kaizen-audit-knowledge meta/`）。省略時は knowledge/ 全体
- `--scope=knowledge`: learning-auditor をスキップして knowledge-auditor のみ実施
- `--scope=learnings`: knowledge-auditor をスキップして learning-auditor のみ実施
- `--scope=all`（デフォルト）: 両方実施
- `directory` が `projects/learnings/` 配下、または `projects/` の場合、knowledge-auditor は対象ファイルなしとして空のレポートを返す（`projects/` 配下は registry 自動同期データであり、knowledge content として精査する対象ではない）。learning-auditor は常に `projects/learnings/` 全体を対象とする（部分監査の概念がない）

**言語**: ユーザーの言語に合わせて応答すること

---

## 実行手順

### Step 1: knowledge/ の確認

`knowledge/` symlinkが存在するか確認する。

存在しない場合:
- 「knowledge/ symlinkが見つかりません。/kaizen-init-project でプロジェクトを初期化してください。」と表示して終了

### Step 1.5: 機械チェックの実行

`framework/bin/kaizen-check-knowledge.sh` を **常に knowledge/ 全体** に対して実行する（引数を渡さない）。

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-knowledge.sh"
```

**全体スキャン固定の理由**: 機械チェックは安価（数秒）で、部分監査時でも他ディレクトリの鮮度警告・行数乖離を発見できるため。「前回監査以降の変化」の 2 節は、全体スキャンのときだけ出る。

**終了コードと最終行**: 検出の有無は、終了コードではなく出力で読む。

| 終了コード | 最終行 | 対応 |
|---|---|---|
| `0` | `==== result: scanned` | すべての節を判定した。次へ進む |
| `2` | `==== result: incomplete (…)` | 判定できなかった節がある（`python3` が無くアンカーを検査していない、読めないファイルがある、git が失敗した、など）。括弧の中を Step 3 のレポートの先頭に転記し、監査は続ける。**判定できなかった節の「none」を「問題なし」と読まない** |
| `1` | （出力なし） | 環境変数・引数の誤り。stderr の `Error:` を表示して終了する |

**出力の読み方**:

- **サイズ欄**: 行数（600 超 / 800 超）とバイト（60KB 超 / 100KB 超）の 2 軸で警告が出る。行数は書いた量、バイトは読む側の負荷の目安で、密度の高いファイルは行数が基準内でもバイトで超える。どちらか一方でも付いていれば、サイズの指摘として扱う
- **`ledger >100KB`**: 監査ログ（`meta/AUDIT_HISTORY.md`）は追記だけで増えるので、分割ではなく、古いエントリを別ファイルへ切り出す提案にする
- **Long lines**: 1 行が 3,000 バイトを超える行の一覧。情報であり、警告ではない（1 項目に句を積み増して、処方が行末に埋もれた行の候補。分けるかどうかは監査で決める）
- **freshness source**: 日付の出どころ。`knowledge/` が git の管理下なら最終コミットの日付で、ファイル末尾の更新日の行は読まない。管理外なら更新日の行から取る。コミットの日付は機械的な一括編集でも若返るので、精査の優先度の目安として読む（内容を見直した日ではない）
- **Changes since the last audit / Growth of files over 60KB**: 監査の外で行われたファイルの追加（`A`）・削除（`D`）・改名（`R`）と、大型ファイルの増分。起点は `meta/AUDIT_HISTORY.md` の、当日より前の最新エントリ。`not run (…)` は「変化なし」ではなく、起点が無い（初回の監査、git の管理外）ので判定していない。区画ごとに巡回して監査しているなら、対象の区画を前回監査した日を `--since YYYY-MM-DD` で渡す（構造変更の起点だけが動く）

**結果の振り分け**:
- 部分監査（`$ARGUMENTS` あり）: 対象ディレクトリの行のみ抜粋を Step 2 の auditor プロンプトに渡し、対象外の警告は Step 3 の「対象外の警告」セクションに保持（「前回監査以降の変化」の 2 節も、対象ディレクトリの行は auditor に、それ以外は「対象外の警告」に分ける）
- 全体監査（`$ARGUMENTS` なし）: 全結果を auditor に渡す

**フレームワークリンクの確認**: 同じ地点で、プロジェクトの `.claude/` のリンクが配布物に追随しているかも確認する（監査は委譲先のエージェント定義が読めて初めて成立する。宙吊りリンクはエラーなしで「発動しないだけ」になる）:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" check-links
```

- 終了コード `0`（`status=clean`）: 何も出力せず次へ（`foreign:` の行は、ユーザーが意図して複製・差し替えた項目なので差分として扱わない）
- 終了コード `1`（`status=drift`）: `missing:` / `dangling:` の行と `fix=` の行を、Step 3 のレポートの**先頭**に「フレームワークリンクの差分」としてそのまま転記する。自動では同期しない。この結果は auditor には渡さない（knowledge/ の内容とは無関係のため）
- **`dangling:` に `agents/kaizen-knowledge-auditor.md` または `agents/kaizen-learning-auditor.md` が含まれる場合**: その auditor は呼び出せない。該当する Step をスキップし、`fix=` の同期と新しいセッションでの再実行を案内する
- 終了コード `3`（`status=error`）: `error` の内容を 1 行で注記して次へ

### Step 2: kaizen-knowledge-auditor 呼び出し

`--scope=learnings` 指定時はスキップ。

Agent ツールで `kaizen-knowledge-auditor` を呼び出し、監査レポートを取得する。

プロンプトには以下を含める:
- 「knowledge/ 配下のファイルを監査し、監査レポートを作成せよ」
- `$ARGUMENTS` にディレクトリ指定がある場合: 「対象ディレクトリ: `knowledge/$ARGUMENTS`」
- knowledge/ の実体パス: `readlink -f knowledge` の結果
- Step 1.5 の機械チェック結果（該当範囲）を「【機械チェック結果】」ブロックとして添付。**この結果は確定事実として扱い、鮮度・行数とバイト・INDEX乖離・壊れリンク・壊れアンカー/セクション参照の再計算を行わない**旨を明示。最終行が `incomplete` の回は、判定できなかった節も伝える

### Step 2.5: kaizen-learning-auditor 呼び出し

`--scope=knowledge` 指定時はスキップ。

以下のコマンドで対象ファイルの存在を確認:

```bash
ls "$(readlink -f knowledge/projects/learnings)"/*.md 2>/dev/null
```

結果が空の場合、「教訓横断レビュー: 対象ファイルなし（`knowledge/projects/learnings/` が空）」と表示してスキップ。

そうでなければ Agent ツールで `kaizen-learning-auditor` を呼び出し、教訓横断レビューを取得する。

プロンプトには以下を含める:
- 「`knowledge/projects/learnings/` を横断スキャンし、教訓横断レビューを作成せよ」
- `knowledge/projects/learnings/` の実体パス: `readlink -f knowledge/projects/learnings` の結果
- `knowledge/` の実体パス（カバレッジチェック用）: `readlink -f knowledge` の結果

**順次実行（並列ではなく逐次）**: Step 2 → Step 2.5 の順に呼ぶ。両レポートを同一コンテキストで提示する必要があり、learning-auditor は同日中の knowledge 改修を反映した状態で動作させる方が保守的なため。

### Step 3: 監査レポートの提示

両 auditor から返却されたレポートを **2 セクション** でユーザーに提示する:

```markdown
## 監査レポート（knowledge/）

[kaizen-knowledge-auditor の返却内容]

---

## 教訓横断レビュー（projects/learnings/）

[kaizen-learning-auditor の返却内容]
```

スキップした auditor のセクションは表示しない。Step 1.5 でフレームワークリンクの差分を検出した場合は、2 セクションより前に「フレームワークリンクの差分」として転記する。

**性質の差を明示**: knowledge-auditor の候補は **削減・統合**（既存内容を減らす方向）が中心、learning-auditor の候補は **追加・新規セクション**（knowledge/ に内容を増やす方向）が中心であることを、ユーザー提示時に一言添えること。

### Step 4: ユーザー承認（必須・スキップ不可）

以下の選択肢を提示:

```markdown
監査レポートの候補について、どのように進めますか？

1. **全承認** — すべての提案を反映（knowledge-auditor の削減・統合、learning-auditor の昇格を含む）
2. **個別選択** — 候補ごとに承認/却下を選択
3. **キャンセル** — 何もしない
```

**重要**: ユーザーの明示的な承認なしに編集を実行しないこと。

### Step 5: 編集の実行

承認された候補について、まず kaizen-editing-knowledge Skill を発動する:

```xml
<invoke name="Skill">
<parameter name="skill">kaizen-editing-knowledge</parameter>
</invoke>
```

Skill 発動後、承認された各候補の反映方法（削減・統合・新規セクション追加・既存セクションへの追記）に従って knowledge/ ファイルを編集する。

**ファイルの移動・改名・削除、見出しの統廃合を含む編集のあと**は、リンクとアンカーだけをもう一度検査する（数秒。壊れた参照はエラーを出さない）:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-knowledge.sh" --links-only
```

Step 1.5 の時点には無かった行が「Broken relative links」「Broken anchors / section references」に出ていれば、今回の編集で壊した参照である。直してから Step 6 へ進む。

### Step 6: AUDIT_HISTORY.md への記録

各 auditor の返却に含まれる「ログ用サマリー」ブロックを `knowledge/meta/AUDIT_HISTORY.md` に追記する。

1. `knowledge/meta/AUDIT_HISTORY.md` が存在しなければ、`framework/templates/{en,ja}/knowledge/meta/AUDIT_HISTORY.md` からコピーして作成（レジストリの言語に合わせる）
2. ファイル末尾の `**Last updated**:` / `**最終更新**:` 行の直前に、以下の順でブロックを追記:
   - まず `kaizen-knowledge-auditor` のログサマリーブロック（実行した場合）
   - 次に `kaizen-learning-auditor` のログサマリーブロック（実行した場合）
   - 両方実行した場合、**同日付・別エントリ**として 2 ブロック並べる（target が異なるので衝突しない）
3. 日付行を今日に更新
4. 個別候補の採用/却下が Step 5 で確定したら、追記した各エントリに `- **実施結果**: ...` 行を追加する。各候補を以下のタグで分類する:
   - `[採用]` / `[Adopted]`: 削減候補を反映した / 昇格候補を knowledge/ に追加した
   - `[保護]` / `[Protected]`: 削減対象から除外した / 昇格を見送った
   - `[補完]` / `[Supplemented]`: 削減ではなく追補で対応した
   - `[スコープ外]` / `[Out-of-scope]`: 今回の監査範囲外として持ち越した
   - `[過剰]` / `[Overreach]`: 候補自体が過剰反映だったため却下した

### Step 7: knowledge/ の自動コミット

1. **今回の監査で編集・作成・削除した knowledge/ 配下のファイル**（Step 5 で反映したファイルと、Step 6 の `knowledge/meta/AUDIT_HISTORY.md`）を列挙し、それだけをコミットする:
   ```bash
   bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-knowledge-commit.sh" \
     -m "kaizen audit: trim knowledge files and reflect cross-project learnings" \
     -- knowledge/meta/AUDIT_HISTORY.md knowledge/<編集したファイル> knowledge/<削除したファイル>
   ```
   ファイルだけを渡す（ディレクトリは拒否される）。削除・移動したファイルは、消えた側のパスも渡す。`git add -A` やパスを付けない `git commit` は使わない — 他セッションが編集途中のファイルまで自分のコミットに入る。
2. 出力の `[kaizen-knowledge-commit]` ブロックの `status` で分岐:

   | 終了コード | `status` | 対応 |
   |---|---|---|
   | `0` | `committed` | `message:` の件名と `committed:` のファイルが意図どおりか確認して報告 |
   | `0` | `nothing` / `skipped` | 変更なし、または git リポジトリでない。そのまま続行 |
   | `1` | `blocked` | 今回コミットする行に壊れた参照がある（コミットはされていない）。ブロックの後ろの `MISS` 行を直し、同じコマンドを再実行する |
   | `2` | `error` | git の失敗。`git:` / `failed:` の内容を警告として表示して続行 |
   | `3` | `error` | パス・引数の誤り。`error=` を読んで直し、再実行する |
3. `other:` の行（今回のコミットに含めなかった他の未コミット変更）があれば、**触らず**、あることをユーザーに伝える。`gate=` が `passed` 以外なら、その値を報告に含める

> 詳細: `.claude/skills/kaizen-editing-knowledge/FILE_OPERATIONS.md § knowledge/ のコミット`

---

## 禁止事項

| 禁止 | 理由 |
|------|------|
| ユーザー確認なしの編集実行 | 誤削除防止 |
| `$KAIZEN_CLI_DIR` 配下のファイル変更 | 配布元リポジトリを汚染 |
| kaizen-editing-knowledge Skill 発動前の編集 | チェックリスト未実施による情報損失 |

---

## 関連コマンド

| コマンド | 目的 |
|---------|------|
| `/kaizen-suggest-next` | 次のステップの提案 |
| `/kaizen-update-docs` | プロジェクトドキュメントの更新 |
| `/kaizen-reflect-learning` | knowledge/ への知見反映（追加） |
