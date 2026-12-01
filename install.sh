#!/usr/bin/env bash
# SlyM installer.
# Usage: install.sh [--unattended]
set -euo pipefail

SLYM_BIN="${SLYM_BIN:-$HOME/.local/bin}"

UNATTENDED=false
INSTALL_SLYM_SHOW=false
INSTALL_SLYMSH=false
RELEASE="latest"

usage() {
  cat <<EOF
usage: install.sh [options]

options:
  --unattended      do not prompt before installing dependencies
  --release <tag>   install from a specific release tag (default: latest)
  --slym-show       also install slym-show
  --slymsh          also install slymsh
  -h, --help        show this help and exit

installs to \${SLYM_BIN:-\$HOME/.local/bin}
dependencies: curl, jq (installed via the system package manager if missing)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --unattended) UNATTENDED=true ; shift ;;
    --slym-show) INSTALL_SLYM_SHOW=true ; shift ;;
    --slymsh) INSTALL_SLYMSH=true ; shift ;;
    --release) RELEASE="$2" ; shift 2 ;;
    -h|--help)
      usage ;
      exit 0 ;;
    *)
      echo "error: unknown argument: $1" >&2
      usage ;
      exit 1 ;;
  esac
done

say()  { printf '%s\n' "$*"; }
fail() { printf 'error: %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------- deps

missing=()
command -v curl >/dev/null || missing+=("curl")
command -v jq   >/dev/null || missing+=("jq")

if [[ ${#missing[@]} -gt 0 ]]; then
  say "missing dependencies: ${missing[*]}"

  # Detect a package manager.
  os=$(uname -s)
  pkg_install=""
  if [[ "$os" == "Darwin" ]]; then
    command -v brew >/dev/null && pkg_install="brew install ${missing[*]}"
  else
    . /etc/os-release 2>/dev/null || true
    case "${ID:-}${ID_LIKE:-}" in
      *debian*|*ubuntu*) pkg_install="apt-get update && apt-get install -y ${missing[*]}" ;;
      *fedora*|*rhel*)   pkg_install="dnf install -y ${missing[*]}" ;;
      *arch*)            pkg_install="pacman -S --noconfirm ${missing[*]}" ;;
      *alpine*)          pkg_install="apk add ${missing[*]}" ;;
    esac
  fi

  if [[ -z "$pkg_install" ]]; then
    fail "no supported package manager found. Install ${missing[*]} manually, then re-run this script."
  fi

  # Check we can actually run the package manager with sudo.
  if [[ "$os" != "Darwin" ]]; then
    if ! command -v sudo >/dev/null; then
      fail "sudo is not available. Install ${missing[*]} manually or re-run this script with the right privileges."
    fi
    if ! sudo -n true 2>/dev/null; then
      fail "sudo requires a password, or is not permitted. Re-run this script with the right privileges, or install ${missing[*]} manually."
    fi
  fi

  say "install command: $pkg_install"

  if [[ "$UNATTENDED" != true ]]; then
    printf 'install these dependencies now? [y/N] '
    read -r answer
    case "$answer" in
      [yY]|[yY][eE][sS]) ;;
      *) fail "aborted. Install ${missing[*]} manually and re-run." ;;
    esac
  fi

  if [[ "$os" == "Darwin" ]]; then
    eval "$pkg_install"
  else
    sudo sh -c "$pkg_install"
  fi

  # Re-check.
  command -v curl >/dev/null || fail "curl is still missing after install."
  command -v jq   >/dev/null || fail "jq is still missing after install."
  say "dependencies installed."
fi

# ---------------------------------------------------------------- install

install_script() {
  local tmp shasum script url
  script="$1"
  url="$2"
  tmp=$(mktemp)
  shasum=$3
  trap 'rm -f "$tmp"' EXIT
  
  # download
  say "downloading $url"
  curl -fsSL "$url" -o "$tmp" || fail "$script download failed."
  
  head -n1 "$tmp" | grep -q '^#!' || \
      fail "downloaded file does not look like a script."
  [[ "$(sha256sum "$tmp" | sed 's/  .*$//')" == "$shasum" ]] || \
      fail "downloaded file does not look like slym."
  
  # install to path
  
  mkdir -p "$SLYM_BIN"
  chmod +x "$tmp"
  mv "$tmp" "$SLYM_BIN/${script%%.*}"
  trap - EXIT
  
  say "installed $SLYM_BIN/${script%%.*}"
}

SLYM_URL=""
SLYM_DIGEST=""
SLYM_SHOW_URL=""
SLYM_SHOW_DIGEST=""
SLYMSH_URL=""
SLYMSH_DIGEST=""
SLYM_LATEST_RELEASES_API=""
SLYM_LATEST_RELEASES=""

[[ "$RELEASE" == "latest" ]] \
    && SLYM_LATEST_RELEASES_API="https://api.github.com/repos/p-phi/SlyM/releases/latest" \
    || SLYM_LATEST_RELEASES_API="https://api.github.com/repos/p-phi/SlyM/releases/tags/$RELEASE" 

SLYM_LATEST_RELEASES="$(curl -s "$SLYM_LATEST_RELEASES_API"  | jq '[ .assets[]
  | select(.name == "slym.sh" or .name == "slym-show.sh" or .name == "slymsh.sh")
  | { name, digest, browser_download_url } ]')"
SLYM_URL="$(echo "$SLYM_LATEST_RELEASES" | jq -r '.[] | select(.name=="slym.sh") | .browser_download_url')"
SLYM_DIGEST="$(echo "$SLYM_LATEST_RELEASES" | jq -r '.[] | select(.name=="slym.sh") | .digest' | sed 's/^sha256://g')"
SLYM_SHOW_URL="$(echo "$SLYM_LATEST_RELEASES" | jq -r '.[] | select(.name=="slym-show.sh") | .browser_download_url')"
SLYM_SHOW_DIGEST="$(echo "$SLYM_LATEST_RELEASES" | jq -r '.[] | select(.name=="slym-show.sh") | .digest' | sed 's/^sha256://g')"
SLYMSH_URL="$(echo "$SLYM_LATEST_RELEASES" | jq -r '.[] | select(.name=="slymsh.sh") | .browser_download_url')"
SLYMSH_DIGEST="$(echo "$SLYM_LATEST_RELEASES" | jq -r '.[] | select(.name=="slymsh.sh") | .digest' | sed 's/^sha256://g')"

install_script "slym.sh" "$SLYM_URL" "$SLYM_DIGEST"
[[ $INSTALL_SLYM_SHOW == true  ]] && install_script "slym-show.sh" "$SLYM_SHOW_URL" "$SLYM_SHOW_DIGEST"
[[ $INSTALL_SLYMSH == true  ]] && install_script "slymsh.sh" "$SLYMSH_URL" "$SLYMSH_DIGEST"


# ---------------------------------------------------------------- PATH

case ":$PATH:" in
  *":$SLYM_BIN:"*) ;;
  *)
    say ""
    say "$SLYM_BIN is not on your PATH. Add this to your shell config:"
    say "  export PATH=\"$SLYM_BIN:\$PATH\""
    ;;
esac
