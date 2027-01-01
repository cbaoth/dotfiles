# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148,SC2034
#
# 43-scrcpy: scrcpy (Android screen mirroring) from the official static release.
#
# The release tarball goes to ~/.local/opt/scrcpy, with a link in ~/.local/bin:
# no root, no build dependencies. It bundles scrcpy-server and adb, which the
# binary looks up next to itself. Not apt: upstream calls that version obsolete.
# Not upstream's install_release.sh: it builds from source (-dev packages, sudo).
#
# The download is checked against the release's SHA256SUMS.txt.
#
# "Installed" means done, so a re-run needs no network and reports zero
# changes. Update with SCRCPY_UPDATE=1 (no-op if already the latest release).
#
# SC2034: MODULE_* is read by bin/system-setup, which sources this file.
#
# Sourced by bin/system-setup. Helpers (st::*) come from setup/lib/setup-lib.sh.

MODULE_DESC="scrcpy (official static release, ~/.local/opt/scrcpy)"
MODULE_PROFILES=(desktop)
MODULE_DOC="docs/setup/scrcpy.md"

declare -r SCRCPY_DIR="${HOME}/.local/opt/scrcpy"
declare -r SCRCPY_LINK="${HOME}/.local/bin/scrcpy"
declare -r SCRCPY_MAN_LINK="${HOME}/.local/share/man/man1/scrcpy.1"
declare -r SCRCPY_RELEASES="https://github.com/Genymobile/scrcpy/releases"

# Tag of the latest release (e.g. v5.2), taken from the redirect of
# releases/latest: no API rate limit, no JSON parsing.
_scrcpy_latest_tag() {
  local url
  url="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "${SCRCPY_RELEASES}/latest")" \
    || return 1
  [[ "${url}" =~ /tag/(v[0-9][0-9.]*)$ ]] || return 1
  printf '%s' "${BASH_REMATCH[1]}"
}

# Download, verify and unpack release TAG into SCRCPY_DIR. The old install is
# replaced only after the new one is complete.
# Every step returns by hand: st::run calls this with set -e suspended.
_scrcpy_fetch() {
  local -r tag="$1"
  local -r tarball="scrcpy-linux-x86_64-${tag}.tar.gz"
  local -r staging="${SCRCPY_DIR}.new"
  local tmp
  local -i rc=0

  tmp="$(mktemp -d)" || return 1
  {
    curl -fsSL -o "${tmp}/${tarball}" "${SCRCPY_RELEASES}/download/${tag}/${tarball}" \
      && curl -fsSL -o "${tmp}/SHA256SUMS.txt" "${SCRCPY_RELEASES}/download/${tag}/SHA256SUMS.txt" \
      && (cd "${tmp}" && sha256sum --check --strict --ignore-missing SHA256SUMS.txt) \
      && rm -rf -- "${staging}" \
      && mkdir -p -- "${staging}" \
      && tar -xzf "${tmp}/${tarball}" -C "${staging}" --strip-components=1 \
      && [[ -x "${staging}/scrcpy" ]] \
      && printf '%s\n' "${tag}" > "${staging}/.version" \
      && rm -rf -- "${SCRCPY_DIR}" \
      && mv -- "${staging}" "${SCRCPY_DIR}"
  } || rc=1
  rm -rf -- "${tmp}" "${staging}"
  return "${rc}"
}

# Ensure LINK points to TARGET. A regular file in the way is left alone.
_scrcpy_link() {
  local -r target="$1"
  local -r link="$2"

  if [[ -L "${link}" && "$(readlink -- "${link}")" == "${target}" ]]; then
    st::noop "link already in place: ${link}"
  elif [[ -e "${link}" && ! -L "${link}" ]]; then
    st::war "${link} exists and is not a link, leaving it alone"
  else
    st::run "link ${link} -> ${target}" -- _scrcpy_ln "${target}" "${link}"
  fi
}

_scrcpy_ln() {
  mkdir -p -- "${2%/*}" && ln -sfn -- "$1" "$2"
}

module_run() {
  if [[ "$(uname -m)" != "x86_64" ]]; then
    st::war "no static scrcpy release for $(uname -m), skipping"
    return 0
  fi
  if ! st::have_cmd curl; then
    st::war "curl not found — skipping (run '00-apt-base' first, or install curl)"
    return 0
  fi

  if [[ -x "${SCRCPY_DIR}/scrcpy" && -z "${SCRCPY_UPDATE:-}" ]]; then
    st::noop "scrcpy already installed: ${SCRCPY_DIR} (SCRCPY_UPDATE=1 to update)"
  else
    local tag
    if ! tag="$(_scrcpy_latest_tag)"; then
      st::war "cannot determine the latest scrcpy release (offline?), skipping"
      return 0
    fi
    if [[ -x "${SCRCPY_DIR}/scrcpy" \
            && "$(cat "${SCRCPY_DIR}/.version" 2>/dev/null)" == "${tag}" ]]; then
      st::noop "scrcpy is the latest release: ${tag}"
    else
      st::run "install scrcpy ${tag} into ${SCRCPY_DIR}" -- _scrcpy_fetch "${tag}" \
        || return 1
    fi
  fi

  _scrcpy_link "${SCRCPY_DIR}/scrcpy" "${SCRCPY_LINK}"
  _scrcpy_link "${SCRCPY_DIR}/scrcpy.1" "${SCRCPY_MAN_LINK}"

  # A hand-installed copy elsewhere may win on PATH. Not this module's call to
  # remove it.
  local found
  found="$(command -v scrcpy || true)"
  if [[ -n "${found}" && "${found}" != "${SCRCPY_LINK}" ]]; then
    st::war "another scrcpy is on PATH and shadows this one: ${found}"
  fi
}
