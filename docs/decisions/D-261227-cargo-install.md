---
id: D-261227-cargo-install
status: accepted
date: 2026-12-27
reopen_when: the maintainer approves release binaries or a crates.io publish, or the script is to be retired
---

# A Rust port, installed with `cargo install` from the repository

## Context

Public tools that are not written in Rust are to move to Rust. This one is a bash script released as a single file
([D-261128-download-then-run](D-261128-download-then-run.md)), and a Rust rewrite reopens
[D-261223-cargo-subcommand](D-261223-cargo-subcommand.md). The choice of distribution was delegated: port it and
support `cargo install` only; release binaries need the maintainer's yes.

## Considered options

| Option                                  | Why chosen or not                                |
| --------------------------------------- | ------------------------------------------------ |
| **`cargo install --locked --git` only** | no release binaries, nothing permanent published |
| Release binaries                        | not chosen: they need the maintainer's yes       |
| A crates.io publish                     | not chosen: a published version is permanent     |

For reading `Cargo.toml`, the port keeps the script's line-based reading so that both give equal results; a TOML parser
is possible once the script is retired.

## Decision

- The port lives in `src/`, with no dependencies. Package `evocaslab-crate-to-workspace`, commands
  `cargo-crate-to-workspace` (`cargo crate-to-workspace`) and `evocaslab-crate-to-workspace`.
- The install route is `cargo install --locked --git`. No release binaries and no crates.io publish
  (`publish = false`): a published version is permanent.
- The script stays and is still the released file. Both must pass the same smoke and golden tests, and
  `tests/parity.sh` compares their results file for file.
- To keep that equality the port follows the script's line-based reading of `Cargo.toml` instead of a TOML parser.

## Consequences

- Good: Windows users no longer need Git Bash for the installed command; undoing the port is deleting `src/`.
- Bad: two implementations; every change to the conversion rules is made twice, until the script is retired.
- Bad: `cargo install` compiles code the user has not read, unlike the download-then-run route.
- The line-based reading has the script's limits (for example, a single-quoted string is not read). Replacing it with a
  TOML parser is possible once the script is retired.
