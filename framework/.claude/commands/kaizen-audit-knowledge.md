# Audit knowledge files

knowledge/ファイルの品質監査と、プロジェクト横断教訓の昇格候補レビューを実施する。

**実行内容**:
1. `kaizen-knowledge-auditor`: knowledge/ 内部の冗長性・SSOT 違反・鮮度を精査
2. `kaizen-learning-auditor`: `knowledge/projects/learnings/` を横断スキャンし、`knowledge/` への昇格候補を提案
3. 両レポートを提示し、承認された候補を反映

**使い方**:
```
/kaizen-audit-knowledge [directory | file.md] [--scope=knowledge|learnings|all]
```

- `directory` を指定すると、その配下のみを knowledge-auditor の対象とする（例: `/kaizen-audit-knowledge meta/`）。省略時は knowledge/ 全体
- `directory` の代わりに **ファイル 1 つ**（`.md`）を指定すると、**単一ファイル集中精査**になる（例: `/kaizen-audit-knowledge meta/GETTING_STARTED.md`）。機械チェックのサイズ警告などで、対象が 1 ファイルに特定できているときに使う。knowledge-auditor だけを、そのファイルを対象に起動する（learning-auditor は起動しない。`--scope` は読まない）。ユーザー承認（Step 4）と AUDIT_HISTORY への記録（Step 6）は、通常どおり行う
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
OUT="$(mktemp "${TMPDIR:-/tmp}/kaizen-check.XXXXXX")"
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-knowledge.sh" > "$OUT"
echo "exit=$? file=$OUT"
```

**出力はファイルに保存する**: メインは `file=` のパスを Read で読み、auditor にはそのパスを渡す（Step 2）。プロンプトに全文を貼り付けない — auditor の起動に失敗して呼び直す回に、もう一度貼ることになり、貼り直しのときに手で縮めると、再現できない入力になる。ファイルはプロジェクトの外（一時ディレクトリ）に置く。

**全体スキャン固定の理由**: 機械チェックは安価（数秒）で、部分監査時でも他ディレクトリの鮮度警告・行数乖離を発見できるため。「前回監査以降の変化」の 2 節は、全体スキャンのときだけ出る。

**終了コードと最終行**: 検出の有無は、終了コードではなく出力で読む。

| 終了コード | 最終行 | 対応 |
|---|---|---|
| `0` | `==== result: scanned` | すべての節を判定した。次へ進む |
| `2` | `==== result: incomplete (…)` | 判定できなかった節がある（`python3` が無くアンカーを検査していない、読めないファイルやディレクトリがある、コードフェンスを閉じ忘れたファイルがある、git が失敗した、など）。括弧の中を Step 3 のレポートの先頭に転記し、監査は続ける。**判定できなかった節の「none」を「問題なし」と読まない** |
| `1` | （出力なし） | 環境変数・引数の誤り。stderr の `Error:` を表示して終了する |

**出力の読み方**:

- **サイズ欄**: 行数（600 超 / 800 超）とバイト（60KB 超 / 100KB 超）の 2 軸で警告が出る。行数は書いた量、バイトは読む側の負荷の目安で、密度の高いファイルは行数が基準内でもバイトで超える。どちらか一方でも付いていれば、サイズの指摘として扱う
- **`INDEX >50KB`**: `INDEX.md` は 1 行を探すために全体が読まれるので、ほかのファイルより小さい目安で警告が出る。ファイルの分割ではなく、行を、参照先のディレクトリの `INDEX.md` へ移すか、短くする提案にする
- **`ledger >100KB`**: 監査ログ（`meta/AUDIT_HISTORY.md`）は追記だけで増えるので、分割ではなく、古いエントリを別ファイルへ切り出す提案にする（実施は Step 5 の「監査ログの切り出し」）
- **`archive`**（ヘッダの行）: `meta/archive/`（監査ログの隣）の下にある、凍結したファイルの数。切り出した古いエントリの置き場で、サイズ・鮮度・参照は判定されていない（判定しないと決めたもので、見落としではない）。`not counted` は 0 件ではない（数えられなかった）
- **`not listed`**（ヘッダの行）: ファイルの一覧を最後まで作れなかった（読めないディレクトリがある、`find` が失敗した）。続く行に理由が出る。この回は、**どの節も、一覧に載ったファイルだけの結果である**。何も見つからなかった節には、「none」の代わりに `not judged in full` と出る。読めない理由を解消して実行し直す
- **`- not judged: …`**: リンク先・参照先が、中を見られないディレクトリの下にあるかもしれない行。ファイルがあるかを確かめられていないので、壊れたリンクとして扱わない（リンクを直す候補にも、消す候補にもしない）。「References not judged」の行も同じ
- **`- not read: … below line N`**（「Broken relative links」と「Relative links resolving outside knowledge/」の節の中）: N 行目で開いたコードフェンスが閉じていないファイル。その下のリンクは、本物か引用かを区別できないので、判定していない（「Broken anchors / section references」の節も、その下を読んでいない）。閉じ忘れを直して実行し直す。`(kaizen-extract-section.sh exited …)` と出たファイルは、1 行も読めていない
- **Resolved to a heading stub**（「Broken anchors / section references」の節の中）: 壊れてはいないが、本文が別のファイルへ移り、見出しと移設先の 1 行だけが残った場所（見出しスタブ）に着地している参照。張り替えの漏れで、ほかのどの検査にも出ない。張り替える候補として auditor に渡し、Step 3 のレポートに載せる
- **Long lines**: 1 行が 3,000 バイトを超える行の一覧。情報であり、警告ではない（1 項目に句を積み増して、処方が行末に埋もれた行の候補。分けるかどうかは監査で決める）
- **freshness source**: 日付の出どころ。`knowledge/` が git の管理下なら最終コミットの日付で、ファイル末尾の更新日の行は読まない。管理外なら更新日の行から取る。`git cannot read the repository` と出たら、管理外ではなく、リポジトリを読めていない（理由は `git not read` の行）。直して実行し直す。コミットの日付は機械的な一括編集でも若返るので、精査の優先度の目安として読む（内容を見直した日ではない）
- **Changes since the last audit / Growth of files over 60KB**: 監査の外で行われたファイルの追加（`A`）・削除（`D`）・改名（`R`）と、大型ファイルの増分。起点は `meta/AUDIT_HISTORY.md` の、当日より前の最新エントリ。`not run (…)` は「変化なし」ではなく、起点が無い（初回の監査、git の管理外）か、起点を決められない、またはリポジトリを読めないので、判定していない。`a code fence opened at line N … is never closed` と出たら、監査ログの N 行目で開いたコードフェンスが閉じていない（その下のエントリが、本物か引用かを区別できない）。閉じ忘れを直して実行し直す。区画ごとに巡回して監査しているなら、対象の区画を前回監査した日を `--since YYYY-MM-DD` で渡す（構造変更の起点だけが動く）

**結果の振り分け**:
- 部分監査（ディレクトリ指定あり）と単一ファイル集中精査: auditor には同じファイルのパスを渡し、「対象の行だけを読む」と添える（抜粋を作り直さない。行のパスの読み方は Step 2）。対象外の警告は、メインが Step 3 の「対象外の警告」に載せる（「前回監査以降の変化」の 2 節も、対象外の行はここに分ける）
- 全体監査（`$ARGUMENTS` なし）: 全結果が auditor の対象になる

**フレームワークリンクの確認**: 同じ地点で、プロジェクトの `.claude/` のリンクが配布物に追随しているかも確認する（監査は委譲先のエージェント定義が読めて初めて成立する。宙吊りリンクはエラーなしで「発動しないだけ」になる）:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" check-links
```

- 終了コード `0`（`status=clean`）: 何も出力せず次へ（`foreign:` の行は、ユーザーが意図して複製・差し替えた項目なので差分として扱わない）
- 終了コード `1`（`status=drift`）: `missing:` / `dangling:` の行と `fix=` の行を、Step 3 のレポートの**先頭**に「フレームワークリンクの差分」としてそのまま転記する。`docs/PROJECT_SUMMARY.md` があるプロジェクトでは、`/kaizen-init-project` でも同じ同期ができること（質問なしで、リンクだけを同期する。実行できるのはユーザーだけ）を添える。自動では同期しない。この結果は auditor には渡さない（knowledge/ の内容とは無関係のため）
- **`dangling:` に `agents/kaizen-knowledge-auditor.md` または `agents/kaizen-learning-auditor.md` が含まれる場合**: その auditor は呼び出せない。該当する Step をスキップし、`fix=` の同期と新しいセッションでの再実行を案内する
- 終了コード `3`（`status=error`）: `error` の内容を 1 行で注記して次へ

### Step 1.6: 監査を待っている項目の洗い出し

カレントプロジェクトの `docs/NEXT_STEPS.md` を読み、再開条件・状態に監査を挙げている項目（「次回の監査」「next audit」、`/kaizen-audit-knowledge` など。書き方は項目ごとに違うので、語で絞らず、節を読んで判定する）（`## Deferred` と `## Open items` の両方）を列挙する。監査を待っている判断や計測は、監査の側から読みに行かないと、誰にも拾われない。

- 出た項目は、Step 3 のレポートの「監査を待っていた項目」に載せ、1 件ずつ「今回処理（何を測り、何を決めたか）／見送り（理由）」のどちらかに振り分ける。計測が要る項目は、監査と同じターンで測る
- 該当が無ければ「該当なし」と書く（`docs/NEXT_STEPS.md` が無いプロジェクトも同じ。欄を省かない — 省くと、読んで 0 件だったのか、読まなかったのかを区別できない）
- 今回処理して完了した項目の削除は、本コマンドでは行わない（`docs/NEXT_STEPS.md` に書くのは `/kaizen-update-docs`）。Step 6 のあとの報告で、同コマンドでの剪定を案内する

### Step 2: kaizen-knowledge-auditor 呼び出し

`--scope=learnings` 指定時はスキップ。

Agent ツールで `kaizen-knowledge-auditor` を呼び出し、監査レポートを取得する。

プロンプトには以下を含める:
- 「knowledge/ 配下のファイルを監査し、監査レポートを作成せよ」
- ディレクトリ指定がある場合: 「対象ディレクトリ: `knowledge/<directory>`」
- 単一ファイル集中精査の場合: 「対象ファイル: `knowledge/<file>`（この 1 ファイルだけを精査する）」
- knowledge/ の実体パス: `readlink -f knowledge` の結果
- Step 1.5 で保存した機械チェック結果のファイルの絶対パス: 「【機械チェック結果】`<パス>` を Read せよ」。部分監査・単一ファイルの回は「対象の行だけを読む」と添える。**この結果は確定事実として扱い、鮮度・行数とバイト・INDEX乖離・壊れリンク・壊れアンカー/セクション参照の再計算を行わない**旨を明示。最終行が `incomplete` の回は、判定できなかった節も伝える
- 機械チェックの行のパスの読み方: パスは `$KAIZEN_KNOWLEDGE_DIR` からの相対で出る。`knowledge/` の実体がその下のレジストリ（例: `default/`）なら、`knowledge/meta/X.md` の行は `default/meta/X.md` と書かれている。この接頭辞（`readlink -f knowledge` の結果から `$KAIZEN_KNOWLEDGE_DIR/` を除いたもの）を伝え、**ほかのレジストリの行は対象外**と添える（全体監査の回も同じ）

### Step 2.5: kaizen-learning-auditor 呼び出し

`--scope=knowledge` 指定時はスキップ。単一ファイル集中精査の回はスキップ（対象が 1 ファイルの回に、全プロジェクトの教訓の横断は行わない）。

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

**auditor の起動に失敗したとき**（API のエラーなど。Step 2・Step 2.5 共通）: 同じモデルでの再試行は 1 回まで。2 回目も失敗したら、Agent ツールの `model` でモデルを 1 段下げて起動し、Step 3 のレポートと AUDIT_HISTORY のエントリの両方に、実行したモデルを書く（判定の粒度が通常の回と違う前提で読めるようにする）。機械チェックの結果はファイルに残っているので、呼び直しでも同じ入力を渡せる。中断するより、モデルを下げて続けるほうがよい — 残っているのは内容の判定だけである。

### Step 3: 監査レポートの提示

**提示する前に、採否を左右する事実の主張を、実ファイルで照合する**。auditor の誤りは、そのまま採否の選択肢になり、ユーザーは誤った構図で選ぶことになる。照合するのは次の 4 つ:

| 主張 | 照合のしかた |
|---|---|
| **否定的な報告**（「〜にはもう記述が無い」「該当するファイルは無い」） | 指された場所を Read する。`knowledge/` 全体に無いという主張は `bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh" -- <語>...` で引く（0 件の読み方: `.claude/skills/kaizen-reflect-learning/CRITERIA.md § knowledge/ の検索方法`） |
| **矛盾の構図**（「A と B で値が違う」） | 両方の箇所を読む。指摘先に既に注記があれば、矛盾ではなく、注記済みの差である |
| **重複を集約する向き**（どちらが本文でどちらがポインタか） | 両方を読み、どちらが詳しいか・どちらが参照されているかを確かめる。向きを逆にすると、本文の側が消える |
| **件数・サイズ** | 機械チェックのファイル（Step 1.5）の値と突き合わせる。auditor が数え直した値を採らない |

- 照合で覆った主張は、該当の候補に、訂正後の内容と「auditor の報告は誤り」を併記して提示する（黙って直さない。候補ごと落とすこともしない）
- 照合していない主張を根拠にする候補には、「未照合」と添える
- AUDIT_HISTORY の過去のエントリで `[却下確定]` / `[Rejected]` が付いた昇格候補は、提示から外し、外した件数を 1 行で書く
- **過去のエントリは、切り出された分も含む**: `knowledge/meta/AUDIT_HISTORY.md` に `## アーカイブ`（`## Archives`）の節があれば、古いエントリは `meta/archive/` の下のファイルにある。`[却下確定]` と `[再提示]` の記録は、切り出したあとも有効である（アクティブ側だけを読むと、却下した候補がもう一度提示され、再提示の回数が数え直しになる）。その節がある台帳では、次を 1 回実行し、`knowledge/meta/archive/` のファイルに当たった行を読む。表示される行は途中で切れるので、`§` に出たエントリを `bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" <ファイル> '<見出し>'` で抽出して、候補の名前を確かめる（Step 6 の手順 6 で再提示の回数を数えるときも、同じ結果を使う）:

  ```bash
  bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh" '[却下確定]' '[Rejected]' '[再提示]' '[Re-present]'
  ```

そのうえで、両 auditor の返却を次の構成に統合して提示する。**返却の全文を転載しない** — 判断に効く要点と数値に統合する（全文とサマリーを並べると、同じ内容を二度読ませる）:

```markdown
## 監査レポート（knowledge/）

[kaizen-knowledge-auditor の返却の要点: 削減候補・SSOT 判定・統合提案・保護判定と、判断に効く数値。
 候補は 1 件 1 行（対象ファイルと節 / 提案 / 確信度 / 照合の結果）]

### 対象外の警告

[部分監査・単一ファイルの回だけ。機械チェックのうち、対象外のディレクトリの警告]

---

## 教訓横断レビュー（projects/learnings/）

[kaizen-learning-auditor の返却の要点。昇格候補は「候補名 / 出典プロジェクト / 反映先 / 確信度」を 1 件 1 行に。
 反映先が未決の候補と、再提示の回数（AUDIT_HISTORY の過去のエントリで、その候補に `[再提示]` が付いている回数）を落とさない]

---

### 監査を待っていた項目

[Step 1.6 の項目ごとに「今回処理（何を測り、何を決めたか）／見送り（理由）」を 1 行。0 件なら「該当なし」]
```

スキップした auditor のセクションは表示しない（「監査を待っていた項目」は、常に表示する）。次のものは、2 セクションより前に置く: Step 1.5 で検出したフレームワークリンクの差分、機械チェックの最終行が `incomplete` だった回の括弧の中、モデルを下げて実行した回の実行モデル。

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

承認された候補について、まず `kaizen-editing-knowledge` スキルを発動する（Skill ツール）。

Skill 発動後、承認された各候補の反映方法（削減・統合・新規セクション追加・既存セクションへの追記）に従って knowledge/ ファイルを編集する。

**承認された候補が、節の分割か、監査ログの切り出しのとき**は、手で切り貼りしない。同スキルの分冊（読む条件に当たる）の手順で、スクリプトを使う。どちらも既定は dry-run で、出力を読んでから `--apply` を足す:

| 候補 | 手順 | スクリプト |
|---|---|---|
| 節を別のファイルへ分ける | `.claude/skills/kaizen-editing-knowledge/DELETION_MOVE.md § 節を別ファイルへ移す（逐語移設）` | `framework/bin/kaizen-split-section.py`（逐語で移し、旧い位置に見出しスタブを残し、`--index` で INDEX の逆引きを張り替える） |
| 監査ログの古いエントリを切り出す | `.claude/skills/kaizen-editing-knowledge/DELETION_MOVE.md § 監査ログの切り出し（ローテーション）` | `framework/bin/kaizen-rotate-ledger.py`（`meta/archive/` へ逐語で切り出す。`trigger=not met` なら切らない） |

- どちらも、元のバイト列を復元できることを確かめてから書く（`verify=round trip ok`）。`status=applied` 以外の回は、書かれていないか、不完全である
- `python3` が無い環境では使えない。同じ節の末尾にある手作業の手順に従い、検算を自分で行ったことをユーザーに伝える

**`knowledge/` に新しい節かファイルを足したとき**（教訓の昇格を含む。上のスクリプトでの分割は、`--index` が逆引きを張り替えるので除く）は、`.claude/skills/kaizen-reflect-learning/SKILL.md § 逆引きの登録` を読み、そのとおりに `INDEX.md` に登録する（同じディレクトリに無ければ作る）。登録しない節は、逆引きから見つからない。

**ファイルの移動・改名・削除、見出しの統廃合を含む編集のあと**は、リンクとアンカーだけをもう一度検査する（数秒。壊れた参照はエラーを出さない）:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-knowledge.sh" --links-only
```

Step 1.5 の時点には無かった行が「Broken relative links」「Broken anchors / section references」に出ていれば、今回の編集で壊した参照である。直してから Step 6 へ進む。

### Step 6: AUDIT_HISTORY.md への記録

各 auditor の返却に含まれる「ログ用サマリー」ブロックを `knowledge/meta/AUDIT_HISTORY.md` に追記する。

1. `knowledge/meta/AUDIT_HISTORY.md` が存在しなければ、`framework/templates/{en,ja}/knowledge/meta/AUDIT_HISTORY.md` からコピーして作成する。言語は、次の順で決める（作るときだけ。既にある台帳の言語は変えない）: `knowledge/meta/DOCUMENTATION_GUIDELINES.md` に「精査の基準」の見出しがあれば `ja`、「Review Criteria」の見出しがあれば `en`。どちらも無ければ `knowledge/.lang` の値、そのファイルも無ければ `en`（設定と本文の言語が違うレジストリでは、本文の側に合わせる）
2. ログサマリーのブロックを、`## ログ`（`## Log`）の節の、既存のエントリより上に追記する（新しいものが上）。既存のエントリは、その節で最初の `### YYYY-MM-DD` の見出しから始まる（まだ 1 件も無ければ、節の中に置く）。台帳の冒頭の説明やコメントが別の位置を書いていても、この位置に置く（下の例外も含めて、位置はこの手順で決まる。auditor の申し送りと台帳の運用ルールが書くのは、例外でない場合の位置である）:
   - 上に `kaizen-knowledge-auditor` のログサマリーブロック（実行した場合）
   - その下に `kaizen-learning-auditor` のログサマリーブロック（実行した場合）
   - 両方実行した場合、**同日付・別エントリ**として、2 ブロックをひと続きで置く（target が異なるので衝突しない）
   - **例外は、既存のエントリが古い順に並んでいる台帳**（日付が 2 つ以上あり、下ほど新しい。末尾に足してきた台帳）だけである。並べ直さず、最後のエントリの下に、同じ順で足す。並びが混ざると、古いエントリの切り出し（`kaizen-rotate-ledger.py`）が `refused` になることがある
   - 英語の台帳に書くときは、サマリーのラベル（`**対象**` など）を、台帳の「Entry shape」にあるラベル（`**scope**` など）に直す。値は変えない
3. 日付行を今日に更新
4. 個別候補の採用/却下が Step 5 で確定したら、追記した各エントリに `- **実施結果**: ...`（英語の台帳では `- **outcome**: ...`）行を追加する。各候補を以下のタグで分類する:
   - `[採用]` / `[Adopted]`: 削減候補を反映した / 昇格候補を knowledge/ に追加した
   - `[保護]` / `[Protected]`: 削減対象から除外した / 昇格を見送った
   - `[補完]` / `[Supplemented]`: 削減ではなく追補で対応した
   - `[スコープ外]` / `[Out-of-scope]`: 今回の監査範囲外として持ち越した（追跡先を併記する。下の手順 5）
   - `[過剰]` / `[Overreach]`: 候補自体が過剰反映だったため却下した
   - `[再提示]` / `[Re-present]`: 採らなかった昇格候補を、次回の監査の再提示に委ねた（下の手順 6）
   - `[却下確定]` / `[Rejected]`: 再提示が続いた昇格候補を、今後は提示しないと決めた（下の手順 6）
5. **実施しないと決めた提案は、そのターンで追跡先を決める**。AUDIT_HISTORY にだけ残った提案は、次の監査まで誰も見ない。
   - 対象は、`[スコープ外]` とした提案と、単一ファイル集中精査に回すと決めたファイルである。auditor の申し送りに書かれた候補だけでなく、**メインが持ち越しを決めた提案**も含める（申し送りに現れないので、落ちやすい）
   - 1 件ずつ起票文を作る（背景: 何が基準を超えたか / やること / 終わりの条件 / 再開のきっかけ）。実施結果の行には、追跡先を併記する: `[スコープ外] 候補X（→ NEXT_STEPS: <起票文の件名>）`
   - **本コマンドは `docs/NEXT_STEPS.md` に書き込まない**（書くのは `/kaizen-update-docs`）。起票文を最後の報告に示し、続けて `/kaizen-update-docs` を実行して `## Open items`（先送りなら `## Deferred`）に足すよう案内する。項目の番号 `N<番号>` は同コマンドが採るので、起票文にも監査ログにも書かない（件名で指す）。再開のきっかけが次回の監査なら、そう書く（次回の Step 1.6 が拾う）
   - **直す先が、ほかのプロジェクトの教訓（そのプロジェクトの `docs/LEARNINGS.md`）のとき**は、起票文を作らず、監査ログに訂正依頼の行を書く。監査を実行したプロジェクトの `docs/NEXT_STEPS.md` も、追跡先にならない（直す側のプロジェクトのセッションは、それを読まない）。ミラー（`knowledge/projects/learnings/`）は直さない（次の同期で上書きされる）。今回の learning-auditor のエントリ（無い回は、今回のエントリ）に、1 件 1 行で足す。そのプロジェクトの次の `/kaizen-update-docs` が、id でこの行を探して読む:

     ```markdown
     - **訂正依頼**: → project `<project-id>` — 「<エントリの見出し>」: <直す内容>（根拠: <knowledge/ のファイルと節>）
     ```

     - `<project-id>` は、ミラーのファイル名（`{id}.md`）から写し、バッククォートで囲む。「→ project」からバッククォートまでが検索の鍵なので、形を変えない（英語の台帳では、ラベルだけを `**correction request**` にする）
     - 実施結果には `[スコープ外] 候補X（→ 訂正依頼）` と書く
     - 書く前に、同じ依頼が既にあるか（``bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh" --max-files 100 --max-lines 100 '→ project `<project-id>`'``）と、ミラーのエントリに `**訂正依頼は採らない**`（`**Correction request declined**`）の行があるかを確かめる。どちらかがあれば、書き足さない（前者は `（→ 訂正依頼: <前回の日付>）`、後者は `[保護]` とする）
     - 監査を実行したプロジェクト自身の教訓なら、この行は使わない（上の起票文にする）
     - 最後の報告に、依頼したプロジェクトの id を並べ、そのプロジェクトで `/kaizen-update-docs` を実行すると拾われることを伝える
   - **直す先が kaizen-cli の配布物（`kaizen-` で始まるスキル・コマンド・エージェント、そのスクリプトとテンプレート）のとき**も、起票文を作らず、`.claude/skills/kaizen-reflect-learning/DEFECT_REPORT.md` を読んで kaizen-cli に報告する（kaizen-cli 自身のプロジェクトで監査した回を除く）。実施結果には `[スコープ外] 候補X（→ kaizen-cli #<番号>）` と書く。作れなかった・断られたなら、番号の代わりにその旨を書く
   - 追跡しないと決めた提案は、`[過剰]` か `[保護]` である（`[スコープ外]` のまま追跡先を空にしない）
6. **採らなかった昇格候補**（learning-auditor の候補）は、次のどれにするかをその場で決める:
   - 起票する（上の手順 5 と同じ。反映先が決まらない・前提の確認が要る候補）
   - 次回の再提示に委ねる: `[再提示] 候補X` と書く（英語のファイルでは `[Re-present]`）。候補の名前を残す — auditor のログ用サマリーは件数だけなので、名前を書かなければ、何回目の提示かを次の監査が数えられない
   - **却下を確定する**: AUDIT_HISTORY の過去のエントリで `[再提示]` が 2 回付いている候補（今回が 3 回目以降）は、これも選択肢として示す。選ばれたら `[却下確定] 候補X（理由）` と書く。次回から、Step 3 が提示の前に外す
7. モデルを下げて実行した回は、エントリに `- **実行モデル**: <モデル>（<理由>）`（英語のファイルでは `- **model**: `）の行を足す

### Step 7: knowledge/ の自動コミット

1. **今回の監査で編集・作成・削除した knowledge/ 配下のファイル**（Step 5 で反映したファイルと、Step 6 の `knowledge/meta/AUDIT_HISTORY.md`）を列挙し、それだけをコミットする:
   ```bash
   bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-knowledge-commit.sh" \
     -m "kaizen audit: trim knowledge files and reflect cross-project learnings" \
     -- knowledge/meta/AUDIT_HISTORY.md knowledge/<編集したファイル> knowledge/<削除したファイル>
   ```
   ファイルだけを渡す（ディレクトリは拒否される）。削除・移動したファイルは、消えた側のパスも渡す。分割・切り出しをした回は、新しくできたファイル（分冊、`meta/archive/` の下のファイル）と、書き換えた・作った INDEX も渡す（節を足した回も同じ）。`git add -A` やパスを付けない `git commit` は使わない — 他セッションが編集途中のファイルまで自分のコミットに入る。
2. 出力の `[kaizen-knowledge-commit]` ブロックの `status` で分岐:

   | 終了コード | `status` | 対応 |
   |---|---|---|
   | `0` | `committed` | `message:` の件名と `committed:` のファイルが意図どおりか確認して報告 |
   | `0` | `nothing` / `skipped` | 変更なし、または git リポジトリでない。そのまま続行 |
   | `1` | `blocked` | 今回コミットする行に壊れた参照がある（コミットはされていない）。ブロックの後ろの `MISS` 行を直し、同じコマンドを再実行する |
   | `2` | `error` | git の失敗。`git:` / `failed:` の内容を警告として表示して続行 |
   | `3` | `error` | パス・引数の誤り。`error=` を読んで直し、再実行する |
3. `other:` の行（今回のコミットに含めなかった他の未コミット変更）があれば、**触らず**、あることをユーザーに伝える。`gate=` が `passed` 以外なら、その値を報告に含める。`unpushed=` の値（未 push のコミット。ほかのセッションのものも入る）は、報告に写す（`not counted` は 0 件ではない）

> 詳細: `.claude/skills/kaizen-editing-knowledge/FILE_OPERATIONS.md § knowledge/ のコミット`

---

## 禁止事項

| 禁止 | 理由 |
|------|------|
| ユーザー確認なしの編集実行 | 誤削除防止 |
| `$KAIZEN_CLI_DIR` 配下のファイル変更 | 配布元リポジトリを汚染 |
| kaizen-editing-knowledge Skill 発動前の編集 | チェックリスト未実施による情報損失 |
| auditor の主張を、照合せずに採否の選択肢にする | 誤った構図のまま、ユーザーが選ぶことになる |
| 追跡先の無い `[スコープ外]` | 次の監査まで、誰も見ない提案になる |

---

## 関連コマンド

| コマンド | 目的 |
|---------|------|
| `/kaizen-suggest-next` | 次のステップの提案 |
| `/kaizen-update-docs` | プロジェクトドキュメントの更新 |
| `/kaizen-reflect-learning` | knowledge/ への知見反映（追加） |
