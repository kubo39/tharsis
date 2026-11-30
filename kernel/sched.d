module kernel.sched;

// スレッドの生成と切り替え。データ定義は kernel.thread にある。

import ldc.attributes : naked;
import ldc.llvmasm : __asm;

import kernel.kalloc;
import kernel.klibc : memset;
import kernel.panic : panic;
import kernel.riscv;
import kernel.sections;
import kernel.thread;

nothrow:
@nogc:
@system:

__gshared uint nextId = 1;

pragma(inline, false)
extern (C) @naked void swtch(ref Context prev, ref Context next)
{
    __asm(`
        # 現在のレジスタを prev に保存
        sd ra,  8 * 0(a0)
        sd sp,  8 * 1(a0)
        sd s0,  8 * 2(a0)
        sd s1,  8 * 3(a0)
        sd s2,  8 * 4(a0)
        sd s3,  8 * 5(a0)
        sd s4,  8 * 6(a0)
        sd s5,  8 * 7(a0)
        sd s6,  8 * 8(a0)
        sd s7,  8 * 9(a0)
        sd s8,  8 * 10(a0)
        sd s9,  8 * 11(a0)
        sd s10, 8 * 12(a0)
        sd s11, 8 * 13(a0)

        # next のレジスタを復元
        ld ra,  8 * 0(a1)
        ld sp,  8 * 1(a1)
        ld s0,  8 * 2(a1)
        ld s1,  8 * 3(a1)
        ld s2,  8 * 4(a1)
        ld s3,  8 * 5(a1)
        ld s4,  8 * 6(a1)
        ld s5,  8 * 7(a1)
        ld s6,  8 * 8(a1)
        ld s7,  8 * 9(a1)
        ld s8,  8 * 10(a1)
        ld s9,  8 * 11(a1)
        ld s10, 8 * 12(a1)
        ld s11, 8 * 13(a1)
        ret
    `, "");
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
