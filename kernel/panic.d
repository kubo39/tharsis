module kernel.panic;

// panic、assert の失敗 (__assert)、backtrace。
// どこからでも使われるので、スレッドの操作 (kernel.sched) には依存させない。

import ldc.attributes : cold;
import ldc.intrinsics : llvm_frameaddress;
import ldc.llvmasm : __asm;

import kernel.print : printf;
import kernel.riscv : clearCsr, SSTATUS_SIE;
import kernel.thread : current;

nothrow:
@nogc:
@system:

@cold noreturn panic(string fmt, string file = __FILE__, size_t line = __LINE__, Args...)(Args args)
{
    // タイマ割り込みで他のスレッドに切り替わり、出力が混ざらないように止める
    clearCsr!"sstatus"(SSTATUS_SIE);
    printf!("PANIC: %s:%d: " ~ fmt ~ "\n")(file, line, args);
    backtrace();
    while (true)
        __asm("wfi", "");
}

pragma(inline, false)
void backtrace()
{
    // 今動いているスレッドのカーネルスタックの範囲
    const lo = cast(ulong) current.kstack;
    const hi = cast(ulong) current.stackTop();

    auto fp = cast(ulong) llvm_frameaddress(0);
    uint depth = 0;
    while (fp != 0
      && (fp & 7) == 0
      && fp > lo
      // 一番外側のフレーム (fp == 上端) の ra はスタックの外から来た値なので見ない。
      // ブートスタックでは entry.d が 0 にしているが、spawn したスレッドでは
      // swtch で飛び込んだ threadStart 自身のアドレスが残っている
      && fp < hi
      && depth < 16)
    {
        ulong ra = *cast(ulong*) (fp - 8);
        if (ra == 0)
            break;
        printf!"  #%d:%x\n"(depth, ra - 2);
        fp = *cast(ulong*) (fp - 16);
        depth++;
    }
}

// --checkaction=C で assert の失敗時に呼ばれる
extern (C) noreturn __assert(const(char)* msg, const(char)* file, int line)
{
    // タイマ割り込みで他のスレッドに切り替わり、出力が混ざらないように止める
    clearCsr!"sstatus"(SSTATUS_SIE);
    printf!"PANIC: %s:%d: %s\n"(file, line, msg);
    backtrace();
    while (true)
        __asm("wfi", "");
}
