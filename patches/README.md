# patches/
Patches against upstream Wine, FEX and DXMT, one folder per project. Upstream them; each
patch notes its upstream MR/PR link or why it can't go upstream yet.

| Patch | For | Why it is here |
|---|---|---|
| `wine/0001-ntdll-unix-libraries-outside-virtual_mutex.patch` | Wine 11.0 in the Linux VM | Steam's web helper hung |
| `wine/0002-android-run-inside-an-app-vulkan-aaudio-touch.patch` | Wine 12.0-rc3 in the Android app | run inside an app, Vulkan, sound, touch input |
| `wine/0003-android-fast-waits-and-fences.patch` | Wine 12.0-rc3 in the Android app, on top of 0002 | display fences travel with the frames (on); waiting between threads without the wineserver (off unless `MEDIUM_SYNC=1`) |
| `wine/0006-android-graphics-memory-for-32-bit-programs.patch` | Wine 12.0-rc3 in the Android app | 32-bit games on Qualcomm's driver (not for upstream) |
| `wine/0007-android-videos-through-mediacodec.patch` | Wine 12.0-rc3 in the Android app | videos and sound in games through Android's own decoder (not for upstream) |
| `wine/0008-android-controllers-mouse-and-plain-windows.patch` | Wine 12.0-rc3 in the Android app | controllers beyond XInput, mouse movement at once, plain windows on strict drivers (not for upstream) |
| `vkd3d-proton/0001-optional-stream-output-and-texel-alignment.patch` | vkd3d-proton 3.2 in the Android app | go on without transform feedback and single-texel alignment (not for upstream) |
| `vkd3d-proton/0003-go-on-without-maintenance5-and-6.patch` | vkd3d-proton 3.2 in the Android app | DirectX 12 on older drivers, e.g. Adreno 810 (not for upstream) |
| `vkd3d-proton/build-arm64ec.txt`, `vkd3d-proton/build-i686.txt` | vkd3d-proton 3.2 in the Android app | build settings, not patches |
| `dxvk/0002-spec-constants-without-copyobject.patch` | DXVK 3.2.1 in the Android app | Qualcomm's compiler refused DirectX 9's shaders (not for upstream) |
| `dxvk/0003-keyed-mutex-without-shared-semaphores.patch` | DXVK 3.2.1 in the Android app | pictures handed between two devices, as games do for videos (not for upstream) |
| `dxvk/build-arm64ec.txt`, `dxvk/build-i686.txt` | DXVK 3.2.1 and 2.6.2 in the Android app | build settings, not patches |
| `dxvk-2.6.2/0001-build-with-a-newer-libcxx.patch` | DXVK 2.6.2 in the Android app, for drivers without `maintenance5` | lets it build with our compiler (not for upstream) |

Patches for Wine under Rosetta lie in `rosetta/winemac/`.
