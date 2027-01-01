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
[[ -z ${GH_NO_AUTO_MERGE:-} || "$1 $2" != "pr merge" ]]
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

# A version the changelog already has is refused, and leaves no branch.
printf '# Changelog\n\n## [Unreleased]\n\n- third\n\n## [0.1.0] - 2026-01-01\n\n- first\n' >CHANGELOG.md
git commit --quiet -am again
git push --quiet origin main
if out="$(scripts/release.sh cut 0.1.0 2>&1)"; then fail "existing version must be refused"; fi
grep -q 'CHANGELOG.md already has 0.1.0' <<<"${out}" || fail "existing version: ${out}"
[[ "$(git symbolic-ref --short HEAD)" == main ]] || fail "existing version left another branch checked out"
[[ -z "$(git branch --list release/v0.1.0)" ]] || fail "existing version left a branch"

# Auto-merge that cannot be turned on is a warning, not a failure.
out="$(GH_NO_AUTO_MERGE=1 scripts/release.sh cut 0.3.0 2>&1)" || fail "auto-merge off must not fail: ${out}"
grep -q 'warning: auto-merge could not be turned on' <<<"${out}" || fail "auto-merge off: no warning: ${out}"
[[ "$(git symbolic-ref --short HEAD)" == main ]] || fail "auto-merge off left another branch checked out"

# A commit that fails is reported with the branch to fix it on.
printf '#!/bin/sh\nexit 1\n' >.git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
if out="$(scripts/release.sh cut 0.4.0 2>&1)"; then fail "a failed commit must fail the cut"; fi
grep -q 'the commit failed; fix it on release/v0.4.0' <<<"${out}" || fail "failed commit: ${out}"
if git ls-remote --exit-code --heads origin release/v0.4.0 >/dev/null; then fail "failed commit was pushed"; fi

echo "OK"
