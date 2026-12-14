#!/bin/bash
set -euo pipefail

fail() {
    echo "发布停止。$*" >&2
    exit 1
}

[[ $# == 2 ]] || fail "用法为 ./Scripts/publish.sh 插件名 主版本.次版本.修订号"
plugin=$1
version=$2
[[ $plugin =~ ^[a-zA-Z][a-zA-Z0-9_]*$ ]] || fail "插件名无效。"
number='(0|[1-9][0-9]*)'
[[ $version =~ ^$number\.$number\.$number$ ]] || fail "版本号格式应为 1.0.0，不带 v 前缀。"

cd "$(dirname "$0")/.."
directory="Plugins/$plugin"
[[ -f "$directory/Package.swift" ]] || fail "未找到 $directory/Package.swift。"
changes=$(git status --porcelain --untracked-files=all -- "$directory")
[[ -z $changes ]] || fail "$directory 存在未提交的修改，请先提交该插件的改动。"
tree=$(git rev-parse --verify "HEAD:$directory")
command -v gh >/dev/null || fail "请安装 GitHub CLI 并执行 gh auth login。"
command -v xcodebuild >/dev/null || fail "请安装 Xcode 并选择开发者工具。"

export GH_HOST=github.com
repository="FallPine-iOS/$plugin-SPM"
url="https://github.com/$repository.git"
work=$(mktemp -d "${TMPDIR:-/tmp}/qs-publish.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
release="$work/release"
source_dir="$work/$plugin"

# 仅对明确的 404 创建仓库，认证失败或网络中断直接停止。
create=false
if gh api --include "repos/$repository" --jq '.full_name' > "$work/repository" 2>"$work/api-error"; then
    [[ $(tail -n 1 "$work/repository") == "$repository" ]] || fail "远程仓库名称不匹配，请检查 ${repository}。"
    git clone --quiet --no-checkout "$url" "$release"
    versions=$(git -C "$release" tag --list | sed -En 's/^v?([0-9]+\.[0-9]+\.[0-9]+)$/\1/p' | sort -V)
    if grep -Fxq "$version" <<< "$versions"; then
        latest=$(tail -n 1 <<< "$versions")
        patch=${latest##*.}
        fail "版本 $version 已存在。最新版本为 ${latest}，建议使用 ${latest%.*}.$((10#$patch + 1))。"
    fi
elif grep -Eq '^HTTP/[^ ]+ 404([[:space:]]|$)' "$work/repository"; then
    create=true
else
    cat "$work/api-error" >&2
    fail "无法查询仓库，请检查 GitHub 登录、网络和访问权限。"
fi

# 固定已提交的目录快照，构建生成的文件不会进入发布仓库。
mkdir "$source_dir"
git archive "$tree" | tar -xf - -C "$source_dir"
platforms=(iOS)
case "$plugin" in
    QSAsaAttributionInfo|QSAttributionReport) platforms+=(macOS visionOS) ;;
    QSUserRegister|QSSubscriptionReport) platforms+=(macOS visionOS watchOS tvOS) ;;
esac
for platform in "${platforms[@]}"; do
    echo "正在验证 $plugin $version 的 $platform Release 构建…"
    (
        cd "$source_dir" || exit 1
        xcodebuild -quiet -scheme "$plugin" -configuration Release \
            -destination "generic/platform=$platform" -derivedDataPath "$work/DerivedData" \
            CODE_SIGNING_ALLOWED=NO build
    ) || fail "$platform Release 编译失败，未发布任何内容。"
done

if [[ $create == true ]]; then
    gh repo create "$repository" --public
    git clone --quiet --no-checkout "$url" "$release"
fi

# --no-checkout 保留远端提交历史，工作区仅包含这次发布的文件。
git archive "$tree" | tar -xf - -C "$release"
git -C "$release" add --all --force -- .
if ! git -C "$release" diff --cached --quiet; then
    git -C "$release" commit -m "$plugin $version"
fi
branch=$(git -C "$release" symbolic-ref --short HEAD)
git -C "$release" tag "$version"
git -C "$release" push --atomic origin "HEAD:refs/heads/$branch" "refs/tags/$version"

echo "已发布 $plugin $version"
echo "SPM 安装地址为 $url"
