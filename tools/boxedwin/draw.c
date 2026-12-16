// PE32 GDI smoke test. The host drives this window via real SDL input.
#include "tablet.h"
#include <windowsx.h>
#include <stdio.h>
#include <emmintrin.h>

static HDC canvas;
static DWORD slot;
static int strokes, penStrokes;
static HANDLE tablet;
static BOOL touching;
static UINT packetMessage;

UINT WINAPI WTInfoW(UINT,UINT,void*);
HANDLE WINAPI WTOpenW(HWND,const ContextW*,BOOL);
BOOL WINAPI WTClose(HANDLE);
BOOL WINAPI WTPacket(HANDLE,UINT,void*);

static BOOL startTablet(HWND w) {
    ContextW c;
    if (WTInfoW(3,0,&c)!=sizeof(c)) return FALSE;
    // Request only buttons, X, Y and normal pressure, in WinTab field order.
    c.s.data=c.s.move=0x5c0;
    packetMessage=c.s.base;
    tablet=WTOpenW(w,&c,TRUE);
    return tablet!=NULL;
}

static BOOL drawPacket(HWND w, UINT serial) {
    struct { DWORD buttons, x, y, pressure; } p;
    if (!WTPacket(tablet,serial,&p) || p.x>65535 || p.y>65535 || p.pressure>4095) return FALSE;
    if (!(p.buttons & 1)) {
        if (touching) ++penStrokes;
        touching=FALSE;
        return TRUE;
    }
    // Default WinTab coordinates have a lower-left origin, not SDL's top left.
    POINT pt={ (p.x*(GetSystemMetrics(SM_CXSCREEN)-1)+32767)/65535,
               ((65535-p.y)*(GetSystemMetrics(SM_CYSCREEN)-1)+32767)/65535 };
    if (!ScreenToClient(w,&pt)) return FALSE;
    if (!touching) {
        touching=TRUE;
        return MoveToEx(canvas,pt.x,pt.y,NULL);
    }
    HPEN pen=CreatePen(PS_SOLID,1+17*p.pressure/4095,RGB(19,92,219));
    if (!pen) return FALSE;
    HGDIOBJ prev=SelectObject(canvas,pen);
    BOOL ok=prev && LineTo(canvas,pt.x,pt.y);
    if (prev) SelectObject(canvas,prev);
    DeleteObject(pen);
    InvalidateRect(w,NULL,FALSE);
    return ok;
}
static unsigned int pixels[1024*1024], copy[1024*1024];
static volatile unsigned checksum;

static DWORD WINAPI worker(void *arg) {
    if (TlsGetValue(slot) || !TlsSetValue(slot,arg)) return 1;
    return TlsGetValue(slot)!=arg;
}

static int exercise(void) {
    slot=TlsAlloc();
    if(slot==TLS_OUT_OF_INDEXES || !TlsSetValue(slot,&slot)) return 0;
    HANDLE t=CreateThread(NULL,0,worker,&canvas,0,NULL);
    DWORD code;
    if(!t || WaitForSingleObject(t,5000)!=WAIT_OBJECT_0 ||
       !GetExitCodeThread(t,&code) || code || TlsGetValue(slot)!=&slot) return 0;
    CloseHandle(t);
    TlsFree(slot);
    HKEY k;
    if(RegCreateKeyW(HKEY_CURRENT_USER,L"Software\\BoxedWinTest",&k)) return 0;
    const WCHAR name[]=L"\u7b46\u5727";
    WCHAR value[8]={0};
    DWORD bytes=sizeof(value);
    if(RegSetValueExW(k,L"label",0,REG_SZ,(const BYTE*)name,sizeof(name)) ||
       RegQueryValueExW(k,L"label",NULL,NULL,(BYTE*)value,&bytes) ||
       wcscmp(value,name)) return 0;
    RegCloseKey(k);
    HMODULE m=LoadLibraryW(L"gdi32.dll");
    if(!m || !GetProcAddress(m,"BitBlt")) return 0;
    FreeLibrary(m);
    return 1;
}

static double clock_ms(void) {
    LARGE_INTEGER t, rate;
    QueryPerformanceFrequency(&rate);
    QueryPerformanceCounter(&t);
    return 1000.0*t.QuadPart/rate.QuadPart;
}

static void benchmark(FILE *out) {
    unsigned x=1;
    double start=clock_ms();
    for(int i=0;i<500000;i++) x=x*1664525u+1013904223u;
    checksum=x;
    fprintf(out,"integer %.3f %u\n",clock_ms()-start,x);
    start=clock_ms();
    volatile double d=1.0;
    for(int i=0;i<50000;i++) d=d*1.0000001+0.125;
    fprintf(out,"x87 %.3f %.6f\n",clock_ms()-start,d);
    start=clock_ms();
    __m128i v=_mm_set1_epi32(1);
    for(int i=0;i<200000;i++) v=_mm_add_epi32(_mm_slli_epi32(v,1),_mm_set1_epi32(i));
    checksum=_mm_cvtsi128_si32(v);
    fprintf(out,"SSE2 %.3f %u\n",clock_ms()-start,checksum);
    for(unsigned i=0;i<1024*1024;i++) pixels[i]=i*2654435761u;
    start=clock_ms();
    for(int i=0;i<8;i++) {
        memcpy(copy,pixels,sizeof(pixels));
        __asm__ volatile("":::"memory");
    }
    fprintf(out,"copy32MiB %.3f %u\n",clock_ms()-start,copy[1023]);
    start=clock_ms();
    for(int i=0;i<1024*1024;i++) {
        unsigned a=copy[i]>>24;
        pixels[i]=(a*(copy[i]&255)+(255-a)*(pixels[i^1]&255))/255;
    }
    fprintf(out,"alpha1M %.3f %u\n",clock_ms()-start,pixels[1023]);
    start=clock_ms();
    for(int i=0;i<128;i++) {
        int radius=1+i%24;
        Ellipse(canvas,i*4,100-radius,i*4+radius*2,100+radius);
    }
    GdiFlush();
    fprintf(out,"brush128 %.3f\n",clock_ms()-start);
    start=clock_ms();
    for(int i=0;i<32;i++) BitBlt(canvas,0,160,512,160,canvas,0,0,SRCCOPY);
    GdiFlush();
    fprintf(out,"BitBlt32 %.3f\n",clock_ms()-start);
}

static LRESULT CALLBACK proc(HWND w,UINT m,WPARAM key,LPARAM xy) {
    if (tablet && m==packetMessage) {
        if (!drawPacket(w,(UINT)key)) PostQuitMessage(6);
        return 0;
    }
    switch(m) {
    case WM_PAINT: {
        PAINTSTRUCT ps;
        HDC dc=BeginPaint(w,&ps);
        BitBlt(dc,0,0,640,480,canvas,0,0,SRCCOPY);
        EndPaint(w,&ps);
        return 0;
    }
    case WM_LBUTTONDOWN:
        if (tablet) return 0; // synthetic mouse duplicates may not paint
        SetCapture(w);
        MoveToEx(canvas,GET_X_LPARAM(xy),GET_Y_LPARAM(xy),NULL);
        return 0;
    case WM_MOUSEMOVE:
    case WM_LBUTTONUP:
        if(!tablet && GetCapture()==w) {
            LineTo(canvas,GET_X_LPARAM(xy),GET_Y_LPARAM(xy));
            InvalidateRect(w,NULL,FALSE);
            if(m==WM_LBUTTONUP) {ReleaseCapture();strokes++;}
        }
        return 0;
    case WM_KEYDOWN:
        if(key=='T' && strokes && !tablet) {
            if (!startTablet(w)) {PostQuitMessage(5); return 0;}
            PatBlt(canvas,0,0,640,480,WHITENESS);
            InvalidateRect(w,NULL,FALSE);
        }
        if(key=='S' && strokes && penStrokes && !touching && MessageBoxW(w,L"Save test results?",L"BoxedWin",MB_OKCANCEL)==IDOK) {
            FILE *f=fopen("D:\\saved.txt","w");
            if(f){fprintf(f,"mouse=%d pen=%d\n",strokes,penStrokes);fclose(f);}
        }
        if(key==VK_ESCAPE) DestroyWindow(w);
        return 0;
    case WM_DESTROY: PostQuitMessage(!tablet || !WTClose(tablet) ? 7 : 0);return 0;
    }
    return DefWindowProcW(w,m,key,xy);
}

int main(void) {
    if(!exercise()) return 1;
    HDC dc=GetDC(NULL);
    canvas=CreateCompatibleDC(dc);
    SelectObject(canvas,CreateCompatibleBitmap(dc,640,480));
    ReleaseDC(NULL,dc);
    SelectObject(canvas,CreatePen(PS_SOLID,18,RGB(19,92,219)));
    FILE *out=fopen("D:\\bench.txt","w");
    if(!out) return 2;
    benchmark(out);
    fclose(out);
    PatBlt(canvas,0,0,640,480,WHITENESS);
    WNDCLASSW wc={0};
    wc.lpfnWndProc=proc;
    wc.hInstance=GetModuleHandleW(NULL);
    wc.lpszClassName=L"BoxedWinTest";
    if(!RegisterClassW(&wc)) return 3;
    HWND w=CreateWindowW(wc.lpszClassName,L"BoxedWin Drawing",WS_OVERLAPPEDWINDOW,
                         60,60,640,480,NULL,NULL,wc.hInstance,NULL);
    if(!w) return 4;
    ShowWindow(w,SW_SHOW);
    MSG msg;
    BOOL result;
    while((result=GetMessageW(&msg,NULL,0,0))>0){TranslateMessage(&msg);DispatchMessageW(&msg);}
    return result<0 ? 8 : (int)msg.wParam;
}
