# V5: KosmicKrisp needs Metal 4, macOS 26, M3+ and is Vulkan 1.4 conformant
Status: **open**. This Mac is an M5 on macOS 27.3, so it qualifies if the claim holds.
Test: build Mesa KosmicKrisp, `vulkaninfo --summary` (apiVersion, conformance version),
then the same on an M1/M2 to confirm it refuses or lacks features there.
