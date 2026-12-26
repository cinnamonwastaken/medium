#include <windows.h>
#include <stdio.h>
static int bad; static void ck(int ok,const char*w){printf("%s %s\n",ok?"ok  ":"FAIL",w);fflush(stdout);if(!ok)bad++;}
static HANDLE sem,ev[64],mx,all[3]; static volatile LONG taken,inside,wrong,stop,lost;
static DWORD WINAPI cons(void*p){for(;;){DWORD r=WaitForSingleObject(sem,3000);if(r==WAIT_TIMEOUT){InterlockedIncrement(&lost);return 1;}if(InterlockedIncrement(&taken)>=200000)return 0;}}
static DWORD WINAPI prod(void*p){for(int i=0;i<51000;i++){while(!ReleaseSemaphore(sem,1,0))Sleep(0);}return 0;}
static DWORD WINAPI mtx(void*p){for(int i=0;i<20000;i++){if(WaitForSingleObject(mx,5000)){InterlockedIncrement(&lost);return 1;}if(inside++)wrong++;if(i%7==0){WaitForSingleObject(mx,0);ReleaseMutex(mx);}inside--;ReleaseMutex(mx);}return 0;}
static LONG got[16]; static DWORD WINAPI any(void*p){int n=(int)(INT_PTR)p;for(;;){DWORD r=WaitForMultipleObjects(16,ev,FALSE,4000);if(r==WAIT_TIMEOUT){if(!stop)InterlockedIncrement(&lost);return 0;}if(stop)return 0;InterlockedIncrement(&got[r]);SetEvent(ev[16+r]);}}
static HANDLE wa[4],wd; static DWORD WINAPI wall(void*p){for(int i=0;i<10000;i++){if(WaitForMultipleObjects(4,wa,TRUE,4000)==WAIT_TIMEOUT){InterlockedIncrement(&lost);return 1;}SetEvent(wd);}return 0;}
static DWORD WINAPI die(void*p){WaitForSingleObject(mx,INFINITE);return 0;}
static volatile LONG apc; static void CALLBACK ap(ULONG_PTR x){apc+=x;} static volatile DWORD ar; static DWORD WINAPI alt(void*p){for(int i=0;i<2000;i++)ar=WaitForSingleObjectEx(ev[40],3000,TRUE);return 0;}
static DWORD WINAPI churn(void*p){for(int i=0;i<30000;i++){HANDLE a=CreateEvent(0,i&1,0,0);SetEvent(a);if(WaitForSingleObject(a,1000))lost++;CloseHandle(a);}return 0;}
static DWORD WINAPI crowd(void*p){if(WaitForSingleObject(ev[41],8000))InterlockedIncrement(&lost);return 0;}
int main(int c,char**v){HANDLE t[96];
 if(c>1){HANDLE a=OpenEvent(EVENT_ALL_ACCESS,0,"ms_a"),b=OpenEvent(EVENT_ALL_ACCESS,0,"ms_b");for(int i=0;i<5000;i++){if(WaitForSingleObject(a,4000))return 2;SetEvent(b);}HANDLE m=OpenMutex(MUTEX_ALL_ACCESS,0,"ms_m");WaitForSingleObject(m,INFINITE);TerminateProcess(GetCurrentProcess(),7);}
 for(int i=0;i<64;i++)ev[i]=CreateEvent(0,i==41,0,0);
 sem=CreateSemaphore(0,0,100000,0);for(int i=0;i<4;i++)t[i]=CreateThread(0,0,prod,0,0,0);for(int i=4;i<12;i++)t[i]=CreateThread(0,0,cons,0,0,0);WaitForMultipleObjects(12,t,TRUE,60000);ck(!lost&&taken>=200000,"semaphore, 4 give, 8 take");
 lost=0;mx=CreateMutex(0,0,0);for(int i=0;i<6;i++)t[i]=CreateThread(0,0,mtx,0,0,0);WaitForMultipleObjects(6,t,TRUE,60000);ck(!lost&&!wrong,"mutex, 6 threads, recursive");
 lost=0;for(int i=0;i<8;i++)t[i]=CreateThread(0,0,any,(void*)(INT_PTR)i,0,0);int miss=0;for(int i=0;i<40000;i++){int k=i%16;SetEvent(ev[k]);if(i%3==0)SetEvent(ev[(k+5)%16]);if(WaitForSingleObject(ev[16+k],2000))miss++;}printf("  misses %d\n",miss);stop=1;for(int i=0;i<16;i++)SetEvent(ev[i]);WaitForMultipleObjects(8,t,TRUE,20000);ck(!lost&&!miss,"wait for any of 16, 8 threads");
 stop=0;lost=0;for(int i=0;i<4;i++)wa[i]=CreateEvent(0,0,0,0);wd=CreateEvent(0,0,0,0);t[0]=CreateThread(0,0,wall,0,0,0);for(int i=0;i<10000;i++){for(int k=0;k<4;k++)SetEvent(wa[(k+i)%4]);if(WaitForSingleObject(wd,4000)){lost++;break;}}ck(!lost,"wait for all of 4");
 t[0]=CreateThread(0,0,die,0,0,0);WaitForSingleObject(t[0],INFINITE);ck(WaitForSingleObject(mx,2000)==WAIT_ABANDONED,"mutex of a thread that ended");ck(ReleaseMutex(mx)&&!ReleaseMutex(mx)&&GetLastError()==ERROR_NOT_OWNER,"releasing it once only");
 DWORD a=GetTickCount();DWORD r=WaitForSingleObject(ev[42],200);a=GetTickCount()-a;printf("  %lu after %lu ms\n",r,a);ck(r==WAIT_TIMEOUT&&a>=190&&a<260,"time limit 200 ms");
 a=GetTickCount();r=WaitForMultipleObjects(3,ev+42,TRUE,100);a=GetTickCount()-a;ck(r==WAIT_TIMEOUT&&a>=90&&a<160,"time limit, all");
 t[0]=CreateThread(0,0,alt,0,0,0);Sleep(20);int q=0;for(int i=0;i<2000;i++){LONG o=apc;QueueUserAPC(ap,t[0],1);DWORD s=GetTickCount();while(apc==o&&GetTickCount()-s<2000)SwitchToThread();if(apc==o){q=1;break;}}printf("  %ld done\n",apc);ck(!q,"2000 calls into a waiting thread");
 HANDLE f=CreateSemaphore(0,3,4,0);LONG pv=0;ck(!ReleaseSemaphore(f,2,&pv)&&GetLastError()==ERROR_TOO_MANY_POSTS&&ReleaseSemaphore(f,1,&pv)&&pv==3,"semaphore limit");
 lost=0;for(int i=0;i<4;i++)t[i]=CreateThread(0,0,churn,0,0,0);WaitForMultipleObjects(4,t,TRUE,60000);ck(!lost,"120000 short-lived events");
 lost=0;for(int i=0;i<90;i++)t[i]=CreateThread(0,65536,crowd,0,0,0);Sleep(300);SetEvent(ev[41]);int z=0;for(int i=0;i<90;i++)z+=WaitForSingleObject(t[i],9000)!=0;ck(!lost&&!z,"90 threads on one event");
 t[0]=CreateThread(0,0,crowd,0,0,0);ResetEvent(ev[41]);HANDLE k=CreateThread(0,0,crowd,0,0,0);Sleep(50);for(int i=0;i<200;i++){SuspendThread(k);ResumeThread(k);}SuspendThread(k);SetEvent(ev[41]);ck(WaitForSingleObject(k,100)==WAIT_TIMEOUT,"stopped thread stays stopped");ResumeThread(k);ck(!WaitForSingleObject(k,2000),"and goes on");
 HANDLE x=CreateEvent(0,0,0,"ms_a"),y=CreateEvent(0,0,0,"ms_b"),m=CreateMutex(0,0,"ms_m");STARTUPINFO si={sizeof si};PROCESS_INFORMATION pi;char cl[]="stress.exe x";CreateProcess(0,cl,0,0,0,0,0,0,&si,&pi);z=0;for(int i=0;i<5000&&!z;i++){SetEvent(x);if(WaitForSingleObject(y,5000))z=1;}ck(!z,"two programs");ck(!WaitForSingleObject(pi.hProcess,5000),"waiting for a program to end");ck(WaitForSingleObject(m,2000)==WAIT_ABANDONED,"mutex of a program that was ended");
 ck(SignalObjectAndWait(ev[50],ev[50],1000,FALSE)==0,"signal and wait");HANDLE tm=CreateWaitableTimer(0,0,0);LARGE_INTEGER d;d.QuadPart=-500000;SetWaitableTimer(tm,&d,0,0,0,0);HANDLE mix[2]={ev[51],tm};ck(WaitForMultipleObjects(2,mix,FALSE,2000)==1,"timer next to an event");
 printf("%d failed\n",bad);return bad;}
