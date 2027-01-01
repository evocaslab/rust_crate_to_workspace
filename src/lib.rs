//! Turn a git repository that holds one Rust crate into a cargo workspace.
//!
//! The Rust port of `scripts/rust_crate_to_workspace.sh`: the same checks, the same messages and the same files.

mod manifest;

use std::ffi::OsString;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode};
use std::{env, fs};

const VERSION: &str = env!("CARGO_PKG_VERSION");

/// The package-owned paths that move with `Cargo.toml` (when they exist).
const MOVED: [&str; 5] = ["src", "tests", "benches", "examples", "build.rs"];

enum Failure {
    /// Wrong usage, exit 2.
    Usage(String),
    /// A check refused; nothing was changed.
    Refused(String),
    /// A step failed after the checks.
    Broken(String),
}

fn refused<T>(reason: impl Into<String>) -> Result<T, Failure> {
    Err(Failure::Refused(reason.into()))
}

fn broken(what: &str) -> impl FnOnce(std::io::Error) -> Failure + '_ {
    move |error| Failure::Broken(format!("{what}: {error}."))
}

struct Options {
    dry_run: bool,
    inherit: bool,
    repository: PathBuf,
    folder: String,
}

enum Request {
    Help,
    Version,
    Convert(Options),
}

/// Run with the arguments after the program name; `program` is what help and errors call the tool.
pub fn main(program: &str, args: impl IntoIterator<Item = OsString>) -> ExitCode {
    let done = parse(args).and_then(|request| match request {
        Request::Help => {
            print!("{}", usage(program));
            Ok(())
        }
        Request::Version => {
            println!("{program} {VERSION}");
            Ok(())
        }
        Request::Convert(options) => convert(&options),
    });
    match done {
        Ok(()) => ExitCode::SUCCESS,
        Err(Failure::Usage(reason)) => {
            eprintln!("error: {reason}\nTry '{program} --help'.");
            ExitCode::from(2)
        }
        Err(Failure::Refused(reason)) => {
            eprintln!("error: {reason} Nothing was changed.");
            ExitCode::FAILURE
        }
        Err(Failure::Broken(reason)) => {
            eprintln!("error: {reason}");
            ExitCode::FAILURE
        }
    }
}

fn usage(program: &str) -> String {
    format!(
        "{program} {VERSION}
Turn a git repository that holds one Rust crate into a cargo workspace.

Usage: {program} [options] [path_to_repo] [folder_for_members]

Arguments:
  path_to_repo        root of the crate's git repository (default: the current directory)
  folder_for_members  folder that gets the crate and holds future members (default: rust)

Options:
  -n, --dry-run  check everything and print the plan, change nothing
      --inherit  move edition, license, rust-version, repository and authors to [workspace.package] and inherit
                 them in the crate (Cargo 1.64+); for dependencies see cargo-autoinherit
  -h, --help     print this help
  -V, --version  print the version

The crate moves to <folder_for_members>/<crate_name>/ with git mv; a workspace Cargo.toml is written and
everything is staged, never committed: review with 'git diff --cached', then commit.
It refuses (exit 1) on a dirty git tree, a missing Cargo.toml, an existing [workspace], an existing target
folder, or a manifest path that points outside the moved files. Wrong usage exits 2.
"
    )
}

fn parse(args: impl IntoIterator<Item = OsString>) -> Result<Request, Failure> {
    let (mut dry_run, mut inherit) = (false, false);
    let mut positional = Vec::new();
    let mut args = args.into_iter();
    while let Some(arg) = args.next() {
        match arg.to_str() {
            Some("-n" | "--dry-run") => dry_run = true,
            Some("--inherit") => inherit = true,
            Some("-h" | "--help") => return Ok(Request::Help),
            Some("-V" | "--version") => return Ok(Request::Version),
            Some("--") => positional.extend(args.by_ref()),
            Some(option) if option.starts_with('-') => {
                return Err(Failure::Usage(format!("unknown option '{option}'.")));
            }
            _ => positional.push(arg),
        }
    }
    if positional.len() > 2 {
        return Err(Failure::Usage(format!(
            "expected at most 2 arguments, got {}.",
            positional.len()
        )));
    }
    let mut positional = positional.into_iter();
    let repository = positional
        .next()
        .filter(|path| !path.is_empty())
        .map_or_else(|| PathBuf::from("."), PathBuf::from);
    let folder = positional
        .next()
        .filter(|folder| !folder.is_empty())
        .unwrap_or_else(|| "rust".into());
    Ok(Request::Convert(Options {
        dry_run,
        inherit,
        repository,
        folder: members_folder(folder)?,
    }))
}

fn members_folder(folder: OsString) -> Result<String, Failure> {
    let usage = |reason: &str| Failure::Usage(format!("the members folder {reason}."));
    let Ok(folder) = folder.into_string() else {
        return Err(usage("must be valid UTF-8"));
    };
    let folder = folder.trim_end_matches('/');
    if folder.is_empty() {
        return Err(usage("must not be empty"));
    }
    // `has_root` also catches `\x` and, with the prefix check, `C:\x` on Windows.
    let path = Path::new(folder);
    if path.has_root() || path.is_absolute() {
        return Err(usage("must be relative to the repository root"));
    }
    if folder.contains('\\') {
        return Err(usage("must use '/' as the separator"));
    }
    if folder.contains("//") {
        return Err(usage("must not contain '//'"));
    }
    if folder.split('/').any(|part| part == "." || part == "..") {
        return Err(usage("must not contain '.' or '..' parts"));
    }
    Ok(folder.to_owned())
}

fn git(args: &[&str]) -> Result<std::process::Output, Failure> {
    Command::new("git")
        .args(args)
        .output()
        .map_err(broken("cannot run git"))
}

/// Run a git command that changes the repository, its messages shown to the user.
fn git_change(args: &[&str]) -> Result<(), Failure> {
    let status = Command::new("git")
        .args(args)
        .status()
        .map_err(broken("cannot run git"))?;
    if status.success() {
        Ok(())
    } else {
        Err(Failure::Broken(format!("git {} failed.", args.join(" "))))
    }
}

/// Enter the repository and refuse anything that is not a clean git root with a crate.
fn check_repository(options: &Options) -> Result<String, Failure> {
    let shown = options.repository.display();
    if !options.repository.is_dir() {
        return refused(format!("'{shown}' is not a directory."));
    }
    env::set_current_dir(&options.repository).map_err(broken("cannot enter the repository"))?;
    let root = env::current_dir().map_err(broken("cannot read the current directory"))?;
    let root = root.display();
    if options.dry_run {
        println!("Dry run: checking {root}, nothing will change");
    } else {
        println!("Creating workspace in {root}");
    }

    if !git(&["rev-parse", "--is-inside-work-tree"])?
        .status
        .success()
    {
        return refused("Not a git repository.");
    }
    if !git(&["rev-parse", "--show-cdup"])?
        .stdout
        .trim_ascii()
        .is_empty()
    {
        return refused("Not the root of the git repository.");
    }
    let status = git(&["status", "--porcelain"])?;
    if !status.status.success() {
        return refused("Cannot read the git status.");
    }
    if !status.stdout.is_empty() {
        return refused("Git repository is dirty (commit or stash first).");
    }
    if !Path::new("Cargo.toml").is_file() {
        return refused("Cargo.toml not found.");
    }
    fs::read_to_string("Cargo.toml").map_err(broken("cannot read Cargo.toml"))
}

/// The README to copy into the crate; refuses a manifest path that would not move.
fn readme_to_copy(text: &str) -> Result<Option<String>, Failure> {
    let mut readme = None;
    for (kind, value) in manifest::manifest_paths(text) {
        let value = value.strip_prefix("./").unwrap_or(value);
        if value.split('/').any(|part| part == "..") {
            return refused(format!("{kind} = '{value}' points outside the crate."));
        }
        if value.starts_with('/') {
            return refused(format!("{kind} = '{value}' is an absolute path."));
        }
        let top = value.split('/').next().unwrap_or_default();
        if MOVED.contains(&top) {
            continue;
        }
        if kind != "readme" {
            return refused(format!(
                "{kind} = '{value}' is not in src, tests, benches, examples or build.rs, so it would not move."
            ));
        }
        readme = Some(value.to_owned());
    }
    // Without a `readme` key Cargo picks one of these next to the manifest.
    if !manifest::has_readme_key(text) {
        readme = ["README.md", "README.txt", "README"]
            .into_iter()
            .find(|candidate| Path::new(candidate).is_file())
            .map(str::to_owned);
    }
    Ok(readme.filter(|path| Path::new(path).is_file()))
}

/// A link would take the writes elsewhere: the manifest is rewritten and the crate is moved.
fn check_links(folder: &str) -> Result<(), Failure> {
    if Path::new("Cargo.toml").is_symlink() {
        return refused("Cargo.toml is a symbolic link; replace it with the file first.");
    }
    let mut walked = PathBuf::new();
    for part in folder.split('/') {
        walked.push(part);
        if walked.is_symlink() {
            return refused(format!(
                "'{}' is a symbolic link; choose a real folder.",
                walked.display()
            ));
        }
    }
    Ok(())
}

/// The paths of [`MOVED`] that git tracks: `git mv` fails on anything else, after earlier moves are done.
fn tracked_paths() -> Result<Vec<&'static str>, Failure> {
    let mut moved = Vec::new();
    for path in MOVED {
        if !git(&["ls-files", "--", path])?.stdout.is_empty() {
            moved.push(path);
        } else if Path::new(path).exists() {
            eprintln!("Warning: {path} has no file tracked by git; it stays where it is.");
        }
    }
    if !moved.contains(&"src") {
        return refused("src has no file tracked by git.");
    }
    if !git(&["ls-files", "--error-unmatch", "--", "Cargo.toml"])?
        .status
        .success()
    {
        return refused("Cargo.toml is not tracked by git.");
    }
    Ok(moved)
}

/// `git add` refuses an ignored path, which would stop the run after the files had moved.
fn check_ignored(crate_folder: &str, readme: Option<&str>) -> Result<(), Failure> {
    for file in ["Cargo.toml"].into_iter().chain(readme) {
        let target = format!("{crate_folder}/{file}");
        if git(&["check-ignore", "-q", "--", &target])?
            .status
            .success()
        {
            return refused(format!("'{target}' is ignored by git (check .gitignore)."));
        }
    }
    Ok(())
}

/// The two manifests and what goes into them.
struct Plan {
    crate_folder: String,
    moved: Vec<&'static str>,
    readme: Option<String>,
    member: String,
    workspace: String,
}

fn plan(options: &Options, text: &str) -> Result<Plan, Failure> {
    if manifest::has_workspace(text) {
        return refused("Workspace already exists.");
    }
    let Some(name) = manifest::crate_name(text) else {
        return refused("No [package] name in Cargo.toml.");
    };
    if !name
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
    {
        return refused(format!("[package] name '{name}' is not a crate name."));
    }
    println!("Name of the crate is: '{name}'");

    let crate_folder = format!("{}/{name}", options.folder);
    if Path::new(&crate_folder).exists() {
        return refused(format!("'{crate_folder}' already exists."));
    }
    if !Path::new("src").is_dir() {
        return refused("src folder not found.");
    }
    check_links(&options.folder)?;
    let moved = tracked_paths()?;
    let top = options.folder.split('/').next().unwrap_or_default();
    if moved.contains(&top) {
        return refused(format!(
            "the members folder '{}' is inside a path that moves.",
            options.folder
        ));
    }
    let readme = readme_to_copy(text)?;
    check_ignored(&crate_folder, readme.as_deref())?;

    let (root_only, member) = manifest::split(text);
    // Relative `path` dependencies now resolve from the member folder: one `../` per added level.
    let prefix = "../".repeat(crate_folder.split('/').count());
    let (member, rewritten) = manifest::rewrite_path_dependencies(&member, &prefix);
    if rewritten > 0 {
        eprintln!("Rewrote {rewritten} path dependencies (prefix {prefix})");
    }
    let mut member = manifest::trim_blank_end(&member);

    let (mut shared, mut keys) = (String::new(), Vec::new());
    if options.inherit {
        let inherited = manifest::inherit(&member);
        (member, shared, keys) = (inherited.member, inherited.shared, inherited.keys);
    }
    let workspace = manifest::workspace(
        manifest::resolver(text),
        &options.folder,
        &shared,
        &root_only,
    );

    if manifest::has_include_or_exclude(&member) {
        eprintln!(
            "Warning: Cargo.toml has include/exclude; its globs now match from {crate_folder}/, check them."
        );
    }
    if !root_only.is_empty() {
        println!(
            "Moving the root-only tables ([profile.*], [patch.*], [replace]) to the workspace Cargo.toml"
        );
    }
    if !keys.is_empty() {
        println!("Inheriting from [workspace.package]: {}", keys.join(", "));
    } else if options.inherit {
        println!(
            "Nothing to inherit: [package] has no edition, license, rust-version, repository or authors"
        );
    }
    Ok(Plan {
        crate_folder,
        moved,
        readme,
        member,
        workspace,
    })
}

fn print_indented(text: &str) {
    for line in text.split('\n') {
        if line.chars().all(|c| c == ' ' || c == '\t') {
            println!("{line}");
        } else {
            println!("    {line}");
        }
    }
}

fn convert(options: &Options) -> Result<(), Failure> {
    let text = check_repository(options)?;
    let Plan {
        crate_folder,
        moved,
        readme,
        member,
        workspace,
    } = plan(options, &text)?;
    let dry_run = options.dry_run;

    println!("Moving crate to {crate_folder}");
    if dry_run {
        println!("would run: mkdir -p {crate_folder}");
    } else {
        fs::create_dir_all(&crate_folder).map_err(broken("cannot create the crate folder"))?;
    }
    let destination = format!("{crate_folder}/");
    for path in moved.into_iter().chain(["Cargo.toml"]) {
        if dry_run {
            println!("would run: git mv -- {path} {destination}");
        } else {
            git_change(&["mv", "--", path, &destination])?;
        }
    }

    let copy = readme.map(|readme| {
        let target = format!("{crate_folder}/{readme}");
        (readme, target)
    });
    if let Some((readme, target)) = &copy {
        println!("Copying {readme} (readme) into the crate; the original stays");
        let parent = target.rsplit_once('/').map_or(".", |(parent, _)| parent);
        if dry_run {
            println!("would run: mkdir -p {parent}");
            println!("would run: cp -- {readme} {target}");
        } else {
            fs::create_dir_all(parent).map_err(broken("cannot create the readme folder"))?;
            fs::copy(readme, target).map_err(broken("cannot copy the readme"))?;
        }
    }

    let member_manifest = format!("{crate_folder}/Cargo.toml");
    if dry_run {
        println!("would write {member_manifest}:");
        print_indented(&member);
        println!("would write Cargo.toml:");
        print_indented(&workspace);
        println!("Dry run done: nothing was changed.");
        return Ok(());
    }

    fs::write(&member_manifest, format!("{member}\n"))
        .map_err(broken("cannot write the crate's Cargo.toml"))?;
    fs::write("Cargo.toml", format!("{workspace}\n"))
        .map_err(broken("cannot write the workspace Cargo.toml"))?;
    if let Some((_, target)) = &copy {
        git_change(&["add", "--", target])?;
    }
    git_change(&["add", "--", &member_manifest, "Cargo.toml"])?;
    println!("Done. Review with 'git diff --cached', run 'cargo check --workspace', then commit.");
    Ok(())
}
