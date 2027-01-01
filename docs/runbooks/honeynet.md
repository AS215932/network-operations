# Research honeynet — Phase 1 runbook

Phase 1 adds an isolated VM `honey` on xcp01 and a `/64` of fake Hyrule
Networks personas. Nothing in this PR is applied automatically. Public
exposure stays **off** (`rtr_honeynet_expose: false`) until the owner
finishes the checks below.

Findings, if published, are attributed to **Hyrule Networks / AS215932**.

## Addressing

`2a0c:b641:b5f::/64` was unused in inventory and configs (docs listed
`b52–b5f` as future expansion). It sits inside the announced, RPKI-valid
`/44`. No BGP announcement change.

| Address | Role |
|---------|------|
| `2a0c:b641:b5f::fe` | rtr gateway on `enX5` / `xenbr-honey` |
| `2a0c:b641:b5f::10` | honey management (SSH, node_exporter) |
| `::1` `::2` | r1.core / r2.core (Cisco personas) |
| `::3` | edge-mikrotik |
| `::20` | noc-jump |
| `::21` | web01 (.env / .git / backups) |
| `::22` | db01 (Redis / MongoDB decoys) |
| `::23` | ai-gw (OpenAI-compatible + MCP) |
| `::24` | canary callback host |

IPv6 only. No new OVH Additional IPv4.

## Containment

- Own Xen network `xenbr-honey`. honey is not on infra or customer L2.
- rtr static route: `2a0c:b641:b5f::/64 via 2a0c:b641:b5f::10`.
- rtr drops honeynet → infra/customer/overlay/mgmt, except Vector to
  `log:6000`, DNS to rtr Unbound, and NTP to rtr chrony.
- honey nftables default-deny egress (same allowlist). Containers cannot
  initiate off-box connections.
- Public inbound is rate-limited (`40/second`, burst 80).
- BGP/179 is listen-only: no OPEN-initiated sessions, no UPDATE/NLRI, no
  routing daemon.
- SNMP replies are tiny and rate-limited.
- SSH to honey: ops prefix + ci only.
- No outbound scanning. Cowrie download/VT plugins stay off.

## Deploy (owner)

Check Icinga on mon before and after each live step.

1. Confirm spare capacity on xcp01 (2 vCPU, 4 GiB, 60 GiB).
2. Create the isolated network if needed (`ansible-playbook playbooks/dom0.yml`
   after merge, or `xe network-create name-label=xenbr-honey`).
3. Attach rtr `enX5` to `xenbr-honey` (`xe vif-create` device=5). Deploy
   `configs/rtr/networkd/10-enX5.network`, then `networkctl reload`.
4. Apply the FRR static route: `playbooks/frr.yml --limit rtr`.
5. Dry-run, then create the VM:

   ```sh
   HONEY_NET=<xenbr-honey-uuid> KIM_PUBKEY_FILE=~/id_kim.pub scripts/create-honey-vm.sh
   HONEY_NET=<uuid> KIM_PUBKEY_FILE=~/id_kim.pub scripts/create-honey-vm.sh --apply
   ```

6. Bootstrap accounts from the ops workstation:

   ```sh
   KIM_KEY_PATH=<id_kim> ansible-playbook playbooks/kim-ops-key.yml --tags apply --limit honey
   CI_KEY_PATH=<id_ci> ansible-playbook playbooks/ci-runner-key.yml --tags apply --limit honey
   ```

7. Open a **bootstrap egress window** (`honeynet_bootstrap_egress: true` in
   `host_vars/honey.yml`), then:

   ```sh
   ansible-playbook playbooks/firewall.yml --tags apply --limit honey,rtr,log -e firewall_apply=true
   ansible-playbook playbooks/honeynet.yml --tags apply -e honeynet_apply=true
   ansible-playbook playbooks/monitoring.yml --tags apply --limit honey,mon -e monitoring_apply=true
   ansible-playbook playbooks/logs.yml --tags apply --limit honey,log -e logs_apply=true
   ansible-playbook playbooks/knot.yml --tags apply --limit dns
   ansible-playbook playbooks/prometheus.yml --tags apply --limit mon -e prometheus_apply=true
   ```

8. Confirm from honey: `curl -6 https://deb.debian.org` fails after you set
   `honeynet_bootstrap_egress: false` and re-apply honeynet. Confirm
   `ping6` from honey to `2a0c:b641:b50:2::50` fails. Confirm Vector can
   reach `log:6000`.
9. Issue Let's Encrypt certificates for the `*.lab.as215932.net` names
   (DNS-01 via Knot on the proxy/ops path — honey cannot reach ACME).
   Copy `persona.crt` / `persona.key` to `/opt/honeynet/tls/` and restart
   `honeynet-decoys`.
10. Ask RIPE to delegate reverse DNS for `2a0c:b641:b5f::/64` to
    `ns1/ns2.servify.network`. Until then PTRs exist only on our Knot.
11. Flip `rtr_honeynet_expose: true` and re-apply firewall to rtr.
12. Remove `:!honey` from `scripts/ci/check-drift.sh` once the VM is in
    the sweep.

Abuse mail for `as215932.net` should work before exposure; the zone is
currently parked.

## Kill switch (provider complaint)

Do this first, then investigate:

1. On rtr: `/usr/local/sbin/honeynet-kill-switch.sh expose-off`
2. If egress is suspected: `honeynet-kill-switch.sh egress-lock`
3. Durable: set `rtr_honeynet_expose: false`, apply firewall `--limit rtr`
4. Last resort: pause or shut down the honey VM in XOA

Production forwarding is not part of the kill switch.

## Teardown

1. Kill switch (`expose-off` + `egress-lock`).
2. `xe vm-shutdown` / destroy honey; destroy `xenbr-honey` VIFs on rtr.
3. Remove the FRR static route and `enX5` address; revert firewall.
4. Remove `lab.as215932.net` records and the honeynet reverse zone.
5. Loki retains honeynet streams for 90 days, then the compactor deletes them.

## Owner-held items

- Merge this PR (do not apply from the assistant).
- Spare capacity check on the OVH host.
- RIPE reverse delegation for the honeynet `/64`.
- Let's Encrypt issuance (TSIG already on proxy; honey has no ACME egress).
- `KIM_PUBKEY_FILE` / `CI_KEY_PATH` for bootstrap.
- Throwaway GitHub account for `honeynet/decoy-repo/` (not the AS215932 org).
- Canary token rotation: replace `PLACEHOLDER` values at deploy, never commit
  live tokens.
- Confirm abuse@ / noc@ delivery before public exposure.
- Servperso / OVH are **not** being notified; containment is the control.

## Decoy repository

`honeynet/decoy-repo/` is the public IaC lure. Publish it later from a
separate throwaway account. Tokens in that tree are placeholders.
