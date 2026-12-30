#!/usr/bin/env bash
# Put a real bash 3.2 (the macOS system bash version) on a Linux x86_64 machine, from the official `bash:3.2` image
# pinned by digest; needs docker. The binary, its musl loader and its one library are copied into DIR, and DIR/bash
# is the shell to use: the GNU tools stay those of the machine.
#
# Usage: tests/bash32.sh DIR     prints the path of DIR/bash, for RCTW_BASH

set -o errexit
set -o pipefail
set -o nounset

image="bash:3.2@sha256:cf0cad9724a4ef6abc3a94e83bb3b7622770ed3063f4a4827339c0ab62d2b643"

[[ $# -eq 1 ]] || {
  echo "usage: tests/bash32.sh DIR" >&2
  exit 1
}
mkdir -p "$1"
dir="$(cd "$1" && pwd -P)"

container="$(docker create "${image}")"
trap 'docker rm "${container}" >/dev/null' EXIT
docker cp --follow-link "${container}:/usr/local/bin/bash" "${dir}/bash.bin"
docker cp --follow-link "${container}:/lib/ld-musl-x86_64.so.1" "${dir}/ld-musl-x86_64.so.1"
docker cp --follow-link "${container}:/usr/lib/libncursesw.so.6" "${dir}/libncursesw.so.6"

# The machine has no musl: start bash through its own loader. --argv0 keeps $BASH pointing at this wrapper.
printf '#!/bin/sh\nexec "%s/ld-musl-x86_64.so.1" --library-path "%s" --argv0 "%s/bash" "%s/bash.bin" "$@"\n' \
  "${dir}" "${dir}" "${dir}" "${dir}" >"${dir}/bash"
chmod +x "${dir}/bash"

# shellcheck disable=SC2016 # expanded by the bash under test, not here
version="$("${dir}/bash" -c 'echo "${BASH_VERSION}"')"
[[ ${version} == 3.2.* ]] || {
  echo "error: expected bash 3.2, got ${version}" >&2
  exit 1
}
echo "bash ${version}" >&2
echo "${dir}/bash"
