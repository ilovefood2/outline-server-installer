#!/usr/bin/env bash
#
# Install Node.js 22 LTS, Go, git, and build tools needed to compile Outline Server
# on Debian/Ubuntu or Amazon Linux, for arm64 or x86_64 hosts.
#
set -euo pipefail

log() { printf '==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

if [[ "$(id -u)" -ne 0 ]]; then
  die "Run as root: sudo $0"
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/build_node_env.sh"

PACKAGE_FAMILY=""
PACKAGE_MANAGER=""
if command -v apt-get >/dev/null 2>&1; then
  PACKAGE_FAMILY="deb"
  PACKAGE_MANAGER="apt-get"
  export DEBIAN_FRONTEND=noninteractive
elif command -v dnf >/dev/null 2>&1; then
  PACKAGE_FAMILY="rpm"
  PACKAGE_MANAGER="dnf"
elif command -v yum >/dev/null 2>&1; then
  PACKAGE_FAMILY="rpm"
  PACKAGE_MANAGER="yum"
else
  die "Unsupported package manager. Supported systems use apt-get, dnf, or yum."
fi

package_install() {
  if [[ "${PACKAGE_FAMILY}" == "deb" ]]; then
    apt-get install -y --no-install-recommends "$@"
  else
    "${PACKAGE_MANAGER}" install -y "$@"
  fi
}

if [[ "${PACKAGE_FAMILY}" == "deb" ]]; then
  log "Updating apt indexes..."
  apt-get update -y
else
  log "Refreshing ${PACKAGE_MANAGER} metadata..."
  "${PACKAGE_MANAGER}" makecache -y
fi

log "Installing base packages..."
if [[ "${PACKAGE_FAMILY}" == "deb" ]]; then
  package_install ca-certificates curl git build-essential python3 openssl gnupg tar gzip xz-utils
else
  # Amazon Linux 2023 includes curl-minimal and gnupg2-minimal by default.
  # Installing their full variants causes DNF to request a conflicting erase.
  package_install ca-certificates git gcc gcc-c++ make python3 openssl tar gzip xz
  if ! command -v curl >/dev/null 2>&1; then
    package_install curl-minimal
  fi
  if ! command -v gpg >/dev/null 2>&1 && ! command -v gpg2 >/dev/null 2>&1; then
    package_install gnupg2-minimal
  fi
fi

# Install the build tool privately so an existing system Node installation can coexist.
install_build_node() (
  umask 022
  case "$(uname -m)" in
    aarch64|arm64)
      node_arch=arm64
      checksum=2c80687029b236cb3db838be270e061391b6cee0bf32ac9aa303a3f15c405152
      ;;
    x86_64)
      node_arch=x64
      checksum=d97f6cf3dcda8aac8401ffc168b0e6b6debb387a10816752e40e4bc88de33fa2
      ;;
    *) die "Unsupported architecture for Node.js." ;;
  esac
  bindir="${OUTLINE_NODE_DIR%/*}"
  install -d -m 0755 "${bindir}"
  work="$(mktemp -d "${bindir}/.node.XXXXXXXX")"
  trap 'rm -rf "${work}"' EXIT
  release="node-v${OUTLINE_NODE_VERSION}-linux-${node_arch}"
  archive="${work}/${release}.tar.xz"
  curl -fsSL --retry 2 --connect-timeout 15 "https://nodejs.org/dist/v${OUTLINE_NODE_VERSION}/${release}.tar.xz" -o "${archive}"
  printf '%s  %s\n' "${checksum}" "${archive}" | sha256sum -c -
  tar --no-same-owner --no-same-permissions -xJf "${archive}" -C "${work}"
  "${work}/${release}/bin/node" --version >/dev/null \
    || die "Node.js 22 requires a compatible Linux host (glibc 2.28 or newer). Use a current OS or a prebuilt image."
  mv -T "${work}/${release}" "${OUTLINE_NODE_DIR}" \
    || [[ -x "${OUTLINE_NODE_DIR}/bin/node" ]]
)

if [[ ! -x "${OUTLINE_NODE_DIR}/bin/node" ]]; then
  getconf GNU_LIBC_VERSION | awk '$1 == "glibc" { split($2, v, "."); ok = v[1] > 2 || (v[1] == 2 && v[2] >= 28) } END { exit !ok }' \
    || die "Node.js 22 requires glibc 2.28 or newer. Use a current Linux distribution or supply a prebuilt image."
  log "Installing Node.js ${OUTLINE_NODE_VERSION} LTS for the build..."
  install_build_node
fi
[[ "$("${OUTLINE_NODE_DIR}/bin/node" --version)" == "v${OUTLINE_NODE_VERSION}" ]] \
  || die "The installed Outline Node.js build tool failed validation: ${OUTLINE_NODE_DIR}"

# --- Go ---
NEED_GO=1
if command -v go >/dev/null 2>&1; then
  # Accept Go 1.21+
  if go version | grep -Eq 'go1\.(2[1-9]|[3-9][0-9])'; then
    log "Go already present: $(go version)"
    NEED_GO=0
  fi
fi

if (( NEED_GO )); then
  ARCH="$(uname -m)"
  case "${ARCH}" in
    aarch64|arm64) GO_ARCH="arm64" ;;
    x86_64)        GO_ARCH="amd64" ;;
    *) die "Unsupported arch for Go install: ${ARCH}" ;;
  esac
  GO_VERSION="${GO_VERSION:-1.22.12}"
  log "Installing Go ${GO_VERSION} (${GO_ARCH})..."
  TMP="$(mktemp -d)"
  curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${GO_ARCH}.tar.gz" -o "${TMP}/go.tgz"
  rm -rf /usr/local/go
  tar -C /usr/local -xzf "${TMP}/go.tgz"
  rm -rf "${TMP}"
  ln -sfn /usr/local/go/bin/go /usr/local/bin/go
  ln -sfn /usr/local/go/bin/gofmt /usr/local/bin/gofmt
fi

# Ensure PATH for non-login shells
if ! grep -q '/usr/local/go/bin' /etc/profile.d/go.sh 2>/dev/null; then
  echo 'export PATH=/usr/local/go/bin:$PATH' > /etc/profile.d/go.sh
fi
export PATH="/usr/local/go/bin:${PATH}"

log "Versions:"
"${OUTLINE_NODE_DIR}/bin/node" -v
"${OUTLINE_NODE_DIR}/bin/npm" -v
go version
git --version

log "Build dependencies are ready."
