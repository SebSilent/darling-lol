#!/usr/bin/env bash
# Launch League of Legends (Darling) from a desktop icon, without a terminal.
#
# Nothing in this launcher closes anything on its own: no client-window idle stop,
# no in-game client close or hide, no runtime teardown when the runner exits. The
# session ends only when you close it or the game exits.
#
# Log: ~/.local/share/darling-lol/launch.log
set -uo pipefail

ROOT=/home/silent/Projects/LOL
DARLING=/usr/local/bin/darling
PREFIX="$HOME/.darling"
LOGDIR="$HOME/.local/share/darling-lol"
LOG="$LOGDIR/launch.log"

mkdir -p "$LOGDIR"
exec >>"$LOG" 2>&1
echo "=== launch $(date '+%F %T') ==="

cd "$ROOT" || exit 1

# Boot a clean runtime. darlingserver and mldr are long-lived and they spawn the
# game, so a runtime left over from an earlier launch is stopped here and the game
# starts from a fresh boot. Issue #436: a stale session is the usual reason the
# game cannot complete its 127.0.0.1 handshake.
if pgrep -x darlingserver >/dev/null 2>&1; then
	echo "stopping an existing runtime"
	"$DARLING" shutdown >/dev/null 2>&1
	for _ in 1 2 3 4 5 6 7 8 9 10; do
		pgrep -x darlingserver >/dev/null 2>&1 || break
		sleep 1
	done
	if pgrep -x darlingserver >/dev/null 2>&1; then
		pkill -9 -x darlingserver 2>/dev/null
		sleep 2
	fi
fi
rm -f "$PREFIX/.init.pid"

# Guest /tmp is <prefix>/private/tmp; Indium reads its tuning files there when the
# Metal device is created, so they must exist before launch.
guest_tmp="$PREFIX/private/tmp"
mkdir -p "$guest_tmp"
# NVIDIA timeline waits can wake late after GPU completion; Indium polls for this
# many microseconds before blocking (vendor default 2000, capped at 10000).
echo 10000 >"$guest_tmp/metal-wait-spin-us" 2>/dev/null ||
	echo "warning: could not write metal-wait-spin-us"
# Opt-in instrumentation: LOL_MEASURE=1 records per-frame worker and present
# timestamps to metal-frame-intervals.csv and metal-present-intervals*.csv.
if [ "${LOL_MEASURE:-0}" = 1 ]; then
	: >"$guest_tmp/metal-frame-interval-capture"
	echo "measurement enabled for this match"
fi

# The game runs in a transient systemd user scope with MemorySwapMax=0, so the
# kernel cannot evict its pages to zram. systemd destroys the scope when the game
# exits, crashes or is killed, so there is no system state left to undo.
#
# Adapted from the RunLoL.sh attached to issue #436, minus the parts that do not
# apply here: zink (we are on NVIDIA, not Mesa), RCLOL_WAYLAND=1 (broken, fixed
# only in the still-open PR #437), switcherooctl (single GPU) and gamemoderun
# (not installed). Their DISABLE_MANGOHUD / DISABLE_LSFGVK / DISABLE_VKDAEDALUS
# are kept for parity but are no-ops on this machine - none of those tools exist.
#
# The Vulkan layer suppression that used to live here was dead code and has been
# removed. This host does have implicit layer manifests (Steam overlay/Fossilize,
# gamescope WSI, NVIDIA Optimus), but none of them carries "enable_default": they
# activate only through their enable_environment variable, which is set when a game
# is launched through Steam or with PRIME offload. Neither applies here, so nothing
# was injecting into Indium and there was nothing to suppress.
#
# The MKL overrides force Intel MKL's dispatch to the AVX2 path. Under profile=compat
# the guest claims an Intel i7-9750H through CPUID, but XGETBV and XSAVE are not
# trapped, so xgetbv returns the real AMD XCR0 (no MPX, no Processor Trace). MKL
# validates AVX support through XCR0, sees an Intel CPU with non-Intel save state,
# and aborts with "CPU 0 is not supported" - which the 16.24 Riot Client then turns
# into "mutex lock failed: Invalid argument". profile=host would fix MKL but earns
# VAN 101 (invalid system), so the Intel identity is mandatory and MKL is what has to
# be told. Both your CPU and the claimed one support AVX2, so this picks a path that
# is correct on the real hardware.
exec systemd-run --user --scope --quiet \
	--property=MemorySwapMax=0 \
	--property=Description="League of Legends (Darling)" \
	-- env \
	DISPLAY="${DISPLAY:-:0}" \
	RCLOL_REGION=LAS \
	RCLOL_LOCALE=en_US \
	RCLOL_CLEAN_STALE_HELPERS=1 \
	RCLOL_STOP_AFTER_CLIENT_SECONDS=0 \
	RCLOL_CLIENT_IN_GAME_TRICKS=0 \
	RCLOL_CLOSE_CLIENT_IN_GAME=0 \
	RCLOL_HIDE_CLIENT_IN_GAME=0 \
	RCLOL_HIDE_LEAGUE_SPLASH=0 \
	MKL_ENABLE_INSTRUCTIONS=AVX2 \
	MKL_DEBUG_CPU_TYPE=5 \
	sh scripts/run.sh
