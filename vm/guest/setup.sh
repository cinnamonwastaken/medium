#!/bin/bash
# Sets up the Medium Linux VM (Path B). Runs inside a fresh Fedora 45 Cloud guest as the user
# "medium" (passwordless sudo, from cloud-init); Medium sends it over SSH: `bash -s < setup.sh`.
# Safe to run again. Prints "@@STEP <n>/<total> <text>" lines for the app's progress display.
#   MEDIUM_KEYMAP  xkb layout for the desktop (de, us, fr, ...), from the Mac's keyboard layout
set -euo pipefail
TOTAL=6
step() { echo "@@STEP $1/$TOTAL $2"; }
X86=/opt/x86deb

step 1 "Systempakete werden installiert"
# FEX 2604 + Vulkan thunk (x86 apps call the guest's arm64 Venus driver; the x86 RootFS's own Mesa
# Venus fails RESOURCE_CREATE_BLOB), weston + Xwayland as the desktop on the virtio-gpu display.
# gcc + vulkan-headers build Medium's Vulkan layer, MinGW + meson + glslang build DXVK (step 5),
# patch applies Medium's Wine patches (step 2).
sudo dnf install -y -q --setopt=install_weak_deps=False \
  fex-emu fex-emu-thunks vulkan-loader mesa-vulkan-drivers \
  weston seatd xorg-x11-server-Xwayland perl-interpreter binutils wget2-wget \
  gcc vulkan-headers git meson ninja-build glslang patch \
  mingw64-gcc-c++ mingw32-gcc-c++ mingw64-winpthreads-static mingw32-winpthreads-static
# qemu-user's x86 binfmt handlers would take x86 binaries away from FEX
for q in qemu-x86_64-static qemu-i386-static qemu-i486-static; do sudo ln -sf /dev/null /etc/binfmt.d/$q.conf; done
sudo systemctl restart systemd-binfmt

step 2 "Wine für Windows-Programme wird installiert"
# FEX cannot run Wine's new WoW64 mode (32-bit code inside a 64-bit process: "32-bit syscall from a
# 64-bit process"), and Fedora's x86-64 Wine is built only that way; 32-bit programs such as
# SteamSetup.exe and Steam.exe then fail. WineHQ's Debian packages are classic multiarch builds
# (wine-stable-amd64 + wine-stable-i386), so 32-bit programs run as real 32-bit processes, which
# FEX handles. Fedora has no aarch64 Wine and no FEX WoW64 DLLs, so an x86-64 Debian 13 root is
# FEX's RootFS. Wine 11 rather than Debian's 10.0: under 10.0 Steam's web UI stays black (its
# vkd3d-shader cannot compile ANGLE's D3D11 shaders, "shader_spirv_compile_shader ... ret -5").
WINE=/opt/wine-stable
chroot_mounts() { for m in proc dev dev/pts sys; do mountpoint -q $X86/$m || sudo mount --bind /$m $X86/$m; done; }
chroot_umount() { for m in sys dev/pts dev proc; do mountpoint -q $X86/$m && sudo umount -l $X86/$m; done; true; }
in_root() { chroot_mounts; sudo chroot $X86 /usr/bin/env LANG=C.UTF-8 LC_ALL=C.UTF-8 /bin/bash -c "$1"; }
if [ ! -x $X86/usr/bin/apt-get ]; then
  chroot_umount; sudo rm -rf $X86
  DB=$(mktemp -d)
  V=$(curl -fsSL https://deb.debian.org/debian/pool/main/d/debootstrap/ | grep -o 'debootstrap_[0-9.]*_all.deb' | sort -V | tail -1)
  (cd $DB && curl -fsSLO https://deb.debian.org/debian/pool/main/d/debootstrap/$V && ar x $V data.tar.gz && tar xzf data.tar.gz)
  sudo DEBOOTSTRAP_DIR=$DB/usr/share/debootstrap $DB/usr/sbin/debootstrap --arch=amd64 --foreign \
    --variant=minbase trixie $X86 http://deb.debian.org/debian >/dev/null
  rm -rf $DB
  # FEX (the x86 binfmt handler) is a dynamic aarch64 program: put its loader and libraries where
  # it looks for them inside the chroot (paths Debian x86 leaves unused).
  for f in /lib/ld-linux-aarch64.so.1 $(ldd /usr/bin/FEX | grep -o '/lib64/[^ ]*'); do
    sudo install -D -m755 "$(readlink -f $f)" $X86/usr/lib64/$(basename $f)
  done
  sudo ln -sf ../lib64/ld-linux-aarch64.so.1 $X86/usr/lib/ld-linux-aarch64.so.1
  sudo install -m755 /usr/bin/FEX /usr/bin/FEXServer $X86/usr/bin/
  in_root "/debootstrap/debootstrap --second-stage" >/dev/null
  chroot_umount
fi
# Packages: WineHQ's Wine 11 (it brings its own fonts; without Tahoma & co. Chromium's DirectWrite
# font fallback in Steam's web helper recursed until its stack overflowed), and in both
# architectures the libraries Wine only dlopens (its packages merely recommend them): the Vulkan
# loader, and the X extensions winex11 needs. Without XComposite, Vulkan cannot draw into another
# process's window, so Steam's web UI (GPU process drawing into the browser's window) stays black.
# Liberation fonts are metric-compatible Arial/Times/Courier.
# The Wine version is pinned: Medium patches its ntdll.so (below), which must match it exactly.
WINE_VERSION=11.0.0.0~trixie-1 WINE_SOURCE=11.0
LIBS="libvulkan1 libxcomposite1 libxrandr2 libxi6 libxcursor1 libxinerama1 libxxf86vm1 libxrender1"
PKGS="$(printf "%s=$WINE_VERSION " winehq-stable wine-stable wine-stable-amd64 wine-stable-i386) fonts-liberation2 $LIBS $(printf '%s:i386 ' $LIBS)"
installed_wine() { awk '/^Package: wine-stable-amd64$/{p=1} p&&/^Version:/{print $2; exit}' $X86/var/lib/dpkg/status; }
if [ ! -x $X86$WINE/bin/wine ] || [ ! -e $X86/usr/lib/i386-linux-gnu/libXcomposite.so.1 ] || [ "$(installed_wine)" != "$WINE_VERSION" ]; then
  sudo cp /etc/resolv.conf $X86/etc/resolv.conf
  # apt's _apt sandbox user makes sqv abort under FEX
  echo 'APT::Sandbox::User "root";' | sudo tee $X86/etc/apt/apt.conf.d/99medium-fex >/dev/null
  sudo rm -f $X86/etc/apt/sources.list.d/winehq-trixie.sources
  in_root "dpkg --add-architecture i386 && apt-get update -qq && DEBIAN_FRONTEND=noninteractive \
    apt-get install -y -qq --no-install-recommends ca-certificates >/dev/null"
  sudo mkdir -p $X86/etc/apt/keyrings
  curl -fsSL https://dl.winehq.org/wine-builds/winehq.key | sudo tee $X86/etc/apt/keyrings/winehq-archive.key >/dev/null
  curl -fsSL https://dl.winehq.org/wine-builds/debian/dists/trixie/winehq-trixie.sources \
    | sudo tee $X86/etc/apt/sources.list.d/winehq-trixie.sources >/dev/null
  in_root "apt-get update -qq && DEBIAN_FRONTEND=noninteractive \
    apt-get install -y -qq --no-install-recommends --reinstall --allow-downgrades $PKGS >/dev/null \
    && apt-mark hold winehq-stable wine-stable wine-stable-amd64 wine-stable-i386 >/dev/null && apt-get clean"
  chroot_umount
  # a (re)installed Wine brings its own ntdll.so again: patch it anew below
  sudo rm -f $X86$WINE/lib/wine/x86_64-unix/ntdll.so.medium $X86$WINE/lib/wine/x86_64-unix/ntdll.so.winehq
fi
[ -x $X86$WINE/bin/wine ] && [ -x $X86$WINE/lib/wine/i386-unix/wine ] || { echo "Wine wurde nicht installiert" >&2; exit 1; }
# Wine reaches its own files through Z: = /, which bypasses FEX's RootFS overlay
sudo ln -sfn $X86$WINE $WINE
# Medium's Wine patches (patches/wine, sent along to /tmp/medium-guest/wine-patches): ntdll.so built
# from the matching Wine source inside the x86 root (under FEX, once; a stamp records the patch set).
# 0001 fixes a lock cycle that hung Steam's web helper GPU process at start.
PATCHES=/tmp/medium-guest/wine-patches
NTDLL=$X86$WINE/lib/wine/x86_64-unix/ntdll.so
if ls $PATCHES/*.patch >/dev/null 2>&1; then
  STAMP="$WINE_VERSION $(cat $PATCHES/*.patch | sha256sum | cut -c1-16)"
  if [ "$(cat $NTDLL.medium 2>/dev/null)" != "$STAMP" ]; then
    sudo rm -rf $X86/build && sudo mkdir -p $X86/build
    curl -fsSL https://dl.winehq.org/wine/source/$WINE_SOURCE/wine-$WINE_SOURCE.tar.xz -o /tmp/wine.tar.xz
    sudo tar xJf /tmp/wine.tar.xz -C $X86/build && rm -f /tmp/wine.tar.xz
    for p in $PATCHES/*.patch; do sudo patch -s -p1 -d $X86/build/wine-$WINE_SOURCE < $p; done
    sudo cp /etc/resolv.conf $X86/etc/resolv.conf
    in_root "DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends build-essential flex bison \
        libunwind-dev gcc-mingw-w64-x86-64 >/dev/null && mkdir -p /build/w64 && cd /build/w64 \
      && ../wine-$WINE_SOURCE/configure --enable-win64 --with-unwind --without-x --without-freetype \
        --without-gstreamer --without-pulse --without-alsa --without-cups --without-dbus --without-gnutls \
        --without-sane --without-usb --without-v4l2 --without-vulkan --without-opencl --without-pcap \
        --without-wayland --without-ffmpeg --without-netapi --without-krb5 --without-gphoto --without-sdl \
        --without-udev --without-capi --without-oss --without-xinerama >/build/configure.log 2>&1 \
      && make -j$(nproc) dlls/ntdll/ntdll.so >/build/make.log 2>&1 && strip dlls/ntdll/ntdll.so"
    chroot_umount
    [ -f $X86/build/w64/dlls/ntdll/ntdll.so ] || { echo "Wine-Korrektur konnte nicht gebaut werden" >&2; exit 1; }
    [ -f $NTDLL.winehq ] || sudo cp -p $NTDLL $NTDLL.winehq
    sudo install -m644 $X86/build/w64/dlls/ntdll/ntdll.so $NTDLL
    echo "$STAMP" | sudo tee $NTDLL.medium >/dev/null
    sudo rm -rf $X86/build
  fi
fi
# Leftovers of the Wines used before (setup versions 1-3)
for l in /usr/lib64/wine-wow64 /usr/share/wine /usr/lib/wine /usr/lib/x86_64-linux-gnu /usr/lib/i386-linux-gnu; do
  [ -L $l ] && sudo rm $l
done
sudo rm -rf /opt/x86root
# (no autoremove: it would take the dlopen-only X libraries Wine needs, see PKGS)
if [ -x $X86/usr/lib/wine/wine64 ]; then
  in_root "DEBIAN_FRONTEND=noninteractive apt-get purge -y -qq wine wine64 wine32:i386 'libwine*' fonts-wine >/dev/null" 2>/dev/null || true
  chroot_umount
fi
sudo dnf clean all -q

step 3 "FEX wird eingerichtet"
mkdir -p ~/.fex-emu
printf '%s\n' "{\"Config\":{\"RootFS\":\"$X86\",\"ThunkHostLibs\":\"/usr/lib64/fex-emu/HostThunks\",\"ThunkGuestLibs\":\"/usr/share/fex-emu/GuestThunks\",\"ThunkConfig\":\"$HOME/.fex-emu/thunks.json\"}}" > ~/.fex-emu/Config.json
printf '%s\n' '{"ThunksDB":{"Vulkan":1}}' > ~/.fex-emu/thunks.json
[ "$(FEX /usr/bin/uname -m)" = x86_64 ] || { echo "FEX startet keine x86-Programme" >&2; exit 1; }

step 4 "Bildschirm und Eingabe werden eingerichtet"
# kmscon would hold DRM master; cloud-image logind sessions have no seat, so seatd hands weston
# the display and input devices.
sudo systemctl mask -q kmsconvt@tty1.service kmsconvt@.service
sudo usermod -aG video,render,input medium
mkdir -p ~/.config
cat > ~/.config/weston.ini <<INI
[core]
idle-time=0
xwayland=true
[shell]
locking=false
panel-position=none
background-color=0xff000000
[keyboard]
keymap_layout=${MEDIUM_KEYMAP:-us}
INI
sudo tee /etc/systemd/system/medium-seatd.service >/dev/null <<'UNIT'
[Unit]
Description=seatd for the Medium desktop
[Service]
ExecStart=/usr/bin/seatd -g medium
[Install]
WantedBy=multi-user.target
UNIT
sudo tee /etc/systemd/system/medium-desktop.service >/dev/null <<'UNIT'
[Unit]
Description=Medium desktop (weston + Xwayland on the VM display)
After=medium-seatd.service systemd-user-sessions.service
Requires=medium-seatd.service
[Service]
User=medium
Environment=LIBSEAT_BACKEND=seatd XDG_RUNTIME_DIR=/run/user/1000
ExecStartPre=+/usr/bin/install -d -o medium -g medium -m 700 /run/user/1000
ExecStart=/usr/bin/weston --backend=drm --renderer=pixman --log=/tmp/weston.log
Restart=on-failure
[Install]
WantedBy=multi-user.target
UNIT
sudo systemctl daemon-reload
sudo systemctl enable -q medium-seatd medium-desktop

step 5 "Grafik für Direct3D wird gebaut"
# Metal (KosmicKrisp/MoltenVK, through Venus) has no geometry shaders, wireframe fill or transform
# feedback, so DXVK and wined3d refuse D3D10/11. Medium's layer reports them and keeps them from
# the driver (vm/guest/medium-vk-compat; Medium sends its source along to /tmp/medium-guest).
LAYER_SRC=/tmp/medium-guest/medium-vk-compat
if [ -f $LAYER_SRC/medium_vk_compat.c ]; then
  gcc -O2 -Wall -fPIC -shared -fvisibility=hidden -o /tmp/libmedium_vk_compat.so $LAYER_SRC/medium_vk_compat.c -lpthread
  sudo install -m755 /tmp/libmedium_vk_compat.so /usr/local/lib64/libmedium_vk_compat.so
  sudo install -Dm644 $LAYER_SRC/medium_vk_compat.json /etc/vulkan/implicit_layer.d/medium_vk_compat.json
fi
[ -f /usr/local/lib64/libmedium_vk_compat.so ] || { echo "Vulkan-Schicht fehlt" >&2; exit 1; }
# DXVK (D3D8-11 on Vulkan), built from its release tag. 2.6.2: 2.7 also requires
# VK_KHR_pipeline_library, which Venus does not offer; 2.6 does not build with Fedora's MinGW headers.
DXVK_VERSION=2.6.2
DXVK=/opt/dxvk-$DXVK_VERSION
if [ ! -f $DXVK/x64/d3d11.dll ] || [ ! -f $DXVK/x32/d3d11.dll ]; then
  B=$(mktemp -d)
  git -c advice.detachedHead=false clone -q --depth 1 --branch v$DXVK_VERSION --recurse-submodules \
    --shallow-submodules https://github.com/doitsujin/dxvk.git $B/dxvk 2>/dev/null
  for a in 64 32; do
    (cd $B/dxvk && meson setup --cross-file build-win$a.txt --buildtype release --prefix $B/out \
       --bindir x$a --libdir x$a -Db_ndebug=if-release -Dbuild_id=false build$a >/dev/null \
       && ninja -C build$a install >/dev/null)
  done
  sudo rm -rf $DXVK && sudo mkdir -p $DXVK/x64 $DXVK/x32
  sudo cp $B/out/x64/*.dll $DXVK/x64/ 2>/dev/null; sudo cp $B/out/x32/*.dll $DXVK/x32/ 2>/dev/null
  rm -rf $B
fi
[ -f $DXVK/x64/d3d11.dll ] && [ -f $DXVK/x32/d3d11.dll ] || { echo "DXVK wurde nicht gebaut" >&2; exit 1; }
sudo ln -sfn $DXVK /opt/dxvk

step 6 "Medium-Befehle werden installiert"
# The Mac's bottles folder arrives as the virtio-fs tag "bottles" (only when Medium shares it).
sudo mkdir -p /mnt/bottles
grep -q '^bottles ' /etc/fstab || echo 'bottles /mnt/bottles virtiofs defaults,nofail 0 0' | sudo tee -a /etc/fstab >/dev/null
sudo tee /usr/local/bin/medium-wine >/dev/null <<'SH'
#!/bin/bash
# medium-wine <prefix> <program> [args...]: run x86 Wine (FEX) in a bottle on the Medium desktop.
# D3D8-11 go through DXVK (installed into the bottle on first use), D3D12 through Wine's vkd3d,
# what is left of wined3d (ddraw) through its Vulkan renderer. MEDIUM_VK_COMPAT turns on Medium's
# Vulkan layer (geometry shaders etc. reported, see medium-vk-compat).
export WINEPREFIX="$1"; shift
export DISPLAY=:0 XDG_RUNTIME_DIR=/run/user/$(id -u) MEDIUM_VK_COMPAT=1
export WINEDEBUG="${WINEDEBUG:--all}" WINE_D3D_CONFIG="${WINE_D3D_CONFIG:-renderer=vulkan}"
[ "$(cat "$WINEPREFIX/.medium-dxvk" 2>/dev/null)" = "$(readlink -f /opt/dxvk)" ] || medium-dxvk "$WINEPREFIX"
cd "${MEDIUM_CWD:-$WINEPREFIX}"
exec FEX /opt/wine-stable/bin/wine "$@"
SH
sudo tee /usr/local/bin/medium-wineboot >/dev/null <<'SH'
#!/bin/bash
# medium-wineboot <prefix> [winver]: create (or update) a bottle, with system32 and syswow64.
export WINEPREFIX="$1" WINEDEBUG=-all
mkdir -p "$WINEPREFIX"
W="$WINEPREFIX/drive_c/windows"
mode=-i; [ -f "$WINEPREFIX/system.reg" ] && mode=-u
timeout 600 FEX /opt/wine-stable/bin/wine wineboot $mode >/dev/null 2>&1
FEX /opt/wine-stable/bin/wineserver -w 2>/dev/null
[ -n "${2:-}" ] && FEX /opt/wine-stable/bin/wine winecfg /v "$2" >/dev/null 2>&1
FEX /opt/wine-stable/bin/wineserver -w 2>/dev/null
[ -f "$WINEPREFIX/system.reg" ] && [ -f "$W/system32/kernel32.dll" ] && [ -f "$W/syswow64/kernel32.dll" ]
SH
sudo tee /usr/local/bin/medium-dxvk >/dev/null <<'SH'
#!/bin/bash
# medium-dxvk <prefix>: put DXVK into a bottle (64-bit DLLs in system32, 32-bit in syswow64) and
# prefer them over Wine's own. Remembers the installed version in <prefix>/.medium-dxvk.
export WINEPREFIX="$1" WINEDEBUG=-all
W="$WINEPREFIX/drive_c/windows"
[ -d "$W/system32" ] && [ -d "$W/syswow64" ] || exit 0
for d in d3d8 d3d9 d3d10core d3d11 dxgi; do
  cp /opt/dxvk/x64/$d.dll "$W/system32/$d.dll" && cp /opt/dxvk/x32/$d.dll "$W/syswow64/$d.dll" || exit 1
  FEX /opt/wine-stable/bin/wine reg add 'HKCU\Software\Wine\DllOverrides' /v $d /d native /f >/dev/null 2>&1
done
# (no "wineserver -w": the bottle may be running Steam; reg add has finished its write already)
readlink -f /opt/dxvk > "$WINEPREFIX/.medium-dxvk"
SH
sudo tee /usr/local/bin/medium-stop >/dev/null <<'SH'
#!/bin/bash
# medium-stop <prefix>: end every Windows program of a bottle.
WINEPREFIX="$1" FEX /opt/wine-stable/bin/wineserver -k
SH
sudo tee /usr/local/bin/medium-steam >/dev/null <<'SH'
#!/bin/bash
# medium-steam <prefix> <steam.exe> [args...]: start the Windows Steam client in a bottle, or hand
# the args to the one already running. Under Wine + FEX, Steam's web UI sometimes never connects to
# the client (no "Websocket connection" in transport_steamui.txt, window stays empty); then Steam is
# restarted, at most 4 times, but never while a game of the bottle runs. Stays until Steam exits.
P="$1"; EXE="$2"; shift 2
S=$(dirname "$EXE"); T="$S/logs/transport_steamui.txt"; STATE="/tmp/medium-steam-$(echo "$P" | md5sum | cut -c1-8)"
ui() { grep -c "Websocket connection" "$T" 2>/dev/null || echo 0; }
steam_pid() { pgrep -f '^[A-Za-z]:\\[^=-]*\\[Ss]team\.exe( |$)' | head -1; }  # the client itself, as Wine names it
game_running() { # a Windows program of this bottle that is not part of Steam or Wine itself
  for p in $(pgrep -f '\.exe'); do
    [ "$(tr '\0' '\n' < /proc/$p/environ 2>/dev/null | grep -x "WINEPREFIX=$P")" ] || continue
    tr '\0' ' ' < /proc/$p/cmdline | grep -qiE 'steam\.exe|steamwebhelper|steamservice|steamerrorreporter|gameoverlayui|services\.exe|explorer\.exe|winedevice|plugplay|svchost|rpcss|start\.exe|conhost|tabtip|wineboot|winemenubuilder|wineserver' || return 0
  done; return 1
}
export MEDIUM_CWD="$S"
pid=$(steam_pid)
if [ -n "$pid" ]; then
  # Running: hand over the args, unless its UI never came up (then fall through to a restart).
  before=$(cat "$STATE" 2>/dev/null || echo -1)
  if [ "$(ui)" -gt "$before" ] || game_running; then
    medium-wine "$P" "$EXE" "$@"
    while kill -0 "$pid" 2>/dev/null; do sleep 5; done
    exit 0
  fi
  echo "medium-steam: Steam-Oberfläche hängt, Steam wird neu gestartet" >&2
fi
for try in 1 2 3 4; do
  medium-stop "$P"; sleep 2
  before=$(ui); echo "$before" > "$STATE"
  medium-wine "$P" "$EXE" "$@" &
  w=$!
  for t in $(seq 1 60); do
    sleep 3
    kill -0 $w 2>/dev/null || exit 0                     # Steam quit (or handed over and quit)
    [ "$(ui)" -gt "$before" ] && { wait $w; exit $?; }   # UI connected: stay until Steam exits
  done
  game_running && { wait $w; exit $?; }                  # a game runs: never restart under it
  echo "medium-steam: Versuch $try: Steam-Oberfläche nach 180 s nicht verbunden" >&2
done
echo "medium-steam: Steam startet nicht richtig (4 Versuche)" >&2
wait $w
SH
sudo tee /usr/local/bin/medium-clock >/dev/null <<'SH'
#!/bin/bash
# medium-clock <unix time>: set the guest clock from the Mac's when they differ by more than 2 s.
# The guest clock falls behind while the Mac sleeps; Steam then rejects every certificate.
d=$(( $1 - $(date +%s) )); [ ${d#-} -le 2 ] && exit 0
sudo -n date -u -s "@$1" >/dev/null && echo "medium-clock: um ${d} s gestellt"
SH
sudo chmod 755 /usr/local/bin/medium-wine /usr/local/bin/medium-wineboot /usr/local/bin/medium-dxvk /usr/local/bin/medium-stop \
  /usr/local/bin/medium-steam /usr/local/bin/medium-clock
# chrony steps the clock whenever it is more than 1 s off (default: only in the first 3 updates).
if ! grep -q '^makestep 1.0 -1' /etc/chrony.conf; then
  sudo sed -i 's/^makestep .*/makestep 1.0 -1/' /etc/chrony.conf
  grep -q '^makestep' /etc/chrony.conf || echo 'makestep 1.0 -1' | sudo tee -a /etc/chrony.conf >/dev/null
  sudo systemctl restart chronyd
fi
echo "@@DONE"
