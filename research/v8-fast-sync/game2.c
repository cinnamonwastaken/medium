#define COBJMACROS
#include <windows.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <stdio.h>
#include <math.h>
static const char hlsl[]="cbuffer c:register(b0){float t;float a;float2 p;};struct V{float4 p:SV_Position;float3 c:COLOR;};"
"V vs(uint i:SV_VertexID,uint n:SV_InstanceID){V o;float r=t+i*2.0944+n*0.21;float s=0.9-n*0.028;o.p=float4(cos(r)*s/a,sin(r)*s,0.5,1);o.c=0.5+0.5*cos(float3(0,2,4)+i*2.1+t*0.7+n*0.1);return o;}"
"float4 ps(V v):SV_Target{float3 c=v.c;[loop]for(int k=0;k<24;k++)c=c*0.98+0.02*sin(c*7+t+k);return float4(c,1);}";
static LRESULT CALLBACK wp(HWND h,UINT m,WPARAM w,LPARAM l){ if(m==WM_DESTROY)PostQuitMessage(0); return DefWindowProcA(h,m,w,l);}
#define NW 6
static HANDLE jq,jd; static volatile LONG next_,left_; static int NJ=48,JW=6000;
static DWORD WINAPI worker(void*p){for(;;){WaitForSingleObject(jq,INFINITE);LONG j;InterlockedDecrement(&next_);volatile double x=0;for(int k=0;k<JW;k++)x+=k*0.5;if(!InterlockedDecrement(&left_))SetEvent(jd);}}
static int cmp(const void*a,const void*b){double x=*(double*)a-*(double*)b;return x<0?-1:x>0;}
static double ft[200000];
int main(int ac,char**av){ if(ac>2)NJ=atoi(av[2]);if(ac>3)JW=atoi(av[3]); jq=CreateSemaphoreA(0,0,100000,0);jd=CreateEventA(0,0,0,0);for(int i=0;i<NW;i++)CreateThread(0,0,worker,0,0,0); FILE*f=stdout; setvbuf(f,0,_IONBF,0); int W=640,H=400; fprintf(f,"%d-bit, screen %dx%d\n",(int)sizeof(void*)*8,W,H);
 WNDCLASSA c={0}; c.lpfnWndProc=wp; c.lpszClassName="tri"; RegisterClassA(&c); HWND h=CreateWindowA("tri","tri",WS_POPUP|WS_VISIBLE,0,0,W,H,0,0,0,0);
 DXGI_SWAP_CHAIN_DESC d={0}; d.BufferDesc.Width=W; d.BufferDesc.Height=H; d.BufferDesc.Format=DXGI_FORMAT_R8G8B8A8_UNORM; d.SampleDesc.Count=1; d.BufferUsage=DXGI_USAGE_RENDER_TARGET_OUTPUT; d.BufferCount=2; d.OutputWindow=h; d.Windowed=TRUE; d.SwapEffect=DXGI_SWAP_EFFECT_FLIP_DISCARD;
 IDXGISwapChain*sc; ID3D11Device*dev; ID3D11DeviceContext*cx; D3D_FEATURE_LEVEL fl; HRESULT r=D3D11CreateDeviceAndSwapChain(0,D3D_DRIVER_TYPE_HARDWARE,0,0,0,0,D3D11_SDK_VERSION,&d,&sc,&dev,&fl,&cx); fprintf(f,"device %08lx level %x\n",r,r?0:fl); if(r)return 1;
 IDXGIDevice*xd; IDXGIAdapter*ad; DXGI_ADAPTER_DESC de; ID3D11Device_QueryInterface(dev,&IID_IDXGIDevice,(void**)&xd); IDXGIDevice_GetAdapter(xd,&ad); IDXGIAdapter_GetDesc(ad,&de); fprintf(f,"%ls\n",de.Description);
 ID3DBlob*vb,*pb,*e=0; r=D3DCompile(hlsl,sizeof(hlsl)-1,0,0,0,"vs","vs_5_0",0,0,&vb,&e); if(r)fprintf(f,"vs %08lx %s\n",r,e?(char*)ID3D10Blob_GetBufferPointer(e):""); r=D3DCompile(hlsl,sizeof(hlsl)-1,0,0,0,"ps","ps_5_0",0,0,&pb,&e); if(r){fprintf(f,"ps %08lx %s\n",r,e?(char*)ID3D10Blob_GetBufferPointer(e):"");return 2;}
 ID3D11VertexShader*vs; ID3D11PixelShader*ps; ID3D11Device_CreateVertexShader(dev,ID3D10Blob_GetBufferPointer(vb),ID3D10Blob_GetBufferSize(vb),0,&vs); ID3D11Device_CreatePixelShader(dev,ID3D10Blob_GetBufferPointer(pb),ID3D10Blob_GetBufferSize(pb),0,&ps);
 ID3D11Texture2D*bb; ID3D11RenderTargetView*rt; D3D11_BUFFER_DESC bd={16,D3D11_USAGE_DEFAULT,D3D11_BIND_CONSTANT_BUFFER}; ID3D11Buffer*cb; ID3D11Device_CreateBuffer(dev,&bd,0,&cb);
 D3D11_RASTERIZER_DESC rd={D3D11_FILL_SOLID,D3D11_CULL_NONE}; rd.DepthClipEnable=1; ID3D11RasterizerState*rs; ID3D11Device_CreateRasterizerState(dev,&rd,&rs);
 LARGE_INTEGER q,a,b; QueryPerformanceFrequency(&q); QueryPerformanceCounter(&a); int n=0,sync=ac>1?atoi(av[1]):1; MSG m;
 IDXGISwapChain_GetBuffer(sc,0,&IID_ID3D11Texture2D,(void**)&bb); ID3D11Device_CreateRenderTargetView(dev,(ID3D11Resource*)bb,0,&rt);
 LARGE_INTEGER st=a,la=a; for(;;){ if(NJ){left_=NJ;for(int j=0;j<NJ;j++)ReleaseSemaphore(jq,1,0);WaitForSingleObject(jd,INFINITE);} while(PeekMessageA(&m,0,0,0,PM_REMOVE)){ if(m.message==WM_QUIT)return 0; if(m.message==WM_LBUTTONDOWN||m.message==WM_KEYDOWN)fprintf(f,"input %x at %d,%d key %d\n",m.message,LOWORD(m.lParam),HIWORD(m.lParam),(int)m.wParam); TranslateMessage(&m); DispatchMessageA(&m);}
  float k[4]={GetTickCount()/1000.0f*0.4f,(float)W/H,0,0}; k[0]=fmodf(k[0],6283.0f); ID3D11DeviceContext_UpdateSubresource(cx,(ID3D11Resource*)cb,0,0,k,0,0); float bg[4]={0.05f,0.03f,0.1f,1}; D3D11_VIEWPORT v={0,0,W,H,0,1};
  ID3D11DeviceContext_OMSetRenderTargets(cx,1,&rt,0); ID3D11DeviceContext_ClearRenderTargetView(cx,rt,bg); ID3D11DeviceContext_RSSetViewports(cx,1,&v); ID3D11DeviceContext_RSSetState(cx,rs); ID3D11DeviceContext_IASetPrimitiveTopology(cx,D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST); ID3D11DeviceContext_VSSetShader(cx,vs,0,0); ID3D11DeviceContext_PSSetShader(cx,ps,0,0); ID3D11DeviceContext_VSSetConstantBuffers(cx,0,1,&cb); ID3D11DeviceContext_PSSetConstantBuffers(cx,0,1,&cb); ID3D11DeviceContext_DrawInstanced(cx,3,30,0,0);
  if(n%16==0)r=IDXGISwapChain_Present(sc,sync,0);else{ID3D11DeviceContext_Flush(cx);r=0;} if(r)fprintf(f,"present %08lx\n",r); QueryPerformanceCounter(&b); ft[n++]=(double)(b.QuadPart-la.QuadPart)*1000/q.QuadPart; la=b; if((double)(b.QuadPart-st.QuadPart)/q.QuadPart>=4||n==200000){ double s=0;int k=n/5;for(int i=k;i<n;i++)s+=ft[i];qsort(ft+k,n-k,sizeof(double),cmp);double w=0;int c=(n-k)/100;for(int i=n-c;i<n;i++)w+=ft[i];fprintf(f,"%d jobs: %.0f fps, slowest 1%% %.0f fps\n",NJ,(n-k)*1000/s,c*1000/w);fflush(f);TerminateProcess(GetCurrentProcess(),0);} } }