#!/usr/bin/env bash
# Launch League of Legends (Darling). Baseline version: no environment tweaks.
#
# Everything upstream's own defaults decide stays upstream's call. The only
# additions are the two things a desktop icon needs and cannot get from a
# terminal: a fresh runtime (issue #436 shows a stale session breaks the game's
# 127.0.0.1 handshake) and a DISPLAY value.
#
# Removed from the previous version, for reference:
#   systemd-run --scope MemorySwapMax=0  (kept game pages out of zram)
#   RCLOL_STOP_AFTER_CLIENT_SECONDS      (upstream default is 60)
#   RCLOL_CLIENT_IN_GAME_TRICKS=0        (upstream default is already off)
#   RCLOL_CLOSE/HIDE_CLIENT_IN_GAME=0    (same)
#   RCLOL_HIDE_LEAGUE_SPLASH=0           (same)
#   RCLOL_CLEAN_STALE_HELPERS=1
#   MKL_ENABLE_INSTRUCTIONS / MKL_DEBUG_CPU_TYPE
#   metal-wait-spin-us=10000             (NVIDIA GPU-wait polling)
#   compat.hostname / compat.power_profiles are read from the prop file, not here
#
# Log: ~/.local/share/darling-lol/launch.log
set -uo pipefail

ROOT=/home/silent/Projects/LOL
LOG="$HOME/.local/share/darling-lol/launch.log"
mkdir -p "$(dirname "$LOG")"
exec >>"$LOG" 2>&1

echo "=== launch $(date '+%F %T') ==="
cd "$ROOT" || exit 1

/usr/local/bin/darling shutdown
sleep 5
rm -f "$HOME/.darling/.init.pid"

# Guest /tmp is <prefix>/private/tmp, and Indium reads this when it creates the
# Metal device. NVIDIA timeline waits can wake late after GPU completion; the
# vendor default poll budget is 2000us and the cap is 10000. Restored here after
# the baseline rewrite dropped it.
echo 10000 > "$HOME/.darling/private/tmp/metal-wait-spin-us" 2>/dev/null ||
	echo "warning: could not write metal-wait-spin-us"

# THE CRASH FIX. Riot's 16.24 bundles the Krisp noise-cancellation SDK, whose
# Intel MKL cannot initialise under Darling (no xgetbv/XSAVE reporting), and Krisp
# continues after that failure and corrupts memory: "Intel MKL ERROR: CPU 0 is not
# supported" then mutex lock failed (SIGABRT) or SIGSEGV, with the crash frames
# resolving to libkrisp-audio-sdk.9.16.0.dylib. Disabling noise suppression stops
# Krisp loading at all. Same as unticking Noise Suppression in the client's Voice
# settings; re-asserted here because the client rewrites this file.
prefs="$HOME/.darling/Applications/League of Legends.app/Contents/LoL/Config/LCULocalPreferences.yaml"
if [ -f "$prefs" ] && grep -q 'noiseSuppressionEnabled: true' "$prefs"; then
	sed -i 's/^\( *noiseSuppressionEnabled: \)true/\1false/' "$prefs"
	echo "noise suppression disabled (Krisp crash workaround)"
fi

# No MKL variables here: MKL_ENABLE_INSTRUCTIONS and MKL_DEBUG_CPU_TYPE were
# tested and changed nothing, because the MKL failure is inside the Krisp
# noise-cancellation SDK and the real fix is not loading Krisp at all
# (noiseSuppressionEnabled: false in the client's LCULocalPreferences.yaml).
exec env DISPLAY="${DISPLAY:-:0}" sh scripts/run.sh
