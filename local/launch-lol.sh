#!/usr/bin/env bash
# Launch League of Legends (Darling) from a desktop icon, without a terminal.
#
# This script only launches the game. It never enables or disables system swap
# and changes no persistent system setting - the swapoff/swapon toggle is yours
# to run by hand. The one thing it does set is a limit on the game's own
# transient cgroup, which disappears with the game.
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

# Boot a clean runtime. darlingserver and mldr are long-lived and they are what
# spawn the game, so a runtime left over from an earlier launch is stopped here
# and the game starts from a fresh boot.
cd "$ROOT" || exit 1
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
# A server stopped above can leave a stale marker that makes `darling shell` fail.
rm -f "$PREFIX/.init.pid"

# The guest's /tmp is <prefix>/private/tmp, and Indium reads its tuning files
# there when the Metal device is created - so they must exist before launch.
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
# exits, crashes or is killed, so there is no system state left to undo - which is
# why this is a scope property and not a swapoff/swapon pair.
#
# RCLOL_CLIENT_IN_GAME_TRICKS reads closeLeagueClientDuringGame from the installed
# client's LCULocalPreferences.yaml - yours is true - so the client UI closes for
# the match and reopens afterwards.
exec systemd-run --user --scope --quiet \
	--property=MemorySwapMax=0 \
	--property=Description="League of Legends (Darling)" \
	-- env \
	DISPLAY="${DISPLAY:-:0}" \
	RCLOL_REGION=LAS \
	RCLOL_LOCALE=en_US \
	RCLOL_STOP_AFTER_CLIENT_SECONDS=900 \
	RCLOL_CLIENT_IN_GAME_TRICKS=1 \
	sh scripts/run.sh
