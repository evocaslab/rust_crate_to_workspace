#!/usr/bin/env bash
# Test `scripts/release.sh cut` in a scratch clone with a local bare origin and a fake gh.
# Usage: tests/release.sh

set -o errexit
set -o pipefail
set -o nounset

here="$(cd "$(dirname "$0")/.." && pwd -P)"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'SH'
#!/usr/bin/env bash
echo "$*" >>"${GH_LOG}"
SH
chmod +x "${tmp}/bin/gh"
export PATH="${tmp}/bin:${PATH}" GH_LOG="${tmp}/gh.log"

git init --quiet --bare "${tmp}/origin.git"
git init --quiet "${tmp}/repo"
cd "${tmp}/repo"
git symbolic-ref HEAD refs/heads/main
git config user.email test@example.com
git config user.name test
git config commit.gpgsign false
mkdir scripts
cp "${here}/scripts/release.sh" scripts/
printf '# Changelog\n\n## [Unreleased]\n\n## [0.1.0] - 2026-01-01\n\n- first\n' >CHANGELOG.md
git add -A
git commit --quiet -m init
git remote add origin "${tmp}/origin.git"
git push --quiet origin main

# An empty Unreleased section releases nothing and leaves no branch.
if scripts/release.sh cut 0.2.0 2>/dev/null; then fail "empty Unreleased must be refused"; fi
[[ -z "$(git branch --list 'release/*')" ]] || fail "refused cut left a branch"

printf '# Changelog\n\n## [Unreleased]\n\n- second\n\n## [0.1.0] - 2026-01-01\n\n- first\n' >CHANGELOG.md
if scripts/release.sh cut 0.2.0 2>/dev/null; then fail "dirty tree must be refused"; fi
git commit --quiet -am change
git push --quiet origin main

scripts/release.sh cut 0.2.0 >/dev/null
[[ "$(git symbolic-ref --short HEAD)" == main ]] || fail "cut left another branch checked out"
cut="$(git show origin/release/v0.2.0:CHANGELOG.md)"
grep -q '^## \[0\.2\.0\] - ' <<<"${cut}" || fail "pushed changelog not cut"
if grep -q '^## \[0\.2\.0\]' < <(git show origin/main:CHANGELOG.md); then fail "main must not change"; fi
grep -q '^pr create --base main --head release/v0.2.0 ' "${GH_LOG}" || fail "no pull request opened"
grep -qx 'pr merge release/v0.2.0 --auto --merge' "${GH_LOG}" || fail "auto-merge not turned on"

echo "OK"
