#!/usr/bin/env bash
# Tests scrub_once.sh's verdict with a fake zpool and curl: clears only after
# a clean scrub with unchanged counts. Touches no pool, sends nothing.
set -uo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT; mkdir "$T/bin"; fails=0; export T SCRUB_TEST=1
cat > "$T/bin/zpool" <<'S'
#!/bin/bash
case "$1" in
  scrub) [ -f "$T/noscrub" ] && exit 1; cp "$T/w_after" "$T/w"; cp "$T/scan_after" "$T/scan" ;;
  clear) echo x >> "$T/cleared" ;;
  status) printf '  pool: datapool\n state: ONLINE\n  scan: %s\nconfig:\n\n\tNAME STATE READ WRITE CKSUM\n\tdatapool ONLINE 0 0 0\n\t  sda ONLINE 0 %s 0\n\nerrors: %s\n' "$(cat "$T/scan")" "$(cat "$T/w")" "$(cat "$T/errs")" ;;
esac
S
printf '#!/bin/sh\n' > "$T/bin/curl"; chmod +x "$T/bin/"*; export PATH="$T/bin:$PATH"
CLEAN="scrub repaired 0B in 00:30:00 with 0 errors on Wed Dec 16 02:30:00 2026"
t() { # name scan w_after errs want_cleared want_title
  rm -f "$T/cleared"; echo 8 > "$T/w"; echo old > "$T/scan"; echo "$2" > "$T/scan_after"; echo "$3" > "$T/w_after"; echo "$4" > "$T/errs"
  out=$("$HERE/scrub_once.sh" run 2>/dev/null); c=no; [ -f "$T/cleared" ] && c=yes
  [ "$c" = "$5" ] && [[ "$out" == "$6"* ]] && echo "ok   $1" || { echo "FAIL $1: cleared=$c, $out"; fails=1; }
}
t "clean: clears" "$CLEAN" 8 "No known data errors" yes "Disk check clean, alert cleared"
t "new write errors: keeps" "$CLEAN" 9 "No known data errors" no "Disk check found a problem"
t "repaired data: keeps" "${CLEAN/0B/64K}" 8 "No known data errors" no "Disk check found a problem"
t "scrub errors: keeps" "${CLEAN/with 0/with 3}" 8 "3 data errors" no "Disk check found a problem"
t "cancelled scrub: keeps" "scrub canceled on Wed Dec 16" 8 "No known data errors" no "Disk check found a problem"
touch "$T/noscrub"; t "scrub refused: keeps" "$CLEAN" 8 "No known data errors" no "Disk check did not run"
[ "$fails" -eq 0 ] && echo "all passed" || exit 1
