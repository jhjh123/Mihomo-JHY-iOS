#!/bin/bash
# 一条龙：建仓库 → 推代码 → 触发 Actions → 等编译 → 下载 ipa
#
# 用法（token 只从环境变量或 ~/.gh_token 读，不放命令行参数，避免进 shell 历史）：
#   export GITHUB_TOKEN=ghp_xxx
#   bash scripts/github-publish.sh                 # 默认私有仓库 Mihomo-JHY-iOS
#   bash scripts/github-publish.sh --public        # 建成公开
#   bash scripts/github-publish.sh --repo 别的名字
#
# 需要 token 的权限：classic 勾 repo + workflow；fine-grained 勾 Contents/Actions/Workflows 的 Read and write
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

API="https://api.github.com"
REPO="Mihomo-JHY-iOS"
VISIBLE="private"
BRANCH="main"

while [ $# -gt 0 ]; do
  case "$1" in
    --public) VISIBLE="public" ;;
    --repo)   REPO="${2:?--repo 后面要跟仓库名}"; shift ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
  shift
done

# ---------- 1. 取 token ----------
TOKEN="${GITHUB_TOKEN:-}"
if [ -z "$TOKEN" ] && [ -f "$HOME/.gh_token" ]; then
  TOKEN="$(tr -d '\r\n' < "$HOME/.gh_token")"
fi
if [ -z "$TOKEN" ]; then
  cat >&2 <<'EOF'
没有 token。先设置再跑：
  export GITHUB_TOKEN=ghp_xxxxxxxx
  # 或者：printf '%s' 'ghp_xxxxxxxx' > ~/.gh_token && chmod 600 ~/.gh_token
EOF
  exit 1
fi

api() {  # api <方法> <路径> [body]
  local method="$1" path="$2" body="${3:-}"
  if [ -n "$body" ]; then
    curl -sS -X "$method" -H "Authorization: Bearer $TOKEN" \
      -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28" \
      -d "$body" "$API$path"
  else
    curl -sS -X "$method" -H "Authorization: Bearer $TOKEN" \
      -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28" \
      "$API$path"
  fi
}

# ---------- 2. 确认身份 ----------
LOGIN="$(api GET /user | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d.get("login",""))')"
if [ -z "$LOGIN" ]; then
  echo "token 无效或没有权限（/user 没返回 login）" >&2
  exit 1
fi
echo "登录身份：$LOGIN"

# ---------- 3. 建仓库（已存在就跳过） ----------
CODE="$(api GET "/repos/$LOGIN/$REPO" | python3 -c 'import sys,json; d=json.load(sys.stdin); print("EXIST" if "full_name" in d else "NONE")')"
if [ "$CODE" = "EXIST" ]; then
  echo "仓库已存在：$LOGIN/$REPO"
else
  echo "创建 $VISIBLE 仓库 $LOGIN/$REPO"
  api POST /user/repos "{\"name\":\"$REPO\",\"private\":$([ "$VISIBLE" = "private" ] && echo true || echo false),\"auto_init\":false}" \
    | python3 -c 'import sys,json; d=json.load(sys.stdin); print("已创建：" + d.get("full_name", d.get("message","?")))'
fi

# ---------- 4. 初始化并推送 ----------
if [ ! -d .git ]; then
  git init -q
  git checkout -q -b "$BRANCH" 2>/dev/null || git branch -qM "$BRANCH"
fi
git add -A
git -c user.name="${GIT_AUTHOR_NAME:-MihomoJHY}" -c user.email="${GIT_AUTHOR_EMAIL:-mihomo@local}" \
  commit -q -m "iOS 工程骨架：巨魔路线 + Actions 出 ipa" 2>/dev/null || echo "没有新改动，跳过 commit"

# token 通过一次性的 http.extraheader 传入，不写入 .git/config
B64="$(printf 'x-access-token:%s' "$TOKEN" | base64 | tr -d '\n')"
git -c http.extraheader="AUTHORIZATION: basic $B64" push -q -u "https://github.com/$LOGIN/$REPO.git" "$BRANCH" --force
echo "已推送：https://github.com/$LOGIN/$REPO"

# ---------- 5. 触发 workflow ----------
sleep 3
api POST "/repos/$LOGIN/$REPO/actions/workflows/build-troll-ipa.yml/dispatches" \
  "{\"ref\":\"$BRANCH\"}" >/dev/null || { echo "触发失败（token 可能缺 workflow 权限）" >&2; exit 1; }
echo "已触发 build-troll-ipa，开始等编译（一般 3-6 分钟）"

# ---------- 6. 等结果 ----------
RUN_ID=""
for i in $(seq 1 40); do
  sleep 15
  RUN_ID="$(api GET "/repos/$LOGIN/$REPO/actions/runs?per_page=1" \
    | python3 -c 'import sys,json; r=json.load(sys.stdin).get("workflow_runs",[]); print(r[0]["id"] if r else "")')"
  [ -z "$RUN_ID" ] && { echo "还没排上队…"; continue; }
  STATUS="$(api GET "/repos/$LOGIN/$REPO/actions/runs/$RUN_ID" \
    | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d.get("status","")+"/"+str(d.get("conclusion","")))')"
  echo "第 $i 次查询：$STATUS"
  case "$STATUS" in
    completed/success) break ;;
    completed/*) echo "构建失败，下面是失败步骤的日志片段：" >&2
                 api GET "/repos/$LOGIN/$REPO/actions/runs/$RUN_ID/jobs" \
                   | python3 -c 'import sys,json
for j in json.load(sys.stdin).get("jobs",[]):
    print("job:", j["name"], j["conclusion"])
    for s in j.get("steps",[]):
        print("   ", s["conclusion"], s["name"])' >&2
                 exit 1 ;;
  esac
done

# ---------- 7. 下载 ipa ----------
URL="$(api GET "/repos/$LOGIN/$REPO/actions/artifacts?per_page=10" \
  | python3 -c 'import sys,json
a=[x for x in json.load(sys.stdin).get("artifacts",[]) if x["name"]=="Mihomo-JH.Y-troll-ipa"]
print(a[0]["archive_download_url"] if a else "")')"
if [ -z "$URL" ]; then
  echo "没找到 artifact，去网页看看：https://github.com/$LOGIN/$REPO/actions" >&2
  exit 1
fi
rm -rf /tmp/gh-art && mkdir -p /tmp/gh-art
curl -sSL -H "Authorization: Bearer $TOKEN" -o /tmp/gh-art/artifact.zip "$URL"
unzip -o -q /tmp/gh-art/artifact.zip -d /tmp/gh-art
IPA="$(find /tmp/gh-art -name '*.ipa' | head -1)"
if [ -z "$IPA" ]; then
  echo "artifact 里没有 ipa" >&2
  exit 1
fi
cp "$IPA" "$ROOT/Mihomo-JH.Y-troll.ipa"
echo "拿到 ipa：$ROOT/Mihomo-JH.Y-troll.ipa"
ls -lh "$ROOT/Mihomo-JH.Y-troll.ipa"
shasum -a 256 "$ROOT/Mihomo-JH.Y-troll.ipa" 2>/dev/null || sha256sum "$ROOT/Mihomo-JH.Y-troll.ipa"
