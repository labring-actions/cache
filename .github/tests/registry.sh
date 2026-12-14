#!/bin/bash
set -euo pipefail
script=$(cd "$(dirname "$0")/../scripts" && pwd)/registry
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
export GOPROXY=off GOTOOLCHAIN=local CGO_ENABLED=0 GOOS=linux
mkdir -p src/.github/scripts
echo 'package main; var Version string; func main() { println(Version) }' >src/main.go
cat >src/.github/scripts/build-registry.sh <<'BUILD'
set -eu
[[ $2 == /* && $3 == "$(git rev-parse HEAD)" ]]
archive="registry_${3}_linux_${1}.tar.gz"
GOARCH=${override:-$1} go build -mod=vendor -buildvcs=false -trimpath -ldflags "-s -w -X main.Version=${version:-3.1.4+sealos.${3:0:12}}" -o "$2/registry" main.go
cd "$2"
tar -czf "$archive" registry
rm registry
sha256sum "$archive" >"$archive.sha256"
case ${fault:-} in
  corrupt) echo bad >>"$archive" ;;
  unrelated) sha256sum "$archive" >other; sha256sum other >"$archive.sha256" ;;
  missing) rm "$archive.sha256" ;;
  failed) exit 1 ;;
esac
BUILD
git init -q src
git -C src add .
git -C src -c user.name=test -c user.email=test@example.org -c commit.gpgsign=false commit -qm fixture
export DISTRIBUTION_SHA=$(git -C src rev-parse HEAD)
export ARCH
for ARCH in amd64 arm64; do
  bash "$script" "$PWD/src"
  [[ -x registry ]]
  rm registry
done
reject() {
  if env "$@" bash "$script" "$PWD/src" || [[ -e registry ]]; then
    echo "Unexpected success for $*" >&2
    exit 1
  fi
}
reject DISTRIBUTION_SHA=main
reject DISTRIBUTION_SHA="$(git -C src rev-parse HEAD^{tree})"
reject ARCH=386
reject override=amd64
short=${DISTRIBUTION_SHA:0:12}
wrong=0
if [[ ${short:0:1} == 0 ]]; then wrong=1; fi
reject version="3.1.4+sealos.$wrong${short:1}"
reject version="3.1.4+sealos.${short}0"
for fault in corrupt unrelated missing failed; do
  reject fault="$fault"
done
