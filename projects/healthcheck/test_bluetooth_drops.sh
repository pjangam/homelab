#!/usr/bin/env bash
# Tests check_bluetooth_drops.sh with a fake journalctl: no alert is sent and
# the real journal is not read.
set -uo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fails=0
cat > "$T/journalctl" <<S
#!/usr/bin/env bash
case "\$*" in *--since*) cat "$T/recent" ;; *) cat "$T/controller" ;; esac
S
chmod +x "$T/journalctl"
lines() { for _ in $(seq "$1"); do echo "$2"; done; }
DROP='usb 1-1: USB disconnect, device number 60'
HANG='Bluetooth: hci0: command 0x0c03 tx timeout'
OK='xhci_hcd 0000:00:14.0: xHCI Host Controller'
DEAD='xhci_hcd 0000:00:14.0: HC died; cleaning up'
check() { # name, controller line, recent lines, expected headline part ("" = silent)
  echo "$2" > "$T/controller"; printf '%s' "${3:+$3$'\n'}" > "$T/recent"
  local out; out=$(JOURNALCTL="$T/journalctl" "$HERE/check_bluetooth_drops.sh")
  if { [ -z "$4" ] && [ -z "$out" ]; } || { [ -n "$4" ] && head -1 <<< "$out" | grep -q "^🔥.*$4"; }; then echo "PASS: $1"
  else echo "FAIL: $1"; sed 's/^/    /' <<< "$out"; fails=$((fails+1)); fi
}
check "healthy is silent"                       "$OK"   ""                    ""
check "one drop is silent"                      "$OK"   "$DROP"               ""
check "four drops are silent"                   "$OK"   "$(lines 4 "$DROP")"  ""
check "a loop alerts"                           "$OK"   "$(lines 85 "$DROP")" "crash-looping"
check "hangs without drops alert (November)"    "$OK"   "$(lines 80 "$HANG")" "crash-looping"
check "drops on another port are ignored"       "$OK"   "$(lines 85 "${DROP/1-1/1-4}")" ""
check "a dead controller alerts with no drops"  "$DEAD" ""                    "USB controller died"
check "a dead controller wins over the loop"    "$DEAD" "$(lines 85 "$DROP")" "USB controller died"
# healthcheck.sh re-sends when a headline changes, so counts must stay out of it.
a=$(echo "$OK" > "$T/controller"; lines 40 "$DROP" > "$T/recent"; JOURNALCTL="$T/journalctl" "$HERE/check_bluetooth_drops.sh" | head -1)
b=$(lines 85 "$DROP" > "$T/recent"; JOURNALCTL="$T/journalctl" "$HERE/check_bluetooth_drops.sh" | head -1)
if [ -n "$a" ] && [ "$a" = "$b" ]; then echo "PASS: the headline does not change with the count"; else echo "FAIL: headline changes: $a / $b"; fails=$((fails+1)); fi
echo; [ "$fails" -eq 0 ] && { echo "All checks passed."; exit 0; }
echo "$fails check(s) failed."; exit 1
