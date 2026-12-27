# 配布物の不備の報告

kaizen-reflect-learning の分冊。直す先が、いまのプロジェクトの中ではなく、kaizen-cli の配布物にある件を報告する手順（読む条件の表は `.claude/skills/kaizen-reflect-learning/SKILL.md § 要熟考の行き先`）。`/kaizen-update-docs` と `/kaizen-audit-knowledge` も、ここを読む。

配布物は、プロジェクトの側から書き換えない。直せるのは kaizen-cli のリポジトリだけなので、報告は、そのリポジトリの issue にする。いまのプロジェクトの `docs/NEXT_STEPS.md` には足さない: 直す側は読まず、そのプロジェクトの読み手には関係が無い。

---

## 対象

- **配布物**: `kaizen-` で始まるスキル・コマンド・エージェント（プロジェクト独自のものを除く）、`$KAIZEN_CLI_DIR/framework/` の下のスクリプトとテンプレート
- **対象になる件**: 手順の不備、スクリプトの不具合、配布物を変える提案。配布物の手順は妥当だったのに従わなかった件も入る（止める手段を足せるのは、配布物の側だけである）
- **対象にならない件**: プロジェクト独自のスキル・コマンドの不備。`knowledge/` の記述の誤り。環境の設定の誤り

**いまのプロジェクトが kaizen-cli 自身なら、この手順を使わない**。直す先が手元にあるので、ふつうの残件と同じに、`/kaizen-update-docs` で `docs/NEXT_STEPS.md` に起票する。プロジェクトルートで確かめる:

```bash
[ -f framework/.claude/skills/kaizen-reflect-learning/SKILL.md ] && echo "self=yes" || echo "self=no"
```

---

## 手順

1 から順に行う。3 の承認までは、外に何も送らない。

### 1. 既に報告・判断されていないかを探す

報告を書く前に、2 か所を探す。語は、症状の文ではなく、手順やスクリプトの名前、節の名前から 2〜3 個選ぶ。

**手元の kaizen-cli**（今の本文、見送った記録、残件）:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh" --also "$KAIZEN_CLI_DIR/docs" -- '<語>' '<語>'
git -C "$KAIZEN_CLI_DIR" log -1 --date=short --format='version=%h %ad'
```

`docs/NEXT_STEPS.md`・`docs/decisions/`・`docs/DESIGN_PRINCIPLES.md` に当たった節を読む。0 件の読み方は `.claude/skills/kaizen-reflect-learning/CRITERIA.md § knowledge/ の検索方法`。

**issue**（閉じたものを含む。語は 1 つずつ渡す）:

```bash
R=$(cd "$KAIZEN_CLI_DIR" && gh repo view --json nameWithOwner,hasIssuesEnabled \
      --jq 'if .hasIssuesEnabled then .nameWithOwner else error("issues are disabled") end') &&
  echo "repo=$R" &&
  gh api -X GET search/issues -f q="repo:$R is:issue "'<語>' -f per_page=100 \
    --jq '"total=\(.total_count) rows=\(.items|length) incomplete=\(.incomplete_results)", (.items[]|"#\(.number) \(.state) \(.state_reason // "-") \((.closed_at // "-")[0:10]) \(.title)")'
```

- `total=` の行が出なければ、検索できていない（0 件ではない）。`gh` が無い・認証されていない、リポジトリが見えない、issue が無効、のどれかなら、下の「issue を作れないとき」へ進む
- `rows=` が `total=` より少ない回と、`incomplete=true` の回は、一部しか見ていない。語を絞って引き直す
- `repo=` が、使っている kaizen-cli の配布元でない（自分の fork など）なら、宛先をユーザーに確かめる

題名が近いものは、本文とコメントを読む（`gh issue view <番号> -R <repo= の値> --json state,body,comments`）。読んだ結果で分ける:

| 見つかったもの | 行うこと |
|---|---|
| 同じ不備の、開いている issue | 新しく作らない。今回の観測を、その issue へのコメントにする（足す事実が無ければ、番号を伝えて終わる） |
| 同じ不備の、`completed` で閉じた issue | 閉じた日付と、手元の `version=` の日付を比べる。手元が古ければ、報告せずに kaizen-cli の更新を案内する。手元のほうが新しければ、再発として新しく作り、番号を挙げる。同じ日なら、手元の本文に修正が入っているかを読んで決める |
| 採らないと決めた記録（`not_planned` の issue、`docs/decisions/`、`docs/NEXT_STEPS.md` の `## Deferred`） | 理由を読む。覆す事実が無ければ、報告しない（記録の場所をユーザーに伝える）。あれば、その記録を挙げて新しく作る |
| `duplicate` で閉じた issue | 重複先の issue で判断する |
| `docs/NEXT_STEPS.md` の `## Open items` に、同じ件 | kaizen-cli の側は知っている。足す事実があるときだけ、項目の件名を挙げて新しく作る |
| 無い | 新しく作る |

### 2. 報告を書く

書く場所を、プロジェクトの外に作る（表示された場所を、下のコマンドの `<置き場>` に入れる）:

```bash
D=$(mktemp -d "${TMPDIR:-/tmp}/kaizen-report.XXXXXX") && echo "dir=$D"
```

題名を `<置き場>/title`（1 行）に、本文を `<置き場>/body.md` に書く。コメントなら、本文だけでよい。

本文に書くこと:

- **何が起きたか**: 日付、モデル（分からなければ「モデル不明」）、手元の `version=` の値、症状。再現したか、推定かを書き分ける
- **どの記述か**: 配布物のファイル（`framework/` からのパス）と節
- **直し方の案**（あれば）と、**実装の前に確かめること**
- **検索したこと**: 使った語と、見つかった近い issue・記録

**使う側の情報は、既定では書かない**。issue は、リポジトリが公開なら誰でも読め、いま非公開でも、あとで公開されうる。

- 書かない: プロジェクト名、リポジトリ名、会社・顧客・個人の名前、メールアドレス、絶対パス、コミットのハッシュ（手元の kaizen-cli の `version=` は除く）、プロジェクトのコードやデータの抜粋、`knowledge/` と auto memory の本文
- 「あるプロジェクトで」のように言い換え、症状は、使い捨てのディレクトリで再現できる形にする
- 名前やコミットが無いと伝わらないなら、3 で、それを書くことを名指しして確かめる

書いたら、書かないと決めた語を機械で探す。`<本文にある語>` は、検索が働いていることを確かめるための語である。プロジェクトルートで実行する:

```bash
grep -niF -e '<本文にある語>' -e "$HOME" -e "$(basename "$PWD")" -e '<ほかに書かない名前>' '<置き場>/title' '<置き場>/body.md'
```

`<本文にある語>` の行だけが出れば、残っていない。その行も出なければ、探せていない（0 件とは読まない）。

### 3. 承認を得る

宛先（`repo=` の値）、題名、本文の**全文**を見せ、作ってよいかを、1 件ずつ選べる形で聞く。コメントなら、宛先の issue の番号と題名も見せる。

- `knowledge/` への反映や、`/kaizen-update-docs` の提案への承認は、報告を含まない。まとめて聞く回も、別の項目にする
- 承認のあとで本文を変えたら、もう一度見せる
- ユーザーに確認できないセッションでは、作らない。下の「issue を作れないとき」と同じに、報告の文面を示して終わる

### 4. 作る

```bash
gh issue create -R '<repo= の値>' --title "$(cat '<置き場>/title')" --body-file '<置き場>/body.md'
```

既にある issue に足すときは、次を使う:

```bash
gh issue comment '<番号>' -R '<repo= の値>' --body-file '<置き場>/body.md'
```

成功すると、URL が出る。最後の報告に、その URL を書く。失敗したら、同じコマンドを繰り返す前に、作られていないことを確かめる（`gh issue list -R '<repo= の値>' --limit 5`）。

ユーザーが断った件は、どこにも残さない。残っていないことを、最後の報告に書く。

---

## issue を作れないとき

`gh` が無い・認証されていない、リポジトリが見えない、issue が無効、作成が拒否された、のどれかなら、2 の題名と本文をそのまま会話に示し、次を伝える:

- issue を作れなかったことと、その理由（出たエラー）
- 重複を探せていないなら、そのこと
- 文面は会話にしか残っていないこと。送るなら、GitHub の画面で kaizen-cli の issue を作るか、kaizen-cli を管理している人に渡す

`docs/NEXT_STEPS.md` には足さない（残すように、ユーザーが頼んだときを除く）。
