#!/bin/bash
# scripts/create-honey-vm.sh — create the `honey` research honeynet VM on xcp01.
#
# Isolated on xenbr-honey (no L2 adjacency to infra or customer VMs).
# kim-only, same shape as scripts/create-overlay-vm.sh. Dry-run by default.
#
# Usage (xcp01 dom0 as kim):
#   HONEY_NET=<xenbr-honey uuid> KIM_PUBKEY_FILE=~/id_kim.pub scripts/create-honey-vm.sh
#   HONEY_NET=<uuid> KIM_PUBKEY_FILE=~/id_kim.pub scripts/create-honey-vm.sh --apply
set -euo pipefail

TEMPLATE=8937845a-c13e-f6c0-678e-441f2eb07418
SR=2581856f-cc58-3c8d-017b-35a121d75d70

NAME=honey
DESC="Research honeynet (Phase 1 decoys, isolated xenbr-honey)"
VCPU=2
MEM=4294967296       # 4 GiB
DISK=64424509440     # 60 GiB
IPV6=2a0c:b641:b5f::10
GW6=2a0c:b641:b5f::fe
DNS6=2a0c:b641:b50:2::1

apply=false
[ "${1:-}" = "--apply" ] && apply=true

BACKEND="${BACKEND:-auto}"
if [ "$BACKEND" = "auto" ]; then
  if command -v xe >/dev/null 2>&1; then BACKEND=xe; else BACKEND=xo; fi
fi
case "$BACKEND" in xe|xo) ;; *) echo "BACKEND must be auto, xe or xo" >&2; exit 2 ;; esac

: "${KIM_PUBKEY_FILE:?set KIM_PUBKEY_FILE to the kim operator public key}"
: "${HONEY_NET:?set HONEY_NET to the xenbr-honey network UUID}"
KIM_KEY="$(cat "$KIM_PUBKEY_FILE")"
case "$KIM_KEY" in
  ssh-ed25519\ *|ssh-rsa\ *|ecdsa-sha2-*) ;;
  *) echo "KIM_PUBKEY_FILE does not look like an OpenSSH public key" >&2; exit 2 ;;
esac

CLOUD="#cloud-config
hostname: ${NAME}
fqdn: honey.lab.as215932.net
manage_etc_hosts: true
users:
  - name: kim
    shell: /bin/sh
    sudo: ALL=(ALL) NOPASSWD:ALL
    ssh_authorized_keys:
      - ${KIM_KEY}
disable_root: true
ssh_pwauth: false
package_update: true
package_upgrade: true
runcmd:
  - [sh, -c, 'if id svag >/dev/null 2>&1; then pkill -u svag || true; userdel -r svag; fi; if [ -f /etc/sudoers.d/90-cloud-init-users ]; then sed -i -e \"/^# User rules for svag/d\" -e \"/^svag /d\" /etc/sudoers.d/90-cloud-init-users; fi']"

NETCFG="version: 2
ethernets:
  enX0:
    addresses:
      - ${IPV6}/64
    nameservers:
      addresses:
        - ${DNS6}
      search:
        - lab.as215932.net
    routes:
      - to: ::/0
        via: ${GW6}
        on-link: true"

if ! $apply; then
  echo "DRY RUN (backend ${BACKEND}) — would create ${NAME} (${VCPU} vCPU, ${MEM} B RAM, ${DISK} B disk) at ${IPV6} gw ${GW6} net ${HONEY_NET}"
  echo "--- cloud-config ---"; echo "$CLOUD"
  echo "--- network-config ---"; echo "$NETCFG"
  echo "Re-run with --apply to create and start the VM."
  exit 0
fi

if [ "$BACKEND" = "xe" ]; then
  X="sudo xe"
  if [ -n "$($X vm-list name-label="$NAME" --minimal)" ]; then
    echo "${NAME} already exists; refusing to create a second one" >&2; exit 1
  fi
  existing_macs="$($X vif-list params=MAC --minimal | tr ',' '\n' | tr 'A-F' 'a-f')"
  MAC=""
  for _ in 1 2 3 4 5; do
    cand="$(python3 -c 'import os; b=bytearray(os.urandom(6)); b[0]=(b[0]|2)&0xfe; print(":".join("%02x"%x for x in b))')"
    if ! printf '%s\n' "$existing_macs" | grep -qx "$cand"; then MAC="$cand"; break; fi
  done
  [ -n "$MAC" ] || { echo "could not pick a unique MAC" >&2; exit 1; }

  VM_ID=$($X vm-install template=$TEMPLATE new-name-label="$NAME" sr-uuid=$SR)
  $X vm-param-set uuid="$VM_ID" name-description="$DESC"
  $X vm-memory-limits-set uuid="$VM_ID" static-min=$MEM dynamic-min=$MEM dynamic-max=$MEM static-max=$MEM
  $X vm-param-set uuid="$VM_ID" VCPUs-max=$VCPU
  $X vm-param-set uuid="$VM_ID" VCPUs-at-startup=$VCPU
  ROOTVDI=$($X vbd-list vm-uuid="$VM_ID" userdevice=0 params=vdi-uuid --minimal)
  $X vdi-param-set uuid="$ROOTVDI" name-label="${NAME}-root"
  $X vdi-resize uuid="$ROOTVDI" disk-size=$DISK
  for v in $($X vif-list vm-uuid="$VM_ID" --minimal | tr ',' ' '); do $X vif-destroy uuid="$v"; done
  $X vif-create vm-uuid="$VM_ID" network-uuid="$HONEY_NET" device=0 mac="$MAC" >/dev/null

  T=$(mktemp -d); IMG=$T/seed.img; M=$T/mnt; mkdir "$M"
  trap 'sudo umount "$M" 2>/dev/null || true; rm -rf "$T"' EXIT
  dd if=/dev/zero of="$IMG" bs=1M count=4 status=none
  mkfs.vfat -n CIDATA "$IMG" >/dev/null
  sudo mount -o loop "$IMG" "$M"
  printf 'instance-id: %s-%s\nlocal-hostname: %s\n' "$NAME" "$(date +%Y%m%d%H%M)" "$NAME" | sudo tee "$M/meta-data" >/dev/null
  printf '%s\n' "$CLOUD" | sudo tee "$M/user-data" >/dev/null
  printf '%s\n' "$NETCFG" | sudo tee "$M/network-config" >/dev/null
  sudo umount "$M"
  SEED=$($X vdi-create sr-uuid=$SR name-label="${NAME}-cidata" type=user virtual-size=4194304)
  $X vdi-import uuid="$SEED" filename="$IMG" format=raw
  $X vbd-create vm-uuid="$VM_ID" vdi-uuid="$SEED" device=1 bootable=false type=Disk mode=RO >/dev/null

  $X vm-start uuid="$VM_ID"
  echo "${NAME} created and started: ${VM_ID} (MAC ${MAC}, seed VDI ${SEED}; detach/destroy the seed after first boot)"
  exit 0
fi

VM_ID=$(xo-cli vm.create \
  name_label="$NAME" \
  name_description="$DESC" \
  template=$TEMPLATE \
  VIFs="json:[{\"network\":\"$HONEY_NET\"}]" \
  CPUs.number=$VCPU \
  memory=$MEM \
  bootAfterCreate=false \
  destroyCloudConfigVdiAfterBoot=true \
  cloudConfig="$CLOUD" \
  networkConfig="$NETCFG")

VDI_ID=$(xo-cli --list-objects type=VBD VM="$VM_ID" is_cd_drive=false | python3 -c "import sys,json; d=json.load(sys.stdin); print(d[0]['VDI'] if d else '')")
if [ -n "$VDI_ID" ]; then
  xo-cli vdi.set id="$VDI_ID" size="$DISK"
fi
xo-cli vm.setBootOrder vm="$VM_ID" order=c
xo-cli vm.start id="$VM_ID"
echo "${NAME} created and started: ${VM_ID}"
