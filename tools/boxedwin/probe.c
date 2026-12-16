#include "tablet.h"
#include <stdio.h>
#include <math.h>

UINT WINAPI WTInfoW(UINT,UINT,void*);
HANDLE WINAPI WTOpenW(HWND,const ContextW*,BOOL);
BOOL WINAPI WTQueueSizeSet(HANDLE,int);
BOOL WINAPI WTClose(HANDLE);
BOOL WINAPI WTPacket(HANDLE,UINT,void*);
int WINAPI WTPacketsPeek(HANDLE,int,void*);

static BOOL checkPen(void) {
    UINT cursors, first, count, deviceMask, cursorMask, capabilities;
    BYTE tip, buttons, map[32];
    LONG axis[4];
    // SAI queries cursor capabilities and the normal-pressure range on open.
    return WTInfoW(1,5,&cursors)==sizeof(cursors) && cursors==1 &&
        WTInfoW(100,3,&count)==sizeof(count) && count==cursors &&
        WTInfoW(100,4,&first)==sizeof(first) && first==0 &&
        WTInfoW(100,6,&deviceMask)==sizeof(deviceMask) &&
        WTInfoW(100,15,axis)==sizeof(axis) && axis[0]==0 && axis[1]==4095 &&
        WTInfoW(200,19,&capabilities)==sizeof(capabilities) && capabilities==0 &&
        WTInfoW(200,3,&cursorMask)==sizeof(cursorMask) && cursorMask==deviceMask &&
        (cursorMask&0x15e2)==0x15e2 &&
        WTInfoW(200,4,&buttons)==sizeof(buttons) && buttons==1 &&
        WTInfoW(200,9,&tip)==sizeof(tip) && tip==0 &&
        WTInfoW(200,7,map)==sizeof(map) && map[tip]==0 &&
        WTInfoW(200,8,map)==sizeof(map) && map[0]==1;
}

int main(void) {
    ContextW c;
    FILE *log=fopen("D:\\pen.csv","w");
    if(!log || WTInfoW(3,0,&c)!=sizeof(c)) return 1;
    if(!checkPen()) return 6;
    HWND w=CreateWindowW(L"STATIC",L"Probe",0,0,0,0,0,HWND_MESSAGE,0,0,0);
    HANDLE h=WTOpenW(w,&c,TRUE);
    if(!h || !WTQueueSizeSet(h,512)) return 2;
    fprintf(log,"serial,ms,x,y,pressure,contact,missing\n");
    DWORD start=GetTickCount(), last=0;
    while(GetTickCount()-start<15000 && last<512) {
        MSG m;
        if(!PeekMessageW(&m,0,0,0,PM_REMOVE)) {Sleep(1);continue;}
        if(m.message!=c.s.base) { DispatchMessageW(&m); continue; }
        DWORD p[13], peek[13];
        if(WTPacketsPeek(h,1,peek)!=1 || !WTPacket(h,m.wParam,p) ||
           memcmp(peek,p,sizeof(p))) return 3;
        unsigned i=last, t=i%64, group=i/64;
        unsigned down=group!=5 || t%8;
        unsigned expected=group==1?t*65:group==2?4095-t*65:group==3?
            (unsigned)(2047*(1+sin(t*.1))):down?2048:0;
        fprintf(log,"%lu,%lu,%lu,%lu,%lu,%lu,%lu\n",p[4],p[2],p[7],p[8],p[9],p[6],p[4]-last-1);
        if(p[4]!=last+1 || p[5]!=0 || p[7]!=i*128 || p[8]!=32767 || p[9]!=expected ||
           p[6]!=down || p[10]!=1800 || p[11]!=450 || p[2]!=i*5+(group==6?t%4:0)) return 4;
        last=p[4];
    }
    if(last!=512 || !WTClose(h)) return 5;
    fprintf(log,"PASS\n");
    return fclose(log);
}
