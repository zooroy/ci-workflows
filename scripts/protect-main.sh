#!/usr/bin/env bash
# 在「專案 repo」設定 main 的 branch protection 與 auto-merge
# 用法：./scripts/protect-main.sh OWNER/REPO
#
# 需求：
#   - 已登入 gh（gh auth login）
#   - public repo，或 private repo 搭配 GitHub Pro / Team（Free 方案的 private repo 不支援 branch protection）
set -euo pipefail

REPO="${1:?用法：$0 OWNER/REPO}"

echo "→ 設定 $REPO 的 main branch protection"
gh api -X PUT "repos/$REPO/branches/main/protection" --input - <<'JSON'
{
  "required_status_checks": {
    "strict": false,
    "contexts": ["ci / check", "ci / db", "ci / e2e", "ci / security"]
  },
  "enforce_admins": false,
  "required_pull_request_reviews": null,
  "restrictions": null,
  "allow_force_pushes": false,
  "allow_deletions": false
}
JSON

echo "→ 開啟 auto-merge、squash merge，合併後自動刪除分支"
gh repo edit "$REPO" \
  --enable-auto-merge \
  --enable-squash-merge \
  --delete-branch-on-merge

echo "✅ 完成。被跳過（skipped）的 job 會視為通過，所以沒有 db / e2e 的專案也不會卡住。"
