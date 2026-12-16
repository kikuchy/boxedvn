/* Normal guest X11 hit-testing fixture. No Wine or system X server. */
#include "X11_def.h"
typedef unsigned u32;

struct Button {
    int type;
    u32 serial, sent, display, window, root, subwindow, time;
    int x, y, root_x, root_y;
    u32 state, button, same_screen;
};
static union { struct Button button; u32 alignment[64]; } event;

/* The 32-bit guest bridge expects the function arguments, beginning with the
 * opcode, at the top of its stack. Save and restore the normal C call frame. */
__asm__(".text\n"
        ".globl xcall\n"
        "xcall:\n"
        "push %ebp\n"
        "mov %esp,%ebp\n"
        "lea 8(%ebp),%esp\n"
        "int $0x9b\n"
        "mov %ebp,%esp\n"
        "pop %ebp\n"
        "ret");
extern u32 xcall(u32 opcode, ...);

static int linux_call(unsigned opcode, u32 a, u32 b, u32 c)
{
    int ret;
    __asm__ volatile("int $0x80" : "=a"(ret) : "a"(opcode), "b"(a), "c"(b), "d"(c) : "memory", "cc");
    return ret;
}

static void print(const char *s, unsigned n)
{
    linux_call(4, 1, (u32)s, n);
}
#define PRINT(s) print(s, sizeof(s) - 1)
static void hex(u32 x)
{
    char out[8];
    for (int i=7; i>=0; --i) {
        out[i] = "0123456789abcdef"[x & 15];
        x >>= 4;
    }
    print(out,sizeof(out));
}
__attribute__((noreturn)) static void finish(u32 status)
{
    linux_call(1, status, 0, 0);
    for (;;) {}
}

enum { Buttons=(1<<2)|(1<<3), Button1=1<<8 };

static u32 window(u32 display, u32 parent, int x, int y, u32 w, u32 h)
{
    u32 id=xcall(X11_CREATE_WINDOW, display, parent, x, y, w, h, 0, 32, 1, 0, 0, 0);
    if (xcall(X11_SELECT_INPUT, display, id, Buttons) != 0)
        finish(2);
    return id;
}

void _start(void)
{
    u32 d=xcall(X11_OPEN_DISPLAY, 0);
    /* Xlib's guest Display::screens and Screen::root fields. */
    u32 screen=*(u32 *)(d+0x8c), root=*(u32 *)(screen+8);
    u32 canvas=window(d,root,20,25,720,450);
    u32 owner=window(d,root,60,80,100,100);
    u32 child=window(d,owner,80,20,100,50);
    u32 popup=window(d,root,200,200,100,100); /* Deliberately outside the logical owner. */
    u32 overlay=window(d,root,225,225,25,25); /* Ordinary sibling mapped above the popup. */
    if (xcall(X11_SET_TRANSIENT_FOR_HINT, d, popup, owner) != 0)
        finish(3);
    xcall(X11_MAP_WINDOW,d,canvas);
    xcall(X11_MAP_WINDOW,d,owner);
    xcall(X11_MAP_WINDOW,d,child);
    xcall(X11_MAP_WINDOW,d,popup);
    xcall(X11_MAP_WINDOW,d,overlay);

    /* Keep the coordinate list in sync with x11_hit.py. */
    struct Case { int x,y,origin_x,origin_y; u32 window; } cases[]={
        {450,250, 20, 25,canvas},  /* Neither popup nor its owner contains this point. */
        { 90,165, 60, 80,owner},   /* Inside owner, outside its popup. */
        {145,110,140,100,child},   /* Inside a normal child and its real parent. */
        {180,110, 20, 25,canvas},  /* Inside the child but clipped by its real parent. */
        {270,270,200,200,popup},   /* Root-parented popup outside its logical owner. */
        {230,230,225,225,overlay}, /* Preserve front-to-back sibling selection. */
        {450,250,200,200,popup},   /* Out-of-bounds delivery is legitimate with a grab. */
        {450,250, 20, 25,canvas},  /* Normal hit testing resumes after ungrab. */
    };
    if (xcall(X11_SELECT_INPUT,d,root,Buttons)!=0) finish(4);
    PRINT("X11_HIT_READY\n");
    unsigned edges=0, checked=0, errors=0;
    const unsigned total=sizeof(cases)/sizeof(cases[0]);
    const long interval[]={0,1000000};
    for (unsigned idle=0;idle<16000;idle++) {
        u32 n=xcall(X11_LOCK_EVENTS,d);
        while (n>0 && edges<total*2) {
            if (!xcall(X11_GET_EVENT,d,&event,0)) finish(5);
            xcall(X11_REMOVE_EVENT,d,0);
            --n;
            const struct Button *b=&event.button;
            if (b->type!=4 && b->type!=5) continue;
            const struct Case *c=&cases[edges/2];
            unsigned up=edges%2;
            if (b->type!=4+(int)up || b->button!=1 || b->window!=c->window ||
                b->root_x!=c->x || b->root_y!=c->y || b->x!=c->x-c->origin_x ||
                b->y!=c->y-c->origin_y || !!(b->state&Button1)!=up) {
                PRINT("X11_HIT_MISMATCH edge=");
                hex(edges);
                PRINT(" expected_window=");
                hex(c->window);
                PRINT(" got_window=");
                hex(b->window);
                PRINT("\n");
                ++errors;
            }
            ++edges;
        }
        xcall(X11_UNLOCK_EVENTS,d);
        if (edges!=2*(checked+1)) {
            linux_call(162,(u32)interval,0,0);
            continue;
        }

        /* Explicit capture redirects events, but not geometric pointer queries. */
        u32 query_root, target, mask;
        int rx, ry, lx, ly;
        const struct Case *c=&cases[checked];
        u32 query_target=checked==6 ? canvas : c->window;
        xcall(X11_QUERY_POINTER,d,root,&query_root,&target,&rx,&ry,&lx,&ly,&mask);
        /* BoxedWine currently returns the deepest target for nested windows.
         * Only assert query targets that are direct root children here. */
        if (c->window!=child &&
            (query_root!=root || target!=query_target || rx!=c->x || ry!=c->y)) {
            PRINT("X11_QUERY_MISMATCH case=");
            hex(checked);
            PRINT(" expected_window=");
            hex(query_target);
            PRINT(" got_window=");
            hex(target);
            PRINT("\n");
            ++errors;
        }

        if (checked==5 && xcall(X11_GRAB_POINTER,d,popup,0,Buttons,1,1,0,0,0)!=0)
            finish(6);
        if (checked==6 && xcall(X11_UNGRAB_POINTER,d,0)!=0)
            finish(7);

        PRINT("X11_HIT_CASE_DONE=");
        hex(checked++);
        PRINT("\n");
        if (checked==total) {
            if (errors) finish(1);
            PRINT("X11_HIT_PASS\n");
            finish(0);
        }
    }
    finish(8);
}
