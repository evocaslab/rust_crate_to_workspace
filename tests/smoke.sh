#!/usr/bin/env bash
# Smoke test: run the script on scratch `cargo new` crates and check the result.
# Usage: tests/smoke.sh   (needs cargo and git)
# RCTW_BIN=<path> tests that binary (the Rust port) instead of the script.

set -o errexit
set -o pipefail
set -o nounset
shopt -s inherit_errexit 2>/dev/null || true # bash 4.4+: set -e inside $(...) too

here="$(cd "$(dirname "$0")/.." && pwd -P)"
script="${here}/scripts/rust_crate_to_workspace.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

# The bash under test: RCTW_BASH=/bin/bash checks the macOS system bash 3.2.
rctw() {
  if [[ -n ${RCTW_BIN:-} ]]; then
    "${RCTW_BIN}" "$@"
  else
    "${RCTW_BASH:-bash}" "${script}" "$@"
  fi
}

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

new_repo() {
  local dir="${tmp}/$1"
  cargo new --quiet --bin "${dir}"
  git -C "${dir}" config user.email test@example.com
  git -C "${dir}" config user.name test
  git -C "${dir}" add -A
  git -C "${dir}" commit --quiet -m init
  echo "${dir}"
}

# 1. Happy path (default folder), then idempotence.
repo="$(new_repo demo)"
(cd "${repo}" && rctw)
[[ -f ${repo}/rust/demo/Cargo.toml ]] || fail "crate Cargo.toml not moved"
[[ -f ${repo}/rust/demo/src/main.rs ]] || fail "src not moved"
grep -q '^\[workspace\]' "${repo}/Cargo.toml" || fail "no workspace Cargo.toml"
git -C "${repo}" diff --cached --quiet -- Cargo.toml && fail "Cargo.toml not staged"
(cd "${repo}" && cargo check --quiet) || fail "workspace does not build"
git -C "${repo}" add -A && git -C "${repo}" commit --quiet -m ws
if (cd "${repo}" && rctw) 2>/dev/null; then fail "second run must refuse"; fi

# 2. Custom folder and path argument.
repo2="$(new_repo other)"
rctw "${repo2}" crates
[[ -f ${repo2}/crates/other/Cargo.toml ]] || fail "custom folder ignored"
(cd "${repo2}" && cargo check --quiet) || fail "custom workspace does not build"

# A members folder inside a moved path, or spelled with '//' or a backslash, is refused before anything moves.
overlap="$(new_repo overlap)"
mkdir -p "${overlap}/tests"
echo 'fn main() {}' >"${overlap}/tests/it.rs"
git -C "${overlap}" add -A
git -C "${overlap}" commit -qm tests
for folder in tests src/sub 'a//b' 'a\b'; do
  if rctw "${overlap}" "${folder}" 2>/dev/null; then fail "members folder ${folder} must be refused"; fi
done
[[ -d ${overlap}/src && -z $(git -C "${overlap}" status --porcelain) ]] || fail "refused folder changed files"

# 3. Dirty tree is refused.
repo3="$(new_repo dirty)"
echo "// x" >>"${repo3}/src/main.rs"
if rctw "${repo3}" 2>/dev/null; then fail "dirty tree must be refused"; fi
[[ -f ${repo3}/Cargo.toml ]] || fail "dirty run changed files"

# 4. Not a crate.
mkdir "${tmp}/empty" && git -C "${tmp}/empty" init --quiet
if rctw "${tmp}/empty" 2>/dev/null; then fail "missing Cargo.toml must be refused"; fi

# 5. A crate with tests/, build.rs, examples/, benches/ and a root README named by `readme =`.
repo5="$(new_repo full)"
(
  cd "${repo5}"
  mkdir tests examples benches
  cat >build.rs <<'RS'
fn main() {
    println!("cargo:rerun-if-changed=build.rs");
}
RS
  cat >tests/it.rs <<'RS'
#[test]
fn integration() {
    assert_eq!(2 + 2, 4);
}
RS
  printf 'fn main() {}\n' >examples/ex.rs
  printf 'fn main() {}\n' >benches/b.rs
  echo "# full" >README.md
  sed -i.bak 's/^edition.*/&\nreadme = "README.md"\nbuild = "build.rs"\n\n[[bench]]\nname = "b"\npath = "benches\/b.rs"\nharness = false/' Cargo.toml
  rm -f Cargo.toml.bak
  git add -A && git commit --quiet -m extras
  rctw
)
for moved in tests/it.rs build.rs examples/ex.rs benches/b.rs src/main.rs README.md; do
  [[ -f ${repo5}/rust/full/${moved} ]] || fail "${moved} not in the crate"
done
for stayed in tests examples benches build.rs; do
  [[ ! -e ${repo5}/${stayed} ]] || fail "${stayed} left at the root"
done
[[ -f ${repo5}/README.md ]] || fail "root README must stay"
(cd "${repo5}" && cargo check --quiet --all-targets) || fail "extras: cargo check --all-targets failed"
(cd "${repo5}" && cargo test --quiet) || fail "extras: cargo test failed"

# 6. Paths that would not move are refused, and nothing changes.
repo6="$(new_repo outside)"
printf '\n[[bin]]\nname = "x"\npath = "tools/x.rs"\n' >>"${repo6}/Cargo.toml"
mkdir "${repo6}/tools" && printf 'fn main() {}\n' >"${repo6}/tools/x.rs"
git -C "${repo6}" add -A && git -C "${repo6}" commit --quiet -m tools
if rctw "${repo6}" 2>/dev/null; then fail "target path outside the moved set must be refused"; fi
[[ -d ${repo6}/src && ! -e ${repo6}/rust ]] || fail "refused run changed files"

repo7="$(new_repo parentreadme)"
sed -i.bak 's/^edition.*/&\nreadme = "..\/README.md"/' "${repo7}/Cargo.toml"
rm -f "${repo7}/Cargo.toml.bak"
git -C "${repo7}" add -A && git -C "${repo7}" commit --quiet -m readme
if rctw "${repo7}" 2>/dev/null; then fail "readme outside the crate must be refused"; fi

# 8. Path dependencies (inline and dotted table) are rewritten; Cargo's automatic README is copied.
mkdir -p "${tmp}/sib/src"
printf '[package]\nname = "sib"\nversion = "0.1.0"\nedition = "2021"\n' >"${tmp}/sib/Cargo.toml"
printf 'pub fn one() -> u8 {\n    1\n}\n' >"${tmp}/sib/src/lib.rs"
repo8="$(new_repo pathdeps)"
(
  cd "${repo8}"
  printf 'sib = { path = "../sib" }\n\n[build-dependencies.sib]\npath = "../sib"\n' >>Cargo.toml
  printf 'fn main() {\n    assert_eq!(sib::one(), 1);\n}\n' >src/main.rs
  echo "# pathdeps" >README.md
  git add -A && git commit --quiet -m deps
  rctw "${repo8}" crates/rust
)
member8="${repo8}/crates/rust/pathdeps"
[[ $(grep -c 'path = "../../../../sib"' "${member8}/Cargo.toml") -eq 2 ]] || fail "path dependencies not rewritten"
[[ -f ${member8}/README.md && -f ${repo8}/README.md ]] || fail "automatic README not copied"
(cd "${repo8}" && cargo check --quiet) || fail "path dependencies: workspace does not build"

# 8a. `readme = true` asks for Cargo's automatic README, so it is copied; `readme = false` copies none.
for value in true false; do
  repo8a="$(new_repo "readme${value}")"
  sed -i.bak "s/^edition.*/&\nreadme = ${value}/" "${repo8a}/Cargo.toml"
  rm -f "${repo8a}/Cargo.toml.bak"
  echo "# readme" >"${repo8a}/README.md"
  git -C "${repo8a}" add -A && git -C "${repo8a}" commit --quiet -m readme
  rctw "${repo8a}"
  copy="${repo8a}/rust/readme${value}/README.md"
  if [[ ${value} == true ]]; then
    [[ -f ${copy} ]] || fail "readme = true: README not copied"
  else
    [[ ! -e ${copy} ]] || fail "readme = false: README copied"
  fi
done

# 9. Command line: help, version, wrong usage (exit 2), and a dry run that refuses like a real run.
# The output is captured first: the exit status still counts and grep -q reads no pipe.
{ help="$(rctw --help)" && grep -q '^Usage: ' <<<"${help}"; } || fail "--help prints no usage"
{ short="$(rctw -V)" && grep -Eq '^(rust_crate_to_workspace\.sh|evocaslab-crate-to-workspace) [0-9]' <<<"${short}"; } ||
  fail "--version prints no version"
# Only the script is a release file.
if [[ -z ${RCTW_BIN:-} ]]; then
  bash "${here}/scripts/release.sh" dist 9.9.9 "${tmp}/dist" >/dev/null || fail "release dist failed"
  { released="$(bash "${tmp}/dist/rust_crate_to_workspace.sh" --version)" &&
    grep -Eq '^rust_crate_to_workspace\.sh 9\.9\.9 \(([0-9a-f]+(-dirty)?|unknown)\)$' <<<"${released}"; } ||
    fail "a released script prints no sha"
fi
expect_exit() {
  local want="$1" got=0
  shift
  rctw "$@" >/dev/null 2>&1 || got=$?
  [[ ${got} -eq ${want} ]] || fail "'$*' exited ${got}, want ${want}"
}
repo9="$(new_repo cli)"
expect_exit 2 --frobnicate
expect_exit 2 "${repo9}" rust extra
expect_exit 2 "${repo9}" ../outside
expect_exit 2 "${repo9}" /abs
expect_exit 0 --dry-run "${repo9}"
[[ -z "$(git -C "${repo9}" status --porcelain)" && ! -e ${repo9}/rust ]] || fail "--dry-run changed files"
echo "// x" >>"${repo9}/src/main.rs"
expect_exit 1 --dry-run "${repo9}"

# 10. --inherit on a manifest with CRLF line endings does not mix endings, and says so when nothing is shared.
repo10="$(new_repo crlf)"
printf '[package]\r\nname = "crlf"\r\nversion = "0.1.0"\r\nedition = "2021"\r\n' >"${repo10}/Cargo.toml"
git -C "${repo10}" -c core.autocrlf=false commit --quiet -am crlf
rctw --inherit "${repo10}" >/dev/null
grep -q '^edition.workspace = true' "${repo10}/rust/crlf/Cargo.toml" || fail "--inherit on CRLF: not inherited"
# Bytes are counted: Git for Windows' awk drops every CR, which is consistent too; grep may hide them there.
crs="$(tr -cd '\r' <"${repo10}/rust/crlf/Cargo.toml" | wc -c)"
lfs="$(tr -cd '\n' <"${repo10}/rust/crlf/Cargo.toml" | wc -c)"
[[ $((crs)) -eq 0 || $((crs)) -eq $((lfs)) ]] || fail "--inherit on CRLF: mixed line endings in the crate"
[[ $(($(tr -cd '\r' <"${repo10}/Cargo.toml" | wc -c))) -eq 0 ]] || fail "--inherit on CRLF: CR in the workspace"
(cd "${repo10}" && cargo check --quiet) || fail "--inherit on CRLF: workspace does not build"
repo11="$(new_repo bare)"
printf '[package]\nname = "bare"\nversion = "0.1.0"\n' >"${repo11}/Cargo.toml"
git -C "${repo11}" commit --quiet -am bare
{ bare="$(rctw --inherit "${repo11}" 2>&1)" && grep -q '^Nothing to inherit' <<<"${bare}"; } ||
  fail "--inherit without shared keys says nothing"
if grep -q 'workspace.package' "${repo11}/Cargo.toml"; then fail "empty [workspace.package] written"; fi

# 12. Directories that git does not track stay where they are; no `git mv` fails half way through.
repo12="$(new_repo untracked)"
mkdir "${repo12}/tests" "${repo12}/benches"
rctw "${repo12}" >/dev/null || fail "empty tests/ and benches/ must not stop the conversion"
[[ -f ${repo12}/rust/untracked/Cargo.toml && -f ${repo12}/rust/untracked/src/main.rs ]] ||
  fail "empty directories: the crate was not moved"

# 13. A members folder that .gitignore hides is refused before anything moves.
repo13="$(new_repo ignored)"
echo "rust/" >>"${repo13}/.gitignore"
git -C "${repo13}" add -A && git -C "${repo13}" commit --quiet -m ignore
expect_exit 1 "${repo13}"
[[ -z "$(git -C "${repo13}" status --porcelain)" && -f ${repo13}/src/main.rs ]] ||
  fail "ignored members folder: files changed"

# 14. TOML literal (single-quoted) strings and dotted `name.path` keys are read like basic strings.
repo14="$(new_repo literal)"
printf "[package]\nname = 'literal'\nversion = '0.1.0'\nedition = '2021'\n\n[dependencies]\nsib.path = '../sib'\n" \
  >"${repo14}/Cargo.toml"
git -C "${repo14}" commit --quiet -am literal
rctw "${repo14}" >/dev/null
grep -q "^sib.path = '../../../sib'" "${repo14}/rust/literal/Cargo.toml" || fail "literal path dependency not rewritten"
grep -q '^resolver = "2"' "${repo14}/Cargo.toml" || fail "literal edition: wrong resolver"
(cd "${repo14}" && cargo check --quiet) || fail "literal strings: workspace does not build"

# 15. A manifest with only a [workspace.*] table is a workspace already.
repo15="$(new_repo subtable)"
printf '\n[workspace.dependencies]\n' >>"${repo15}/Cargo.toml"
git -C "${repo15}" commit --quiet -am subtable
expect_exit 1 "${repo15}"

# 16. A link never leads a write out of the crate: the manifest and the members folder.
mkdir "${tmp}/linktarget"
repo16="$(new_repo linked)"
printf '[package]\nname = "linked"\nversion = "0.1.0"\n\n[profile.release]\nlto = true\n' >"${tmp}/linktarget/Cargo.toml"
cp "${tmp}/linktarget/Cargo.toml" "${tmp}/linktarget.before"
rm "${repo16}/Cargo.toml"
ln -s "${tmp}/linktarget/Cargo.toml" "${repo16}/Cargo.toml"
git -C "${repo16}" commit --quiet -am link
# Git for Windows copies instead of linking unless developer mode is on: nothing to test then.
if [[ -L ${repo16}/Cargo.toml ]]; then
  expect_exit 1 "${repo16}"
  cmp -s "${tmp}/linktarget.before" "${tmp}/linktarget/Cargo.toml" || fail "linked manifest: the file outside changed"

  repo17="$(new_repo linkfolder)"
  mkdir "${tmp}/elsewhere"
  ln -s "${tmp}/elsewhere" "${repo17}/rust"
  git -C "${repo17}" add -A && git -C "${repo17}" commit --quiet -m link
  expect_exit 1 "${repo17}"
  [[ -z "$(ls "${tmp}/elsewhere")" && -z "$(git -C "${repo17}" status --porcelain)" ]] ||
    fail "linked members folder: files changed"
fi

# 18. Each of these refuses for its own reason (exit 1) and changes nothing.
# refuses <message> <repo>
refuses() {
  local said got=0
  said="$(rctw "$2" 2>&1)" || got=$?
  [[ ${got} -eq 1 ]] || fail "'$1': exited ${got}, want 1: ${said}"
  grep -qF -- "$1" <<<"${said}" || fail "'$1' not said: ${said}"
}
unchanged() {
  [[ -z "$(git -C "$1" status --porcelain)" ]] || fail "$1: a refused run changed files"
}

repo18="$(new_repo existing)"
mkdir -p "${repo18}/rust/existing"
echo keep >"${repo18}/rust/existing/keep.txt"
git -C "${repo18}" add -A && git -C "${repo18}" commit --quiet -m existing
refuses "'rust/existing' already exists." "${repo18}"
unchanged "${repo18}"

# The anchored pattern hides the root manifest only, so the check of the target path cannot answer instead.
repo19="$(new_repo manifest)"
git -C "${repo19}" rm --quiet --cached Cargo.toml
echo "/Cargo.toml" >>"${repo19}/.gitignore"
git -C "${repo19}" add -A && git -C "${repo19}" commit --quiet -m ignore
refuses "Cargo.toml is not tracked by git." "${repo19}"
unchanged "${repo19}"

repo20="$(new_repo nosources)"
git -C "${repo20}" rm --quiet src/main.rs && git -C "${repo20}" commit --quiet -m empty
mkdir -p "${repo20}/src"
refuses "src has no file tracked by git." "${repo20}"
unchanged "${repo20}"

# A subdirectory that is a crate itself: only the root check stands in the way.
repo21="$(new_repo parent)"
cargo new --quiet --vcs none --bin "${repo21}/tool"
# cargo adds the new crate to no workspace here, so the parent manifest stays as it was.
git -C "${repo21}" add -A && git -C "${repo21}" commit --quiet -m tool
refuses "Not the root of the git repository." "${repo21}/tool"
unchanged "${repo21}"

cargo new --quiet --vcs none --bin "${tmp}/nongit"
refuses "Not a git repository." "${tmp}/nongit"
[[ -f ${tmp}/nongit/Cargo.toml && ! -e ${tmp}/nongit/rust ]] || fail "not a repository: files changed"

echo "OK"
