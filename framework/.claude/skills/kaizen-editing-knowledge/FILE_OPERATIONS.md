# ファイル操作ガイド

kaizen-editing-knowledge の分冊。シンボリックリンク環境でのknowledge/ファイル操作と、Edit・スクリプトでの書き込みの詳細（読む条件の表は [SKILL.md](SKILL.md) の冒頭）。

---

## Edit の `old_string` は打ち直さずコピーする

`old_string` を目で見て打ち直すと、区切り文字（`・` / `。` / `、`）、ダッシュ（`—` / `-`）、括弧の全角・半角、末尾の空白、強調記号 `**` の位置を取り違え、`String to replace not found` で拒否される。エラーは「見つからない」としか言わず、どの文字が違うかは示さない。

- **Read や検索の出力から、そのままコピーする**。自分が同じセッションで書いた文面も同じ（記憶からの引用は、打ち直しである）
- 同じターンで自分が加えた変更（強調の付与、語の差し替え）を織り込む。編集する前の姿で組まない
- **2 回失敗したら、記憶で組み直さず、該当の範囲を Read し直す**。それでも一致しなければ、近くの別の行（見出し行、隣の箇条書き）を `old_string` に取り、前後の文脈ごと置換する
- 短い定型の行（`### 手順` など）は、正確にコピーしても複数に一致して拒否される。前後の行を含めて一意にする
- `old_string` を行の途中で終えない。長い 1 行の前半だけに一致させると、後半が置換範囲の外に残る（エラーは出ない）
- **`new_string` の側には歯止めが無い**: 文脈として含めた行の空白や記号を落としても、見出しを別の見出しに書き間違えても、表のヘッダ行が 2 本になっても、Edit は成功する。変更しない行を `new_string` に含めるのは最小限にし、書き込み後に節を読み返す（`SKILL.md` の「編集後チェック」）
- 長い行を消すだけなら、Edit に長い `old_string` を写すより、行の範囲で消すほうが取り違えが少ない。消す前に範囲を表示して確かめ、消したあとで `git diff` を読む

→ なぜ: RATIONALE.md §8

### Edit がファイルの状態について何か返したら

Edit が、ファイルを読んでいない・読んだあとで変わっている、という趣旨のメッセージを返したら（拒否でも、成功に添えられた注記でも）、理由を探すより先に、**Read ツールで読み直してからやり直す**。確かめてあるのは次の 1 つで、ほかの形は Claude Code の版によって違う:

- Bash で追記した直後の Edit は成功し、「the file had been modified on disk since you last read it」という注記が付いた。適用は成功しているが、その Edit は、追記の前の内容をもとに組まれている。前後の内容に依存する編集は、読み直してから行う

### Bash・スクリプトで書いたあとの Edit

`sed -i` やスクリプトで書き換えたファイルは、手元にある内容（最後に Read した時点）と違っている。続けて同じファイルを Edit するなら、**先に Read し直す**。複数の Edit を並べて発行する前にも、書き換えが済んでいることを確かめる。

スクリプトで複数の箇所を置換するとき:

- 置換する文字列は、スクリプトに書く場合も、実ファイルからコピーする
- **すべての置換に、件数の検査を付ける**（`assert s.count(old) == 1` など）。一部にだけ付けると、付け忘れた 1 件の不一致が黙って通る
- 置換はメモリ上でまとめて行い、ファイルへの書き込みはスクリプトの最後に 1 回だけ置く（途中の検査で止まったとき、半分だけ書き換わった状態が残らない）。複数のファイルを回すなら、全部を読んで全部の検査を通してから、まとめて書く
- 書き込みのあとで `git diff` を読む（スクリプトが出した「完了」の表示は、書き込まれた証拠ではない）

→ なぜ: RATIONALE.md §2

---

## シンボリックリンク環境でのgit操作

knowledge/は`$KAIZEN_KNOWLEDGE_DIR`へのシンボリックリンク。

### ファイルの削除・移動

knowledge/ のファイルを削除・移動したら、**消えた側のパスも**コミットスクリプトに渡す（渡さないと、削除がコミットに入らず作業ツリーにだけ残る）:

```bash
rm knowledge/some-topic/OLD.md
mv knowledge/some-topic/A.md knowledge/some-topic/B.md
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-knowledge-commit.sh" \
  -m "kaizen: remove OLD, rename A to B" \
  -- knowledge/some-topic/OLD.md knowledge/some-topic/A.md knowledge/some-topic/B.md
```

`git rm` / `git mv` で削除・移動してもよい。ただし、リンク元のプロジェクトからは失敗する（`knowledge/` は別リポジトリへの symlink）ので、実体ディレクトリを `-C` で指定する:

```bash
# NG: リンク元プロジェクトでは失敗する（fatal: ... is beyond a symbolic link）
git rm knowledge/some-topic/SOME_FILE.md

# OK: knowledge/ の実体ディレクトリで実行する（パスは knowledge/ からの相対）
git -C knowledge rm some-topic/SOME_FILE.md
```

`git rm` / `git mv` はその場でステージする。ステージしたまま放置すると、次に誰かがパスなしの `git commit` を打ったときに巻き込まれる。続けてコミットスクリプトに同じパスを渡して確定する。

### knowledge/ のコミット

knowledge/ は全プロジェクト・全セッションが共有する。コミットは、**自分が編集・作成・削除したファイルだけ**を明示して行う。knowledge/ を書き換えるコマンド（`/kaizen-reflect-learning`・`/kaizen-update-docs`・`/kaizen-audit-knowledge`・`/kaizen-unregister-project`・`/kaizen-init-project`）は、下のスクリプトで自動コミットする（knowledge/ が git リポジトリの場合）。手動でコミットするときも同じスクリプトを使う:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-knowledge-commit.sh" \
  -m "kaizen: <変更の要約（1行、英語）>" \
  -- knowledge/some-topic/EDITED.md knowledge/some-topic/REMOVED.md
```

- パスは、プロジェクトから見た `knowledge/...` のまま渡せる（symlink の解決はスクリプトが行う）。プロジェクトルート以外から実行するときは `--knowledge <knowledge/ の実体パス>` を付ける
- **ファイルだけを渡す**。ディレクトリは拒否される（配下にある他セッションの変更まで入るため）
- 削除・移動したファイルは、消えた側のパスも渡す（`rm` でも `git rm` / `git mv` 済みでもよい）。存在せず git も知らないパスは `skipped:` に出て、残りのパスはそのままコミットされる
- knowledge/ の外のパス（プロジェクトの `docs/` など）が 1 つでも混じると、何もステージせずに終了する（終了コード `3`）

**使わないもの**:

| 使わない | 理由 |
|---|---|
| `git add -A` / `git add .`（knowledge/ のリポジトリで） | 他セッションが編集途中のファイルまでステージし、自分のコミットとして確定する。コミットメッセージに現れない変更が履歴に入る |
| パスを付けない `git commit` | index 全体を確定する。他セッションがステージした変更も入る |

**出力の読み方**（`[kaizen-knowledge-commit]` ブロック）:

| 終了コード | `status` | 意味と対応 |
|---|---|---|
| `0` | `committed` | コミットした。`message:` の 1 行目が意図した件名か、`committed:` が渡したファイルだけかを確認する |
| `0` | `nothing` | 渡したパスに変更が無い。何もしていない |
| `0` | `skipped` | knowledge/ が git リポジトリでない（`reason=`）。何もしていない |
| `1` | `blocked` | 参照ゲートが、今回コミットする行に壊れた参照を見つけた。コミットしていない。ブロックの後ろの `MISS` 行を直して、同じコマンドを再実行する |
| `2` | `error` | git の失敗（`git:` / `failed:` の行）。knowledge/ のファイル自体は変わっていない。警告として伝え、作業は続行する |
| `3` | `error` | パス・引数の誤り（`error=`）。何もステージしていない。直して再実行する |

- `other:` の行は、今回のコミットに含めなかった他の未コミット変更（他セッションが作業中のファイルを含む）。**触らない**。あることだけをユーザーに伝える
- `gate=` は参照ゲートの結果。`passed` 以外（`skipped (python3 not found)`・`incomplete`・`not run` など）は、検査が走らなかったか完了しなかったことを表す。報告にそのまま書く

**参照ゲート**: コミットの前に、**今回コミットする行だけ**を照合する（リンク先のファイル、リンクのアンカー、「ファイル名 § 見出し」形式の参照が指す見出し）。

- 判定するのは追加・変更した行だけなので、以前からある壊れた参照ではブロックされない
- `projects/` 配下（レジストリのミラー）は対象外。python3 が無い環境では照合を飛ばし、`gate=skipped` と出す
- 意図して書いた参照（壊れた参照の例示など）でブロックされたら、ユーザーに確認したうえで `--allow-broken-refs` を付けて再実行する
- 見出しの改名や節の削除で**他のファイルからの参照が切れる**ケースは、このゲートでは検出できない。削除・移動の前に行う参照確認（`.claude/skills/kaizen-editing-knowledge/DELETION_MOVE.md § 参照確認（必須）`）と `/kaizen-audit-knowledge` の機械チェックで拾う

---

## ファイルサイズ管理

> 詳細: `knowledge/meta/DOCUMENTATION_GUIDELINES.md`

**基準**:
- 最大800行、600行超で精査検討
- バイトは別の軸: 60KB 超で注意、100KB が上限（密度の高いファイルは、行数より先にバイトで超える）

**精査の優先順位**:
1. **第1優先**: 情報の精査（重複削除、簡潔化）
2. **第2優先**: ファイル分割（精査後も600行超の場合のみ）

**行数とサイズの確認**（一覧の `lines`・`size` の列。警告もここに出る）:
```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-knowledge.sh"
```

---

## バックアップ配置

knowledge/内にバックアップを作成すると全プロジェクトに影響。

```bash
# 正しい配置（プロジェクトローカル）
mkdir -p backups/$(date +%Y-%m-%d)
cp knowledge/file.md backups/$(date +%Y-%m-%d)/file.md.backup
```
