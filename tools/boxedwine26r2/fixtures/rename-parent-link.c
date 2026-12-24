typedef unsigned int U;
static long call(long n,long x,long y,long z) {
    long r; __asm__ volatile("int $0x80":"=a"(r):"a"(n),"b"(x),"c"(y),"d"(z):"memory");return r;
}
#define P(x) ((long)(x))
static void say(const char*s){ U n=0; while(s[n])n++; call(4,1,P(s),n); }
static int put(const char*path,char value) {
    int fd=call(5,P(path),0101|01000,0644);
    if(fd<0)return 0;
    int ok=call(4,fd,P(&value),1)==1; call(6,fd,0,0);return ok;
}
static int has(const char*path,char expected) {
    char c=0; int fd=call(5,P(path),0,0);
    if(fd<0)return 0;
    int ok=(call(3,fd,P(&c),1)==1 && c==expected);call(6,fd,0,0);return ok;
}
static void finish(int success) { say(success?"BVNSYMLINK PASS\n":"BVNSYMLINK FAIL\n");call(1,!success,0,0);for(;;){} }
static int check(const char *one,const char *two,const char *canonical) {
    if(!(put(one,'n') && put(two,'o')))return 0;
    if(call(38,P(one),P(two),0)!=0){say("rename failed\n");return 0;}
    if(!(has(two,'n') && has(canonical,'n') && !has(one,'n'))){say("reopen failed\n");return 0;}
    return 1;
}
void _start(void) {
    if(call(39,P("/tmp/actual"),0755,0)!=0)finish(0);
    if(call(83,P("/tmp/actual"),P("/tmp/alias"),0)!=0)finish(0);
    if(!check("/tmp/actual/a.tmp","/tmp/actual/a.txt","/tmp/alias/a.txt"))finish(0);
    if(!check("/tmp/alias/b.tmp","/tmp/alias/b.txt","/tmp/actual/b.txt"))finish(0);
    if(!check("/tmp/alias/作品.tmp","/tmp/actual/作品.txt","/tmp/alias/作品.txt"))finish(0);
    if(call(38,P("/tmp/actual/b.txt"),P("/tmp/alias/b.txt"),0)!=0 || !has("/tmp/actual/b.txt",'n'))finish(0);
    finish(1);
}
