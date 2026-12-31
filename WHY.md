# Why rust_crate_to_workspace

A Rust project often starts as one crate at the root of its repository. Moving it into a members folder by hand means
`git mv` of the right files, a new workspace `Cargo.toml`, root-only tables moved up and relative `path` dependencies
fixed. `rust_crate_to_workspace` does that in one run and stages the result for review.

## When not to use it

- The crate can stay at the root: add a `[workspace]` table to its `Cargo.toml` and nothing has to move.
- The project is not a git repository. The tool moves with `git mv` and requires a clean tree.
- You want to split one crate into several. It moves the crate whole.

## Compared with

Checked on 2026-12-31.

| Alternative                                                                 | Best at                                                                          | Pick it instead when                                                                                      |
| --------------------------------------------------------------------------- | -------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| [Cargo, by hand](https://doc.rust-lang.org/cargo/reference/workspaces.html) | No extra tool                                                                    | The root package stays in place, or the crate has no tests, path dependencies or profiles to take care of |
| [cargo-workspaces](https://github.com/pksunkara/cargo-workspaces)           | `init` writes `members` from the crates it finds; then versioning and publishing | The crates are already where you want them. `init` moves no file                                          |
| [cargo-wsinit](https://crates.io/crates/cargo-wsinit)                       | Writes or updates the workspace `Cargo.toml`                                     | The same case; its last release is 0.1.4 (2021)                                                           |
| [cargo-autoinherit](https://github.com/mainmatter/cargo-autoinherit)        | Moves shared dependencies to `[workspace.dependencies]`                          | You already have a workspace. It is a good step after this tool                                           |
| [cargo-crate-split](https://github.com/zenide/cargo-crate-split)            | Proposes how to split a large crate without dependency cycles                    | You are deciding which modules become crates; it changes no source                                        |

Cargo has no command for the move: [cargo#7713](https://github.com/rust-lang/cargo/issues/7713) asked for one and was
closed, with the advice to try it as a plugin.

This tool exists for the move itself: files moved with `git mv`, the resolver the edition implied, `[profile.*]`,
`[patch.*]` and `[replace]` taken to the root, relative path dependencies rewritten, a dry run, and refusals before
anything moves.

## What stays out

It stages and never commits, runs no `cargo` build, and does not split crates or share dependencies.

## Sources

Searched on crates.io: workspace convert crate; crate to workspace; and on the web: convert a single Rust crate to a
Cargo workspace. Read on 2026-12-31: the source of
[`cargo workspaces init`](https://github.com/pksunkara/cargo-workspaces/blob/master/cargo-workspaces/src/init.rs) and
of [cargo-wsinit 0.1.4](https://crates.io/crates/cargo-wsinit/0.1.4), the
[cargo-crate-split README](https://github.com/zenide/cargo-crate-split), the
[cargo-autoinherit repository](https://github.com/mainmatter/cargo-autoinherit) and cargo#7713. Other tools may exist.
