# Sourced by tests/test_*.sh. Exit codes, as automake's test drivers read them: 0 every check passed, 1 a check
# failed, 77 nothing failed but a part was skipped (a missing tool). tests/run.sh counts 77 as SKIP, and
# XT_STRICT=1 (the Docker runner and CI) as a failure, so a missing tool can't pass for a green run.
skipped=0
skip() { echo "skip $*"; skipped=1; }
finish() {
  [ "${fail:-0}" != 0 ] && exit 1
  [ "$skipped" != 0 ] && exit 77
  exit 0
}
