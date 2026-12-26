#include <windows.h>
#include <stdio.h>
#include <intrin.h>
static double now(void){LARGE_INTEGER a,f;QueryPerformanceCounter(&a);QueryPerformanceFrequency(&f);return (double)a.QuadPart/f.QuadPart;}
static HANDLE A,B; static volatile LONG stop; static LONG N;
static DWORD WINAPI pong(void*p){for(;;){WaitForSingleObject(A,INFINITE);if(stop)return 0;SetEvent(B);}}
#define W 8
static HANDLE go[W],done[W]; static volatile LONG quit;
static DWORD WINAPI work(void*p){int i=(int)(INT_PTR)p;volatile double x=0;for(;;){WaitForSingleObject(go[i],INFINITE);if(quit)return 0;for(int k=0;k<2000;k++)x+=k*0.5;SetEvent(done[i]);}}
static CRITICAL_SECTION cs; static volatile LONG csn; static DWORD WINAPI crit(void*p){for(int i=0;i<200000;i++){EnterCriticalSection(&cs);csn++;LeaveCriticalSection(&cs);}return 0;}
static volatile LONG wa,wb; static DWORD WINAPI wpong(void*p){LONG last=0;for(;;){while(wa==last){WaitOnAddress((void*)&wa,&last,4,INFINITE);}last=wa;if(stop)return 0;wb=last;WakeByAddressSingle((void*)&wb);}}
int main(){int r[4];__cpuid(r,1);
 printf("cpuid avx %d osxsave %d fma %d f16c %d",r[2]>>28&1,r[2]>>27&1,r[2]>>12&1,r[2]>>29&1);__cpuidex(r,7,0);printf(" avx2 %d; Windows says avx %d avx2 %d\n",r[1]>>5&1,IsProcessorFeaturePresent(39),IsProcessorFeaturePresent(40));
 double t; A=CreateEvent(0,0,0,0);B=CreateEvent(0,0,0,0);HANDLE h=CreateThread(0,0,pong,0,0,0);
 N=20000;t=now();for(int i=0;i<N;i++){SetEvent(A);WaitForSingleObject(B,INFINITE);}t=now()-t;printf("event ping-pong %.1f us per round\n",t/N*1e6);
 stop=1;SetEvent(A);WaitForSingleObject(h,INFINITE);stop=0;
 h=CreateThread(0,0,wpong,0,0,0);t=now();for(LONG i=1;i<=N;i++){wa=i;WakeByAddressSingle((void*)&wa);LONG o=i-1;while(wb==o)WaitOnAddress((void*)&wb,&o,4,INFINITE);}t=now()-t;printf("WaitOnAddress ping-pong %.1f us per round\n",t/N*1e6);
 stop=1;wa=N+1;WakeByAddressSingle((void*)&wa);WaitForSingleObject(h,INFINITE);
 t=now();for(int i=0;i<100000;i++)SetEvent(A);t=now()-t;printf("SetEvent alone %.2f us\n",t/1e5*1e6);
 HANDLE m=CreateMutex(0,0,0);t=now();for(int i=0;i<50000;i++){WaitForSingleObject(m,INFINITE);ReleaseMutex(m);}t=now()-t;printf("free mutex %.2f us\n",t/5e4*1e6);
 for(int i=0;i<W;i++){go[i]=CreateEvent(0,0,0,0);done[i]=CreateEvent(0,0,0,0);CreateThread(0,0,work,(void*)(INT_PTR)i,0,0);}
 int J=3000;t=now();for(int j=0;j<J;j++){for(int i=0;i<W;i++)SetEvent(go[i]);WaitForMultipleObjects(W,done,TRUE,INFINITE);}t=now()-t;printf("8 workers, one job each %.1f us per round\n",t/J*1e6);quit=1;for(int i=0;i<W;i++)SetEvent(go[i]);
 InitializeCriticalSection(&cs);HANDLE c[4];t=now();for(int i=0;i<4;i++)c[i]=CreateThread(0,0,crit,0,0,0);WaitForMultipleObjects(4,c,TRUE,INFINITE);t=now()-t;printf("critical section, 4 threads %.3f us per lock\n",t/8e5*1e6);
 timeBeginPeriod(1);t=now();for(int i=0;i<300;i++)Sleep(1);t=now()-t;printf("Sleep(1) takes %.2f ms\n",t/300*1e3);
 t=now();for(int i=0;i<1000000;i++)now();t=now()-t;printf("clock %.0f ns per 2 calls\n",t/1e6*1e9);
 // plain work: how much slower than native is translated code
 volatile double s=0;t=now();for(int i=0;i<200000000;i++)s+=i;printf("200M double adds %.0f ms\n",(now()-t)*1e3);return 0;}
