#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Source: VIctory-Linux@2bde0309ac12 scripts/linux/victory.sh
# larp.sh [init | play [NAME=value...] | run <larp.exe arguments...>]
# Runs the Windows larp.exe under Proton inside the Steam Linux Runtime, in a prefix of its own.
# Adapted from VIctory-Linux's scripts/linux/victory.sh and this repository's bin/launch.ps1.
#
#   init    makes the Proton prefix (once)
#   play    starts the game as series-x.cmd / series-s.cmd do, with the settings of play.conf
#   run     passes its arguments to larp.exe as they are (e.g. `larp.sh run --help`)
#
# Settings are read from $LARP_CONF (default: ~/.local/share/larp-proton/play.conf); see play.conf.example.sh.
# The whole script is one block: bash reads it all before running it, so a script updated (git pull) while the game
# runs does not go on from a stale position in the new file when the game ends.
{
set -u
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
STATE=${LARP_STATE:-$HOME/.local/share/larp-proton}
CONF=${LARP_CONF:-$STATE/play.conf}
STEAM_DIR=${STEAM_DIR:-$HOME/.local/share/Steam}

# Defaults, then the conf over them.
LARP_DIR=""          # the Larp runtime folder (bin/larp.exe, bin/shader-replace, bin/fsr, options.ini)
TITLE_EXE=""         # the title's executable, in your own unpacked game folder
EXE=""               # larp.exe to run (default: $LARP_DIR/bin/larp.exe)
PROTON="$STEAM_DIR/compatibilitytools.d/Proton-CachyOS Latest"
SLR="$STEAM_DIR/steamapps/common/SteamLinuxRuntime_4"
MOUNT=""             # extra host folders the runtime must see, colon-separated
CONSOLE=series-x     # series-x or series-s
FRAME_RATE=60        # 30, 40, 60
STREAM_BUDGET=""     # MB, empty for the game's own
INTRO=0              # 1 keeps the intro video
DRIVER_JSON=""       # a Vulkan ICD json to use instead of the system's (e.g. a patched RADV)
TRANSFER_QUEUE=0     # 1: RADV's experimental SDMA transfer queue for copies (RADV_EXPERIMENTAL=transfer_queue)
WIN11=1              # 0: leave the prefix's Windows version alone (else larp.exe is told Windows 11, for FSR frame generation)
SWITCHES=""          # extra NAME=value environment for larp.exe (LARP_* switches, RADV_*, ...)
[ -f "$CONF" ] && . "$CONF"

[ -n "$LARP_DIR" ] || { echo "set LARP_DIR in $CONF (the Larp runtime folder)"; exit 1; }
EXE=${EXE:-$LARP_DIR/bin/larp.exe}
[ -x "$PROTON/proton" ] || { echo "no Proton at $PROTON (set PROTON in $CONF)"; exit 1; }
[ -x "$SLR/_v2-entry-point" ] || { echo "no Steam Linux Runtime 4 at $SLR: install 'Steam Linux Runtime 4.0' in Steam"; exit 1; }

win() { local p; p=$(readlink -f "$1"); printf 'Z:%s' "${p//\//\\}"; }

mkdir -p "$STATE/compatdata"
export STEAM_COMPAT_CLIENT_INSTALL_PATH=$STEAM_DIR STEAM_COMPAT_DATA_PATH=$STATE/compatdata
export STEAM_COMPAT_INSTALL_PATH=$LARP_DIR
mounts=$LARP_DIR:$STATE:$REPO
[ -n "$TITLE_EXE" ] && mounts=$mounts:$(dirname "$(readlink -f "$TITLE_EXE")")
[ -n "$MOUNT" ] && mounts=$mounts:$MOUNT
[ -n "$DRIVER_JSON" ] && mounts=$mounts:$(dirname "$(readlink -f "$DRIVER_JSON")")
export STEAM_COMPAT_MOUNTS=$mounts
unset LD_LIBRARY_PATH
slr() { "$SLR/_v2-entry-point" --verb=run -- "$PROTON/proton" "$@"; }

mode=${1:-play}; [ $# -gt 0 ] && shift
if [ "$mode" = init ]; then
    slr run cmd.exe /d /c ver
    exit
fi

# vkd3d-proton's d3d12 and dxgi; Microsoft's d3dcompiler_47.dll beside larp.exe (Wine's own fails some shaders).
export WINEDLLOVERRIDES='d3d12,d3d12core,dxgi=n;d3dcompiler_47=n,b;winemenubuilder.exe=d'
[ -f "$(dirname "$EXE")/d3dcompiler_47.dll" ] ||
    echo "warning: no d3dcompiler_47.dll beside $EXE: Wine's compiler fails some of larp's shaders" >&2
[ -f "$(dirname "$EXE")/d3d12core.dll" ] ||
    echo "warning: no vkd3d-proton beside $EXE: Proton's own crashes RADV on one of larp's shaders (run build-vkd3d.sh)" >&2
[ -n "$DRIVER_JSON" ] && export VK_DRIVER_FILES=$DRIVER_JSON

if [ "$mode" = run ]; then
    cd "$LARP_DIR" || exit 1
    slr runinprefix "$EXE" "$@"
    exit
fi
[ "$mode" = play ] || { echo "usage: larp.sh init | play [NAME=value...] | run <larp.exe arguments>"; exit 1; }

[ -f "$TITLE_EXE" ] || { echo "no title executable at TITLE_EXE='$TITLE_EXE' (set it in $CONF)"; exit 1; }
[ -d "$STATE/compatdata/pfx" ] || { echo "no prefix yet: run '$0 init' first"; exit 1; }
case "$FRAME_RATE" in 30|40|60) ;; *) echo "FRAME_RATE is 30, 40 or 60"; exit 1;; esac
case "$CONSOLE" in series-x|series-s) ;; *) echo "CONSOLE is series-x or series-s"; exit 1;; esac

# Only these switches: none taken over from the shell this is started in (as launch.ps1).
for k in $(env | grep -o '^LARP_[A-Z0-9_]*'); do unset "$k"; done
mkdir -p "$LARP_DIR/cache" "$LARP_DIR/data" "$LARP_DIR/logs"
export LARP_CACHE_DIR=$(win "$LARP_DIR/cache") LARP_DATA_DIR=$(win "$LARP_DIR/data")
export LARP_FRAME_RATE=$FRAME_RATE
export LARP_DLSS_PATH=$(win "$LARP_DIR/bin/dlss") LARP_FSR_PATH=$(win "$LARP_DIR/bin/fsr")
# shellcheck disable=SC2086
for kv in $SWITCHES "$@"; do case "$kv" in *=*) export "$kv";; esac; done
# RADV's own transfer (SDMA) queue, so vkd3d-proton's copy queue runs on the DMA engine (larpcity/larp #498: one
# RX 7900 XTX went from 39-43 ms to 20.5 ms frames). Experimental in Mesa and not yet measured on RDNA 4: opt-in,
# `larp.sh play TRANSFER_QUEUE=1` for one run.
if [ "${TRANSFER_QUEUE:-0}" = 1 ]; then
    case ",${RADV_EXPERIMENTAL:-}," in *,transfer_queue,*) ;; *)
        export RADV_EXPERIMENTAL=${RADV_EXPERIMENTAL:+$RADV_EXPERIMENTAL,}transfer_queue;; esac
    echo "radv:   RADV_EXPERIMENTAL=$RADV_EXPERIMENTAL"
fi
# RADV's compiled code: vkd3d-proton's pipeline blobs leave it to Mesa's disk cache, whose 1 GB default holds a
# fraction of the title's ~95,000 pipelines; an evicted one compiles again at its first draw (seconds of freeze when
# an effect first shows). The cache stays where it is, only its limit is raised; `LARP_WARM_BLOBS=1` for one run
# fills it at the start (from PhialsBasement/larp-linux f954260).
export MESA_SHADER_CACHE_MAX_SIZE=${MESA_SHADER_CACHE_MAX_SIZE:-32G}
# AMD FSR frame generation reads the Windows build and will not start on Windows 10, which a Proton prefix reports
# (larp logs "FSR frame generation: the context could not be made (FidelityFX 6)"). Tell larp.exe alone it runs on
# Windows 11 (Wine's per-program AppDefaults Version), once per prefix, on AMD with FSR present. It only lets frame
# generation start when it is switched on; larp itself never reads the version. `WIN11=0` (or LARP_WIN11=0) skips it.
# From larpcity/larp 41128e8 (v1.3.1-linux-rc.1).
has_win11() {
    [ -f "$1" ] && awk '
        /^\[/ { inside = (tolower($0) ~ /^\[software\\+wine\\+appdefaults\\+larp\.exe\]/); next }
        inside && tolower($0) ~ /^"version"="win11"/ { found = 1 }
        END { exit found ? 0 : 1 }' "$1"
}
amd=0
for v in /sys/class/drm/card*/device/vendor; do [ "$(cat "$v" 2>/dev/null)" = 0x1002 ] && amd=1; done
if [ "${WIN11:-${LARP_WIN11:-1}}" != 0 ] && [ "$amd" = 1 ] && [ -d "$LARP_DIR/bin/fsr" ] &&
    ! has_win11 "$STATE/compatdata/pfx/user.reg"; then
    echo "wine:   reporting Windows 11 to larp.exe for FSR frame generation (WIN11=0 skips this)"
    slr runinprefix reg.exe add 'HKCU\Software\Wine\AppDefaults\larp.exe' /v Version /t REG_SZ /d win11 /f >/dev/null 2>&1 ||
        echo "warning: could not set Windows 11 for larp.exe: FSR frame generation may not start" >&2
fi

args=(run "$(win "$TITLE_EXE")" --execute)
[ "$CONSOLE" = series-s ] && args+=(--console series-s)
[ -n "$STREAM_BUDGET" ] && args+=(--stream-budget "$STREAM_BUDGET")
args+=(--)
[ "$INTRO" = 1 ] || args+=(-skipToIIS)

log=$LARP_DIR/logs/play.log
echo "title:  $TITLE_EXE, as an Xbox $CONSOLE"
echo "proton: $PROTON"
echo "exe:    $EXE"
echo "log:    $log"
# A power-saver (or balanced) profile can hold the CPU's clocks far below boost and cost frames while the card idles;
# a launch outside Steam or gamemode does not change it (from larpcity/larp PR #1924).
if command -v powerprofilesctl >/dev/null 2>&1; then
    case "$(powerprofilesctl get 2>/dev/null || true)" in
        power-saver) echo "warning: power profile is power-saver: the CPU's clocks may be held down (powerprofilesctl set performance)" >&2;;
        balanced) echo "note:   power profile is balanced; performance can avoid CPU throttling in heavy scenes (powerprofilesctl set performance)" >&2;;
    esac
fi
# While the game runs the PC neither sleeps nor counts as idle.
inhibit=()
command -v systemd-inhibit >/dev/null && inhibit=(systemd-inhibit --what=sleep:idle --who=larp "--why=game running")
# Gamepad input is not X or Wayland input, so the desktop's idle timer, screensaver or DPMS can blank the screen
# mid-game, and Wine's SetThreadExecutionState is a stub, so the title's own request reaches nothing. GNOME and KDE
# also hold a session inhibitor while the game runs; on X11 without one, the X server's screensaver and DPMS are
# switched off and put back on exit. gamescope is left alone. INHIBIT_IDLE=0 (conf or environment) turns this off.
# (From larpcity/larp linux-test #1726, adapted to this launcher: the inhibitor wraps the game's command.)
INHIBIT_IDLE=${LARP_LINUX_INHIBIT_IDLE:-${INHIBIT_IDLE:-1}}
xset_restore=""
if [ "$INHIBIT_IDLE" != 0 ]; then
    desktop=",$(echo "${XDG_CURRENT_DESKTOP:-}" | tr '[:upper:]:' '[:lower:],'),"
    session=""
    case "$desktop" in
        *,gamescope,*) desktop=gamescope;;
        *,kde,*) session=kde-inhibit;;
        *,gnome,*) session=gnome-session-inhibit;;
    esac
    [ -n "${GAMESCOPE_WAYLAND_DISPLAY:-}" ] && desktop=gamescope
    if [ "$desktop" = gamescope ]; then
        :
    elif [ -n "$session" ] && command -v "$session" >/dev/null; then
        if [ "$session" = kde-inhibit ]; then
            inhibit+=(kde-inhibit --power --screenSaver)
        else
            inhibit+=(gnome-session-inhibit --app-id larp --reason "game running" --inhibit idle:suspend)
        fi
        echo "idle:   $session keeps the screen on while the game runs"
    elif [ -n "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ] && command -v xset >/dev/null; then
        q=$(xset q 2>/dev/null || true)
        timeout=$(printf '%s\n' "$q" | sed -n 's/.*timeout: *\([0-9]*\) *cycle: *\([0-9]*\).*/\1 \2/p' | head -n1)
        dpms=$(printf '%s\n' "$q" | grep -q 'DPMS is Enabled' && echo +dpms || echo -dpms)
        if [ -n "$timeout" ]; then
            xset_restore="xset s $timeout; xset $dpms"
            trap 'eval "$xset_restore" 2>/dev/null' EXIT
            trap 'exit 130' INT TERM HUP
            xset s off -dpms 2>/dev/null && echo "idle:   X screensaver and DPMS off until the game exits"
        fi
    elif [ -n "$session" ]; then
        echo "idle:   $session is not installed; the screen may blank during gamepad-only play" >&2
    fi
fi
cd "$LARP_DIR" || exit 1
"${inhibit[@]}" "$SLR/_v2-entry-point" --verb=run -- "$PROTON/proton" runinprefix "$EXE" "${args[@]}" 2>&1 | tee "$log"
code=${PIPESTATUS[0]}
echo "exit $code"
exit "$code"
}
