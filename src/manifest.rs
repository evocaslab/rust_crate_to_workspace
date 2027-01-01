//! Reading and rewriting `Cargo.toml` as text.
//!
//! These are the rules of `scripts/rust_crate_to_workspace.sh`, line by line, so that both write the same bytes
//! (`tests/parity.sh`). A TOML serialiser would move comments and blank lines. Change the two together.

/// Keys of `[package]` that `--inherit` moves to `[workspace.package]`.
const SHARED_KEYS: [&str; 5] = [
    "edition",
    "license",
    "rust-version",
    "repository",
    "authors",
];

const DEPENDENCY_TABLES: [&str; 5] = [
    "dependencies",
    "dev-dependencies",
    "dev_dependencies",
    "build-dependencies",
    "build_dependencies",
];

/// The space characters of POSIX `[[:space:]]`.
const SPACE: [char; 6] = [' ', '\t', '\r', '\n', '\x0b', '\x0c'];

/// Lines without their `\n`; a `\r` stays part of the line.
fn lines(text: &str) -> impl Iterator<Item = &str> {
    text.split_terminator('\n')
}

fn unindented(line: &str) -> &str {
    line.trim_start_matches(SPACE)
}

fn is_header(line: &str) -> bool {
    unindented(line).starts_with('[')
}

/// The text after `key =`, when the line sets that key.
fn value_of<'a>(line: &'a str, key: &str) -> Option<&'a str> {
    let rest = unindented(line)
        .strip_prefix(key)?
        .trim_start_matches(SPACE);
    Some(rest.strip_prefix('=')?.trim_start_matches(SPACE))
}

/// The content of the basic (`"`) or literal (`'`) string that `value` starts with.
fn quoted(value: &str) -> Option<&str> {
    let quote = value.chars().next().filter(|c| matches!(c, '"' | '\''))?;
    value.strip_prefix(quote)?.split(quote).next()
}

/// Lines of the `[package]` table, its header included.
fn package_lines(text: &str) -> impl Iterator<Item = &str> {
    lines(text)
        .scan(false, |in_package, line| {
            if is_header(line) {
                *in_package = unindented(line).starts_with("[package]");
            }
            Some((*in_package, line))
        })
        .filter_map(|(in_package, line)| in_package.then_some(line))
}

pub(crate) fn has_workspace(text: &str) -> bool {
    lines(text).any(|line| {
        unindented(line)
            .strip_prefix('[')
            .and_then(|rest| rest.trim_start_matches(SPACE).strip_prefix("workspace"))
            .is_some_and(|rest| rest.trim_start_matches(SPACE).starts_with([']', '.']))
    })
}

pub(crate) fn crate_name(text: &str) -> Option<&str> {
    package_lines(text)
        .find_map(|line| value_of(line, "name").and_then(quoted))
        .filter(|name| !name.is_empty())
}

/// The workspace resolver that keeps the crate's feature resolution: its own `resolver`, else its edition's.
pub(crate) fn resolver(text: &str) -> &'static str {
    let explicit = package_lines(text).find_map(|line| value_of(line, "resolver").and_then(quoted));
    match explicit {
        Some("1") => return "1",
        Some("2") => return "2",
        Some("3") => return "3",
        _ => {}
    }
    let edition = package_lines(text)
        .find_map(|line| value_of(line, "edition").and_then(quoted))
        .unwrap_or_default();
    match edition {
        "2015" | "2018" | "" => "1",
        "2021" => "2",
        _ => "3",
    }
}

/// Whether `[package]` names its README or turns it off; `readme = true` asks for the automatic one, as no key does.
pub(crate) fn has_readme_key(text: &str) -> bool {
    package_lines(text)
        .filter_map(|line| value_of(line, "readme"))
        .any(|value| value.split('#').next().unwrap_or_default().trim() != "true")
}

/// `build` and `readme` of `[package]`, `path` of every target table, in file order.
pub(crate) fn manifest_paths(text: &str) -> Vec<(&'static str, &str)> {
    let mut keys: &[&'static str] = &[];
    let mut found = Vec::new();
    for line in lines(text) {
        if is_header(line) {
            let header = unindented(line);
            keys = if header.starts_with("[package]") {
                &["build", "readme"]
            } else if ["[lib]", "[[bin]", "[[example]", "[[test]", "[[bench]"]
                .iter()
                .any(|target| header.starts_with(target))
            {
                &["path"]
            } else {
                &[]
            };
            continue;
        }
        for &key in keys {
            if let Some(value) = value_of(line, key).and_then(quoted) {
                found.push((key, value));
            }
        }
    }
    found
}

/// Split into the root-only tables (`[profile.*]`, `[patch.*]`, `[replace]`) and the member's manifest.
pub(crate) fn split(text: &str) -> (String, String) {
    let mut root_only = false;
    let (mut root, mut member) = (String::new(), String::new());
    for line in lines(text) {
        if is_header(line) {
            let header = unindented(line);
            root_only = ["[profile]", "[profile.", "[patch]", "[patch.", "[replace]"]
                .iter()
                .any(|table| header.starts_with(table));
        }
        let target = if root_only { &mut root } else { &mut member };
        target.push_str(line);
        target.push('\n');
    }
    (without_final_newlines(root), without_final_newlines(member))
}

fn without_final_newlines(mut text: String) -> String {
    text.truncate(text.trim_end_matches('\n').len());
    text
}

/// Drop blank lines at the end (left by the tables that moved out) and empty the blank ones in between.
pub(crate) fn trim_blank_end(text: &str) -> String {
    let mut out = String::new();
    let mut blank = 0;
    for line in text.split('\n') {
        if line.chars().all(|c| c == ' ' || c == '\t') {
            blank += 1;
            continue;
        }
        out.extend(std::iter::repeat_n('\n', blank));
        blank = 0;
        out.push_str(line);
        out.push('\n');
    }
    without_final_newlines(out)
}

fn is_dependency_header(header: &str) -> bool {
    let Some(rest) = header.strip_prefix('[') else {
        return false;
    };
    rest.match_indices(']').any(|(end, _)| {
        let name = &rest[..end];
        DEPENDENCY_TABLES.iter().any(|table| {
            name.match_indices(table).any(|(start, _)| {
                let after = &name[start + table.len()..];
                (start == 0 || name[..start].ends_with('.'))
                    && (after.is_empty() || after.starts_with('.'))
            })
        })
    })
}

/// The byte offset just past the opening quote of the next `path = "` or `path = '`.
fn next_path_string(text: &str) -> Option<usize> {
    text.match_indices("path").find_map(|(start, key)| {
        let bounded = text[..start]
            .chars()
            .next_back()
            .is_none_or(|c| SPACE.contains(&c) || c == '{' || c == ',' || c == '.');
        if !bounded {
            return None;
        }
        let after_key = &text[start + key.len()..];
        let value = after_key
            .trim_start_matches(SPACE)
            .strip_prefix('=')?
            .trim_start_matches(SPACE)
            .strip_prefix(['"', '\''])?;
        Some(text.len() - value.len())
    })
}

fn is_absolute(path: &str) -> bool {
    let drive = path.as_bytes();
    path.starts_with('/') || (drive.len() > 1 && drive[0].is_ascii_alphabetic() && drive[1] == b':')
}

/// Prefix every relative `path` dependency with `prefix`. Returns the new text and how many were rewritten.
pub(crate) fn rewrite_path_dependencies(text: &str, prefix: &str) -> (String, usize) {
    let mut in_dependencies = false;
    let mut rewritten = 0;
    let mut out = String::new();
    for line in lines(text) {
        let mut rest = line;
        if is_header(line) {
            in_dependencies = is_dependency_header(unindented(line));
        } else if in_dependencies {
            while let Some(end) = next_path_string(rest) {
                out.push_str(&rest[..end]);
                rest = &rest[end..];
                if !is_absolute(rest) {
                    out.push_str(prefix);
                    rewritten += 1;
                }
            }
        }
        out.push_str(rest);
        out.push('\n');
    }
    (without_final_newlines(out), rewritten)
}

/// Remove the strings quoted by `quote`; an unterminated quote stays.
fn without_strings(line: &str, quote: char, backslash: bool) -> String {
    let mut out = String::new();
    let mut rest = line;
    while let Some(start) = rest.find(quote) {
        out.push_str(&rest[..start]);
        let body = &rest[start + 1..];
        let mut escaped = false;
        let end = body.char_indices().find_map(|(index, c)| {
            if escaped {
                escaped = false;
            } else if backslash && c == '\\' {
                escaped = true;
            } else if c == quote {
                return Some(index);
            }
            None
        });
        if let Some(end) = end {
            rest = &body[end + 1..];
        } else {
            out.push(quote);
            rest = body;
        }
    }
    out.push_str(rest);
    out
}

/// Brackets opened minus closed, not counting the ones inside strings and comments.
fn opened(line: &str) -> i64 {
    let code = without_strings(&without_strings(line, '"', true), '\'', false);
    let code = code.split('#').next().unwrap_or_default();
    code.chars()
        .map(|c| match c {
            '[' => 1,
            ']' => -1,
            _ => 0,
        })
        .sum()
}

pub(crate) struct Inherited {
    /// The member's manifest, each shared key replaced by `key.workspace = true`.
    pub member: String,
    /// The original lines, for `[workspace.package]`.
    pub shared: String,
    /// The names of the moved keys.
    pub keys: Vec<&'static str>,
}

pub(crate) fn inherit(text: &str) -> Inherited {
    let (mut member, mut shared) = (String::new(), String::new());
    let mut keys = Vec::new();
    let mut in_package = false;
    let mut depth = 0;
    for line in lines(text) {
        // The workspace manifest is written with LF endings.
        let lf_line = line.strip_suffix('\r').unwrap_or(line);
        if depth > 0 {
            depth += opened(line);
            shared.push_str(lf_line);
            shared.push('\n');
            continue;
        }
        if is_header(line) {
            in_package = unindented(line).starts_with("[package]");
        }
        let key = SHARED_KEYS
            .into_iter()
            .find(|key| in_package && value_of(line, key).is_some());
        if let Some(key) = key {
            depth = opened(line);
            shared.push_str(unindented(lf_line));
            shared.push('\n');
            member.push_str(key);
            member.push_str(".workspace = true");
            if line.ends_with('\r') {
                member.push('\r');
            }
            keys.push(key);
        } else {
            member.push_str(line);
        }
        member.push('\n');
    }
    Inherited {
        member: without_final_newlines(member),
        shared: without_final_newlines(shared),
        keys,
    }
}

pub(crate) fn has_include_or_exclude(text: &str) -> bool {
    lines(text)
        .any(|line| value_of(line, "include").is_some() || value_of(line, "exclude").is_some())
}

pub(crate) fn workspace(resolver: &str, folder: &str, shared: &str, root_only: &str) -> String {
    let mut out =
        format!("[workspace]\nresolver = \"{resolver}\"\n\nmembers = [\n    \"{folder}/*\",\n]\n");
    if !shared.is_empty() {
        out.push_str("\n[workspace.package]\n");
        out.push_str(shared);
        out.push('\n');
    }
    if !root_only.is_empty() {
        out.push('\n');
        out.push_str(root_only);
        out.push('\n');
    }
    without_final_newlines(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dependency_headers() {
        for header in [
            "[dependencies]",
            "[dependencies.sib]",
            "[target.'cfg(unix)'.dev-dependencies]",
            "[build_dependencies] # old spelling",
        ] {
            assert!(is_dependency_header(header), "{header}");
        }
        for header in ["[package]", "[[bin]]", "[my-dependencies]"] {
            assert!(!is_dependency_header(header), "{header}");
        }
    }

    #[test]
    fn only_relative_dependency_paths_are_rewritten() {
        let text = "[lib]\npath = \"src/a.rs\"\n[dependencies]\n\
                    a = { path = \"../a\" }\nb = { path=\"/b\" }\nc = { path = \"C:/c\" }";
        let (out, rewritten) = rewrite_path_dependencies(text, "../../");
        assert_eq!(rewritten, 1);
        assert_eq!(out, text.replace("\"../a\"", "\"../../../a\""));
    }

    #[test]
    fn brackets_in_strings_and_comments_do_not_count() {
        assert_eq!(opened(r#"authors = [ "a [b", 'c]]', # ]]"#), 1);
    }

    #[test]
    fn a_multi_line_array_moves_as_a_whole() {
        let text = "[package]\nauthors = [\n    \"a\",\n]\nname = \"x\"";
        let inherited = inherit(text);
        assert_eq!(
            inherited.member,
            "[package]\nauthors.workspace = true\nname = \"x\""
        );
        assert_eq!(inherited.shared, "authors = [\n    \"a\",\n]");
    }

    #[test]
    fn literal_strings_are_read() {
        assert_eq!(crate_name("[package]\nname = 'x'"), Some("x"));
        let (out, rewritten) =
            rewrite_path_dependencies("[dependencies]\nsib.path = '../sib'", "../");
        assert_eq!(
            (out.as_str(), rewritten),
            ("[dependencies]\nsib.path = '../../sib'", 1)
        );
    }

    #[test]
    fn workspace_tables_count_as_a_workspace() {
        assert!(has_workspace("[ workspace.dependencies ]"));
        assert!(!has_workspace("[workspaces]"));
    }
}
