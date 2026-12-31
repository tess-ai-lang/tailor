#!/usr/bin/env bash
# Tailor CLI executable build script (tessc 0.6.29+)
#
# Usage (bash on POSIX, or Git Bash / MSYS2 on Windows):
#   ./build.sh [-o|--output-dir dist/linux64] [-p|--platform win|posix]
#
# Compiles src/main.tess in static plugin mode using the root tess.toml manifest.
# The selected platform maps to a tessc target triple (win ->
# x86_64-pc-windows-msvc, posix -> x86_64-unknown-linux-gnu) and is passed as
# --target so tessc merges the matching [build.<triple>] table. Plugin bridge
# builds only support the host target (cross-target fails with E4020).
# Runtime files (OpenSSL 3 DLLs and CA certificate bundle) are declared in
# the target-specific tess.toml [build.<triple>] copy lists and copied to the
# output directory by tessc during compilation; this script does not copy any
# files itself.
# Prints the command text of each step before executing it. Any failure aborts
# the build.

set -u

show_step() {
    printf '> %s\n' "$1"
}

die() {
    printf '%s\n' "$1" >&2
    exit 1
}

usage() {
    printf '%s\n' \
        "Usage: ./build.sh [-o|--output-dir <dir>] [-p|--platform win|posix]"
}

if [ "${OS:-}" = "Windows_NT" ]; then
    platform="win"
else
    platform="posix"
fi
output_dir="dist/linux64"

while [ $# -gt 0 ]; do
    case "$1" in
        -o|--output-dir)
            [ $# -ge 2 ] || die "Missing value for $1"
            output_dir="$2"
            shift 2
            ;;
        --output-dir=*)
            output_dir="${1#*=}"
            shift
            ;;
        -p|--platform)
            [ $# -ge 2 ] || die "Missing value for $1"
            platform="$2"
            shift 2
            ;;
        --platform=*)
            platform="${1#*=}"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            usage >&2
            die "Unknown argument: $1"
            ;;
    esac
done

if [ "$platform" != "win" ] && [ "$platform" != "posix" ]; then
    die "Invalid platform: $platform (expected win or posix)"
fi
[ -n "$output_dir" ] || die "OutputDir must not be empty"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="${script_dir}"
case "$output_dir" in
    /*) ;;
    *) output_dir="$repo_root/$output_dir" ;;
esac
# Strip trailing slashes (except when output_dir is the filesystem root).
while [ "${#output_dir}" -gt 1 ] && [ "${output_dir%/}" != "$output_dir" ]; do
    output_dir="${output_dir%/}"
done

show_step "command -v tessc"
if ! command -v tessc >/dev/null 2>&1; then
    die "tessc not found in PATH"
fi

manifest="$repo_root/tess.toml"
read_package_field() {
    local key="$1"
    awk -v key="$key" '
        /^[[:space:]]*\[/ {
            in_pkg = ($0 ~ /^[[:space:]]*\[package\][[:space:]]*$/)
            next
        }
        in_pkg && $0 ~ ("^[[:space:]]*" key "[[:space:]]*=[[:space:]]*\"[^\"]+\"") {
            line = $0
            sub(/^[^"]*"/, "", line)
            sub(/".*$/, "", line)
            print line
            exit
        }
    ' "$manifest"
}

[ -f "$manifest" ] || die "manifest not found: $manifest"
package_name="$(read_package_field name)"
[ -n "$package_name" ] || die "package name not found in [package] section of $manifest"
version="$(read_package_field version)"
[ -n "$version" ] || die "package version not found in [package] section of $manifest"

if [ "$platform" = "win" ]; then
    target="x86_64-pc-windows-msvc"
    exe_name="$package_name.exe"
else
    target="x86_64-unknown-linux-gnu"
    exe_name="$package_name"
fi
exe="$output_dir/$exe_name"

show_step "mkdir -p \"$output_dir\""
mkdir -p "$output_dir" || die "failed to create output directory: $output_dir"
if [ -e "$exe" ]; then
    show_step "rm -f \"$exe\""
    rm -f "$exe" || die "failed to remove existing executable: $exe"
fi

show_step "cd \"$repo_root\""
cd "$repo_root" || die "failed to change directory: $repo_root"

show_step "tessc build --target $target --plugin-mode=static -o \"$exe\" \"src/main.tess\""
if ! tessc build --target "$target" --plugin-mode=static -o "$exe" "src/main.tess"; then
    die "tessc build failed"
fi
[ -f "$exe" ] || die "tessc build failed"

size="$(stat -c %s "$exe" 2>/dev/null || stat -f %z "$exe")"

printf 'Tailor CLI executable built\n'
printf '  package  : %s\n' "$package_name"
printf '  version  : %s\n' "$version"
printf '  platform : %s\n' "$platform"
printf '  exe      : %s\n' "$exe"
printf '  size     : %s bytes\n' "$size"
