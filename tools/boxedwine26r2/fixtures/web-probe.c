#include "tablet.h"
#include <stdio.h>
#include "web-probe-output.h"

UINT WINAPI WTInfoW(UINT,UINT,void*);
HANDLE WINAPI WTOpenW(HWND,const ContextW*,BOOL);
BOOL WINAPI WTQueueSizeSet(HANDLE,int);
BOOL WINAPI WTClose(HANDLE);
BOOL WINAPI WTPacket(HANDLE,UINT,void*);

static int fail(unsigned code, unsigned record) {
    char line[80];
    snprintf(line,sizeof(line),"BWPOINTER FAIL %u at %u\n",code,record);
    probeMessage(line);
    return (int)code;
}
int main(void) {
    ContextW c;
    DWORD axis[4];
    if(WTInfoW(3,0,&c)!=sizeof(c) || WTInfoW(100,15,axis)!=sizeof(axis) || axis[1]!=4095)
        return fail(1,0);
    HWND w=CreateWindowW(L"STATIC",L"Web Pen Probe",0,0,0,0,0,HWND_MESSAGE,0,0,0);
    HANDLE h=WTOpenW(w,&c,TRUE);
    if(!h || !WTQueueSizeSet(h,512)) return fail(2,0);
#ifdef BOXEDWINE_TEST_VIRTUAL_HOVER
    static const DWORD pressure[]={0,1024,2048,3071,0};
    const unsigned firstMotion=2;
#else
    static const DWORD pressure[]={1024,2048,3071,0};
    const unsigned firstMotion=1;
#endif
    const unsigned phases=sizeof(pressure)/sizeof(pressure[0]);
    const unsigned total=100*phases;
    unsigned seen=0, previousX=0, previousY=0;
    DWORD begin=GetTickCount();
    probeMessage("BWPOINTER READY\n");
    while(seen<total && GetTickCount()-begin<60000) {
        MSG m;
        if(!PeekMessageW(&m,0,0,0,PM_REMOVE)) {Sleep(1);continue;}
        if(m.message!=c.s.base) {DispatchMessageW(&m);continue;}
        DWORD p[13];
        unsigned phase=seen%phases;
        if(!WTPacket(h,(UINT)m.wParam,p) || p[4]!=seen+1 || p[9]!=pressure[phase] ||
           p[6]!=(pressure[phase]!=0) || p[7]>65535 || p[8]>65535)
            return fail(3,seen);
        if((phase==firstMotion || phase==firstMotion+1) && (p[7]<=previousX || p[8]!=previousY))
            return fail(4,seen);
        previousX=p[7];
        previousY=p[8];
        ++seen;
    }
    if(seen!=total || !WTClose(h)) return fail(5,seen);
#ifdef BOXEDWINE_TEST_VIRTUAL_HOVER
    probeMessage("BWPOINTER PASS 500 samples, 100 virtual-precontact strokes\n");
#else
    probeMessage("BWPOINTER PASS 400 samples, 100 strokes\n");
#endif
    return 0;
}
