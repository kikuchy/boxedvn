/* Disposable Win32 pressure receiver, no SAI or third-party application. */
#include "tablet.h"
#include <stdio.h>
#include <windowsx.h>

typedef UINT (WINAPI *Info)(UINT,UINT,void*);
typedef HANDLE (WINAPI *Open)(HWND,const ContextW*,BOOL);
typedef BOOL (WINAPI *Close)(HANDLE);
typedef BOOL (WINAPI *Packet)(HANDLE,UINT,void*);

static HMODULE module;
static Open wtOpen;
static Close wtClose;
static Packet wtPacket;
static ContextW context;
static HANDLE tablet;
static FILE *logFile;
static BOOL busy, pressed, touching;
static HWND other;
static unsigned paints, downs, ups, moves, contacts, releases, lastSerial, errors, openCount;
static const RECT repaint={0,0,6,6};

static BOOL loadTablet(HWND w) {
    module=LoadLibraryW(L"wintab32.dll");
    if (!module) return FALSE;
    Info info=(Info)GetProcAddress(module,"WTInfoW");
    wtOpen=(Open)GetProcAddress(module,"WTOpenW");
    wtClose=(Close)GetProcAddress(module,"WTClose");
    wtPacket=(Packet)GetProcAddress(module,"WTPacket");
    if (!info || !wtOpen || !wtClose || !wtPacket || info(3,0,&context)!=sizeof(context)) return FALSE;
    context.s.data=context.s.move=0x5d0; /* serial, buttons, coordinates, normal pressure */
    tablet=wtOpen(w,&context,TRUE);
    ++openCount;
    return tablet!=NULL;
}
static BOOL unloadTablet(void) {
    if (!tablet || !wtClose(tablet)) return FALSE;
    tablet=NULL;
    const BOOL released=FreeLibrary(module);
    module=NULL;
    return released && !GetModuleHandleW(L"wintab32.dll");
}
static void report(const char *prefix) {
    fprintf(logFile,"%s open=%u paints=%u down=%u up=%u moves=%u contacts=%u releases=%u seq=%u errors=%u\n",
            prefix,openCount,paints,downs,ups,moves,contacts,releases,lastSerial,errors);
    fflush(logFile);
}
static LRESULT CALLBACK otherProc(HWND w,UINT m,WPARAM wp,LPARAM lp) {
    if (m==WM_MOUSEMOVE) report("unrelated-motion");
    return DefWindowProcW(w,m,wp,lp);
}
static LRESULT CALLBACK windowProc(HWND w, UINT m, WPARAM wp, LPARAM lp) {
    if (tablet && m==context.s.base) {
        struct { DWORD serial, contact, x, y, pressure; } p;
        if (!wtPacket(tablet,(UINT)wp,&p) || p.serial!=(UINT)wp || (lastSerial && p.serial!=lastSerial+1)) {
            ++errors;
            report("broken-packet");
            return 0;
        }
        lastSerial=p.serial;
        if (p.contact) {
            if (p.pressure!=768) ++errors;
            ++contacts;
            touching=TRUE;
        } else if (touching) {
            touching=FALSE;
            ++releases;
            report("release");
        }
        return 0;
    }
    switch (m) {
    case WM_PAINT: {
        PAINTSTRUCT ps;
        BeginPaint(w,&ps);
        EndPaint(w,&ps);
        if (busy) {
            if (++paints==1) report("paint-ready");
            InvalidateRect(w,&repaint,FALSE);
        }
        return 0;
    }
    case WM_LBUTTONDOWN:
        ++downs;
        if (pressed) ++errors;
        pressed=TRUE;
        report("mouse-down");
        break;
    case WM_MOUSEMOVE:
        if (pressed && (wp&MK_LBUTTON)) {
            POINT p={GET_X_LPARAM(lp),GET_Y_LPARAM(lp)};
            ClientToScreen(w,&p);
            char name[24];
            snprintf(name,sizeof(name),"move-%ld",p.x);
            ++moves;
            report(name);
        }
        break;
    case WM_LBUTTONUP:
        ++ups;
        if (!pressed) ++errors;
        pressed=FALSE;
        report(busy ? "busy-mouse-up" : "idle-mouse-up");
        break;
    case WM_KEYDOWN:
        switch (wp) {
        case 'W':
            report("pause-enter");
            Sleep(1000);
            report("pause-return");
            break;
        case 'B':
            busy=TRUE;
            InvalidateRect(w,&repaint,FALSE);
            break;
        case 'I':
            busy=FALSE;
            report("painting-stopped");
            break;
        case 'T':
            if (pressed || touching || !unloadTablet() || !loadTablet(w)) {
                report("reopen-failed");
                PostQuitMessage(4);
            } else {
                report("reopened");
            }
            break;
        case 'U': {
            // Trial only: capture an ordinary timer message with no callback
            // pointer. Do not dispatch a TimerProc or an extant destination.
            MSG stale;
            if (GetMessageW(&stale,NULL,WM_TIMER,WM_TIMER)<=0 || !stale.hwnd ||
                stale.lParam || !unloadTablet() || IsWindow(stale.hwnd)) {
                report("timer-lifetime-failed");
                PostQuitMessage(9);
            } else {
                DispatchMessageW(&stale);
                if (!loadTablet(w)) PostQuitMessage(10);
                else report("retained-timer-safe");
            }
            break;
        }
        case VK_ESCAPE:
            DestroyWindow(w);
            break;
        }
        return 0;
    case WM_DESTROY:
        if (pressed || touching || !unloadTablet()) ++errors;
        report("closed");
        PostQuitMessage(errors ? 5 : 0);
        return 0;
    }
    return DefWindowProcW(w,m,wp,lp);
}
int main(void) {
    logFile=fopen("D:\\owner.log","w");
    if (!logFile) return 1;
    HINSTANCE h=GetModuleHandleW(NULL);
    WNDCLASSW cls={.lpfnWndProc=windowProc,.hInstance=h,.lpszClassName=L"TabletOwner"};
    if (!RegisterClassW(&cls)) return 2;
    HWND w=CreateWindowW(cls.lpszClassName,L"WinTab owner-thread activity",WS_OVERLAPPEDWINDOW,
                         60,60,640,480,NULL,NULL,h,NULL);
    if (!w || !loadTablet(w)) return 3;
    WNDCLASSW sibling={.lpfnWndProc=otherProc,.hInstance=h,.lpszClassName=L"UnrelatedWindow"};
    if (!RegisterClassW(&sibling)) return 7;
    other=CreateWindowW(sibling.lpszClassName,L"",WS_POPUP,700,80,90,350,NULL,NULL,h,NULL);
    if (!other) return 8;
    ShowWindow(other,SW_SHOWNOACTIVATE);
    ShowWindow(w,SW_SHOW);
    UpdateWindow(w);
    report("ready");
    MSG msg;
    BOOL result;
    while ((result=GetMessageW(&msg,NULL,0,0))>0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    fclose(logFile);
    return result<0 ? 6 : (int)msg.wParam;
}
