# singbox-route-audit

A tiny, zero-dependency, **RAM-only LRU route auditor** for `sing-box` on OpenWrt routers, written in OpenWrt's native `ucode` scripting language — plus a concise set of `sing-box 1.14` & OpenWrt routing pitfalls notes.

## Why?

When running `sing-box` as a transparent router on an embedded OpenWrt device (e.g. 1 GB RAM, SD/eMMC flash):
- You want ongoing visibility into **which domains hit which outbound/rule**, whether any host is **split across two exits** (e.g. IPv4 vs IPv6), or whether LAN clients are bypassing router DNS via DoH or bare IPs.
- You do **not** want to install heavy runtimes (Node/Python) or constantly write connection logs to flash storage.

`singbox-route-audit` polls `sing-box`'s local Clash API (`127.0.0.1:9090/connections`), stores only aggregated `(host, exit)` counters in `/tmp` (tmpfs/RAM) with **bounded LRU eviction** (default 2,500 entries, ~500 KB RAM), and never logs URLs, payloads, or client IPs.

## Features

- **Native OpenWrt `ucode`**: runs directly on OpenWrt 23.05+ / 24.10 / 25.12 with zero extra packages.
- **Bounded memory (LRU)**: evicts the least-recently-seen entries in batches once `MAX_ENTRIES` is reached, so long-running routers never stop recording new hosts or grow unbounded.
- **Actionable report (`route-audit-report.uc`)**:
  - Sampling metadata (`entries/max`, eviction count, timestamps)
  - Traffic totals grouped by outbound exit
  - **Split-exit detector**: automatically flags hosts that landed on more than one exit
  - **DNS-bypass detector**: flags common DoH endpoints and non-direct bare-IP traffic
  - Top 25 hosts by sampled traffic with matched rule string

## Installation on OpenWrt

1. Ensure `clash_api` is enabled on loopback in your `sing-box` config:

```json
"experimental": {
  "clash_api": {
    "external_controller": "127.0.0.1:9090"
  }
}
```

2. Copy scripts to `/usr/local/bin/`:

```sh
install -m 0755 scripts/route-audit-sample.uc /usr/local/bin/
install -m 0755 scripts/route-audit-report.uc /usr/local/bin/
install -m 0755 scripts/sample-cron.sh /usr/local/bin/route-audit-cron.sh
```

3. Add a 1-minute cron entry (`crontab -e`):

```cron
* * * * * /usr/local/bin/route-audit-cron.sh
```

4. Print the audit summary anytime:

```sh
ucode /usr/local/bin/route-audit-report.uc
```

Environment variables (optional): `AUDIT_FILE` (default `/tmp/singbox-route-audit.json`), `MAX_ENTRIES` (default `2500`), `EVICT_BATCH` (default `50`), `DIRECT_EXIT` (default `direct`), `CLASH_API` (default `http://127.0.0.1:9090`).

## Notes & Pitfalls

See [`docs/sing-box-1.14-notes.md`](docs/sing-box-1.14-notes.md) for concise notes on:
- `rule_set` + `ip_cidr` `OR` vs `logical AND` semantics in `sing-box` route rules
- `sing-box 1.14` DNS `evaluate` + `match_response: true` migration
- Transparent router Tailscale STUN (`udp/3478`) & `source_port: 41641` handling
- OpenWrt `auto_redirect`, `flow_offloading`, and ARM multi-core IRQ/RPS tuning

## License

MIT
