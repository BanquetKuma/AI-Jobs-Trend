#!/usr/bin/env bash
# Windows のトースト通知と Gmail で知らせる。 notify.sh <タイトル> <本文>
#
# 週次更新の失敗を知らせるために使う。完了メールは claude -p 経由なので、
# 認証が切れると通知手段ごと死ぬ。Claude に頼らない経路を別に持っておく必要がある。
# Gmail へは Google Apps Script のウェブアプリ経由で送る。宛先と送信元は
# そのスクリプトの持ち主で、URL と合言葉はリポジトリ外の設定ファイルに置く。
# 通知に失敗しても本体の処理は止めない。
set -uo pipefail

TITLE="${1:-AI案件トレンド}"
BODY="${2:-}"

# PowerShell のシングルクォート文字列に入れるためのエスケープ
esc() { printf '%s' "$1" | sed "s/'/''/g"; }

powershell.exe -NoProfile -NonInteractive -Command "
\$ErrorActionPreference='Stop'
try {
  [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType=WindowsRuntime] | Out-Null
  [Windows.UI.Notifications.ToastNotification, Windows.UI.Notifications, ContentType=WindowsRuntime] | Out-Null
  [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType=WindowsRuntime] | Out-Null
  \$AppId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
  \$tpl = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02)
  \$texts = \$tpl.GetElementsByTagName('text')
  \$texts.Item(0).AppendChild(\$tpl.CreateTextNode('$(esc "$TITLE")')) | Out-Null
  \$texts.Item(1).AppendChild(\$tpl.CreateTextNode('$(esc "$BODY")')) | Out-Null
  \$toast = New-Object Windows.UI.Notifications.ToastNotification \$tpl
  [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier(\$AppId).Show(\$toast)
} catch {
  # トーストが出せない環境ではメッセージボックスに落とす
  msg.exe * /TIME:120 '$(esc "$TITLE"): $(esc "$BODY")'
}
" >/dev/null 2>&1 || true

# --- Gmail ---
CONF="$HOME/.config/ai-jobs-trend/mail_alert"
URL=$(sed -n 's/^URL=//p' "$CONF" 2>/dev/null)
TOKEN=$(sed -n 's/^TOKEN=//p' "$CONF" 2>/dev/null)
if [ -z "$URL" ] || [ -z "$TOKEN" ]; then
  echo "notify: $CONF に URL と TOKEN が無いため、メールは送りませんでした" >&2
  exit 0
fi
# 件名と本文はファイルから渡す。Windows の curl は引数の日本語を cp932 に変換して
# 送るため、引数に直接書くと文字化けする。ファイルの中身は UTF-8 のまま送られる。
# パスの変換に頼らないよう、一時ディレクトリに移動して相対パスで指定する。
TMPD=$(mktemp -d)
printf '%s' "$TITLE" > "$TMPD/subject"
printf '%s\n\n（%s %s）' "$BODY" "$(hostname)" "$(date '+%Y-%m-%d %H:%M')" > "$TMPD/body"
# 合言葉はコマンドラインに出さず標準入力から渡す
res=$(cd "$TMPD" && printf '%s' "$TOKEN" | curl -sS -L --max-time 30 \
  --data-urlencode "token@-" \
  --data-urlencode "subject@subject" \
  --data-urlencode "body@body" \
  "$URL" 2>&1)
rm -rf "$TMPD"
[ "$res" = "ok" ] || echo "notify: メール送信に失敗しました: ${res:0:200}" >&2
exit 0
