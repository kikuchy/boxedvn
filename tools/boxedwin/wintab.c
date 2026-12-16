#include "tablet.h"
#include <string.h>

#define API __declspec(dllexport)
#define MASK 0x15ffu
#define LIMIT 2048
static ContextW ctx;
static HWND target;
static UINT_PTR timer;
static BOOL active;
static unsigned first, count, capacity=128;
static BoxedPen queue[LIMIT];

static ContextW defaults(void) {
    ContextW c = {L"BoxedWin Pen", {0}};
    Settings *s=&c.s;
    s->options=4; s->base=0x7ff0; s->rate=240;
    s->data=s->move=MASK; s->down=s->up=1;
    for (int i=0;i<2;i++) {
        s->extent[i]=s->output[i]=65536;
        s->sysExtent[i]=GetSystemMetrics(i ? SM_CYSCREEN : SM_CXSCREEN);
        s->sysSensitivity[i]=s->sensitivity[i]=65536;
    }
    return c;
}

static ContextA narrow(ContextW c) {
    ContextA a={0};
    a.s=c.s;
    WideCharToMultiByte(CP_ACP,0,c.name,40,a.name,40,NULL,NULL);
    return a;
}

static ContextW wide(const ContextA *a) {
    ContextW w={0};
    w.s=a->s;
    MultiByteToWideChar(CP_ACP,0,a->name,40,w.name,40);
    return w;
}

#define RETURN(v) do { if(out) memcpy(out,&(v),sizeof(v)); return sizeof(v); } while(0)
static UINT info(UINT cat, UINT idx, void *out, BOOL unicode) {
    if (!cat) return unicode ? sizeof(ContextW) : sizeof(ContextA);
    if ((cat==3 || cat==4 || cat==400 || cat==500) && !idx) {
        ContextW c=defaults();
        c.s.system=cat==4 || cat==500;
        if (c.s.system) c.s.options|=1;
        if (unicode) RETURN(c);
        ContextA a=narrow(c);
        RETURN(a);
    }
    if ((cat==1 || cat==100 || cat==200) && idx==1) {
        if (unicode) RETURN(L"BoxedWin Pen");
        RETURN("BoxedWin Pen");
    }
    if (cat==1 && (idx==2 || idx==3)) {
        WORD version=0x101;
        RETURN(version);
    }
    UINT zero=0, one=1, mask=MASK;
    if (cat==1 && idx>=4 && idx<=6) RETURN(one);
    if (cat==200) { // WTI_CURSORS + 0: one pen tip, no eraser or mode switch.
        BYTE tip=0, buttons=1;
        BYTE map[32]={0};
        switch (idx) {
        case 2: RETURN(one);               // CSR_ACTIVE
        case 3: RETURN(mask);              // CSR_PKTDATA
        case 4: case 5: RETURN(buttons);   // CSR_BUTTONS, CSR_BUTTONBITS
        case 7: RETURN(map);               // CSR_BUTTONMAP: tip -> button 0
        case 8: map[0]=1; RETURN(map);     // CSR_SYSBTNMAP: SBN_LCLICK
        case 9: RETURN(tip);               // CSR_NPBUTTON
        case 19: RETURN(zero);             // CSR_CAPABILITIES (queried by SAI)
        }
    }
    if (cat==100) {
        if (idx==3) RETURN(one);  // DVC_NCSRTYPES
        if (idx==4) RETURN(zero); // DVC_FIRSTCSR
        if (idx==6) RETURN(mask); // DVC_PKTDATA
        LONG axis[4]={0,65535,0,0};
        if (idx==15) axis[1]=4095;
        if (idx==12 || idx==13 || idx==15) RETURN(axis);
        LONG angles[3][4]={{0,3600,3,3600<<16},{0,900,3,3600<<16},{0}};
        if (idx==17) RETURN(angles);
    }
    return 0;
}
API UINT WINAPI WTInfoW(UINT c,UINT i,void *out){return info(c,i,out,TRUE);}
API UINT WINAPI WTInfoA(UINT c,UINT i,void *out){return info(c,i,out,FALSE);}

static BOOL valid(HANDLE h){return timer && h==(HANDLE)&ctx;}
static void notify(UINT offset, UINT value) {
    if (ctx.s.options & 4) PostMessageW(target,ctx.s.base+offset,value,(LPARAM)&ctx);
}

// The owning UI thread pumps the timer and reads packets. No callback runs
// on a worker thread after the application unloads the DLL.
static void CALLBACK pump(HWND wnd,UINT msg,UINT_PTR id,DWORD now) {
    if (!timer || id!=timer) return;
    for (int n=0;n<64;n++) {
        BoxedPen p;
        int result;
        __asm__ volatile("int $0x80" : "=a"(result) :
                         "a"(BOXED_PEN_READ),"b"(&p),"c"(sizeof(p)) : "memory","cc");
        if (result!=1) break;
        if (!active) continue;
        if (count==capacity) {first=(first+1)%LIMIT; count--;}
        queue[(first+count++)%LIMIT]=p;
        notify(0,p.serial);
    }
}
API HANDLE WINAPI WTOpenW(HWND w,const ContextW *c,BOOL enable) {
    if (timer || !w || !c || (c->s.data & ~MASK)) return NULL;
    ctx=*c; target=w; active=enable; first=count=0;
    timer=SetTimer(NULL,0,10,pump);
    if (!timer) return NULL;
    return &ctx;
}
API HANDLE WINAPI WTOpenA(HWND w,const ContextA *a,BOOL enable) {
    if (!a) return NULL;
    ContextW c=wide(a);
    return WTOpenW(w,&c,enable);
}
API BOOL WINAPI WTClose(HANDLE h) {
    if (!valid(h)) return FALSE;
    KillTimer(NULL,timer); timer=0; count=0; target=NULL;
    return TRUE;
}
API BOOL WINAPI WTEnable(HANDLE h,BOOL b) {
    if (!valid(h)) return FALSE;
    active=b; if(!b) count=0;
    return TRUE;
}
API BOOL WINAPI WTOverlap(HANDLE h,BOOL top) {
    if (!valid(h)) return FALSE;
    ctx.s.status=top ? 1 : 2;
    return TRUE;
}
API BOOL WINAPI WTGetW(HANDLE h,ContextW *c) {
    if(!valid(h)||!c) return FALSE;
    *c=ctx; return TRUE;
}
API BOOL WINAPI WTGetA(HANDLE h,ContextA *a) {
    if(!valid(h)||!a) return FALSE;
    *a=narrow(ctx); return TRUE;
}
API BOOL WINAPI WTSetW(HANDLE h,const ContextW *c) {
    if(!valid(h)||!c||(c->s.data & ~MASK)) return FALSE;
    ctx=*c; count=0; return TRUE;
}
API BOOL WINAPI WTSetA(HANDLE h,const ContextA *a) {
    if (!a) return FALSE;
    ContextW c=wide(a);
    return WTSetW(h,&c);
}
API int WINAPI WTQueueSizeGet(HANDLE h){return valid(h)?(int)capacity:0;}
API BOOL WINAPI WTQueueSizeSet(HANDLE h,int n) {
    if(!valid(h)||n<1||n>LIMIT) return FALSE;
    capacity=n; count=0; return TRUE;
}
static LONG scale(int axis,LONG v) {
    Settings *s=&ctx.s;
    LONG extent=s->extent[axis], output=s->output[axis];
    if (!extent) return s->origin[axis];
    LONGLONG d=(LONGLONG)v-s->in[axis];
    if (output<0) d-=extent-1;
    return (LONG)(s->origin[axis]+d*output/extent);
}
static BYTE *pack(BoxedPen p,BYTE *dst) {
    if (!dst) return NULL;
    // pkCursor indexes WTI_CURSORS; the host tool tag is not a cursor ID.
    DWORD words[]={ (DWORD)&ctx,0,p.ms,ctx.s.data,p.serial,0,p.contact,
        scale(0,p.x),scale(1,65535-p.y),0,p.pressure,0,p.azimuth,p.altitude,0 };
    for (int i=0;i<=12;i++) if (ctx.s.data&(1u<<i)) {
        int size=i==12 ? 12 : 4;
        memcpy(dst,words+i,size); dst+=size;
    }
    return dst;
}
static unsigned findSerial(UINT serial) {
    for(unsigned i=0;i<count;i++) if(queue[(first+i)%LIMIT].serial==serial) return i;
    return count;
}
static int readPackets(unsigned start,unsigned end,int max,BYTE *out,BOOL remove) {
    if(max<=0 || start>=end) return 0;
    unsigned n=min((unsigned)max,end-start);
    for(unsigned i=0;i<n;i++) out=pack(queue[(first+start+i)%LIMIT],out);
    if(remove) {
        if(!start) first=(first+n)%LIMIT;
        else for(unsigned i=start+n;i<count;i++) queue[(first+i-n)%LIMIT]=queue[(first+i)%LIMIT];
        count-=n;
    }
    return n;
}
API BOOL WINAPI WTPacket(HANDLE h,UINT serial,void *out) {
    if(!valid(h)) return FALSE;
    unsigned i=findSerial(serial);
    if(i==count) return FALSE;
    pack(queue[(first+i)%LIMIT],out);
    first=(first+i+1)%LIMIT; count-=i+1;
    return TRUE;
}
API int WINAPI WTPacketsGet(HANDLE h,int n,void *p){return valid(h)?readPackets(0,count,n,p,TRUE):0;}
API int WINAPI WTPacketsPeek(HANDLE h,int n,void *p){return valid(h)?readPackets(0,count,n,p,FALSE):0;}
static int range(HANDLE h,UINT a,UINT b,int n,void *p,int *copied,BOOL remove) {
    unsigned start=findSerial(a), end=findSerial(b);
    int total=valid(h) && start<=end && end<count ? end-start+1 : 0;
    int got=total ? readPackets(start,end+1,n,p,remove) : 0;
    if(copied) *copied=got;
    return total;
}
API int WINAPI WTDataGet(HANDLE h,UINT a,UINT b,int n,void *p,int *k){return range(h,a,b,n,p,k,TRUE);}
API int WINAPI WTDataPeek(HANDLE h,UINT a,UINT b,int n,void *p,int *k){return range(h,a,b,n,p,k,FALSE);}
