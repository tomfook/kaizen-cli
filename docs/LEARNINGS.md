# Project Learnings

プロジェクト固有の教訓・制約・落とし穴を記録する。
汎用パターンに昇格したら `knowledge/` に移動し、ここからは削除する。

---

### 新コマンド追加時の更新対象ドキュメント

CLAUDE.md と PROJECT_SUMMARY.md だけでなく、以下も更新が必要:
- `README.md` / `README.ja.md` — コマンド一覧
- `docs/CONCEPT.md` / `docs/CONCEPT.ja.md` — コマンド紹介セクション
- `docs/QUICKSTART.md` / `docs/QUICKSTART.ja.md` — Tips セクション

---

### 参考にした実装から機能を取り込むときのチェックポイント

参考にした実装から改善を持ち込む際に毎回繰り返し発生する判断:

- **除外**: 参考元に固有のドメイン情報、リポジトリ・ストレージの運用、業務種別固有テンプレート
- **保留**: このリポジトリで前提が揃っていない機能（中央集約された前提構造が必要なものは、まず対応するレジストリ構造を整備してから取り込む）
- **置換**: prefix（参考元の prefix → `kaizen-`）、`context/` → `knowledge/`、環境変数（共有リポジトリを指す参考元の変数 → `KAIZEN_KNOWLEDGE_DIR`）、skill参照、`git` コマンドの前提
- **レジストリ構造差分の補完**: 参考元は種別ごとのディレクトリに各プロジェクト固有ファイルが中央集約されているが、このリポジトリのレジストリは `projects/details/` のみ（PROJECT_SUMMARY コピー）で他の集約ツリーは持たない。中央集約を前提とする機能を取り込む際は、対応する集約ツリー（例: `projects/learnings/`）を新設し、`kaizen-update-docs` の Step 5 に sync サブステップを追加するパターンで補完する
- **bilingual 対応**: 参考元は JA 単一だがこのリポジトリはテンプレート/ドキュメントが EN/JA 両対応のため、grep パターンや出力は両言語を考慮する（例: `**最終更新**:` と `**Last updated**:` を両方検出する）

---

### framework/.claude/ に要素を追加したら dev リポジトリ自身の .claude/ を再同期する

kaizen-cli リポジトリは自身のコマンドをドッグフーディングするため、`.claude/` に `framework/.claude/` への symlink を持つ。`framework/.claude/{skills,commands,agents}/` に新規要素を追加しても、dev リポジトリの `.claude/` 配下の symlink は自動更新されない。古いまま放置すると `/kaizen-reflect-learning` 等のサブエージェント委譲が黙って劣化する（`.claude/agents/` 不在で reflector/verifier が見つからない等）。

- 新規 skill/command/agent 追加時は `.claude/` 配下に対応 symlink を手動追加する（または `/kaizen-init-project` を再実行）
- `.claude/` に新しいサブディレクトリ（例: `agents/`）を作る場合、`.gitignore` に `/.claude/<dir>/kaizen-*` を追加する。symlink は machine 固有の絶対パスを含むためコミットしてはならない
