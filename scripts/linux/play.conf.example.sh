# SPDX-License-Identifier: GPL-3.0-or-later
# Source: VIctory-Linux@2bde0309ac12 scripts/linux/play.conf.example.sh
# play.conf: a shell file scripts/linux/larp.sh sources. Copy to ~/.local/share/larp-proton/play.conf and edit.

# The Larp runtime folder (from a release zip: bin/larp.exe, bin/shader-replace, bin/fsr, bin/D3D12, options.ini).
# A larp.exe built on Linux (scripts/linux/build.sh) is copied into its bin/ by `build.sh --install`.
LARP_DIR="$HOME/Games/Larp"
# The title's executable, in your own unpacked game folder (larp's docs/setup-and-quickstart.md).
TITLE_EXE=""
# Proton: Proton-CachyOS 11 (or GE-Proton 11) needs the Steam Linux Runtime 4.
# A "Latest" folder is replaced when Proton updates. To keep a tested Proton, copy it to a folder of its own and name
# that here, e.g. cp -a --reflink=auto ".../Proton-CachyOS Latest" ~/.local/share/larp-proton/proton/<version>
# (its "version" file names it). Outside compatibilitytools.d Steam does not list it twice.
PROTON="$HOME/.local/share/Steam/compatibilitytools.d/Proton-CachyOS Latest"
# Extra host folders the runtime must see (another drive with the game), colon-separated.
MOUNT=""

# series-x (16 GB+ VRAM) or series-s (8-12 GB).
CONSOLE=series-x
# 30, 40 or 60.
FRAME_RATE=60
# The game's streaming budget in MB: lower it if the card's memory fills (e.g. 3000), raise it (up to four times the
# game's) to keep more texture levels resident on a slow disk; empty for the game's own.
STREAM_BUDGET=""
# 1 keeps the intro video.
INTRO=0

# A Vulkan driver json to use instead of the system's: the RADV build-radv.sh makes (faces and mouths, with
# RADV_VICTORY_CU_MODE=1 in SWITCHES), e.g.
#   DRIVER_JSON="$HOME/.local/share/larp-proton/mesa-local/share/vulkan/icd.d/radeon_icd.x86_64.json"
# empty for the system's.
DRIVER_JSON=""
# 1 keeps the screen from blanking while the game runs (gamepad input does not count as activity): kde-inhibit or
# gnome-session-inhibit on KDE/GNOME, xset on bare X11. 0 turns it off.
INHIBIT_IDLE=1
# 1 turns on RADV's experimental transfer queue (RADV_EXPERIMENTAL=transfer_queue): copies run on the card's DMA
# engine. One RX 7900 XTX report halved its frame times; not yet measured on RDNA 4. Off by default; for one run:
# larp.sh play TRANSFER_QUEUE=1
TRANSFER_QUEUE=0
# AMD FSR frame generation will not start on the Windows 10 a Proton prefix reports; larp.sh tells larp.exe alone
# (Wine's per-program AppDefaults) it runs on Windows 11, once, on AMD. It only lets frame generation start when you
# switch it on. 0 leaves the prefix alone.
WIN11=1

# Extra environment for larp.exe, as options.ini sets it on Windows (docs/environment-variables.md has them all):
#   LARP_HOST_MAX_WAVE=32        wave_lanes = 32 (try it on an RX 9000 whose picture stays black)
#   RADV_VICTORY_CU_MODE=1       with build-radv.sh's driver: the face shaders' workaround
#   LARP_DIRECT_PAGES=0          title pages as views, without larp_pages.so (a built larp.exe)
#   LARP_MNK=1                   darner_mouse = on
#   LARP_HEAP_FIRST_LANE=1       heap_first_lane = on (try it on an RX 7000/9000 that crashes while playing)
#   LARP_D3D12_DRED=1            gpu_debug = on (crash data for a "device removed" in logs/play.log)
#   LARP_DISPLAY_MODE=borderless
#   VKD3D_DEBUG=warn WINEDEBUG=-all   (logging of vkd3d-proton / Wine)
SWITCHES=""
