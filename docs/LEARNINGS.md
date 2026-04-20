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
- **保留**: このリポジトリで前提が揃っていない機能（例: `learnings-auditor` は learnings 集約ツリーが未整備のため持ち込めない）
- **置換**: prefix（参考元の prefix → `kaizen-`）、`context/` → `knowledge/`、環境変数（共有リポジトリを指す参考元の変数 → `KAIZEN_KNOWLEDGE_DIR`）、skill参照、`git` コマンドの前提
- **bilingual 対応**: 参考元は JA 単一だがこのリポジトリはテンプレート/ドキュメントが EN/JA 両対応のため、grep パターンや出力は両言語を考慮する（例: `**最終更新**:` と `**Last updated**:` を両方検出する）
