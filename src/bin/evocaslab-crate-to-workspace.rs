//! The same tool under its collision-proof name.

fn main() -> std::process::ExitCode {
    crate_to_workspace::main("evocaslab-crate-to-workspace", std::env::args_os().skip(1))
}
