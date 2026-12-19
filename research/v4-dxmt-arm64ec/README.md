# V4: DXMT arm64/ARM64EC build works with V1
Status: **open**. Needs V1 + V2.
Test: build DXMT for ARM64EC, run its D3D11 triangle sample and one D3D11 game under FEX.
Pass: frames render via Metal (Metal HUD shows the process), no wined3d fallback.
