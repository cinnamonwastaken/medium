// D3D12 present check for Path B: open a window, create a flip-model DXGI swap chain and clear it
// to a colour that cycles through hues for a few seconds, then print frames per second.
// Shows whether a D3D12 frame reaches the screen (in the VM: Xwayland -> weston -> medium-vm window).
// Build (llvm-mingw): x86_64-w64-mingw32-clang -O2 d3d12_present.c -ld3d12 -ldxgi -ldxguid -luser32 -o d3d12_present.exe
// Usage: d3d12_present.exe [seconds]
#define COBJMACROS
#define INITGUID
#define WIDL_C_INLINE_WRAPPERS
#include <windows.h>
#include <d3d12.h>
#include <dxgi1_4.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define W 960
#define H 600
#define FRAMES 2
#define CK(x) do { HRESULT hr_ = (x); if (FAILED(hr_)) { printf("FAIL %s = 0x%08lx\n", #x, (unsigned long)hr_); return 1; } } while (0)

static LRESULT CALLBACK wndproc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_DESTROY) { PostQuitMessage(0); return 0; }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int main(int argc, char **argv)
{
    double seconds = argc > 1 ? atof(argv[1]) : 8;
    WNDCLASSW wc = {0};
    wc.lpfnWndProc = wndproc;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.lpszClassName = L"d3d12_present";
    wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    RegisterClassW(&wc);
    RECT r = {0, 0, W, H};
    AdjustWindowRect(&r, WS_OVERLAPPEDWINDOW, FALSE);
    HWND hwnd = CreateWindowW(L"d3d12_present", L"Medium D3D12", WS_OVERLAPPEDWINDOW | WS_VISIBLE,
                              40, 40, r.right - r.left, r.bottom - r.top, NULL, NULL, wc.hInstance, NULL);

    IDXGIFactory4 *factory;
    ID3D12Device *device;
    ID3D12CommandQueue *queue;
    ID3D12CommandAllocator *alloc;
    ID3D12GraphicsCommandList *list;
    ID3D12DescriptorHeap *heap;
    ID3D12Fence *fence;
    IDXGISwapChain1 *sc1;
    IDXGISwapChain3 *sc;
    ID3D12Resource *buffers[FRAMES];
    CK(CreateDXGIFactory1(&IID_IDXGIFactory4, (void **)&factory));
    CK(D3D12CreateDevice(NULL, D3D_FEATURE_LEVEL_11_0, &IID_ID3D12Device, (void **)&device));

    D3D12_COMMAND_QUEUE_DESC qd = {D3D12_COMMAND_LIST_TYPE_DIRECT};
    CK(ID3D12Device_CreateCommandQueue(device, &qd, &IID_ID3D12CommandQueue, (void **)&queue));
    DXGI_SWAP_CHAIN_DESC1 sd = {0};
    sd.Width = W; sd.Height = H; sd.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
    sd.SampleDesc.Count = 1; sd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    sd.BufferCount = FRAMES; sd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
    CK(IDXGIFactory4_CreateSwapChainForHwnd(factory, (IUnknown *)queue, hwnd, &sd, NULL, NULL, &sc1));
    CK(IDXGISwapChain1_QueryInterface(sc1, &IID_IDXGISwapChain3, (void **)&sc));

    D3D12_DESCRIPTOR_HEAP_DESC hd = {D3D12_DESCRIPTOR_HEAP_TYPE_RTV, FRAMES};
    CK(ID3D12Device_CreateDescriptorHeap(device, &hd, &IID_ID3D12DescriptorHeap, (void **)&heap));
    UINT inc = ID3D12Device_GetDescriptorHandleIncrementSize(device, D3D12_DESCRIPTOR_HEAP_TYPE_RTV);
    D3D12_CPU_DESCRIPTOR_HANDLE rtv0 = ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(heap);
    for (UINT i = 0; i < FRAMES; i++) {
        CK(IDXGISwapChain3_GetBuffer(sc, i, &IID_ID3D12Resource, (void **)&buffers[i]));
        D3D12_CPU_DESCRIPTOR_HANDLE h = {rtv0.ptr + i * inc};
        ID3D12Device_CreateRenderTargetView(device, buffers[i], NULL, h);
    }
    CK(ID3D12Device_CreateCommandAllocator(device, D3D12_COMMAND_LIST_TYPE_DIRECT, &IID_ID3D12CommandAllocator, (void **)&alloc));
    CK(ID3D12Device_CreateCommandList(device, 0, D3D12_COMMAND_LIST_TYPE_DIRECT, alloc, NULL,
                                      &IID_ID3D12GraphicsCommandList, (void **)&list));
    ID3D12GraphicsCommandList_Close(list);
    CK(ID3D12Device_CreateFence(device, 0, D3D12_FENCE_FLAG_NONE, &IID_ID3D12Fence, (void **)&fence));
    HANDLE ev = CreateEventW(NULL, FALSE, FALSE, NULL);

    LARGE_INTEGER freq, t0, t;
    QueryPerformanceFrequency(&freq);
    QueryPerformanceCounter(&t0);
    UINT64 value = 0;
    unsigned frames = 0;
    MSG msg;
    for (;;) {
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
            if (msg.message == WM_QUIT) goto done;
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        QueryPerformanceCounter(&t);
        double s = (double)(t.QuadPart - t0.QuadPart) / freq.QuadPart;
        if (s >= seconds) break;

        UINT i = IDXGISwapChain3_GetCurrentBackBufferIndex(sc);
        ID3D12CommandAllocator_Reset(alloc);
        ID3D12GraphicsCommandList_Reset(list, alloc, NULL);
        D3D12_RESOURCE_BARRIER b = {D3D12_RESOURCE_BARRIER_TYPE_TRANSITION};
        b.Transition.pResource = buffers[i];
        b.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
        b.Transition.StateBefore = D3D12_RESOURCE_STATE_PRESENT;
        b.Transition.StateAfter = D3D12_RESOURCE_STATE_RENDER_TARGET;
        ID3D12GraphicsCommandList_ResourceBarrier(list, 1, &b);
        float h6 = fmod(s * 0.5, 1.0) * 6, x = 1 - fabs(fmod(h6, 2) - 1);
        float rgb[6][3] = {{1, x, 0}, {x, 1, 0}, {0, 1, x}, {0, x, 1}, {x, 0, 1}, {1, 0, x}};
        float *c = rgb[(int)h6 % 6], color[4] = {c[0], c[1], c[2], 1};
        D3D12_CPU_DESCRIPTOR_HANDLE h = {rtv0.ptr + i * inc};
        ID3D12GraphicsCommandList_ClearRenderTargetView(list, h, color, 0, NULL);
        b.Transition.StateBefore = D3D12_RESOURCE_STATE_RENDER_TARGET;
        b.Transition.StateAfter = D3D12_RESOURCE_STATE_PRESENT;
        ID3D12GraphicsCommandList_ResourceBarrier(list, 1, &b);
        ID3D12GraphicsCommandList_Close(list);
        ID3D12CommandQueue_ExecuteCommandLists(queue, 1, (ID3D12CommandList **)&list);
        CK(IDXGISwapChain3_Present(sc, 1, 0));
        ID3D12CommandQueue_Signal(queue, fence, ++value);
        if (ID3D12Fence_GetCompletedValue(fence) < value) {
            ID3D12Fence_SetEventOnCompletion(fence, value, ev);
            WaitForSingleObject(ev, INFINITE);
        }
        frames++;
    }
done:
    QueryPerformanceCounter(&t);
    double s = (double)(t.QuadPart - t0.QuadPart) / freq.QuadPart;
    printf("PASS: %u frames in %.1f s = %.1f fps (%dx%d, vsync on)\n", frames, s, frames / s, W, H);
    return 0;
}
