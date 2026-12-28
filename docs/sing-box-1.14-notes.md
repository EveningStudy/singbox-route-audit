# sing-box 1.14 & OpenWrt Practical Pitfalls

Notes distilled from real-world deployment and debugging of `sing-box 1.14` on OpenWrt / ARM routers.

## 1. Mixing `rule_set` and `ip_cidr` in a single default route rule is `OR`, not `AND`

In `sing-box` default route rules, destination matchers (`domain`, `domain_suffix`, `rule_set`, `ip_cidr`) are evaluated as a logical **OR** when placed in the same rule object.

**Wrong** (rejects *all* matching domains **or** *all* IPv6 traffic):

```json
{
  "rule_set": ["example-set"],
  "ip_cidr": ["::/0"],
  "action": "reject"
}
```

**Correct** (use an explicit `logical` rule with `"mode": "and"`):

```json
{
  "type": "logical",
  "mode": "and",
  "rules": [
    { "rule_set": ["example-set"] },
    { "ip_cidr": ["::/0"] }
  ],
  "action": "reject"
}
```

This is especially useful when an IPv4-only upstream outbound handles a domain set while a dual-stack fallback handles literal IPv6 addresses: rejecting IPv6 specifically for that domain set lets modern clients fall back to IPv4 via Happy Eyeballs (RFC 8305) in milliseconds without splitting IPv4 and IPv6 traffic across different exits.

## 2. Migrating GeoIP/IP checks in DNS rules (`evaluate` + `match_response`)

Starting in `sing-box 1.14`, legacy address-filtering fields directly inside DNS rules are deprecated in favor of explicit response matching (`evaluate` + `match_response: true`).

If you use FakeIP for known remote domains and want unclassified domains to be checked against a GeoIP rule-set **without** leaking queries to a local resolver first:

```json
{
  "query_type": ["A"],
  "action": "evaluate",
  "server": "dns-remote"
},
{
  "query_type": ["A"],
  "match_response": true,
  "rule_set": ["geoip-local"],
  "action": "route",
  "server": "dns-local"
},
{
  "query_type": ["A"],
  "server": "dns-fakeip"
}
```

How it works:
1. Known local domains hit `dns-local` directly; known remote domains hit `dns-fakeip` directly (0 ms).
2. Unclassified domains are first evaluated via `dns-remote`.
3. Only if the resolved IP matches `geoip-local` does the rule re-route to `dns-local` for an optimal local CDN IP; otherwise it falls through to `dns-fakeip`.

## 3. Tailscale STUN & WireGuard bypass on transparent routers

When running `sing-box` in transparent `tun` + `auto_redirect` mode on a LAN gateway, allowing only `udp/41641` is not enough for LAN clients running Tailscale.

Tailscale clients send STUN probes to **`udp/3478`** and often initiate WireGuard traffic **from** `source_port: 41641` to arbitrary remote ports. If those packets are captured by a non-direct outbound:
- `tailscale netcheck` reports the remote outbound IP instead of the router's real WAN IP.
- Direct peer-to-peer NAT traversal fails and traffic falls back to distant DERP relays.

Place these direct rules **before** `action: "sniff"`:

```json
{
  "network": "udp",
  "port": [41641, 3478],
  "outbound": "direct"
},
{
  "network": "udp",
  "source_port": [41641],
  "outbound": "direct"
}
```

## 4. OpenWrt `auto_redirect` + `flow_offloading` & single-core SoftIRQ bottlenecks

- **Disable `flow_offloading`**: OpenWrt software/hardware flow offloading bypasses `nftables` hooks required by `sing-box` `auto_redirect`.
- **Check IRQ affinity & RPS on ARM routers**: With `flow_offloading=0`, high-throughput TCP forwarding runs through CPU SoftIRQs and user-space splice. If both WAN (`eth0`) and LAN (`eth1`) IRQs default to CPU 0 (common on quad-core ARM boards missing an entry in `/etc/hotplug.d/net/40-net-smp-affinity`), CPU 0 can saturate at 99% SoftIRQ around 650–700 Mbps and trigger NIC RX FIFO overflows while other cores sit idle.
- Splitting WAN/LAN hard IRQs onto separate cores, spreading `rps_cpus` onto the remaining cores, and enlarging the NIC RX ring buffer (`ethtool -G`) typically restores full 1 Gbps line rate with zero RX FIFO overflows.
