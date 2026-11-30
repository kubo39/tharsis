module kernel.thread;

import kernel.riscv : PAGE_SIZE;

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

__gshared Thread[10] threads;
__gshared Thread* current;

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
