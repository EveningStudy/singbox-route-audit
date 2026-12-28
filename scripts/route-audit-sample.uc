// In-memory LRU route auditor for sing-box Clash API (/connections)
// Runtime: OpenWrt native ucode (zero Python/Node dependencies, RAM-only in /tmp)

import { stdin, readfile, writefile } from 'fs';

const AUDIT_FILE = getenv('AUDIT_FILE') || '/tmp/singbox-route-audit.json';
const MAX_ENTRIES = int(getenv('MAX_ENTRIES') || '2500');
const EVICT_BATCH = int(getenv('EVICT_BATCH') || '50');

let raw = stdin.read('all');
if (!raw) exit(0);

let data;
try {
  data = json(raw);
} catch (e) {
  exit(0);
}

let conns = data?.connections || [];
if (length(conns) == 0) exit(0);

let now = time();
let state = {
  started_at: now,
  updated_at: now,
  evicted: 0,
  hosts: {},
  conns: {}
};

let prev = readfile(AUDIT_FILE);
if (prev) {
  try {
    let p = json(prev);
    if (p && p.hosts) {
      state = p;
      if (!state.started_at) state.started_at = now;
      if (state.evicted == null) state.evicted = 0;
    }
  } catch (e) {}
}
state.updated_at = now;

let active_ids = {};
for (let c in conns) {
  let id = c?.id;
  if (!id) continue;

  let m = c?.metadata || {};
  let is_ip_only = !m.host;
  let host = m.host || m.destinationIP || '';
  if (!host) continue;

  let chains = c?.chains || [];
  let exit_node = length(chains) > 0 ? chains[0] : 'unknown';
  let top_group = length(chains) > 0 ? chains[length(chains) - 1] : exit_node;
  let rule = c?.rule || '';

  let total_b = (c?.download || 0) + (c?.upload || 0);
  let prev_b = state.conns[id] || 0;
  let delta = total_b >= prev_b ? (total_b - prev_b) : total_b;
  active_ids[id] = total_b;

  let key = host + '|' + exit_node;
  if (!state.hosts[key]) {
    let ks = keys(state.hosts);
    if (length(ks) >= MAX_ENTRIES) {
      // LRU eviction: drop entries with oldest last_seen (tie-break by seen & bytes)
      sort(ks, (a, b) => {
        let ra = state.hosts[a], rb = state.hosts[b];
        let ta = ra.last_seen || 0, tb = rb.last_seen || 0;
        if (ta != tb) return ta - tb;
        let sa = ra.seen || 0, sb = rb.seen || 0;
        if (sa != sb) return sa - sb;
        return (ra.bytes || 0) - (rb.bytes || 0);
      });
      let drop_n = length(ks) - MAX_ENTRIES + EVICT_BATCH;
      for (let i = 0; i < drop_n && i < length(ks); i++) {
        delete state.hosts[ks[i]];
        state.evicted += 1;
      }
    }
    state.hosts[key] = {
      host: host,
      exit: exit_node,
      group: top_group,
      rule: rule,
      seen: 0,
      bytes: 0,
      ip_only: is_ip_only,
      last_seen: now
    };
  }

  state.hosts[key].seen += 1;
  state.hosts[key].bytes += delta;
  state.hosts[key].rule = rule;
  state.hosts[key].last_seen = now;
}

// Keep only currently active connection IDs to bound memory tightly
state.conns = active_ids;

writefile(AUDIT_FILE + '.tmp', sprintf('%J\n', state));
