---
title: "Ngine2 - #0 - How I write C++"
subtitle: Just a quick blog on how I use C++
author: Loc Dao
date: 2026-12-26
category: articles
summary: How I write C++ in my engine, what each habit costs me, and where it already bit me.
---

C++ has a lot of features. I use maybe a third of them.

I am not an expert. I just want to share how I write it in Ngine2, and what
each habit costs me, because every habit here costs something. If a blog post
tells you a rule is free, it is lying to you.

Ngine2 is the new version of zod-ngine, my older engine. The new one replaces
C99 with C++. It is a hobby project, so it gets my spare time and nothing
else. The demos in this post are non-graphic console apps built on top of the
engine. The UI is still in progress, so no pretty pictures yet. Sorry.

## C with classes

Most of my C++ is C with classes on top. If I need a loop, I write a loop.
Revolutionary, I know.

The build uses `-fno-exceptions -fno-rtti`, so errors are just values:

```cpp
enum class ParsedResult : u32 { Ok, CvarArity, EmptyGroup, NoMemory, TooMany, BadArgv };
```

The upside is that I can read the code a year later and still know what the
machine is doing. The downside is more lines, and every caller has to check the
result. I also give up most of the standard library. That one hurts less than
you would think.

## Raw pointers

I am not afraid of raw pointers. I am afraid of a pointer where nobody knows
who frees it, or how long it stays valid. So I want two answers for every one:

- Who owns it, and who frees it?
- If I only borrow it, how long is it valid?

```cpp
// argv is kept as a pointer, not copied. it has to stay valid
// from start() to the last run_commands().
bool start(int argc, const char *const *argv);
```

The compiler checks none of this. If I break the promise, that is a dangling
pointer, and it is my problem. I run the tests under ASAN and hope.

I do use RAII, mostly for cleanup on every exit path. `AppCore` shuts the
engine down in its destructor, so I cannot forget on the error path.

## Static initialization

A system, like the log or the command system, is a class with static storage,
hidden in one `.cpp`. The rest of the engine only sees an interface and a
global pointer:

```cpp
// log_system.h
class LogSystem { /* interface */ };
extern LogSystem *log_system;

// log_system.cpp
class LogSystemLocal : public LogSystem { /* code */ };

LogSystemLocal log_system_local;
LogSystem     *log_system = &log_system_local;
```

`cmd_system` works the same way. There is no heap and no `new`. Nothing to free,
so nothing to leak.

Yes, it is global state. It only stays sane because the engine is single
threaded by design, and I keep it that way until something forces me not to.

## Small things in headers

I like to put small things in headers: constants, inline functions, small
classes. When it is all in one file I see the whole idea at once.

Some very powerful libraries take this to the extreme.
[miniaudio](https://github.com/mackron/miniaudio) is a whole audio library in
one header. You define `MINIAUDIO_IMPLEMENTATION` in one source file, include
the header, and compile it with your own code. There is no build system to wire
up. SQLite does the same with a `.c` file: the
[amalgamation](https://sqlite.org/amalgamation.html) puts the whole database in
one file, `sqlite3.c`, and SQLite says one translation unit also lets the
compiler optimize better, 5 to 10% faster in their measurements.

The price is compile time. Change a header and everything that includes it
rebuilds. So bigger code goes in a `.cpp`, and so does anything I want to hide,
like `LogSystemLocal` above. 

## Cap everything

Every container and every string has a maximum, even the ones that can grow. A
string is a buffer that counts its NUL, and it gets cut, it never grows:

```cpp
#ifndef ZOD_NGINE2_ARGS_CAP_INIT
    #define ZOD_NGINE2_ARGS_CAP_INIT (16u)
#endif
```

Because of this I always know the memory layout and the worst case. The engine
can even print its own budget, `memory 118984 / 164352 bytes`. The whole
terminal app is about 4.5 MB resident, but most of that is the binary and libc.
The part that is mine is a few hundred kB.

My first demo capped the command table at 32 entries. With every command included,
`eventqpush` did not fit, and the engine refused to register it. No crash. Just
a log line, `eventqpush refused: no room`, and a command that was not there.

The fix was one number in the demo's `config.h`, 32 to 48. The cap did its job:
it told me where the limit is, and it did not quietly grow. But you only find
out by hitting it. That is why every cap is a `#define` an app can change.

## Tweak with define

Those defines live in one header, and the build forces it into every file with
`-include`. An app tunes the engine without editing it.

Here is the catch. The library and the app must be built with the same tweak.
If they are not, class layouts can differ between files, and it still compiles.
I have not been bitten by this yet.
## enum or enum class

`enum class` by default. It keeps names out of the global scope and does not
turn into an `int` behind my back. I only use a plain `enum` when I want bit
operations, like flags:

```cpp
enum EngineFlag : u32 { ENGINE_FLAG_HELP = 1u << 0, ENGINE_FLAG_VERSION = 1u << 1 };
```

I also use an enum instead of a `bool` parameter. `LogFile::None` reads better
at the call site than `false`. Nobody has ever wondered what `LogFile::None`
means.

## struct or class

`struct` by default. I use `class` when I want inheritance, or when I want
private data that must stay consistent. `ParsedArgs` is a class for that
second reason.

One trick I like: a struct with `operator()` is a small callable, and you do not
need `std::function`:

```cpp
struct StderrCvarChanged {
    void operator()();
};
```

## What it looks like

Enough rules. Here is a small app with all of them. It is a CLI tool, and it is
three files: `main.cpp`, `config.h` and `command.h`.

`main()` fills one config struct and calls one function. The engine does the
rest: arguments, cvars, the log, commands.

![main.cpp of the cli demo](../assets/ngine2-0/demo-cli-main.png)

The app declares its own flags in a table. The help text lives in the same
table, so `--help` cannot drift from the real flags.

![flags.h of the cli demo](../assets/ngine2-0/demo-cli-flags.png)

The tweak header holds the caps. This is the file from the `eventqpush` story:

![config.h of the cli demo](../assets/ngine2-0/demo-cli-config.png)

A command is a class and one global object. Including the header registers it.
There is no init list to forget to update.

![echo command, header](../assets/ngine2-0/demo-command-header.png)

![echo command, body](../assets/ngine2-0/demo-command-body.png)

Building and running it:

![make cli and make run-cli](../assets/ngine2-0/start-make.png)

The help text comes from the flag table:

![--help output](../assets/ngine2-0/cli-help.png)

A startup command, and a bad argument. Bad arguments exit with 2, and a valid
run exits with 0:

![--command echo](../assets/ngine2-0/result-cli-command.png)

![unknown flag](../assets/ngine2-0/result-cli-error.png)

The same engine as a stdin shell, taking cvars and commands from the command
line:

![stdin shell](../assets/ngine2-0/result-stdin-shell.png)

And as an interactive terminal shell:

![tty shell](../assets/ngine2-0/tty-shell.png)

## Success, mostly

It works, and the habits mostly pay for themselves. Mostly.

It also has holes. There is no graphic UI yet. Windows is not built yet, only
POSIX. And the caps will bite me again, because I will forget one.

If you take one thing from this post, take this: pick a rule, write down what
it costs, and keep it only while it pays. Everything else is taste.

Next I will probably write about the event queue, and about keeping one code
base working on both Windows and POSIX. We will see which one I finish first.
