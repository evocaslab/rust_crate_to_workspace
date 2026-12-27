//! `cargo crate-to-workspace`.

fn main() -> std::process::ExitCode {
    // Cargo passes the subcommand's name as the first argument.
    let args = std::env::args_os()
        .skip(1)
        .enumerate()
        .filter(|(index, arg)| !(*index == 0 && arg == "crate-to-workspace"))
        .map(|(_, arg)| arg);
    crate_to_workspace::main("cargo crate-to-workspace", args)
}
