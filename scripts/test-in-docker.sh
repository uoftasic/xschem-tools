#!/usr/bin/env bash
# Run the whole test suite in the IIC-OSIC-TOOLS 2026.11 image, pinned by digest, the same way on any machine and
# in CI. Needs Docker and git; downloads the image (about 20 GB) and klayout-tools at a pinned commit.
#   scripts/test-in-docker.sh                 every test
#   scripts/test-in-docker.sh simcfg e2e      only these (tests/test_<name>.sh)
# Environment:
#   OUT=<dir>          results: results.tap, junit.xml, logs/ (default tests/out)
#   KT_REF=<commit>    klayout-tools commit to test against (default below: the contract this checkout vendors)
#   KT_DIR=<dir>       use this klayout-tools checkout instead of cloning one
#   XT_STRICT=0        let a part skip when a tool is missing (default 1: that is a failure)
#   IMAGE=<ref>        another image, for trying a new release (default the pinned digest)
# The tests run as your user id, with a passwd entry (PyOPUS and xschem look the user up), under Xvfb.
# The checkout is mounted read-only: a test that writes into it fails.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
IMAGE=${IMAGE:-hpretl/iic-osic-tools:2026.11@sha256:bc8a36ad88a3c9a8edf24cb4fa97141aaa570e1243be50b28eb90f980498e380}
# klayout-tools main with contract xschem 0.9.0 (uoftasic/klayout-tools 7c7ab46, after PR #6)
KT_REF=${KT_REF:-7c7ab46e4bca79a788d6e79df85a5a609673f87d}
KT_URL=${KT_URL:-https://github.com/uoftasic/klayout-tools.git}
OUT=${OUT:-$here/tests/out}
cache=${XDG_CACHE_HOME:-$HOME/.cache}/xschem-tools-tests

mkdir -p "$OUT" "$cache"
OUT=$(cd "$OUT" && pwd)
if [ -z "${KT_DIR:-}" ]; then
  KT_DIR=$cache/klayout-tools
  [ -d "$KT_DIR/.git" ] || git clone -q --filter=blob:none --no-checkout "$KT_URL" "$KT_DIR"
  git -C "$KT_DIR" cat-file -e "$KT_REF^{commit}" 2>/dev/null || git -C "$KT_DIR" fetch -q origin '+refs/heads/*:refs/remotes/origin/*' '+refs/pull/*/head:refs/remotes/pr/*'
  git -C "$KT_DIR" -c advice.detachedHead=false checkout -q --force "$KT_REF"
fi
KT_DIR=$(cd "$KT_DIR" && pwd)
echo "klayout-tools: $KT_DIR at $(git -C "$KT_DIR" rev-parse --short=12 HEAD 2>/dev/null || echo '?')"

docker image inspect "$IMAGE" >/dev/null 2>&1 || docker pull "$IMAGE"
# a passwd and group entry for the calling user, added to the image's own files
uid=$(id -u); gid=$(id -g)
etc=$(mktemp -d)
trap 'rm -rf "$etc"' EXIT
docker run --rm --entrypoint cat "$IMAGE" /etc/passwd > "$etc/passwd"
docker run --rm --entrypoint cat "$IMAGE" /etc/group > "$etc/group"
grep -q "^[^:]*:[^:]*:$uid:" "$etc/passwd" || echo "tester:x:$uid:$gid:xschem-tools tests:/tmp/home:/bin/bash" >> "$etc/passwd"
grep -q "^[^:]*:[^:]*:$gid:" "$etc/group" || echo "tester:x:$gid:" >> "$etc/group"
chmod 644 "$etc/passwd" "$etc/group"

name=xschem-tools-tests-$$
docker run --rm --name "$name" --init \
  --user "$uid:$gid" --entrypoint bash \
  -v "$etc/passwd:/etc/passwd:ro" -v "$etc/group:/etc/group:ro" \
  -v "$here:/foss/designs/xschem-tools:ro" -v "$KT_DIR:/foss/designs/klayout-tools:ro" -v "$OUT:/out" \
  -e HOME=/tmp/home -e OUT=/out -e XT_STRICT="${XT_STRICT:-1}" -e KLAYOUT_TOOLS=/foss/designs/klayout-tools \
  -e XT_KT_REF="$(git -C "$KT_DIR" rev-parse HEAD 2>/dev/null || echo "$KT_REF")" \
  "$IMAGE" -lc '
    mkdir -p "$HOME" && cd "$HOME"
    fc-cache >/dev/null 2>&1 || true        # a cold font cache blocks the first Tk window for ~15 s
    git config --global --add safe.directory "*" 2>/dev/null || true
    echo "image: $(cat /etc/iic-osic-tools-version 2>/dev/null || echo 2026.11)"
    xvfb-run -a -s "-screen 0 1600x1000x24" bash /foss/designs/xschem-tools/tests/run.sh "$@"
  ' run "$@"
