#!/usr/bin/env bash
# 毎朝のログイン確認。Windowsタスクスケジューラから Git Bash で呼ばれる。
#
#   "C:\Program Files\Git\bin\bash.exe" -lc "/c/dev/AI-Jobs-Trend/scripts/auth_check.sh"
#
# WSL からも動く（scripts/env.sh が環境の違いを吸収する）。
#
# 2026-11-13〜27 に GitHub と Claude のログイン切れが金曜19時の本番で初めて
# 発覚し、公開が遅れた。切れた日のうちに Gmail で知らせ、金曜までに直せるようにする。
# 通知は Claude を経由しない notify.sh（Apps Script）なので、Claude が切れていても届く。
set -uo pipefail

# REPO / CLAUDE / NO_PLUGINS を環境に合わせて決める
. "$(dirname "${BASH_SOURCE[0]}")/env.sh"

cd "$REPO" || exit 1
mkdir -p logs
LOG="logs/auth-check.log"
problems=()

# --- 生存の合図 ---
# PC が止まっている・サインインしていない間は、このスクリプト自体が動かず通知も出せない
# （2026-12-05〜12 に1週間気づけなかった）。毎朝 Apps Script に合図を送り、26時間
# 途絶えたら Apps Script 側（checkHeartbeat）がメールを出す。ログイン確認の成否とは
# 関係なく送り、失敗しても本体は止めない。
CONF="$HOME/.config/ai-jobs-trend/mail_alert"
HB_URL=$(sed -n 's/^URL=//p' "$CONF" 2>/dev/null)
HB_TOKEN=$(sed -n 's/^TOKEN=//p' "$CONF" 2>/dev/null)
if [ -n "$HB_URL" ] && [ -n "$HB_TOKEN" ]; then
  hb=$(printf '%s' "$HB_TOKEN" | curl -sS -L --max-time 30 \
    --data-urlencode "token@-" --data-urlencode "kind=heartbeat" "$HB_URL" 2>&1)
  [ "$hb" = "ok" ] || echo "$(date -Is) 合図の送信に失敗: ${hb:0:200}" >>"$LOG"
else
  echo "$(date -Is) $CONF に URL と TOKEN が無いため、合図は送りませんでした" >>"$LOG"
fi

# --- GitHub: push の認証が通るか ---
# push は gh のログインではなく、このリポジトリ専用の fine-grained token で行う
# （gh のトークンが毎週のように失効したため、2026-12-04 に切り替えた）。
# トークンは $PAT に置き、.git/config のリポジトリ専用ヘルパーが読む。設定し直すとき:
#   git config --local --add credential.https://github.com.helper ""
#   git config --local --add credential.https://github.com.helper \
#     '!f() { test "$1" = get && echo username=x-access-token && printf "password=%s\n" "$(cat ~/.config/ai-jobs-trend/github_pat)"; }; f'
PAT="$HOME/.config/ai-jobs-trend/github_pat"
PAT_WARN_DAYS=14
RENEW="https://github.com/settings/personal-access-tokens で「AI-Jobs-Trend mini PC」を再生成（Regenerate）し、
  read -rs t && printf '%s' \"\$t\" > $PAT && unset t で保存し直してください。"

# 公開リポジトリは読むだけなら認証が要らないので、push --dry-run で書き込み側を確かめる。
if ! out=$(GIT_TERMINAL_PROMPT=0 timeout 60 git push --dry-run origin HEAD:refs/heads/main 2>&1); then
  problems+=("GitHub: push の認証が通りません（${out:0:200}）。
  $RENEW")
fi

# トークンの有効期限が近づいたら、切れる前に知らせる
exp=$(curl -sI --max-time 30 -H "Authorization: Bearer $(cat "$PAT" 2>/dev/null)" \
        https://api.github.com/repos/BanquetKuma/AI-Jobs-Trend \
      | sed -n 's/^github-authentication-token-expiration: *//Ip' | tr -d '\r')
if [ -n "$exp" ]; then
  days=$(( ($(date -d "$exp" +%s) - $(date +%s)) / 86400 ))
  if [ "$days" -le "$PAT_WARN_DAYS" ]; then
    problems+=("GitHub: push 用トークンの有効期限まで残り ${days} 日です（$(date -d "$exp" '+%Y-%m-%d %H:%M')）。
  $RENEW")
  fi
fi

# --- Claude: 実際に1回呼んで、ログインの更新まで通るか ---
if ! out=$(timeout 180 "$CLAUDE" -p "OK とだけ返してください" --settings "$NO_PLUGINS" --max-turns 1 </dev/null 2>&1) \
   || grep -qiE 'authenticat|oauth|/login|expired' <<<"$out"; then
  problems+=("Claude: 呼び出しに失敗しました（${out:0:200}）。
  ミニPCで claude を起動して /login してください。")
fi

if [ ${#problems[@]} -eq 0 ]; then
  echo "$(date -Is) ok" >>"$LOG"
  exit 0
fi

body=$(printf '%s\n\n' "${problems[@]}")
echo "$(date -Is) fail: ${body//$'\n'/ }" >>"$LOG"
"$REPO/scripts/notify.sh" "AI案件トレンド: ログインが切れています（金曜の更新前に直してください）" \
  "$body次の金曜19時の自動更新までに直せば、欠測は出ません。" >>"$LOG" 2>&1
exit 1
