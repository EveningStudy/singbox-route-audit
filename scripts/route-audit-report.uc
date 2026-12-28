// Summary report generator for route-audit-sample.uc
// Highlights traffic by exit, split-exit hosts (same host across >1 exit),
// bare-IP / DoH traffic, and top active hosts.

import { readfile } from 'fs';

const AUDIT_FILE = getenv('AUDIT_FILE') || '/tmp/singbox-route-audit.json';
const MAX_ENTRIES = int(getenv('MAX_ENTRIES') || '2500');
const DIRECT_EXIT = getenv('DIRECT_EXIT') || 'direct';

let raw = readfile(AUDIT_FILE);
if (!raw) {
  print("No route audit samples found at " + AUDIT_FILE + "\n");
  exit(0);
}

let st = json(raw) || {};
let db = st.hosts || st;
let arr = values(db);

let by_exit = {};
let by_host = {};
let bare_non_direct = [];
let doh_hits = [];
let doh_list = [
  "dns.google",
  "cloudflare-dns.com",
  "dns.quad9.net",
  "doh.pub",
  "dns.alidns.com",
  "mozilla.cloudflare-dns.com",
  "doh.opendns.com"
];

for (let r in arr) {
  let b = r.bytes != null ? r.bytes : ((r.dl || 0) + (r.ul || 0));
  r._b = b;
  by_exit[r.exit] = (by_exit[r.exit] || 0) + b;

  if (!by_host[r.host]) by_host[r.host] = [];
  push(by_host[r.host], r);

  if (r.ip_only && r.exit != DIRECT_EXIT) push(bare_non_direct, r);
  for (let d in doh_list) {
    if (r.host == d || index(r.host, "." + d) >= 0) push(doh_hits, r);
  }
}

printf("=== 0. AUDIT META ===\n  entries=%d/%d  evicted=%d  started=%s  updated=%s\n\n",
  length(arr), MAX_ENTRIES, st.evicted || 0,
  st.started_at ? ("" + st.started_at) : "unknown",
  st.updated_at ? ("" + st.updated_at) : "unknown");

print("=== 1. TRAFFIC SUMMARY BY EXIT (SAMPLED) ===\n");
for (let e in keys(by_exit)) {
  printf("  %-14s : %.2f MB\n", e, by_exit[e] / 1048576.0);
}

print("\n=== 2. SPLIT-EXIT HOSTS (SAME HOST ROUTED TO >1 EXIT) ===\n");
let splits = [];
for (let h in keys(by_host)) {
  if (length(by_host[h]) > 1) {
    let tot = 0;
    for (let r in by_host[h]) tot += r._b;
    push(splits, { host: h, total: tot, rows: by_host[h] });
  }
}
if (length(splits) == 0) {
  print("  None detected.\n");
} else {
  sort(splits, (a, b) => b.total - a.total);
  for (let i = 0; i < length(splits) && i < 20; i++) {
    let s = splits[i];
    let parts = [];
    for (let r in s.rows) {
      push(parts, sprintf("%s:%.1fKB(seen=%d)", r.exit, r._b / 1024.0, r.seen));
    }
    printf("  %-40s | %s\n", s.host, join(" ; ", parts));
  }
}

print("\n=== 3. POTENTIAL DNS-BYPASS / BARE-IP & DoH HITS ===\n");
if (length(doh_hits) == 0 && length(bare_non_direct) == 0) {
  print("  None detected.\n");
} else {
  for (let r in doh_hits) {
    printf("  [DoH]     %-14s %-40s %.1f KB\n", r.exit, r.host, r._b / 1024.0);
  }
  sort(bare_non_direct, (a, b) => b._b - a._b);
  for (let i = 0; i < length(bare_non_direct) && i < 15; i++) {
    let r = bare_non_direct[i];
    printf("  [BARE-IP] %-14s %-40s %.1f KB (seen=%d)\n", r.exit, r.host, r._b / 1024.0, r.seen);
  }
}

print("\n=== 4. TOP 25 HOSTS BY TRAFFIC ===\n");
sort(arr, (a, b) => (b._b - a._b) || (b.seen - a.seen));
printf("%-12s %-11s %6s %10s  %-40s %s\n", "EXIT", "GROUP", "SEEN", "SUM_KB", "HOST", "RULE");
for (let i = 0; i < length(arr) && i < 25; i++) {
  let r = arr[i];
  printf("%-12s %-11s %6d %10.1f  %-40s %s\n", r.exit, r.group, r.seen, r._b / 1024.0, r.host, r.rule);
}
