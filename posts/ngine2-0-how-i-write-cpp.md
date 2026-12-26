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
each habit costs me. Every habit here costs something.

Ngine2 is the new version of zod-ngine, my older engine. It replaces C99 with
C++. It is a hobby project, built in my spare time. The demos here are
non-graphic console apps. The UI is still in progress.

## C with classes

Most of my C++ is C with classes. If I need a loop, I write a loop.

The build uses `-fno-exceptions -fno-rtti`, so errors are values:

```cpp
enum class ParsedResult : u32 { Ok, CvarArity, EmptyGroup, NoMemory, TooMany, BadArgv };
```

Upside: I can read it a year later and still know what the machine does.
Downside: more lines, every caller checks the result, and I give up most of
the standard library. That hurts less than you would think.

## Raw pointers

I am not afraid of raw pointers. I am afraid of a pointer where nobody knows
who frees it, or how long it is valid. I want two answers for each one:

- Who owns it, and who frees it?
- If I only borrow it, how long is it valid?

```cpp
// argv is kept as a pointer, not copied. it has to stay valid
// from start() to the last run_commands().
bool start(int argc, const char *const *argv);
```

The compiler checks none of this. Break the promise and you get a dangling
pointer. I run the tests under ASAN and hope.

I do use RAII, mostly for cleanup on every exit path. `AppCore` shuts the
engine down in its destructor, so the error path cannot forget.

## Static initialization

A system, like the log or the command system, is a static object hidden in one
`.cpp`. The rest of the engine sees an interface and a global pointer:

```cpp
// log_system.h
class LogSystem { /* interface */ };
extern LogSystem *log_system;

// log_system.cpp
class LogSystemLocal : public LogSystem { /* code */ };

LogSystemLocal log_system_local;
LogSystem     *log_system = &log_system_local;
```

`cmd_system` works the same way. No heap, no `new`, nothing to leak.

Yes, it is global state. It stays sane because the engine is single threaded
by design.

## Small things in headers

I put small things in headers: constants, inline functions, small classes. I
see the whole idea in one file.

Some powerful libraries go all the way.
[miniaudio](https://github.com/mackron/miniaudio) is a whole audio library in
one header: define `MINIAUDIO_IMPLEMENTATION` in one source file, include it,
compile it with your code. SQLite's
[amalgamation](https://sqlite.org/amalgamation.html) is the same idea in one C
file, `sqlite3.c`. SQLite measured 5 to 10% faster code from the single
translation unit.

The price is compile time. Change a header and everything that includes it
rebuilds. So bigger code, and anything I want to hide, goes in a `.cpp`, like
`LogSystemLocal` above.

## Cap everything

Every container and string has a maximum, even the ones that can grow. A
string is a buffer that counts its NUL. It gets cut, it never grows:

```cpp
#ifndef ZOD_NGINE2_ARGS_CAP_INIT
    #define ZOD_NGINE2_ARGS_CAP_INIT (16u)
#endif
```

So I always know the maximum memory. Every container has a cap, so the worst
case is a number I can add up. The engine prints it:
`memory 118984 / 164352 bytes`. The whole terminal app is about 4.5 MB
resident, mostly the binary and libc. The part that is mine is a few hundred
kB.

The price: someone picks the numbers. My first demo capped the command table
at 32. With every command included, `eventqpush` did not fit. No crash, just a
log line, `eventqpush refused: no room`, and a missing command.

The fix was one number in the demo's `config.h`, 32 to 48. The cap told me
where the limit is, and it did not quietly grow. You only find out by hitting
it, so every cap is a `#define` an app can change.

## Tweak with define

Those defines live in one header, forced into every file with `-include`. An
app tunes the engine without editing it.

The library and the app must use the same tweak. If not, class layouts can
differ between files, and it still compiles. I have not been bitten by this
yet.

## Defaults cost too

An idle terminal app, just waiting for a key, used about 12.8% of a core. The
default wait sleeps in whole milliseconds, then spins for the last fraction of
a millisecond to hit the deadline. Every tick. At 144 ticks a second, that is a
lot of spinning for nothing.

One value fixes it:

```cpp
EventLoopConfig loop;
loop.wait = EventLoopWait::SleepOnly;

app::ShellConfig config;
config.loop = &loop;
```

Idle CPU is now about 0.0%. The price: a wake-up may come a tick late. Fine
for a console, not for a game.

## enum or enum class

`enum class` by default. It scopes its names and does not turn into an `int`
behind my back. Plain `enum` only for bit operations, like flags:

```cpp
enum EngineFlag : u32 { ENGINE_FLAG_HELP = 1u << 0, ENGINE_FLAG_VERSION = 1u << 1 };
```

I use an enum instead of a `bool` parameter. `LogFile::None` reads better than
`false`.

## struct or class

`struct` by default. `class` for inheritance, or for private data that must
stay consistent (`ParsedArgs`).

A trick I like: a struct with `operator()` is a small callable. No
`std::function`:

```cpp
struct StderrCvarChanged {
    void operator()();
};
```

## What it looks like

Enough rules. Here is a small CLI app: `main.cpp`, `config.h`, `command.h`.

`main()` fills one config struct and calls one function. The engine does the
rest: arguments, cvars, log, commands.

![main.cpp of the cli demo](../assets/ngine2-0/demo-cli-main.png)

The app declares its flags in a table. The help text is in the same table, so
`--help` cannot drift.

![flags.h of the cli demo](../assets/ngine2-0/demo-cli-flags.png)

The tweak header holds the caps. This is the file from the `eventqpush` story:

![config.h of the cli demo](../assets/ngine2-0/demo-cli-config.png)

A command is a class and one global object. Including the header registers it.
No init list.

![echo command, header](../assets/ngine2-0/demo-command-header.png)

![echo command, body](../assets/ngine2-0/demo-command-body.png)

Building and running it:

![make cli and make run-cli](../assets/ngine2-0/start-make.png)

The help text comes from the flag table:

![--help output](../assets/ngine2-0/cli-help.png)

A startup command (exit 0), and a bad argument (exit 2):

![--command echo](../assets/ngine2-0/result-cli-command.png)

![unknown flag](../assets/ngine2-0/result-cli-error.png)

The same engine as a stdin shell:

![stdin shell](../assets/ngine2-0/result-stdin-shell.png)

And as an interactive terminal shell:

![tty shell](../assets/ngine2-0/tty-shell.png)

## Success, mostly

It works, and the habits mostly pay for themselves. Mostly.

Next I will probably write about the event queue, and about keeping one code
base working on both Windows and POSIX. We will see which one I finish first.
