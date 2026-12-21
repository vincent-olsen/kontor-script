#!/usr/bin/env bash
# kontor installer
#
#   curl -fsSL https://raw.githubusercontent.com/vincent-olsen/kontor-script/main/install.sh | bash
#
# What it does:
#   1. Checks that this is macOS and that python3 works (offers the Xcode
#      Command Line Tools installer if it doesn't)
#   2. Downloads kontor and installs it to /usr/local/bin when that is writable
#      without sudo, otherwise to ~/.local/bin
#   3. Adds that directory to PATH in your shell startup file if it isn't there
#   4. Runs `kontor doctor`, which triggers the macOS permission prompts
#
# Options (environment variables):
#   KONTOR_INSTALL_DIR=<dir>   Install somewhere else
#   KONTOR_REF=<git ref>       Install a tag or branch instead of main
#   KONTOR_NO_MODIFY_PATH=1    Never touch shell startup files
#   KONTOR_SHA256=<hex>        Refuse to install unless kontor has this SHA-256
#
# Uninstall:
#   curl -fsSL https://raw.githubusercontent.com/vincent-olsen/kontor-script/main/install.sh | bash -s -- --uninstall

# Everything runs from main() at the bottom, so a partial download does nothing.

set -euo pipefail
# With CDPATH set, `cd` on a relative path can land in another directory and
# prints it, which would end up in `$(cd … && pwd)` results.
unset CDPATH

KONTOR_REPO="${KONTOR_REPO:-vincent-olsen/kontor-script}"
KONTOR_REF="${KONTOR_REF:-main}"
SOURCE_URL="https://raw.githubusercontent.com/${KONTOR_REPO}/${KONTOR_REF}/kontor"
PATH_MARKER="# added by kontor installer"
# Where the last install put kontor, so --uninstall finds a KONTOR_INSTALL_DIR.
INSTALL_RECORD="$HOME/.config/kontor/.install-dir"

if [[ -t 1 ]]; then
    RED=$'\033[0;31m' GREEN=$'\033[0;32m' YELLOW=$'\033[0;33m'
    CYAN=$'\033[0;36m' DIM=$'\033[2m' BOLD=$'\033[1m' RESET=$'\033[0m'
else
    RED="" GREEN="" YELLOW="" CYAN="" DIM="" BOLD="" RESET=""
fi

info() { printf '%s\n' "${BOLD}==>${RESET} $*"; }
ok()   { printf '%s\n' "  ${GREEN}✓${RESET} $*"; }
warn() { printf '%s\n' "  ${YELLOW}!${RESET} $*"; }
die()  { printf '%s\n' "${RED}error:${RESET} $*" >&2; exit 1; }

# Show $HOME as ~ in messages. Not ${1/#$HOME/~}: bash 5 tilde-expands the
# replacement, which makes that a no-op.
tildify() {
    case "$1" in
        "$HOME"|"$HOME"/*) printf '~%s' "${1#"$HOME"}" ;;
        *) printf '%s' "$1" ;;
    esac
}

check_macos() {
    [[ "$(uname -s)" == "Darwin" ]] || die "kontor only runs on macOS."
    ok "macOS $(sw_vers -productVersion)"
}

# /usr/bin/python3 is a stub until the Command Line Tools are installed.
check_python() {
    local version
    if version="$(python3 -c 'import sys; print(sys.version.split()[0])' 2>/dev/null)"; then
        ok "python3 ${version}"
        return
    fi
    if ! xcode-select -p >/dev/null 2>&1; then
        xcode-select --install >/dev/null 2>&1 || true
        die "python3 needs the Xcode Command Line Tools. A macOS installer window should
       have opened; finish it, then run this installer again."
    fi
    die "python3 is not working. Fix it (python3 --version) and run this installer again."
}

pick_install_dir() {
    if [[ -n "${KONTOR_INSTALL_DIR:-}" ]]; then
        printf '%s' "$KONTOR_INSTALL_DIR"
    elif [[ -d /usr/local/bin && -w /usr/local/bin ]]; then
        printf '%s' "/usr/local/bin"
    else
        printf '%s' "$HOME/.local/bin"
    fi
}

# Use the kontor next to this script when run from a clone (./install.sh),
# otherwise download it.
fetch_kontor() {
    local dest="$1" self="${BASH_SOURCE[0]:-}" here
    if [[ -n "$self" && -f "$self" ]]; then
        here="$(cd "$(dirname "$self")" && pwd)"
        if [[ -f "$here/kontor" ]]; then
            cp "$here/kontor" "$dest"
            ok "Using local copy $(tildify "$here/kontor")"
            return
        fi
    fi
    curl -fsSL --proto '=https' --tlsv1.2 --retry 2 "$SOURCE_URL" -o "$dest" \
        || die "Could not download $SOURCE_URL"
    ok "Downloaded kontor from ${KONTOR_REPO}@${KONTOR_REF}"
}

verify_kontor() {
    local file="$1"
    if [[ "$(head -n 1 "$file")" != "#!/usr/bin/env bash" ]] || ! grep -q '^KONTOR_VERSION=' "$file"; then
        die "The downloaded file doesn't look like kontor. Nothing was installed."
    fi
    bash -n "$file" || die "The downloaded kontor has syntax errors. Nothing was installed."
    if [[ -n "${KONTOR_SHA256:-}" ]]; then
        local actual expected
        actual="$(shasum -a 256 "$file" | awk '{ print $1 }')"
        # shasum prints lowercase hex; some tools print the same hash in uppercase.
        expected="$(tr '[:upper:]' '[:lower:]' <<< "$KONTOR_SHA256")"
        [[ "$actual" == "$expected" ]] \
            || die "Checksum mismatch (expected $KONTOR_SHA256, got $actual). Nothing was installed."
        ok "Checksum matches"
    fi
}

install_kontor() {
    local src="$1" dir="$2" target="$2/kontor"
    mkdir -p "$dir" || die "Could not create $dir"
    if [[ -L "$target" ]]; then
        die "$(tildify "$target") is a symlink to $(readlink "$target"). Remove it or set
       KONTOR_INSTALL_DIR to install somewhere else."
    fi
    # Write next to the target and rename, so a running kontor is never half-written.
    cp "$src" "$target.tmp.$$"
    chmod 0755 "$target.tmp.$$"
    mv -f "$target.tmp.$$" "$target"
    mkdir -p "$(dirname "$INSTALL_RECORD")"
    (cd "$dir" && pwd) > "$INSTALL_RECORD"
    ok "Installed $("$target" version) to $(tildify "$target")"
}

shell_rc_file() {
    local f
    case "$(basename "${SHELL:-}")" in
        zsh)  printf '%s' "${ZDOTDIR:-$HOME}/.zshrc" ;;
        bash)
            # Login shells read only the first of these that exists, so add to
            # that one: creating ~/.bash_profile would stop ~/.profile loading.
            for f in "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
                if [[ -f "$f" ]]; then
                    printf '%s' "$f"
                    return
                fi
            done
            printf '%s' "$HOME/.bash_profile"
            ;;
        fish) printf '%s' "$HOME/.config/fish/conf.d/kontor.fish" ;;
        *)    printf '' ;;
    esac
}

# Remove the installer's PATH lines from a startup file. Rewrites in place (not
# mv) to keep the file's permissions and any symlink.
remove_path_lines() {
    local rc="$1" tmp status=0
    tmp="$(mktemp)"
    # -a: without it BSD grep prints "Binary file … matches" instead of the
    # lines of a file that holds a NUL byte. Exit 1 only means no line was
    # kept; anything above that is an error, and the file stays as it is.
    grep -avF "$PATH_MARKER" "$rc" > "$tmp" || status=$?
    if [[ $status -gt 1 ]]; then
        rm -f "$tmp"
        die "Could not read $(tildify "$rc"), so it was left unchanged. Remove the line ending in '$PATH_MARKER' by hand."
    fi
    cat "$tmp" > "$rc"
    rm -f "$tmp"
}

# Whether a line can be added to this startup file. A read-only one, such as a
# home-manager link into /nix/store, gets the manual hint instead.
rc_writable() {
    local rc="$1" rc_dir
    rc_dir="$(dirname "$rc")"
    if [[ -e "$rc" ]]; then
        [[ -w "$rc" ]]
    else
        mkdir -p "$rc_dir" 2>/dev/null && [[ -w "$rc_dir" ]]
    fi
}

ensure_on_path() {
    local dir="$1" rc line shown_dir
    case ":$PATH:" in
        *":$dir:"*) return ;;
    esac

    # Prefer $HOME in the line we write, so the rc file stays portable.
    shown_dir="$dir"
    if [[ "$dir" == "$HOME/"* ]]; then
        shown_dir="\$HOME/${dir#"$HOME"/}"
    fi

    rc="$(shell_rc_file)"
    if [[ "$(basename "${SHELL:-}")" == "fish" ]]; then
        line="fish_add_path --path \"$shown_dir\" $PATH_MARKER"
    else
        line="export PATH=\"$shown_dir:\$PATH\" $PATH_MARKER"
    fi

    if [[ -n "${KONTOR_NO_MODIFY_PATH:-}" || -z "$rc" ]]; then
        warn "$(tildify "$dir") is not on your PATH. Add this to your shell startup file:"
        printf '      %s\n' "$line"
        return
    fi

    if [[ -f "$rc" ]] && grep -qxF "$line" "$rc"; then
        ok "PATH entry already in $(tildify "$rc")"
    elif ! rc_writable "$rc"; then
        warn "$(tildify "$rc") can't be written, so it was left unchanged."
        warn "$(tildify "$dir") is not on your PATH. Add this to your shell startup file:"
        printf '      %s\n' "$line"
        return
    else
        # A kontor line for another directory would leave this one off PATH.
        if [[ -f "$rc" ]] && grep -qF "$PATH_MARKER" "$rc"; then
            remove_path_lines "$rc"
        fi
        printf '\n%s\n' "$line" >> "$rc"
        ok "Added $(tildify "$dir") to PATH in $(tildify "$rc")"
    fi
    NEEDS_NEW_SHELL=1
}

# Warn when another kontor on PATH would run instead of the one just installed.
check_shadowing() {
    local target="$1" found
    found="$(command -v kontor 2>/dev/null || true)"
    if [[ -n "$found" && "$found" != "$target" ]]; then
        warn "Another kontor comes first on your PATH: $(tildify "$found")"
        warn "Remove it, or 'kontor' will keep running that one."
    fi
}

uninstall() {
    local removed=0 dir target rc recorded=""
    info "Uninstalling kontor"
    if [[ -f "$INSTALL_RECORD" ]]; then
        recorded="$(cat "$INSTALL_RECORD")"
    fi
    for dir in "${KONTOR_INSTALL_DIR:-}" "$recorded" /usr/local/bin "$HOME/.local/bin"; do
        [[ -n "$dir" ]] || continue
        target="$dir/kontor"
        # Only remove regular files the installer put there, never symlinks.
        if [[ -f "$target" && ! -L "$target" ]] && grep -q '^KONTOR_VERSION=' "$target"; then
            rm -f "$target"
            ok "Removed $(tildify "$target")"
            removed=1
        fi
    done
    [[ $removed -eq 1 ]] || warn "No installed kontor found"
    rm -f "$INSTALL_RECORD"

    for rc in "${ZDOTDIR:-$HOME}/.zshrc" "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
        if [[ -f "$rc" ]] && grep -qF "$PATH_MARKER" "$rc"; then
            remove_path_lines "$rc"
            ok "Removed PATH entry from $(tildify "$rc")"
        fi
    done
    if [[ -f "$HOME/.config/fish/conf.d/kontor.fish" ]] \
        && grep -qF "$PATH_MARKER" "$HOME/.config/fish/conf.d/kontor.fish"; then
        rm -f "$HOME/.config/fish/conf.d/kontor.fish"
        ok "Removed $(tildify "$HOME/.config/fish/conf.d/kontor.fish")"
    fi

    echo ""
    echo "Your saved layouts are still in ~/.config/kontor. Delete them with:"
    echo "  rm -rf ~/.config/kontor"
}

usage() {
    cat << 'EOF'
Usage: install.sh [--uninstall]

Environment:
  KONTOR_INSTALL_DIR=<dir>   Install somewhere else (default: /usr/local/bin if
                             writable without sudo, otherwise ~/.local/bin)
  KONTOR_REF=<git ref>       Install a tag or branch instead of main
  KONTOR_NO_MODIFY_PATH=1    Never touch shell startup files
  KONTOR_SHA256=<hex>        Refuse to install unless kontor has this SHA-256
EOF
}

TMP_FILE=""
cleanup() { [[ -z "$TMP_FILE" ]] || rm -f "$TMP_FILE"; }

main() {
    case "${1:-}" in
        "") ;;
        --uninstall) uninstall; return ;;
        -h|--help) usage; return ;;
        *) die "Unknown option '$1'. Use --uninstall or --help." ;;
    esac

    info "Installing kontor"
    check_macos
    check_python

    local dir
    dir="$(pick_install_dir)"
    TMP_FILE="$(mktemp)"
    trap cleanup EXIT

    fetch_kontor "$TMP_FILE"
    verify_kontor "$TMP_FILE"
    install_kontor "$TMP_FILE" "$dir"
    # install_kontor created it. PATH entries must be absolute, or every shell
    # resolves them against its current directory.
    dir="$(cd "$dir" && pwd)"

    NEEDS_NEW_SHELL=0
    ensure_on_path "$dir"
    if [[ $NEEDS_NEW_SHELL -eq 1 ]]; then
        # New shells put $dir first on PATH, so check from their point of view.
        PATH="$dir:$PATH" check_shadowing "$dir/kontor"
    else
        check_shadowing "$dir/kontor"
    fi

    echo ""
    info "Checking permissions"
    echo "    ${DIM}macOS may ask to let your terminal control System Events and use Accessibility.${RESET}"
    echo "    ${DIM}Allow both; kontor can't read or move windows without them.${RESET}"
    echo ""
    # New shells get the PATH entry from the rc file; this one needs it now.
    PATH="$dir:$PATH" "$dir/kontor" doctor || true

    echo ""
    info "Next steps"
    if [[ $NEEDS_NEW_SHELL -eq 1 ]]; then
        echo "  Open a new terminal window so PATH picks up kontor, then:"
    fi
    echo "  1. Arrange your windows the way you want them"
    echo "  2. ${CYAN}kontor save code \"IDE + terminal + browser\"${RESET}"
    echo "  3. Later, restore it with ${CYAN}kontor code${RESET}"
}

main "$@"
