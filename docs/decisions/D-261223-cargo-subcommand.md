---
id: D-261223-cargo-subcommand
status: accepted
date: 2026-12-23
reopen_when: 25 stars, 100 script downloads of one release, 3 requests for `cargo install`, or a Rust rewrite
---

# No cargo subcommand on crates.io for now; use the cheap ways to be found

## Context

Rust users look for tools on crates.io and expect `cargo install`. This tool is one bash script, published as a
GitHub release asset ([D-261128-download-then-run](D-261128-download-then-run.md)). The question is whether to offer
it as `cargo crate-to-workspace`. Each claim that carries the decision has a label: strong, moderate or weak evidence.

Demand:

- The need is real but modest. [cargo#7713][issue] has 10 thumbs-up, and a 2021 comment that explains the use case
  has 56. Cargo closed the issue in 2020: new commands have a high bar and can be prototyped as a plugin (strong).
- This repository shows almost no use yet: 1 star, 0 forks, and 4 downloads of the v0.3.0 script in 24 days, with our
  own possibly among them (strong for the counts).
- No crate that moves an existing crate into a workspace turned up in crates.io, GitHub and web searches (moderate:
  crates.io search is noisy).
- A crates.io page alone does not bring users: `cargo-wsinit`, the nearest neighbour, had 6 downloads in the last 90
  days; `cargo-autoinherit` had 3,380 (moderate: two examples, and `cargo-wsinit` was last updated in 2021).

## Drivers

- Rust users can find the tool where they already look
- one implementation of the conversion rules, covered by the golden tests
- it works on Linux, macOS and Windows as documented
- low upkeep for a small personal repo
- nothing permanent is published before there is demand

## Considered options

| Option                       | Fits the drivers             | Cost                        | Hard to undo | Evidence |
| ---------------------------- | ---------------------------- | --------------------------- | ------------ | -------- |
| **not now, cheap discovery** | partly: fewer people find it | under an hour               | no           | moderate |
| Rust port on crates.io       | yes, as the only version     | rewrite, crates.io release  | yes          | moderate |
| crate that embeds the script | no: often fails on Windows   | small crate, second release | yes          | strong   |
| script on PATH as `cargo-*`  | no: easier to run, not find  | a few lines, one smoke test | no           | strong   |

**Rust port.** The best end state for users: `cargo install`, and no need for bash or awk. Next to the script it
means two implementations of the same manifest rules (resolver, root-only tables, `--inherit`, path dependencies,
README, refusals), each change written and tested twice. So a port makes sense only as a replacement for the script
(moderate: judgment from the code). The golden files can check it, so it must print the same messages and keep the
manifest formatting.

**Crate that embeds the script.** One implementation, but `cargo install` would promise more than it delivers. The
option the Git for Windows installer recommends puts only Git wrappers on `PATH`, not `bash`, so a program started
from PowerShell cannot count on finding it (strong). The user also no longer reads the script before running it, which
was the point of D-261128.

**Script on PATH.** Cargo runs any executable named `cargo-<name>` on `PATH`, so Linux and macOS need no crate. It
fails today, because cargo passes `crate-to-workspace` as the first argument and the script takes it for the
repository path (strong; dropping that argument is untested). On Windows cargo looks for `cargo-<name>.exe` (strong).
It does not help anyone find the tool. It is the first step if a user asks for the cargo spelling.

## Decision

In the context of a one-file bash tool with almost no measured use, facing the wish to be found by Rust users, we
chose to publish nothing on crates.io for now and to use the cheap ways to be found, over a Rust port, a crate that
embeds the script and a script on `PATH`, to keep one implementation and publish nothing permanent, accepting that
people who search only crates.io will not find the tool.

Cheap discovery:

1. One comment on [cargo#7713][issue] (closed, not locked), saying what the tool does beyond the scripts posted there
   and that it is ours. The maintainer posts it or approves the text.
2. GitHub topics `cargo`, `workspace`, `monorepo` and `refactoring`, next to the current three. Not
   `cargo-subcommand`: it is not one.
3. The README uses the words people search for: convert a Rust crate to a Cargo workspace.
4. Not yet: awesome-rust, which asks for 50 stars, 2,000 crates.io downloads or a comparable measure (strong).

If the decision is reopened in favour of crates.io:

- Build the Rust port as the only implementation. The last script release stays available, without new features.
- Package `evocaslab-crate-to-workspace`, by the naming rule for public packages, with the commands
  `cargo-crate-to-workspace` and `evocaslab-crate-to-workspace`.
- Trusted publishing needs a crate that already exists, so the first publish uses a temporary API token, deleted once
  the trusted publisher is added (strong).

## Consequences

- Good: one implementation, and no registry account, token or second release path.
- Good: no permanent step; a published crate version cannot be overwritten.
- Bad: no `cargo install`, nothing on crates.io, and Windows users still need Git Bash.
- Risk: someone else may take the name `cargo-crate-to-workspace` (free on 2026-12-23). crates.io forbids crates that
  only hold a name, so we do not reserve it.

## Confirmation

Reopen when one of these is true. The numbers are our judgment, set well above today's values:

- the repository has 25 stars, or one release's script asset has 100 downloads
- three different people ask for `cargo install`, a cargo subcommand or Windows without bash
- a feature needs a real TOML parser, so the awk code would have to be rewritten anyway

Close the question for good if Cargo gets its own command for this. Check the counts when a release is cut:

```shell
gh api repos/evocaslab/rust_crate_to_workspace --jq .stargazers_count
gh api repos/evocaslab/rust_crate_to_workspace/releases --jq '.[] | .tag_name, (.assets[] | .name, .download_count)'
```

## Follow-up (2026-12-27)

The Rust rewrite that reopens this record exists. [D-261227-cargo-install](D-261227-cargo-install.md) replaces the
"publish nothing" choice for `cargo install --git`; crates.io stays unpublished. Unlike the plan above, the script
stays next to the port for now.

## Sources

All read on 2026-12-23.

- [cargo#7713][issue]: reactions, the closing comment, a [2021 comment][comment]
- GitHub API for this repository: stars, forks, release downloads
- crates.io API: name checks, searches, downloads of [cargo-wsinit](https://crates.io/crates/cargo-wsinit) and
  [cargo-autoinherit](https://crates.io/crates/cargo-autoinherit)
- [Cargo book: custom subcommands](https://doc.rust-lang.org/cargo/reference/external-tools.html#custom-subcommands)
- [Cargo source, `main.rs`](https://github.com/rust-lang/cargo/blob/master/src/bin/cargo/main.rs): the `.exe` suffix
- [Cargo book: publishing](https://doc.rust-lang.org/cargo/reference/publishing.html): a publish is permanent
- [crates.io policies](https://crates.io/policies): name squatting, deletion
- [crates.io trusted publishing](https://crates.io/docs/trusted-publishing): prerequisites
- [Git for Windows installer source](https://github.com/git-for-windows/build-extra/blob/main/installer/install.iss):
  the `PATH` options
- [awesome-rust: contributing](https://github.com/rust-unofficial/awesome-rust/blob/main/CONTRIBUTING.md)
- Local test: the script on `PATH` as `cargo-crate-to-workspace`, Linux, cargo 1.100.0

[issue]: https://github.com/rust-lang/cargo/issues/7713
[comment]: https://github.com/rust-lang/cargo/issues/7713#issuecomment-873772412
