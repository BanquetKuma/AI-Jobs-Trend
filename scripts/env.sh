# 実行環境の違い（Windows の Git Bash / WSL）を吸収する。各スクリプトが source する。
#
# 2026-12 に自動実行を WSL から Windows へ移した。切り戻せるよう、どちらから
# 呼ばれても動く形にしてある。パスや実行ファイル名をスクリプトに直接書かないこと。

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CREDS="$HOME/.claude/.credentials.json"

# 無人実行では superpowers プラグインを切る。起動時フックが手順を差し込み、
# 計画や確認を挟んでスキルの動きが変わるのを防ぐ（対話セッションでは有効のまま）。
NO_PLUGINS='{"enabledPlugins":{"superpowers@claude-plugins-official":false}}'

case "$(uname -s)" in
  MINGW*|MSYS*)
    # Windows の python3 は Microsoft Store のスタブを指すことがあるので python を使う。
    PY=python
    # パイプ越しの出力が cp932 になり、日本語が化けるのを防ぐ。
    export PYTHONUTF8=1
    ;;
  *)
    PY=python3
    ;;
esac

# WSL はタスクスケジューラから非ログインシェルで呼ばれ、~/.local/bin が PATH に無い。
if [ -x "$HOME/.local/bin/claude" ]; then
  CLAUDE="$HOME/.local/bin/claude"
else
  CLAUDE="$(command -v claude 2>/dev/null || echo claude)"
fi
