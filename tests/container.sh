#!/usr/bin/env bash
# =============================================================================
# Script Name: tests/container.sh
# Description: Runs install.sh and uninstall.sh in a throwaway container and
#              checks the result. Needs podman; meant for a lab host with a copy
#              of this repo, not for a machine whose home holds real dotfiles.
# Author: Juan Garcia (arpatek)
# Created: 2026-12-17
# Version: 1.0
# =============================================================================
#
# Checks, in order, as an unprivileged user with passwordless sudo:
#   dry run       exits 0 and leaves $HOME exactly as it was
#   install       exits 0
#   links         every link into the repo resolves
#   rerun         a dry run after the install proposes nothing
#   shell         an interactive login shell starts with nothing on stderr
#   uninstall     exits 0, leaves no link into the repo, restores ~/.bashrc
#
# CentOS Stream stands in for RHEL: its os-release is rewritten to rhel.

# ──[ Bash Version Check ]──────────────────────────────────────────────────────
if ((BASH_VERSINFO[0] < 4)); then
  printf "container.sh requires bash 4 or higher (detected: %s)\n" "$BASH_VERSION" >&2
  exit 1
fi

set -eo pipefail

# ──[ Paths ]───────────────────────────────────────────────────────────────────
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# ──[ Shared Utilities ]────────────────────────────────────────────────────────
# shellcheck source=/dev/null
source "$REPO_DIR/lib.sh"

# ──[ Error Trap ]──────────────────────────────────────────────────────────────
trap 'printf "%s container.sh failed at line %s\n" "$(FAILED)" "$LINENO" >&2' ERR

# ──[ Argument Parsing ]────────────────────────────────────────────────────────
usage() {
  printf "Usage: tests/container.sh IMAGE [TIER] [--bash] [--keep]\n"
  printf "  IMAGE    debian:13, quay.io/centos/centos:stream10, fedora:45 ...\n"
  printf "  TIER     minimal, server (default) or workstation\n"
  printf "  --bash   Pass --bash to install.sh\n"
  printf "  --keep   Skip the uninstall check\n"
}

IMAGE=""
TIER="server"
INSTALL_FLAGS=""
KEEP=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    minimal | server | workstation) TIER="$1" ;;
    --bash) INSTALL_FLAGS="--bash" ;;
    --keep) KEEP=true ;;
    -h | --help) usage; exit 0 ;;
    -*) printf "Unknown option: %s\n" "$1" >&2; usage >&2; exit 1 ;;
    *) IMAGE="$1" ;;
  esac
  shift
done
[[ -n "$IMAGE" ]] || { usage >&2; exit 1; }
command -v podman >/dev/null 2>&1 || { printf "%s podman is not installed\n" "$(FAILED)" >&2; exit 1; }

# ──[ Container Script ]────────────────────────────────────────────────────────
# Runs as root inside the container. $1 tier, $2 install flags, $3 keep.
read -r -d '' CONTAINER_SCRIPT <<'SCRIPT' || true
set -o pipefail
tier="$1" flags="$2" keep="$3" failures=0
# Saved before anything else runs: a package manager reading stdin would eat it.
cat >/tmp/repo.tar
pass() { printf "PASS  %s\n" "$1"; }
fail() { printf "FAIL  %s\n" "$1"; failures=$((failures + 1)); }

if grep -q '^ID="\?centos' /etc/os-release; then
  sed -i 's/^ID=.*/ID="rhel"/' /etc/os-release
fi
export DEBIAN_FRONTEND=noninteractive
if command -v apt-get >/dev/null; then
  apt-get update -qq && apt-get install -y -qq sudo passwd findutils diffutils tar >/dev/null
else
  # By path: Fedora moved script out of util-linux into util-linux-script.
  dnf install -y -q sudo shadow-utils findutils diffutils util-linux /usr/bin/script tar >/dev/null
fi </dev/null || { printf "FAIL  container setup\n"; exit 1; }

useradd -m -s /bin/bash tester
printf "tester ALL=(ALL) NOPASSWD: ALL\n" >/etc/sudoers.d/tester
mkdir -p /home/tester/git/dotfiles
tar -C /home/tester/git/dotfiles -xf /tmp/repo.tar
chown -R tester: /home/tester/git

as_tester() { su - tester -c "cd ~/git/dotfiles && $1"; }
snapshot() { find /home/tester -path /home/tester/git -prune -o -printf '%p %y %l\n' | sort; }

before="$(snapshot)"
if as_tester "./install.sh $tier $flags --dry-run" >/tmp/dry.log 2>&1; then pass "dry run exits 0"; else fail "dry run exits 0"; cat /tmp/dry.log; fi
if [[ "$(snapshot)" == "$before" ]]; then pass "dry run changes nothing"; else fail "dry run changes nothing"; diff <(printf "%s\n" "$before") <(snapshot); fi

if as_tester "./install.sh $tier $flags" >/tmp/install.log 2>&1; then
  pass "install exits 0"
else
  fail "install exits 0"; cat /tmp/install.log; printf "%d failed\n" "$failures"; exit 1
fi
# dnf5 progress lines start with [n/N] and say Installing too.
grep -E '^\S+ (Not supported|Installing)' /tmp/install.log | grep -v '^\[' | sed 's/^/      /'

dangling="$(find /home/tester -xtype l -print)"
if [[ -z "$dangling" ]]; then pass "no dangling links"; else fail "no dangling links"; printf "%s\n" "$dangling"; fi

as_tester "./install.sh $tier $flags --dry-run" >/tmp/rerun.log 2>&1
if ! grep -q '\[dry-run\]' /tmp/rerun.log; then pass "rerun proposes nothing"; else fail "rerun proposes nothing"; grep '\[dry-run\]' /tmp/rerun.log; fi

# script gives the shell a terminal: without one zsh cannot start its line
# editor and bash has no job control, and both say so on stderr.
login_shell="$(awk -F: '$1 == "tester" { print $7 }' /etc/passwd)"
# A shell that never ran leaves no shell.err, which must not read as clean.
if su - tester -c "script -qec 'TERM=xterm-256color $login_shell -lic exit 2>/tmp/shell.err' /dev/null" \
  >/dev/null 2>/tmp/su.err && [[ -f /tmp/shell.err ]]; then
  # bash prints "logout" on stderr whenever a login shell exits.
  errors="$(grep -vx logout /tmp/shell.err || true)"
else
  errors="$(cat /tmp/su.err)"
  errors="${errors:-the login shell did not run}"
fi
if [[ -z "$errors" ]]; then pass "login shell $login_shell starts clean"; else fail "login shell $login_shell starts clean"; printf "%s\n" "$errors"; fi

if [[ "$keep" != true ]]; then
  if as_tester "./uninstall.sh -y" >/tmp/uninstall.log 2>&1; then pass "uninstall exits 0"; else fail "uninstall exits 0"; cat /tmp/uninstall.log; fi
  left="$(find /home/tester -path /home/tester/git -prune -o -type l -lname '/home/tester/git/dotfiles/*' -print)"
  if [[ -z "$left" ]]; then pass "no links left"; else fail "no links left"; printf "%s\n" "$left"; fi
  if [[ -f /home/tester/.bashrc && ! -L /home/tester/.bashrc ]]; then pass ".bashrc restored"; else fail ".bashrc restored"; fi
fi

printf "%d failed\n" "$failures"
((failures == 0))
SCRIPT

# ──[ Main ]────────────────────────────────────────────────────────────────────
printf "%s %s, %s tier%s\n" "$(BANNER)" "$IMAGE" "$TIER" "${INSTALL_FLAGS:+, $INSTALL_FLAGS}"
if tar -C "$REPO_DIR" --exclude=.git -cf - . |
  podman run --rm -i "$IMAGE" bash -c "$CONTAINER_SCRIPT" _ "$TIER" "$INSTALL_FLAGS" "$KEEP"; then
  printf "%s All checks passed\n" "$(COMPLETE)"
else
  printf "%s Checks failed\n" "$(FAILED)" >&2
  exit 1
fi
