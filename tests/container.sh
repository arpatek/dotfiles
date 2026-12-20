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
#   dry run       exits 0 and changes nothing: $HOME, the clone, /etc/passwd,
#                 /usr/local, the package list and the package repo configs
#   install       exits 0
#   links         every link into the repo resolves
#   rerun         a dry run after the install exits 0, proposes nothing, and
#                 counts every link of the tier as in place
#   shell         the login shell is the one asked for, and an interactive
#                 login shell starts with nothing on stderr
#   uninstall     exits 0, leaves no link into the repo, restores ~/.bashrc
#                 and the login shell
#   logs          no run printed its error trap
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
trap 'printf "%s container.sh failed at %s line %s\n" "$(FAILED)" "${BASH_SOURCE[0]}" "$LINENO" >&2' ERR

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
login_shell() { awk -F: '$1 == "tester" { print $7 }' /etc/passwd; }
# Everything a dry run must leave alone. The clone gets sizes and times too: a
# run that writes through a link changes a file in place.
snapshot() {
  find /home/tester -path /home/tester/git -prune -o -printf '%p %y %l\n'
  find /home/tester/git -printf '%p %y %l %s %T@\n'
  find /usr/local /etc/yum.repos.d /etc/dnf /etc/apt -printf '%p %y %l %s\n' 2>/dev/null
  cat /etc/passwd
  if command -v rpm >/dev/null; then rpm -qa; else dpkg-query -W; fi
} 2>/dev/null
snapshot_sorted() { snapshot | sort; }

before="$(snapshot_sorted)"
if as_tester "./install.sh $tier $flags --dry-run" >/tmp/dry.log 2>&1; then pass "dry run exits 0"; else fail "dry run exits 0"; cat /tmp/dry.log; fi
if [[ "$(snapshot_sorted)" == "$before" ]]; then pass "dry run changes nothing"; else fail "dry run changes nothing"; diff <(printf "%s\n" "$before") <(snapshot_sorted); fi

if as_tester "./install.sh $tier $flags" >/tmp/install.log 2>&1; then
  pass "install exits 0"
else
  fail "install exits 0"; cat /tmp/install.log; printf "%d failed\n" "$failures"; exit 1
fi
# dnf5 progress lines start with [n/N] and say Installing too.
grep -E '^\S+ (Not supported|Installing)' /tmp/install.log | grep -v '^\[' | sed 's/^/      /'

dangling="$(find /home/tester -xtype l -print)"
if [[ -z "$dangling" ]]; then pass "no dangling links"; else fail "no dangling links"; printf "%s\n" "$dangling"; fi

if as_tester "./install.sh $tier $flags --dry-run" >/tmp/rerun.log 2>&1; then pass "rerun exits 0"; else fail "rerun exits 0"; cat /tmp/rerun.log; fi
if ! grep -q '\[dry-run\]' /tmp/rerun.log; then pass "rerun proposes nothing"; else fail "rerun proposes nothing"; grep '\[dry-run\]' /tmp/rerun.log; fi

# The rerun's count covers the table's rows, Debian's shims and the downloads.
# Each row of the tier must be a link to its source in the clone.
declare -A rank=([minimal]=1 [server]=2 [workstation]=3)
shell=zsh
if [[ "$flags" == *--bash* ]]; then shell=bash; fi
rows=0 wrong=""
while read -r row_tier row_shell src dst; do
  ((rank[$row_tier] <= rank[$tier])) || continue
  [[ "$row_shell" == any || "$row_shell" == "$shell" ]] || continue
  rows=$((rows + 1))
  if [[ "$(readlink "/home/tester/$dst")" != "/home/tester/git/dotfiles/$src" ]]; then
    wrong+="~/$dst -> $(readlink "/home/tester/$dst" || printf "not a link")"$'\n'
  fi
done < <(grep -vE '^[[:space:]]*(#|$)' /home/tester/git/dotfiles/linux/links.conf)
counted="$(sed -n 's/.* \([0-9][0-9]*\) links already in place.*/\1/p' /tmp/rerun.log)"
if [[ -z "$wrong" ]] && ((rows > 0 && ${counted:-0} >= rows)); then
  pass "rerun counts $counted links in place, all $rows rows linked"
else
  fail "rerun counts ${counted:-no} links in place, all $rows rows linked"; printf "%s" "$wrong"
fi

wanted_shell=/usr/bin/zsh
if [[ "$shell" == bash ]]; then wanted_shell=/bin/bash; fi
if [[ "$(readlink -f "$(login_shell)")" == "$(readlink -f "$wanted_shell")" ]]; then
  pass "login shell is $wanted_shell"
else
  fail "login shell is $wanted_shell, not $(login_shell)"
fi

# script gives the shell a terminal: without one zsh cannot start its line
# editor and bash has no job control, and both say so on stderr.
login_shell="$(login_shell)"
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
  left="$(find /home/tester -path /home/tester/git -prune -o -type l \( -lname '/home/tester/git/dotfiles/*' -o -lname '/usr/bin/batcat' -o -lname '/usr/bin/fdfind' \) -print)"
  if [[ -z "$left" ]]; then pass "no links left"; else fail "no links left"; printf "%s\n" "$left"; fi
  if [[ -f /home/tester/.bashrc && ! -L /home/tester/.bashrc ]]; then pass ".bashrc restored"; else fail ".bashrc restored"; fi
  # useradd above made it /bin/bash.
  if [[ "$(login_shell)" == /bin/bash ]]; then pass "login shell restored"; else fail "login shell restored, still $(login_shell)"; fi
fi

if ! grep -H 'failed at ' /tmp/*.log; then pass "no error trap in any log"; else fail "no error trap in any log"; fi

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
