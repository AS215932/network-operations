# Changelog

All notable changes to Hyrule Networks (AS215932) `network-operations` are
documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed
- Vault Agent AppRole auth now survives restarts (`vault_agent_require_durable_secret_id`),
  and every agent host publishes freshness metrics with an Icinga check on them.
  A response-wrapped SecretID is consumed on first read, so the 2026-07-18 restart
  left `vault-agent-hyrule-cloud` on `api` 403-looping until 2026-07-25 with
  `/opt/hyrule-cloud/.env` frozen and no alert. See
  `docs/runbooks/vault-agent-durable-auth.md`.

### Added
- Phase 1 research honeynet: isolated `honey` VM, `2a0c:b641:b5f::/64`, rtr static route and containment, decoy services, 90-day Loki retention, and health-only monitoring. Public exposure stays off until the owner enables it.
- Profile/README optimization pass: roadmap, architecture diagrams, screenshots, contributing guide, and changelog.

### Removed
- In-repo Engineering Loop runtime, prompt/skill docs, Pi extension, model
  policies, and loop-specific test suite after extraction to
  `AS215932/engineering-loop`.

## [2025.06] — Infrastructure hardening & automation

### Added
- Promotion-runbook documentation for app deployments.
- `apply.yml` playbook orchestration with GitHub environment gates.
- Agentic engineering loop extracted into its own repository (`engineering-loop`).

### Changed
- Moved production deploy authority from app repos into `network-operations`.
- Switched Icinga queries to REST-API-first in `hyrule-mcp`.

## [2025.05] — Multi-homing & IXP expansion

### Added
- Additional IXP presence and peering sessions.
- RPKI ROA and IRR object registration finalized.
- WireGuard full-mesh overlay for stateless routing.

### Changed
- Refined BGP routing policy and ECMP load balancing.

## [2025.04] — Core routing fabric

### Added
- Deployed core routers `cr1-nl1`, `cr1-de1`, `cr1-ch1` on FreeBSD + FRRouting.
- Deployed edge router `rtr` at OVH on Debian 13 + FRRouting.
- OSPFv3 internal connectivity established.

## [2025.03] — ASN & prefix allocation

### Added
- AS215932 assigned.
- IPv6 prefix allocation received.
- PeeringDB and RIPE IRR records created.
