#!/usr/bin/env bash
#
# Install and enable Docker on Debian/Ubuntu or Amazon Linux.
#
set -euo pipefail

log() { printf '==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

ensure_package_swap() {
  local total_kb swap_kb swapfile=/swapfile.outline
  total_kb="$(awk '/MemTotal/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
  swap_kb="$(awk '/SwapTotal/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
  if (( total_kb > 0 && total_kb < 3500000 && swap_kb < 1500000 )); then
    log "Low memory detected (${total_kb} kB); ensuring 2G swap before package installation..."
    if [[ ! -f "${swapfile}" ]]; then
      fallocate -l 2G "${swapfile}" 2>/dev/null || \
        dd if=/dev/zero of="${swapfile}" bs=1M count=2048 status=progress
      chmod 600 "${swapfile}"
      mkswap "${swapfile}" >/dev/null
    fi
    swapon "${swapfile}" 2>/dev/null || true
    if ! grep -qF "${swapfile} none swap sw 0 0" /etc/fstab 2>/dev/null; then
      printf '%s\n' "${swapfile} none swap sw 0 0" >> /etc/fstab
    fi
  fi
}

if [[ "$(id -u)" -ne 0 ]]; then
  die "Run as root: sudo $0"
fi

ensure_package_swap

if command -v docker >/dev/null 2>&1; then
  log "Docker already installed: $(docker --version)"
else
  OS_ID=""
  OS_VERSION=""
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    OS_ID="${ID:-}"
    OS_VERSION="${VERSION_ID:-}"
  fi
  if [[ "${OS_ID}" == "amzn" ]]; then
    if [[ "${OS_VERSION}" == "2" ]] && command -v amazon-linux-extras >/dev/null 2>&1; then
      log "Installing Docker from Amazon Linux Extras..."
      amazon-linux-extras install -y docker
    elif command -v dnf >/dev/null 2>&1; then
      log "Installing Docker from Amazon Linux packages..."
      dnf install -y --setopt=install_weak_deps=False docker
    elif command -v yum >/dev/null 2>&1; then
      log "Installing Docker from Amazon Linux packages..."
      yum install -y --setopt=install_weak_deps=False docker
    else
      die "Could not find dnf or yum on Amazon Linux."
    fi
  else
    log "Installing Docker via get.docker.com..."
    curl -fsSL https://get.docker.com | sh
  fi
fi

systemctl enable --now docker.service

# Allow invoking user (if sudo) to use docker without root next time
if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
  usermod -aG docker "${SUDO_USER}" || true
  log "Added ${SUDO_USER} to the docker group (log out/in for it to apply)."
fi

docker info >/dev/null
log "Docker is ready."
