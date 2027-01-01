#!/usr/bin/env bash
# Parity test: the Rust port and the shell script give the same result, file for file.
# Each case is copied twice; the script runs on one copy and the binary on the other. Exit code, output, `git status`
# and every file outside .git must be equal.
#
# Usage: tests/parity.sh   (needs cargo and git; builds the binary unless RCTW_BIN names one)
# RCTW_BASH=/bin/bash runs the script with another bash.

set -o errexit
set -o pipefail
set -o nounset
shopt -s inherit_errexit 2>/dev/null || true # bash 4.4+: set -e inside $(...) too

here="$(cd "$(dirname "$0")/.." && pwd -P)"
script="${here}/scripts/rust_crate_to_workspace.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

binary="${RCTW_BIN:-}"
if [[ -z ${binary} ]]; then
  cargo build --quiet --locked --manifest-path "${here}/Cargo.toml" --target-dir "${here}/target"
  binary="${here}/target/debug/evocaslab-crate-to-workspace"
fi

failed=0
count=0

commit_all() {
  git -C "$1" init --quiet
  git -C "$1" config user.email test@example.com
  git -C "$1" config user.name test
  git -C "$1" config core.autocrlf false
  git -C "$1" add -A
  git -C "$1" commit --quiet -m case
}

# Run "$2..." inside copy $1 of the case; write its output and resulting state to $1.txt.
record() {
  local copy="$1" code=0 out native
  shift
  out="$(cd "${copy}/repo" && "$@" 2>&1)" || code=$?
  # A native Windows binary prints C:\... for the same folder.
  native="$(cd "${copy}/repo" && { pwd -W 2>/dev/null || pwd -P; })"
  {
    echo "exit ${code}"
    # Through the environment: awk -v would read the backslashes of a Windows path as escapes.
    printf '%s\n' "${out}" | A="${native//\//\\}" B="${native}" C="$(cd "${copy}/repo" && pwd -P)" awk '
      function mask(needle,   i) {
        while ((i = index($0, needle)) > 0) { $0 = substr($0, 1, i - 1) "<repo>" substr($0, i + length(needle)) }
      }
      # The usage hint names the program, which differs between the script and the port.
      { sub(/^Try \047.* --help\047\.$/, "Try \047<program> --help\047.") }
      { mask(ENVIRON["A"]); mask(ENVIRON["B"]); mask(ENVIRON["C"]); print }
    '
    git -C "${copy}/repo" status --short
  } >"${copy}.txt"
}

# same <name> <source folder> [arguments...]
same() {
  local name="$1" source="$2" sh rs
  shift 2
  count=$((count + 1))
  sh="${tmp}/${count}-sh"
  rs="${tmp}/${count}-rs"
  mkdir "${sh}" "${rs}"
  cp -R "${source}" "${sh}/repo"
  commit_all "${sh}/repo"
  cp -R "${sh}/repo" "${rs}/repo"
  record "${sh}" "${RCTW_BASH:-bash}" "${script}" "$@"
  record "${rs}" "${binary}" "$@"
  if diff -u "${sh}.txt" "${rs}.txt" && diff -r -x .git "${sh}/repo" "${rs}/repo"; then
    echo "ok: ${name}"
  else
    echo "FAIL: ${name}: the port differs from the script" >&2
    failed=1
  fi
}

# The smoke test's sample crate.
cargo new --quiet --vcs none --bin "${tmp}/demo"
same "sample crate" "${tmp}/demo"
same "sample crate, dry run" "${tmp}/demo" --dry-run
same "sample crate, custom folder" "${tmp}/demo" . crates/rust/
same "sample crate, inherit" "${tmp}/demo" --inherit

for dir in "${here}"/tests/fixtures/*/; do
  dir="${dir%/}"
  name="${dir##*/}"
  same "fixture ${name}" "${dir}"
  same "fixture ${name}, inherit, dry run" "${dir}" --inherit --dry-run
done

# A case of its own manifest: case_of <name> <manifest, printf format>
case_of() {
  mkdir -p "${tmp}/$1/src"
  echo 'fn main() {}' >"${tmp}/$1/src/main.rs"
  # shellcheck disable=SC2059 # the manifest is the format: it carries the line endings
  printf "$2" >"${tmp}/$1/Cargo.toml"
}

package='[package]\nname = "odd"\nversion = "0.1.0"\n'
case_of crlf '[package]\r\nname = "odd"\r\nversion = "0.1.0"\r\nedition = "2021"\r\n\r\n[profile.dev]\r\nlto = true\r\n'
# Git for Windows' awk drops CR, so the script cannot be the reference there.
crlf_length="$(printf 'a\r\n' | awk '{ print length($0) }')"
if [[ ${crlf_length} -eq 2 ]]; then
  same "CRLF" "${tmp}/crlf" --inherit
fi
case_of blanks "${package}"'include = ["src"]\nauthors = [\n  "a ] # [",\n]\n   \n[profile.release]\nlto = true\n  \n[dependencies]\n\n\n'
same "blank lines, include, a multi-line array" "${tmp}/blanks" --inherit
same "blank lines, dry run" "${tmp}/blanks" --inherit --dry-run
case_of workspace "${package}"'[workspace]\n'
same "refusal: workspace" "${tmp}/workspace"
case_of literal "[package]\nname = 'odd'\nversion = '0.1.0'\nedition = '2021'\n\n[dependencies]\nsib.path = '../sib'\n"
same "literal strings and a dotted path" "${tmp}/literal"
case_of subtable "${package}"'[workspace.dependencies]\n'
same "refusal: workspace sub-table" "${tmp}/subtable"
case_of resolver "${package}"'edition = "2018"\nresolver = "2"\n'
same "an explicit resolver" "${tmp}/resolver"
case_of badname '[package]\nname = "a/b"\nversion = "0.1.0"\n'
same "refusal: not a crate name" "${tmp}/badname"
case_of untracked "${package}"
mkdir "${tmp}/untracked/tests"
same "an empty folder stays" "${tmp}/untracked"
case_of ignored "${package}"
echo 'rust/' >"${tmp}/ignored/.gitignore"
same "refusal: ignored members folder" "${tmp}/ignored"
case_of linked "${package}"
mkdir "${tmp}/real"
ln -s "${tmp}/real" "${tmp}/linked/rust"
[[ ! -L ${tmp}/linked/rust ]] || same "refusal: linked members folder" "${tmp}/linked"
# Git for Windows rewrites a `/` argument of a native program to its install folder.
[[ $(uname -s) =~ ^(MINGW|MSYS|CYGWIN) ]] || same "refusal: members folder /" "${tmp}/demo" . /
case_of nameless '[package]\nversion = "0.1.0"\n'
same "refusal: no name" "${tmp}/nameless"
case_of outside "${package}"'[[bin]]\nname = "x"\npath = "tools/x.rs"\n'
same "refusal: target path" "${tmp}/outside"
case_of parent "${package}"'readme = "../README.md"\n'
same "refusal: readme outside" "${tmp}/parent"
case_of absolute "${package}"'build = "/build.rs"\n'
same "refusal: absolute path" "${tmp}/absolute"
mkdir -p "${tmp}/nosrc"
# shellcheck disable=SC2059 # as above
printf "${package}" >"${tmp}/nosrc/Cargo.toml"
same "refusal: no src" "${tmp}/nosrc"
mkdir -p "${tmp}/nomanifest"
echo x >"${tmp}/nomanifest/file"
same "refusal: no Cargo.toml" "${tmp}/nomanifest"
same "refusal: not a directory" "${tmp}/demo" missing

[[ ${failed} -eq 0 ]] || exit 1
echo "OK: ${count} parity cases"
