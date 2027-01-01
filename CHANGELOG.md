# Changelog

All notable changes are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- A Rust port with the same behaviour, installed with `cargo install --git`: `cargo crate-to-workspace` and
  `evocaslab-crate-to-workspace`. The script stays and is still the released file.

### Fixed

- `readme = true` is read as Cargo reads it: the automatic README is copied into the crate, no longer left behind.
- The paths that will be written are checked first; a symbolic link among them is refused.
- An empty or git-ignored `tests`, `benches`, `examples` or `build.rs` no longer stops the run half way, with `src`
  already moved; it stays where it is, with a warning. A crate folder hidden by `.gitignore` is refused before
  anything moves.
- Single-quoted TOML strings are read: `name = 'x'` no longer creates a folder named `name = 'x'`, and a
  single-quoted `edition` and `path` keep the right resolver and are rewritten. Dotted `dependency.path` keys are
  rewritten too.
- A manifest with only `[workspace.*]` tables counts as an existing workspace and is refused.
- A members folder inside a path that moves (`src`, `tests`, ...), with a backslash or with `//` is refused before
  anything moves; repeated trailing slashes are dropped.
- An explicit `resolver` in `[package]` is kept as the workspace resolver.

## [0.4.0] - 2026-12-23

### Added

- `--inherit` moves `edition`, `license`, `rust-version`, `repository` and `authors` into `[workspace.package]` and
  writes `<key>.workspace = true` in the crate, so the next member starts with the same settings.

### Changed

- A released script's `--version` prints the commit it was built from: `X.Y.Z (sha)`.

- README: a maturity line and a docs map with links to the decision records and the security policy.

## [0.3.0] - 2026-11-29

### Added

- `--dry-run` (`-n`) prints the plan and both new `Cargo.toml` files and changes nothing; `--help` and `--version`.
  Wrong usage (unknown option, too many arguments, an absolute members folder or one with `..`) exits with code 2.
- `[profile.*]`, `[patch.*]` and `[replace]` move into the workspace `Cargo.toml`, where Cargo reads them; in a
  member they were ignored with a warning.
- The workspace resolver follows the crate's edition (`"1"` for 2015/2018, `"2"` for 2021, `"3"` for 2024) instead of
  always `"2"`, so feature resolution does not change.
- Golden tests (`tests/golden.sh`): six fixture crates, compared with `tests/golden/*.txt`, each result must pass
  `cargo check --workspace --all-targets`.
- CI on Linux, macOS (system bash 3.2) and Windows (Git Bash); zizmor audits the workflows.
- Auto-release: a changelog version without a tag on `main` makes the `release` workflow publish the tag and a GitHub
  release with the version-stamped script, `SHA256SUMS` and a build provenance attestation (`just rel-cut X.Y.Z`).

### Fixed

- Git for Windows: the "root of the git repository" check compared `C:/…` with `/c/…` and always refused.
- A `[patch]` path is no longer rewritten for the member folder (it now stays in the root manifest).

### Changed

- The repository moved from `Alirex` to `evocaslab` (GitHub redirects the old URLs); the README, skill and security
  links name the new owner. The README states what the tool does in its first lines and lists the alternatives.
- The README downloads the script, shows it and then runs it, instead of piping `curl` into `bash`.
- Public-repo docs: brand kit, `ARCHITECTURE.md`, user stories, a decision record, `dossier.yaml`, an agent skill in
  `skills/rust-crate-to-workspace/`, and a release workflow that creates the GitHub release from a `v*` tag.

- Git history rewritten on 2026-11-28 to replace a personal commit e-mail: every commit SHA changed, and the tag
  `v0.1.0` keeps its name but points at the rewritten commit. A download URL that names a commit SHA needs the
  tag or `main` instead. A clone from before that date needs `git fetch --force --tags` and a reset of `main`.

## [0.2.0] - 2026-10-25

### Added

- MIT license (`LICENSE.txt`, #2).
- The script also moves `tests/`, `benches/`, `examples/` and `build.rs` into the member folder, and copies the file
  named by `readme =`; it refuses when a `readme`, `build` or target `path` points outside the crate or outside the
  moved set (B-261025-crate-to-workspace-extra-dirs).
- Relative path dependencies are rewritten for the member folder, Cargo's automatic README (no `readme` key) is
  copied, and `include`/`exclude` get a warning (B-261025-crate-to-workspace-v020).

## [0.1.0] - 2026-10-25

First tagged version.

### Added

- `scripts/rust_crate_to_workspace.sh`: moves `src` and `Cargo.toml` into `<folder>/<crate>/` (default folder `rust`)
  and stages a workspace `Cargo.toml` with `<folder>/*` as members.
- Smoke test (`tests/smoke.sh`) and CI on Linux and macOS.

### Fixed

- The dirty git tree check never fired; it now refuses on any uncommitted change.
- Refuses when the target folder already exists, outside a git repository root, or without a `[package]` name.
- Works with bash 3.2 and BSD tools (no GNU-only `mkdir --parents`, `\s` in grep and sed, `realpath`).
- Errors go to stderr.
