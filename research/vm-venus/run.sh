#!/usr/bin/env bash
# Spike for Path B: boot Fedora aarch64 in krunkit (libkrun, Venus GPU on) and check whether the
# guest sees the Mac GPU through Vulkan. Writes everything under build/vm (not checked in).
#   research/vm-venus/run.sh start   # boot in the background, wait for SSH
#   research/vm-venus/run.sh ssh ... # run a command in the guest
#   research/vm-venus/run.sh stop
#   research/vm-venus/run.sh setup-fex  # FEX + x86 RootFS + Vulkan thunk in the guest
#   research/vm-venus/run.sh setup-wine # x86 Wine 11.23 as FEX RootFS + prefix (after setup-fex)
#   research/vm-venus/run.sh setup-display # weston + Xwayland desktop for medium-vm's window
# HOST_KRUN=new: our libkrun/krunkit from host/build.sh; HOST_VULKAN=kosmickrisp|moltenvk.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VM="$ROOT/build/vm"
BASE="$VM/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2"
DISK="$VM/disk.qcow2"
GVPROXY=/opt/homebrew/opt/podman/libexec/podman/gvproxy
MAC=5a:94:ef:e4:0c:ee          # gvproxy's static lease: 192.168.127.2
SSH=(ssh -i "$VM/id_ed25519" -p 2223 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
     -o LogLevel=ERROR -o ConnectTimeout=5 medium@127.0.0.1)

seed() {
  [ -f "$VM/id_ed25519" ] || ssh-keygen -q -t ed25519 -N "" -C medium-vm -f "$VM/id_ed25519"
  rm -rf "$VM/seed" "$VM/seed.iso"; mkdir -p "$VM/seed"
  printf 'instance-id: medium-vm-1\nlocal-hostname: medium-vm\n' > "$VM/seed/meta-data"
  cat > "$VM/seed/user-data" <<UD
#cloud-config
users:
  - name: medium
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys: ["$(cat "$VM/id_ed25519.pub")"]
growpart: { mode: auto, devices: ["/"] }
packages: [vulkan-tools, mesa-vulkan-drivers]
UD
  hdiutil makehybrid -quiet -iso -joliet -default-volume-name cidata -o "$VM/seed.iso" "$VM/seed"
}

case "${1:-}" in
  start)
    [ -f "$DISK" ] || { cp "$BASE" "$DISK"; seed; }
    rm -f "$VM/net.sock"
    "$GVPROXY" -listen-vfkit "unixgram://$VM/net.sock" -ssh-port 2223 -pid-file "$VM/gvproxy.pid" \
      > "$VM/gvproxy.log" 2>&1 &
    sleep 1
    # HOST_KRUN=new: our libkrun 1.19.8 built against current virglrenderer (build/vm-host, see
    # host/build.sh); it dlopens the Vulkan loader, so HOST_VULKAN only picks the ICD.
    # Otherwise Homebrew's libkrun, which links libMoltenVK.dylib directly: for KosmicKrisp the
    # Khronos loader is put in its place.
    KK_ICD="$ROOT/build/runtime/stage/kosmickrisp/kosmickrisp_icd.json"
    MVK_ICD=/opt/homebrew/etc/vulkan/icd.d/MoltenVK_icd.json
    KRUNKIT=krunkit; FW=()
    if [ "${HOST_KRUN:-brew}" = new ]; then
      KRUNKIT="$ROOT/build/vm-host/krunkit/target/release/krunkit"   # + VIRGL_RENDERER_RENDER_SERVER flag
      FW=(--firmware-path /opt/homebrew/share/krunkit/KRUN_EFI.silent.fd)
      export DYLD_LIBRARY_PATH="$ROOT/build/vm-host/lib:/opt/homebrew/opt/vulkan-loader/lib"
      if [ "${HOST_VULKAN:-moltenvk}" = kosmickrisp ]; then export VK_DRIVER_FILES="$KK_ICD"; else export VK_DRIVER_FILES="$MVK_ICD"; fi
    elif [ "${HOST_VULKAN:-moltenvk}" = kosmickrisp ]; then
      mkdir -p "$VM/kk-shim"
      ln -sf /opt/homebrew/opt/vulkan-loader/lib/libvulkan.1.dylib "$VM/kk-shim/libMoltenVK.dylib"
      export DYLD_LIBRARY_PATH="$VM/kk-shim"
      export VK_DRIVER_FILES="$KK_ICD"
    fi
    "$KRUNKIT" "${FW[@]}" ${KRUN_LOG_LEVEL:+--krun-log-level "$KRUN_LOG_LEVEL"} --cpus 4 --memory 4096 --pidfile "$VM/krunkit.pid" --log-file "$VM/krunkit.log" \
      --device "virtio-blk,path=$DISK,format=qcow2" \
      --device "virtio-blk,path=$VM/seed.iso,format=raw" \
      --device "virtio-net,type=unixgram,path=$VM/net.sock,mac=$MAC,offloading=on,vfkitMagic=on" \
      --device "virtio-serial,logFilePath=$VM/console.log" > "$VM/krunkit.stderr" 2>&1 &
    for i in $(seq 1 120); do "${SSH[@]}" true 2>/dev/null && { echo "guest up after ${i}x5s"; exit 0; }; sleep 5; done
    echo "no SSH after 10 min, see $VM/console.log"; exit 1 ;;
  ssh) shift; exec "${SSH[@]}" "$@" ;;
  setup-fex)
    # FEX 2604 + Fedora's x86 RootFS + Vulkan thunk (x86 apps call the guest's arm64 Venus driver;
    # the RootFS's own x86 Mesa 26.2.2 Venus fails RESOURCE_CREATE_BLOB with EINVAL). qemu-user's
    # x86 binfmt handlers are masked so FEX gets x86 binaries.
    "${SSH[@]}" 'set -e
      sudo dnf install -y -q --setopt=install_weak_deps=False fex-emu fex-emu-rootfs-fedora fex-emu-thunks erofs-fuse
      sudo dnf clean all -q
      for q in qemu-x86_64-static qemu-i386-static qemu-i486-static; do sudo ln -sf /dev/null /etc/binfmt.d/$q.conf; done
      sudo systemctl restart systemd-binfmt
      mkdir -p ~/.fex-emu
      printf "%s\n" "{\"Config\":{\"RootFS\":\"/usr/share/fex-emu/RootFS/default.erofs\",\"ThunkHostLibs\":\"/usr/lib64/fex-emu/HostThunks\",\"ThunkGuestLibs\":\"/usr/share/fex-emu/GuestThunks\",\"ThunkConfig\":\"$HOME/.fex-emu/thunks.json\"}}" > ~/.fex-emu/Config.json
      printf "%s\n" "{\"ThunksDB\":{\"Vulkan\":1}}" > ~/.fex-emu/thunks.json
      FEX /usr/bin/uname -m' ;;
  setup-wine)
    # x86-64 Fedora root with Wine 11.23 (Fedora has no aarch64 Wine) used as FEX's RootFS, a Wine
    # prefix, and the links the skipped RPM scriptlets would have made. Run after setup-fex.
    "${SSH[@]}" 'set -e
      sudo dnf install -y -q --use-host-config --installroot=/opt/x86root --forcearch=x86_64 --releasever=45 \
        --setopt=install_weak_deps=False --setopt=tsflags=noscripts wine-core wine-filesystem vulkan-loader bash coreutils || true  # filesystem.rpm fails, see below
      cd /opt/x86root   # filesystem.rpm fails to unpack without scriptlets: make the usrmerge links by hand
      for d in lib64:usr/lib64 lib:usr/lib bin:usr/bin sbin:usr/bin; do n=${d%%:*}; t=${d#*:}
        if [ -d $n ] && [ ! -L $n ]; then sudo cp -a $n/. $t/ && sudo rm -rf $n; fi; [ -e $n ] || sudo ln -s $t $n; done
      sudo ln -sf wine64 usr/bin/wine; sudo ln -sf wineserver64 usr/bin/wineserver
      W=usr/lib64/wine-wow64/wine/x86_64-windows   # what "alternatives" would select
      for d in dxgi d3d9 d3d10 d3d10_1 d3d10core d3d11; do sudo ln -sf wine-$d.dll $W/$d.dll; done
      # Wine reaches its own files through Z: = /, which bypasses FEX'"'"'s RootFS overlay
      sudo ln -sfn /opt/x86root/usr/share/wine /usr/share/wine
      sudo ln -sfn /opt/x86root/usr/lib64/wine-wow64 /usr/lib64/wine-wow64
      sed -i "s|\"RootFS\":\"[^\"]*\"|\"RootFS\":\"/opt/x86root\"|" ~/.fex-emu/Config.json
      # wine.inf setup (rundll32) spins forever under FEX; the prefix works without finishing it
      WINEDEBUG=-all timeout 120 FEX /usr/bin/wine wineboot -i >/dev/null 2>&1 || true
      FEX /usr/bin/wineserver -k || true
      WINEDEBUG=-all FEX /usr/bin/wine cmd /c ver' ;;
  stop)
    "${SSH[@]}" sudo poweroff 2>/dev/null || true; sleep 3
    for p in krunkit gvproxy; do [ -f "$VM/$p.pid" ] && kill "$(cat "$VM/$p.pid")" 2>/dev/null || true; done ;;
  setup-display)
    # Desktop for medium-vm's window: weston (DRM, pixman) with Xwayland on the virtio-gpu scanout,
    # started at boot through seatd (the cloud image's logind sessions have no seat). kmscon would
    # hold DRM master, so it is masked. Wine then draws through Xwayland (DISPLAY=:0).
    "${SSH[@]}" 'set -e
      sudo dnf install -y -q --setopt=install_weak_deps=False weston seatd xorg-x11-server-Xwayland foot
      sudo systemctl mask -q kmsconvt@tty1.service kmsconvt@.service
      sudo usermod -aG video,render,input medium   # Vulkan/GL on /dev/dri for Wine and Xwayland
      mkdir -p ~/.config
      printf "[core]\nidle-time=0\nxwayland=true\n[shell]\nlocking=false\npanel-position=none\nbackground-color=0xff000000\n" > ~/.config/weston.ini
      sudo tee /etc/systemd/system/medium-seatd.service >/dev/null <<UNIT
[Unit]
Description=seatd for the Medium desktop
[Service]
ExecStart=/usr/bin/seatd -g medium
[Install]
WantedBy=multi-user.target
UNIT
      sudo tee /etc/systemd/system/medium-desktop.service >/dev/null <<UNIT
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
      sudo systemctl stop kmsconvt@tty1 2>/dev/null || true
      sudo systemctl restart medium-seatd medium-desktop
      sleep 5; systemctl is-active medium-desktop; ls /tmp/.X11-unix/' ;;
  *) sed -n 2,10p "$0" ;;
esac
