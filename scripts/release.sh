#!/usr/bin/env bash
# Release helpers. The version lives only in CHANGELOG.md (the newest `## [X.Y.Z]` heading).
#
# Usage: scripts/release.sh version             print the newest released version in CHANGELOG.md
#        scripts/release.sh notes X.Y.Z         print that version's changelog section (the release notes)
#        scripts/release.sh dist X.Y.Z DIR      write the stamped script and SHA256SUMS into DIR
#        scripts/release.sh cut X.Y.Z           open the release pull request and turn on auto-merge
#
# The release workflow runs `version`, `notes` and `dist`; the maintainer runs `cut`. It branches `release/vX.Y.Z`
# from origin/main, turns the Unreleased section into `## [X.Y.Z] - <today>`, commits, pushes, opens the pull request
# and turns on auto-merge (main takes no direct push). After the merge the workflow tags and publishes vX.Y.Z.

set -o errexit
set -o pipefail
set -o nounset
shopt -s inherit_errexit 2>/dev/null || true # bash 4.4+: set -e inside $(...) too

here="$(cd "$(dirname "$0")/.." && pwd -P)"
changelog="${here}/CHANGELOG.md"

die() {
  echo "error: $1" >&2
  exit 1
}

check_version() {
  [[ $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "'$1' is not X.Y.Z."
}

cmd_version() {
  local version
  version="$(grep -m1 -oE '^## \[[0-9]+\.[0-9]+\.[0-9]+\]' "${changelog}" | tr -d '#[] ' || true)"
  [[ -n ${version} ]] || die "no released version in CHANGELOG.md."
  echo "${version}"
}

cmd_notes() {
  check_version "$1"
  local notes
  notes="$(awk -v head="## [$1]" '
    index($0, head) == 1 { on = 1; next }
    on && /^## \[/ { exit }
    on { print }
  ' "${changelog}")"
  [[ -n ${notes} ]] || die "no section for $1 in CHANGELOG.md."
  printf '%s\n' "${notes}" | awk 'NF { started = 1 } started'
}

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$@"
  else
    shasum -a 256 "$@"
  fi
}

cmd_dist() {
  check_version "$1"
  local out="$2" name="rust_crate_to_workspace.sh"
  mkdir -p "${out}"
  local sha stamp
  if sha="$(git -C "${here}" rev-parse --short HEAD 2>/dev/null)"; then
    [[ -z "$(git -C "${here}" status --porcelain --untracked-files=no)" ]] || sha="${sha}-dirty"
  else
    sha="unknown"
  fi
  stamp="$1 (${sha})"
  awk -v v="${stamp}" '
    !done && /^version="0\.0\.0-dev"$/ { print "version=\"" v "\""; done = 1; next }
    { print }
    END { if (!done) exit 1 }
  ' "${here}/scripts/${name}" >"${out}/${name}" || die "no version line to stamp in ${name}."
  chmod +x "${out}/${name}"
  [[ "$(bash "${out}/${name}" --version)" == "${name} ${stamp}" ]] || die "the stamped script reports another version."
  (cd "${out}" && sha256 "${name}" >SHA256SUMS)
  echo "wrote ${out}/${name} and ${out}/SHA256SUMS"
}

cmd_cut() {
  check_version "$1"
  local branch="release/v$1" previous
  cd "${here}"
  command -v gh >/dev/null 2>&1 || die "gh (the GitHub CLI) is needed to open the pull request."
  [[ -z "$(git status --porcelain)" ]] || die "the tree is not clean: commit or remove the changes first."
  git fetch --quiet origin main
  previous="$(git symbolic-ref --quiet --short HEAD || git rev-parse HEAD)"
  git switch --quiet --no-track -c "${branch}" origin/main || die "cannot create ${branch} (does it exist already?)."
  if ! cut_changelog "$1"; then
    git switch --quiet "${previous}"
    git branch --quiet -d "${branch}"
    exit 1
  fi
  git commit --quiet -m "chore(release): v$1" -- CHANGELOG.md || die "the commit failed; fix it on ${branch}."
  git push --quiet -u origin "${branch}"
  gh pr create --base main --head "${branch}" --title "chore(release): v$1" --body "$(cmd_notes "$1")"
  if gh pr merge "${branch}" --auto --merge; then
    echo "Auto-merge is on: v$1 is released when the required check passes."
  else
    echo "warning: auto-merge could not be turned on (repository setting 'Allow auto-merge')." \
      "Merge the pull request when its check passes." >&2
  fi
  git switch --quiet "${previous}"
}

# Turn the Unreleased section into `## [$1] - <today>`; refuses an existing version and an empty section.
cut_changelog() {
  if grep -q "^## \[$1\]" "${changelog}"; then
    echo "error: CHANGELOG.md already has $1." >&2
    return 1
  fi
  if ! awk '/^## \[Unreleased\]/ { on = 1; next } on && /^## \[/ { exit } on && NF { found = 1 }
    END { exit !found }' "${changelog}"; then
    echo "error: nothing to release: no entries under '## [Unreleased]' in CHANGELOG.md." >&2
    return 1
  fi
  local today updated
  today="$(date -u +%Y-%m-%d)"
  updated="$(awk -v v="$1" -v d="${today}" '
    !done && /^## \[Unreleased\]/ { print; print ""; print "## [" v "] - " d; done = 1; next }
    { print }
  ' "${changelog}")"
  printf '%s\n' "${updated}" >"${changelog}"
}

[[ $# -ge 1 ]] || die "usage: scripts/release.sh version | notes X.Y.Z | dist X.Y.Z DIR | cut X.Y.Z"
command="$1"
shift
case "${command}" in
  version) cmd_version ;;
  notes)
    [[ $# -eq 1 ]] || die "usage: notes X.Y.Z"
    cmd_notes "$1"
    ;;
  dist)
    [[ $# -eq 2 ]] || die "usage: dist X.Y.Z DIR"
    cmd_dist "$1" "$2"
    ;;
  cut)
    [[ $# -eq 1 ]] || die "usage: cut X.Y.Z"
    cmd_cut "$1"
    ;;
  *) die "unknown command '${command}'." ;;
esac
