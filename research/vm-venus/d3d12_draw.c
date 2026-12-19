// D3D12 draw check for Path B: compile HLSL (vs_5_0/ps_5_0) with D3DCompile, build a pipeline,
// draw a full-screen triangle into a 64x64 render target, read it back and verify every pixel.
// Also prints the highest supported feature level and shader model, and the time per frame.
// Build (llvm-mingw): x86_64-w64-mingw32-clang -O2 d3d12_draw.c -ld3d12 -ld3dcompiler -ldxguid -o d3d12_draw.exe
#define COBJMACROS
#define INITGUID
#define WIDL_C_INLINE_WRAPPERS
#include <windows.h>
#include <d3d12.h>
#include <d3dcompiler.h>
#include <stdio.h>

#define W 64
#define H 64
#define CK(x) do { HRESULT hr_ = (x); if (FAILED(hr_)) { printf("FAIL %s = 0x%08lx\n", #x, (unsigned long)hr_); return 1; } } while (0)

static const char hlsl[] =
    "float4 vs(uint id : SV_VertexID) : SV_Position {\n"
    "    float2 uv = float2((id << 1) & 2, id & 2);\n"
    "    return float4(uv * float2(2, -2) + float2(-1, 1), 0, 1);\n"
    "}\n"
    "float4 ps(float4 pos : SV_Position) : SV_Target {\n"
    "    return float4(pos.x < 32.0 ? 0.0 : 1.0, 1.0, 0.0, 1.0);\n"
    "}\n";

static ID3D12Device *dev;
static ID3D12CommandQueue *queue;
static ID3D12Fence *fence;
static UINT64 fence_value;
static HANDLE fence_event;

static int wait_gpu(void)
{
    ID3D12CommandQueue_Signal(queue, fence, ++fence_value);
    ID3D12Fence_SetEventOnCompletion(fence, fence_value, fence_event);
    return WaitForSingleObject(fence_event, 10000) == WAIT_OBJECT_0;
}

int main(void)
{
    CK(D3D12CreateDevice(NULL, D3D_FEATURE_LEVEL_11_0, &IID_ID3D12Device, (void **)&dev));

    static const D3D_FEATURE_LEVEL levels[] = { D3D_FEATURE_LEVEL_11_0, D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_12_0,
                                                D3D_FEATURE_LEVEL_12_1, D3D_FEATURE_LEVEL_12_2 };
    D3D12_FEATURE_DATA_FEATURE_LEVELS fl = { ARRAYSIZE(levels), levels };
    if (SUCCEEDED(ID3D12Device_CheckFeatureSupport(dev, D3D12_FEATURE_FEATURE_LEVELS, &fl, sizeof(fl))))
        printf("max feature level: %d_%d\n", fl.MaxSupportedFeatureLevel >> 12, (fl.MaxSupportedFeatureLevel >> 8) & 0xf);
    D3D12_FEATURE_DATA_SHADER_MODEL sm = { D3D_SHADER_MODEL_6_7 };
    if (SUCCEEDED(ID3D12Device_CheckFeatureSupport(dev, D3D12_FEATURE_SHADER_MODEL, &sm, sizeof(sm))))
        printf("shader model: %d.%d\n", sm.HighestShaderModel >> 4, sm.HighestShaderModel & 0xf);

    ID3DBlob *vs, *ps, *err = NULL;
    if (FAILED(D3DCompile(hlsl, sizeof(hlsl) - 1, "t.hlsl", NULL, NULL, "vs", "vs_5_0", 0, 0, &vs, &err)) ||
        FAILED(D3DCompile(hlsl, sizeof(hlsl) - 1, "t.hlsl", NULL, NULL, "ps", "ps_5_0", 0, 0, &ps, &err)))
    {
        printf("FAIL D3DCompile: %s\n", err ? (char *)ID3D10Blob_GetBufferPointer(err) : "?");
        return 1;
    }

    D3D12_ROOT_SIGNATURE_DESC rsd = { 0 };
    ID3DBlob *rsb;
    CK(D3D12SerializeRootSignature(&rsd, D3D_ROOT_SIGNATURE_VERSION_1, &rsb, NULL));
    ID3D12RootSignature *rs;
    CK(ID3D12Device_CreateRootSignature(dev, 0, ID3D10Blob_GetBufferPointer(rsb), ID3D10Blob_GetBufferSize(rsb),
                                        &IID_ID3D12RootSignature, (void **)&rs));

    D3D12_GRAPHICS_PIPELINE_STATE_DESC pd = { 0 };
    pd.pRootSignature = rs;
    pd.VS.pShaderBytecode = ID3D10Blob_GetBufferPointer(vs); pd.VS.BytecodeLength = ID3D10Blob_GetBufferSize(vs);
    pd.PS.pShaderBytecode = ID3D10Blob_GetBufferPointer(ps); pd.PS.BytecodeLength = ID3D10Blob_GetBufferSize(ps);
    pd.BlendState.RenderTarget[0].RenderTargetWriteMask = D3D12_COLOR_WRITE_ENABLE_ALL;
    pd.SampleMask = 0xffffffff;
    pd.RasterizerState.FillMode = D3D12_FILL_MODE_SOLID;
    pd.RasterizerState.CullMode = D3D12_CULL_MODE_NONE;
    pd.RasterizerState.DepthClipEnable = TRUE;
    pd.PrimitiveTopologyType = D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE;
    pd.NumRenderTargets = 1;
    pd.RTVFormats[0] = DXGI_FORMAT_R8G8B8A8_UNORM;
    pd.SampleDesc.Count = 1;
    ID3D12PipelineState *pso;
    LARGE_INTEGER f, t0, t1;
    QueryPerformanceFrequency(&f);
    QueryPerformanceCounter(&t0);
    CK(ID3D12Device_CreateGraphicsPipelineState(dev, &pd, &IID_ID3D12PipelineState, (void **)&pso));
    QueryPerformanceCounter(&t1);
    printf("pipeline creation: %.2f ms\n", (t1.QuadPart - t0.QuadPart) * 1000.0 / f.QuadPart);

    D3D12_COMMAND_QUEUE_DESC qd = { D3D12_COMMAND_LIST_TYPE_DIRECT };
    CK(ID3D12Device_CreateCommandQueue(dev, &qd, &IID_ID3D12CommandQueue, (void **)&queue));
    ID3D12CommandAllocator *alloc;
    CK(ID3D12Device_CreateCommandAllocator(dev, D3D12_COMMAND_LIST_TYPE_DIRECT, &IID_ID3D12CommandAllocator, (void **)&alloc));
    ID3D12GraphicsCommandList *list;
    CK(ID3D12Device_CreateCommandList(dev, 0, D3D12_COMMAND_LIST_TYPE_DIRECT, alloc, pso, &IID_ID3D12GraphicsCommandList, (void **)&list));
    CK(ID3D12Device_CreateFence(dev, 0, D3D12_FENCE_FLAG_NONE, &IID_ID3D12Fence, (void **)&fence));
    fence_event = CreateEventA(NULL, FALSE, FALSE, NULL);

    D3D12_HEAP_PROPERTIES def = { D3D12_HEAP_TYPE_DEFAULT }, rb = { D3D12_HEAP_TYPE_READBACK };
    D3D12_RESOURCE_DESC td = { D3D12_RESOURCE_DIMENSION_TEXTURE2D, 0, W, H, 1, 1, DXGI_FORMAT_R8G8B8A8_UNORM, { 1, 0 },
                               D3D12_TEXTURE_LAYOUT_UNKNOWN, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET };
    ID3D12Resource *rt;
    CK(ID3D12Device_CreateCommittedResource(dev, &def, D3D12_HEAP_FLAG_NONE, &td, D3D12_RESOURCE_STATE_RENDER_TARGET, NULL, &IID_ID3D12Resource, (void **)&rt));
    D3D12_PLACED_SUBRESOURCE_FOOTPRINT fp;
    UINT64 total;
    ID3D12Device_GetCopyableFootprints(dev, &td, 0, 1, 0, &fp, NULL, NULL, &total);
    D3D12_RESOURCE_DESC bd = { D3D12_RESOURCE_DIMENSION_BUFFER, 0, total, 1, 1, 1, DXGI_FORMAT_UNKNOWN, { 1, 0 },
                               D3D12_TEXTURE_LAYOUT_ROW_MAJOR, D3D12_RESOURCE_FLAG_NONE };
    ID3D12Resource *buf;
    CK(ID3D12Device_CreateCommittedResource(dev, &rb, D3D12_HEAP_FLAG_NONE, &bd, D3D12_RESOURCE_STATE_COPY_DEST, NULL, &IID_ID3D12Resource, (void **)&buf));
    D3D12_DESCRIPTOR_HEAP_DESC hd = { D3D12_DESCRIPTOR_HEAP_TYPE_RTV, 1 };
    ID3D12DescriptorHeap *heap;
    CK(ID3D12Device_CreateDescriptorHeap(dev, &hd, &IID_ID3D12DescriptorHeap, (void **)&heap));
    D3D12_CPU_DESCRIPTOR_HANDLE rtv = ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(heap);
    ID3D12Device_CreateRenderTargetView(dev, rt, NULL, rtv);

    D3D12_VIEWPORT vp = { 0, 0, W, H, 0, 1 };
    D3D12_RECT sc = { 0, 0, W, H };
    static const float black[4] = { 0, 0, 0, 0 };

    /* 100 frames of clear + draw, each waited on, to time the round trip through the whole stack. */
    const int frames = 100;
    QueryPerformanceCounter(&t0);
    for (int i = 0; i < frames; i++)
    {
        if (i) { ID3D12CommandAllocator_Reset(alloc); ID3D12GraphicsCommandList_Reset(list, alloc, pso); }
        ID3D12GraphicsCommandList_SetGraphicsRootSignature(list, rs);
        ID3D12GraphicsCommandList_OMSetRenderTargets(list, 1, &rtv, FALSE, NULL);
        ID3D12GraphicsCommandList_RSSetViewports(list, 1, &vp);
        ID3D12GraphicsCommandList_RSSetScissorRects(list, 1, &sc);
        ID3D12GraphicsCommandList_ClearRenderTargetView(list, rtv, black, 0, NULL);
        ID3D12GraphicsCommandList_IASetPrimitiveTopology(list, D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
        ID3D12GraphicsCommandList_DrawInstanced(list, 3, 1, 0, 0);
        CK(ID3D12GraphicsCommandList_Close(list));
        ID3D12CommandList *lists[] = { (ID3D12CommandList *)list };
        ID3D12CommandQueue_ExecuteCommandLists(queue, 1, lists);
        if (!wait_gpu()) { printf("fence wait: TIMEOUT (10 s) in frame %d\n", i); return 2; }
    }
    QueryPerformanceCounter(&t1);
    printf("frames: %d, avg submit+wait: %.3f ms\n", frames, (t1.QuadPart - t0.QuadPart) * 1000.0 / f.QuadPart / frames);

    ID3D12CommandAllocator_Reset(alloc);
    ID3D12GraphicsCommandList_Reset(list, alloc, NULL);
    D3D12_RESOURCE_BARRIER b = { D3D12_RESOURCE_BARRIER_TYPE_TRANSITION };
    b.Transition.pResource = rt;
    b.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
    b.Transition.StateBefore = D3D12_RESOURCE_STATE_RENDER_TARGET;
    b.Transition.StateAfter = D3D12_RESOURCE_STATE_COPY_SOURCE;
    ID3D12GraphicsCommandList_ResourceBarrier(list, 1, &b);
    D3D12_TEXTURE_COPY_LOCATION dst = { buf, D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT }, src = { rt, D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX };
    dst.PlacedFootprint = fp;
    src.SubresourceIndex = 0;
    ID3D12GraphicsCommandList_CopyTextureRegion(list, &dst, 0, 0, 0, &src, NULL);
    CK(ID3D12GraphicsCommandList_Close(list));
    ID3D12CommandList *lists[] = { (ID3D12CommandList *)list };
    ID3D12CommandQueue_ExecuteCommandLists(queue, 1, lists);
    if (!wait_gpu()) { printf("fence wait: TIMEOUT (10 s)\n"); return 2; }

    unsigned char *p;
    D3D12_RANGE r = { 0, (SIZE_T)total };
    CK(ID3D12Resource_Map(buf, 0, &r, (void **)&p));
    int bad = 0;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++)
        {
            unsigned char *px = p + fp.Offset + (size_t)y * fp.Footprint.RowPitch + x * 4;
            unsigned char want_r = x < 32 ? 0 : 255;
            if (px[0] != want_r || px[1] != 255 || px[2] != 0 || px[3] != 255) bad++;
        }
    printf("pixels: %d of %d wrong (left: %u %u %u %u, right: %u %u %u %u)\n", bad, W * H,
           p[fp.Offset], p[fp.Offset + 1], p[fp.Offset + 2], p[fp.Offset + 3],
           p[fp.Offset + 63 * 4], p[fp.Offset + 63 * 4 + 1], p[fp.Offset + 63 * 4 + 2], p[fp.Offset + 63 * 4 + 3]);
    printf("RESULT %s\n", bad ? "FAIL" : "PASS");
    return bad ? 1 : 0;
}
