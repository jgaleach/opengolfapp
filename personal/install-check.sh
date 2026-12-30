#!/bin/bash
# Tests install-iphone.sh's phone-finding and install steps with the bash that
# comes with macOS, a pretend Xcode, and a real device list. No phone needed.
set -euo pipefail
cd "$(dirname "$0")"
echo "bash $BASH_VERSION"
/bin/bash -n install-iphone.sh
T="$(mktemp -d)"; mkdir "$T/bin"
cat > "$T/bin/xcrun" <<'X'
#!/bin/bash
case "$*" in
  *"list devices"*)
    prev=""; for a in "$@"; do [ "$prev" = "--json-output" ] && cp "$FAKE_JSON" "$a"; prev="$a"; done
    cat "$FAKE_TABLE" ;;
  *"install app"*) echo "$*" >> "$FAKE_LOG" ;;
esac
X
chmod +x "$T/bin/xcrun"
cat > "$T/table" <<'X'
Name            Hostname   Identifier                                    State       Model                        Reality  
-------------   --------   -------------------------------------------   ---------   --------------------------   ---------
iPhone 18 Pro              FAFFE2F7-CA4A-49E5-A8DE-E9C8CB28755A (UDID)   shutdown    iPhone 18 Pro (iPhone19,2)   simulated
jPhone                     00008140-000000000000001C (UDID)              connected   iPhone 16 Pro (iPhone17,1)   physical 
X
grep iPhone "$T/table" | grep -v physical > "$T/none"
echo '{}' > "$T/empty.json"
# Everything from step 4 on, as it is in the script.
{ echo 'set -euo pipefail'; grep '^stop()' install-iphone.sh; echo 'pb() { echo later; }; APP=/x/Fake.app'; sed -n '/^# 4\. Install/,$p' install-iphone.sh; } > "$T/steps.sh"
run() { rm -rf "$T/w"; mkdir "$T/w"; : > "$T/log"; PATH="$T/bin:$PATH" WORK="$T/w" FAKE_JSON="$T/empty.json" FAKE_TABLE="$1" FAKE_LOG="$T/log" OGA_DEVICE="${2:-}" /bin/bash "$T/steps.sh" > "$T/out" 2>&1; }
run "$T/table" && grep -q "device 00008140-000000000000001C " "$T/log" && echo "ok   finds the real iPhone"
run "$T/table" MINE && grep -q "device MINE " "$T/log" && echo "ok   OGA_DEVICE still wins"
if run "$T/none"; then echo "FAIL installed with no phone"; exit 1; fi
grep -q "STOPPED: Connect and unlock" "$T/out" && echo "ok   stops with no phone"
