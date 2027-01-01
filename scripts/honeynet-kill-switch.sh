#!/bin/bash
# scripts/honeynet-kill-switch.sh — emergency containment on rtr.
# Deployed to /usr/local/sbin/honeynet-kill-switch.sh by roles/honeynet.
#
# Usage:
#   honeynet-kill-switch.sh expose-off   # drop public traffic to b5f::/64
#   honeynet-kill-switch.sh egress-lock  # drop all honeynet-sourced forwards
#   honeynet-kill-switch.sh status
#
# Production forwarding is left untouched. Prefer the Ansible flag
# rtr_honeynet_expose: false for a durable kill; this script is the
# break-glass path if a provider complaint arrives before a playbook run.
set -euo pipefail

PREFIX="2a0c:b641:b5f::/64"
ACTION="${1:-status}"

need_root() {
  if [ "$(id -u)" -ne 0 ]; then
    echo "run as root on rtr" >&2
    exit 1
  fi
}

case "$ACTION" in
  expose-off)
    need_root
    nft add rule inet filter forward ip6 daddr "$PREFIX" counter drop comment \"honeynet kill switch expose-off\"
    echo "public exposure to ${PREFIX} dropped"
    ;;
  egress-lock)
    need_root
    nft add rule inet filter forward ip6 saddr "$PREFIX" counter drop comment \"honeynet kill switch egress-lock\"
    echo "honeynet egress locked"
    ;;
  status)
    nft list chain inet filter forward | grep -E 'honeynet|b5f' || true
    ;;
  *)
    echo "usage: $0 expose-off|egress-lock|status" >&2
    exit 2
    ;;
esac
