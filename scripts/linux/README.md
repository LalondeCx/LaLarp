# LaLarp: running larp on Linux (Proton, vkd3d-proton, RADV)

The Windows `larp.exe` runs under Proton inside the Steam Linux Runtime, in a prefix of its own. Adapted from
[VIctory-Linux](https://github.com/LloydNicholson/VIctory-Linux/blob/main/scripts/linux/README.md)'s scripts.
LaLarp follows larp-amd `v2026.12.06-amd-4.5.1`. Tested on CachyOS (kernel 7.3), RX 9070 XT, Mesa 26.3.1 (RADV),
Proton-CachyOS 11.0 (20261015), with a `larp.exe` built from this repository at that merge (8eb9510).

## What it needs

- Steam with **Steam Linux Runtime 4.0** and **Proton-CachyOS 11** (or GE-Proton 11) in
  `~/.local/share/Steam/compatibilitytools.d`.
- The **Larp runtime folder** from a release zip (`bin/larp.exe`, `bin/shader-replace`, `bin/fsr`, `bin/D3D12`,
  `options.ini`): e.g. `larp-amd-fix-4.2.zip` from larp-amd's releases.
- Your own unpacked game folder (see the repository's `docs/setup-and-quickstart.md`); `TITLE_EXE` in `play.conf` names
  its executable. Nothing of the game is part of this repository.
- Microsoft's **`d3dcompiler_47.dll`** in the runtime folder's `bin/`, beside `larp.exe` (e.g. from
  `winetricks d3dcompiler_47`'s cache): Wine's own compiler fails some of larp's shaders.
- **A newer vkd3d-proton** beside `larp.exe`: `build-vkd3d.sh` (below).

## Known on Linux

- **Exit 3 a few seconds after the first screen** with the vkd3d-proton Proton ships (Proton-CachyOS 11 20261015,
  GE-Proton11-16): it turns one of larp's translated compute shaders (`23b874f86921fbbe`) into SPIR-V with
  unstructured loop exits (`spirv-val`: "exits the loop ... but not via a structured exit"). Mesa's `spirv_to_nir`
  refuses it and RADV 26.3.1 then dereferences a NULL shader (`radv_shader.c:547`, in `vkCreateComputePipelines`);
  Wine logs `err:vulkan:vkCreateComputePipelines Exception 0xc0000005 in Unix call` (seen with
  `WINEDEBUG=err+all,warn+seh`). vkd3d-proton's master with dxil-spirv's new structurizer (commit
  `71cae091`, 2026-11-25) makes valid SPIR-V of it: `build-vkd3d.sh` builds that and puts its `d3d12.dll` and
  `d3d12core.dll` beside `larp.exe`, where Wine takes them over Proton's.
- **Faces and mouths** (from VIctory-Linux): the console's face shaders depend on the order of a wave's lanes across a
  group barrier, which the translated shader does not keep; on RADV in WGP mode the result can differ from the
  console's. `build-radv.sh` builds the system's Mesa version with `mesa/radv-cu-mode.patch.txt` into
  `~/.local/share/larp-proton/mesa-local` (the system's driver is not touched); then in `play.conf`
  `DRIVER_JSON=<the path it prints>` and `RADV_VICTORY_CU_MODE=1` in `SWITCHES`. Unset, the patched driver is the stock
  one. After a driver change larp makes its pipelines again (about two minutes behind the start screen).
- **Title pages mapped without the wineserver**: `build.sh` also builds `larp_pages.so` (from
  `crates/larp-hle/unix`), which `--install` puts beside `larp.exe`. With it, larp under Wine shows the title's physical
  pages by `mremap` from a view of the whole section kept per allocation, in place of a view per mapping (each one a
  wineserver request under the lock over the process's memory map). The log says
  `title pages shown without the wineserver (larp_pages.so) loaded=true`. `LARP_DIRECT_PAGES=0` turns it off.
- To find a shader that Mesa refuses: `MESA_SPIRV_FAIL_DUMP_PATH=<folder> larp.sh play`, then
  `spirv-val --target-env vulkan1.3 <folder>/*.comp`.

## Set up and play

1. Build vkd3d-proton once (needs `mingw-w64-gcc`, `meson`, `glslang`, `wine`'s `widl`):
   ```bash
   scripts/linux/build-vkd3d.sh
   ```
2. Copy `play.conf.example.sh` to `~/.local/share/larp-proton/play.conf` and set `LARP_DIR`, `TITLE_EXE` and `PROTON`.
3. Make the prefix once, then play:
   ```bash
   scripts/linux/larp.sh init
   scripts/linux/larp.sh play
   ```
   The first start translates every shader (20 to 30 minutes, the bar at the top of the window); input is held
   until it is done. The log is `$LARP_DIR/logs/play.log`. `larp.sh play NAME=value` adds switches for one run
   (`LARP_*`, `VKD3D_DEBUG`, `WINEDEBUG`, ...). `larp.sh run <arguments>` runs `larp.exe` with arguments as given
   (`larp.sh run config`).

`options.ini` is not read on Linux (it is read by `launch.ps1`): its settings are `play.conf`'s `CONSOLE`,
`FRAME_RATE`, `STREAM_BUDGET` and the `LARP_*` switches in `SWITCHES` (the example names each one's option).

`TRANSFER_QUEUE=1` in `play.conf` (or `larp.sh play TRANSFER_QUEUE=1` for one run) turns on RADV's experimental
transfer queue (`RADV_EXPERIMENTAL=transfer_queue`), so copies run on the card's DMA engine. One RX 7900 XTX report
([larp #498](https://github.com/larpcity/larp/issues/498)) halved its frame times; it is off until measured on RDNA 4.

**FSR frame generation.** AMD's FidelityFX frame generation reads the Windows build and does not start on Windows 10,
which a Proton prefix reports (larp logs "FSR frame generation: the context could not be made (FidelityFX 6)"). On an
AMD card with `bin/fsr` present, `larp.sh play` sets Wine's per-program `Version=win11` for `larp.exe` once per prefix
(`HKCU\Software\Wine\AppDefaults\larp.exe`); nothing else in the prefix changes, and frame generation stays off until
it is switched on. `WIN11=0` in `play.conf` leaves the prefix alone. From larpcity/larp 41128e8 (v1.3.1 Linux).

**Shader cache.** `larp.sh` raises Mesa's shader cache limit to 32 GB (`MESA_SHADER_CACHE_MAX_SIZE`; set it in the
shell to change it). Its 1 GB default holds a fraction of the title's ~95,000 pipelines, and vkd3d-proton's pipeline
blobs leave RADV's compiled code to that cache, so an evicted pipeline compiles again at its first draw: a freeze of
seconds when an effect first shows. `larp.sh play LARP_WARM_BLOBS=1` once compiles every pipeline with a blob at the
start (a longer start) and fills the cache for later runs. From
[PhialsBasement/larp-linux](https://github.com/PhialsBasement/larp-linux) (f954260), as are `LARP_DSTORAGE_MERGE`
(on by default) and `LARP_FAR_TEXTURE` (opt-in): see `docs/environment-variables.md`.

**Screen blanking.** Gamepad input is not X or Wayland input, so the desktop can blank the screen mid-game. While
the game runs, `larp.sh` holds `kde-inhibit --power --screenSaver` on KDE (from `kde-cli-tools`) or
`gnome-session-inhibit` on GNOME, besides `systemd-inhibit`; on X11 without either it switches the X server's
screensaver and DPMS off with `xset` and puts them back when the game exits (`xset s default +dpms` restores the
defaults by hand after a crash of the launcher). gamescope is left alone. `INHIBIT_IDLE=0` in `play.conf` (or
`LARP_LINUX_INHIBIT_IDLE=0` in the environment) turns it off. From larpcity/larp #1726.

## Build larp.exe on Linux

The release `larp.exe` runs as it is, without `larp_pages.so`. To build this tree's (needs `clang`, `lld`, `llvm`, rustup, and the MSVC CRT and
Windows SDK from [xwin](https://github.com/Jake-Shadle/xwin) in winsysroot style, `SDK=<folder>`):

```bash
scripts/linux/build.sh --install
```

`dxc` (`directx-shader-compiler`) compiles `shaders/replace`; without it the runtime folder's compiled ones are used
when the sources are unchanged.

## Credits

Adapted from [VIctory-Linux](https://github.com/LloydNicholson/VIctory-Linux)'s `scripts/linux` by Lloyd Nicholson and
contributors (GPL-3.0-or-later): the Proton and Steam Linux Runtime launch, `build-radv.sh` and its Mesa patch, and the
page mapping of `larp_pages.so`. This folder is GPL-3.0-or-later, as the rest of the repository.
