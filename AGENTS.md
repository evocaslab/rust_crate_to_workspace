# rust_crate_to_workspace: instructions for AI agents

A bash script, `scripts/rust_crate_to_workspace.sh`, and its Rust port in `src/`, that turn a git-tracked Rust crate
into a cargo workspace (`src` and `Cargo.toml` move to `<folder>/<crate>/` with `git mv`, a workspace `Cargo.toml` is
staged). Users download the script as one file and run it, so it must stay a single self-contained file; the port is
installed with `cargo install --git` ([decision](docs/decisions/D-261227-cargo-install.md)). Docs never pipe a download
into a shell ([decision](docs/decisions/D-261128-download-then-run.md)).

- The README is the front door: it starts with how to run the repo and is updated in the same commit as any change to a command, recipe, config key, check or layout; run its Quick start once before landing ([HQ docs-match-code](https://github.com/evocaslab/hq/blob/main/practices/docs-match-code.md#the-readme-is-the-front-door)).

## Commands

[just](https://just.systems) is the entry point (`just` lists recipes).

- `just q-check`: the full gate (every prek hook on all files, then the tests). It must pass before committing.
  Prek fixers rewrite files; run it again until it passes.
- `just q-test`: `tests/smoke.sh` (scratch `cargo new` crates, every refusal, the command line), then
  `tests/golden.sh` (the fixture crates in `tests/fixtures/` against `tests/golden/*.txt`, each result `cargo check`ed), then
  `tests/release.sh`, `cargo test` and `tests/parity.sh` (the port against the script).
- `just q-golden-update [fixture...]`: rewrite the golden files after an intended behaviour change; review the diff.
- `just rel-cut X.Y.Z`: release by pull request (changelog cut on `release/vX.Y.Z`, auto-merge); `just rel-dist` builds
  the release files locally.
- `just q-secrets`: gitleaks over the whole history; a real hit is rotated, never allowlisted.
- `just rel-check vX.Y.Z`: the tag must match the top version in `CHANGELOG.md`.
- Never commit the version bump of the `pre-commit-update` hook unasked.

## Rules

- A behaviour change goes into the script and the port (`src/`) in the same commit; `tests/parity.sh` compares them.
  The port stays free of dependencies, and release binaries or a crates.io publish need the maintainer's yes.
- Script: `set -o errexit -o pipefail -o nounset`, quoted expansions, bash 3.2 (macOS) and BSD/GNU portable tools
  only (no `mkdir --parents`, `grep \s`, `realpath`). shellcheck `enable=all`, shfmt. Fix the warning, do not silence it.
- The script refuses (exit 1, message on stderr) on a dirty git tree, a missing `Cargo.toml`, an existing
  `[workspace]` or an existing target folder. Keep these refusals and cover each in `tests/smoke.sh`.
- Behaviour changes update the README and `CHANGELOG.md` (Keep a Changelog, `Unreleased` section).
- Release: the `release` workflow tags and publishes when `CHANGELOG.md` on `main` has a version without a tag
  (`scripts/release.sh`: stamped script, `SHA256SUMS`, build provenance attestation, notes from the changelog
  section). Never tag by hand; there is no package registry. The version lives only in `CHANGELOG.md`; the script
  keeps `version="0.0.0-dev"`, which only the release stamps.
- A behaviour change updates the golden files (`just q-golden-update`) in the same commit; a new kind of crate gets a
  fixture in `tests/fixtures/`. Fixtures use invented names and need no network (path dependencies only).
- The gate runs the tests on Linux (the runner's bash and a real bash 3.2, `tests/bash32.sh`) and Windows (Git Bash).
  macOS (`/bin/bash` 3.2, BSD tools) runs nightly and before a release (`macos.yml`), never in the gate. The test
  steps live once, in `.github/actions/tests`. Keep `.gitattributes` LF-only.
- CI actions are pinned to a full commit SHA with a `# vX.Y.Z` comment; Dependabot keeps them and the hooks current.
- Small personal repo: no review is needed, but `main` takes a change only by a pull request with the required check
  `gate`; conventional commits.
- Change repo files with the Edit and Write tools, never `cat >`, `sed -i` or a heredoc through Bash: the command guard
  denies them and every denial costs a turn. For a change in many files, Write a script and run it. Reasons:
  [practices/agent-instructions.md](https://github.com/evocaslab/hq/blob/main/practices/agent-instructions.md).
- Conformance: edit-rule-present, dev-flow
- Development flow: this repo follows [HQ dev-flow](https://github.com/evocaslab/hq/blob/main/practices/dev-flow.md)
  (kind: library-like tool, one released script, no package registry; no T1; release by
  `release.yml`, tag `vX.Y.Z`); its path is the Atlas model `docs/architecture/dev-flow/`, updated with any change to a
  hook, workflow or release step.
- T0 commit: the `prek` commit hooks. T1 push: none. T2 landing: a pull request with the required check `gate`. T3 after
  merge: `ci.yml` on `main`; `release.yml` when `CHANGELOG.md` changes. T4 nightly: `nightly.yml` (hooks, smoke and
  golden tests, a history secret scan; daily) and `macos.yml` (the tests on macOS; daily, and before every release).
  A red T3 or T4 blocks a deploy and a release tag, never a landing.
- A refusal at commit or landing is fixed at its cause on the branch, then run again. Never `--no-verify` or `SKIP=`,
  never a hand-written push to main; a weakened gate needs a `Gate-change:` line.
- WIP is committed and pushed to the work branch too. An unlanded or WIP branch merges `origin/main` first, then
  continues, and lands only by the dev flow.
- `needs.yaml` states what the repo needs per context (run, develop, test, ci, release); add a need in the same commit
  that introduces it. `needs` is an installed app (`evocaslab-needs`, pinned where the hooks call it). The README "Needs" table is generated by
  `needs render`; the `needs-fresh` hook checks it.
  [HQ needs-by-context](https://github.com/evocaslab/hq/blob/main/practices/needs-by-context.md)

## Practices

Reasoning lives in HQ; these are the binding short versions.

- To find HQ practices or backlog items, call the `hq` MCP tools first (`practices_for`, `practices_get`,
  `practices_search`, `backlog_list`, `backlog_get`; load them with ToolSearch `hq`); fall back to the HQ checkout's
  files and `just` when the server is not connected.
  [Reasoning](https://github.com/evocaslab/hq/blob/main/practices/agent-instructions.md#use-the-mcp-for-practices-and-tasks).
- [quality-gate](https://github.com/evocaslab/hq/blob/main/practices/quality-gate.md)
- [just-task-runner](https://github.com/evocaslab/hq/blob/main/practices/just-task-runner.md)
- [agent-instructions](https://github.com/evocaslab/hq/blob/main/practices/agent-instructions.md)
- [supply-chain-security](https://github.com/evocaslab/hq/blob/main/practices/supply-chain-security.md)
- [releases-and-versions](https://github.com/evocaslab/hq/blob/main/practices/releases-and-versions.md)
- [testing](https://github.com/evocaslab/hq/blob/main/practices/testing.md)
- [gitignore-and-ide](https://github.com/evocaslab/hq/blob/main/practices/gitignore-and-ide.md)
