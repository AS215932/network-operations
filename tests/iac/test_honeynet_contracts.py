"""Phase 1 honeynet contracts: isolation, prefix, listen-only BGP, no secrets."""

import unittest
from pathlib import Path

import yaml

REPO = Path(__file__).resolve().parents[2]


class HoneynetContractsTest(unittest.TestCase):
    def test_prefix_is_the_unused_b5f_64(self):
        all_vars = yaml.safe_load((REPO / "ansible/inventory/group_vars/all.yml").read_text())
        self.assertEqual(all_vars["honeynet_subnet"], "2a0c:b641:b5f::/64")
        self.assertEqual(all_vars["peers"]["honey"]["ipv6"], "2a0c:b641:b5f::10")

    def test_honey_is_not_an_infra_vm(self):
        hosts = yaml.safe_load((REPO / "ansible/inventory/hosts.yml").read_text())
        infra = hosts["all"]["children"]["infra_vms"]["hosts"]
        self.assertNotIn("honey", infra)
        self.assertIn("honey", hosts["all"]["children"]["linux"]["hosts"])
        self.assertIn("honey", hosts["all"]["children"]["honeynet"]["hosts"])

    def test_rtr_static_route_and_no_more_specific_announcement(self):
        frr = (REPO / "configs/rtr/frr.conf").read_text()
        self.assertIn("ipv6 route 2a0c:b641:b5f::/64 2a0c:b641:b5f::10", frr)
        self.assertNotIn("network 2a0c:b641:b5f::/64", frr)
        self.assertIn("ipv6 prefix-list AS215932v6-out seq 5 permit 2a0c:b641:b50::/44", frr)

    def test_exposure_is_held_by_default(self):
        rtr = yaml.safe_load((REPO / "ansible/inventory/host_vars/rtr.yml").read_text())
        self.assertFalse(rtr["rtr_honeynet_expose"])

    def test_generated_rtr_firewall_isolates_honeynet(self):
        ruleset = (REPO / "ansible/generated/rtr/nftables.conf").read_text()
        self.assertIn("honeynet→production v6 isolation", ruleset)
        self.assertIn("honeynet default-deny egress", ruleset)
        self.assertIn("honeynet exposure held / kill switch", ruleset)
        self.assertIn("honeynet→log Vector ship", ruleset)

    def test_decoy_repo_has_placeholder_tokens_only(self):
        env = (REPO / "honeynet/decoy-repo/.env").read_text()
        self.assertIn("PLACEHOLDER", env)
        self.assertNotRegex(env, r"AKIA[0-9A-Z]{16}")

    def test_bgp_listener_never_sends_updates(self):
        src = (REPO / "ansible/roles/honeynet/files/honeynet_decoys.py").read_text()
        self.assertIn("Listen-only", src)
        self.assertNotIn("socket.create_connection", src)
        self.assertNotIn("urlopen", src)

    def test_drift_sweep_skips_honey_until_built(self):
        text = (REPO / "scripts/ci/check-drift.sh").read_text()
        self.assertIn(":!honey", text)


if __name__ == "__main__":
    unittest.main()
