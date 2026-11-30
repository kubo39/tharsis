module kernel.thread;

import ldc.attributes : naked;
import ldc.llvmasm : __asm;

import kernel.kalloc;
import kernel.klibc : memset;
import kernel.print : panic;
import kernel.riscv;
import kernel.sections;

nothrow:
@nogc:
@system:

enum State
{
    unused, runnable, running
}

struct Context
{
    ulong ra;
    ulong sp;
    ulong s0;
    ulong s1;
    ulong s2;
    ulong s3;
    ulong s4;
    ulong s5;
    ulong s6;
    ulong s7;
    ulong s8;
    ulong s9;
    ulong s10;
    ulong s11;
}

pragma(inline, false)
extern (C) @naked void swtch(ref Context prev, ref Context next)
{
    __asm(`
        sd ra, 0(a0)
        sd sp, 8(a0)
        sd s0, 16(a0)
        sd s1, 24(a0)
        sd s2, 32(a0)
        sd s3, 40(a0)
        sd s4, 48(a0)
        sd s5, 56(a0)
        sd s6, 64(a0)
        sd s7, 72(a0)
        sd s8, 80(a0)
        sd s9, 88(a0)
        sd s10, 96(a0)
        sd s11, 104(a0)
        ld ra, 0(a1)
        ld sp, 8(a1)
        ld s0, 16(a1)
        ld s1, 24(a1)
        ld s2, 32(a1)
        ld s3, 40(a1)
        ld s4, 48(a1)
        ld s5, 56(a1)
        ld s6, 64(a1)
        ld s7, 72(a1)
        ld s8, 80(a1)
        ld s9, 88(a1)
        ld s10, 96(a1)
        ld s11, 104(a1)
        ret
    `, "");
}

__gshared Thread[10] threads;
__gshared Thread* current;
__gshared uint nextId = 1;

alias ThreadFn = void function(void*) nothrow @nogc;

struct Thread
{
nothrow:
@nogc:
@system:

    State state;
    Context context;
    ubyte* kstack;  // カーネルスタック
    uint id;
    ThreadFn fn;
    void* args;

    ubyte* stackTop() => kstack + PAGE_SIZE;
}

Thread* spawn(ThreadFn fn, void* args)
{
    foreach (ref thread; threads[1 .. $])
    {
        if (thread.state != State.unused)
            continue;
        void* page = pageAllocator.alloc();
        if (page is null)
            return null;
        memset(page, 0x0, PAGE_SIZE);
        thread.kstack = cast(ubyte*) page;
        thread.context = Context.init;
        thread.context.ra = cast(ulong) &threadStart;
        thread.context.sp = cast(ulong) thread.stackTop();
        thread.fn = fn;
        thread.args = args;
        thread.id = nextId++;
        thread.state = State.runnable;
        return &thread;
    }
    return null;
}

private void threadStart()
{
    setCsr!"sstatus"(SSTATUS_SIE);
    current.fn(current.args);
    panic!"thread returned"();
}

void yield()
{
    const sie = readClearCsr!"sstatus"(SSTATUS_SIE) & SSTATUS_SIE;

    const cur = current - threads.ptr;
    Thread* next = null;
    foreach (i; 1 .. threads.length)
    {
        Thread* t = &threads[(cur + i) % threads.length];
        if (t.state == State.runnable)
        {
            next = t;
            break;
        }
    }

    if (next !is null)
    {
        Thread* prev = current;
        if (prev.state == State.running)
            prev.state = State.runnable;
        next.state = State.running;
        current = next;
        swtch(prev.context, next.context);
    }

    if (sie)
        setCsr!"sstatus"(SSTATUS_SIE);
}

void init()
{
    current = &threads[0];
    current.state = State.running;
    // stackTop() は kstack + PAGE_SIZE なので、ブートスタックも 1 ページである必要がある (kernel.ld)
    assert(__stack_top.ptr - __stack_bottom.ptr == PAGE_SIZE);
    current.kstack = __stack_bottom.ptr;
}
