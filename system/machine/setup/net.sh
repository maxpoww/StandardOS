# setup/net.sh — IS THERE INTERNET, shared by the screen (run.sh) and the
# installer's build (install-build.sh): one probe, sourced. Needs RUN (a
# folder for the answer's body), CACHE_URL, CACHE_HTTP and GITHUB_URL.
# shellcheck shell=bash
probe_cache=fail; probe_github=fail; probe_why=""
# The probe: cache.nixos.org must answer as the cache it is (client.nix's
# test), and GitHub must answer (the newest version's pieces are there).
# curl's code names the cause: 6 DNS, 7/28 unreachable, a TLS error the clock
# or an interception; an http:// answer that is not the cache, a portal.
probe() {
  local body code rc=0
  body=$(mktemp "$RUN/probe.XXXXXX")
  code=$(curl -sS --max-time 8 -o "$body" -w '%{http_code}' "$CACHE_URL/nix-cache-info" 2>/dev/null) || rc=$?
  if [ "$rc" = 0 ] && [ "$code" = 200 ] && grep -q '^StoreDir: /nix/store$' "$body"; then
    probe_cache=ok; probe_why=""
  else
    probe_cache=fail
    case $rc in
      6) probe_why=dns ;;
      7 | 28 | 56 | 52) probe_why=unreachable ;;
      35 | 51 | 53 | 54 | 58 | 59 | 60 | 77 | 80 | 82 | 83 | 90 | 91) probe_why=tls ;;
      *) probe_why=other ;;
    esac
    if [ "$probe_why" = tls ] || [ "$probe_why" = other ]; then
      : > "$body"; rc=0
      code=$(curl -s --max-time 8 -o "$body" -w '%{http_code}' "$CACHE_HTTP/nix-cache-info" 2>/dev/null) || rc=$?
      if [ "$rc" = 0 ] && { [ "$code" != 200 ] || ! grep -q '^StoreDir: /nix/store$' "$body"; }; then
        probe_why=portal
      fi
    fi
  fi
  rm -f "$body"
  rc=0
  code=$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' "$GITHUB_URL" 2>/dev/null) || rc=$?
  if [ "$rc" = 0 ] && [[ "$code" =~ ^[23] ]]; then probe_github=ok; else probe_github=fail; fi
  return 0
}
online() { [ "$probe_cache" = ok ]; }
