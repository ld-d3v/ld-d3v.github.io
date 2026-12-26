---
title: "Ngine2 - #0 - How I write C++"
subtitle: Just a quick blog on how I use C++
author: Loc Dao
date: 2026-12-26
category: articles
summary: How I write C++ in my engine, what each habit costs, and a few tips.
---

I have used C++ for a while. I am not an expert. I just want to share how I
write it in Ngine2, and what each habit costs me.

Ngine2 is the new version of [zod-ngine](https://github.com/lukedaoo/zod-ngine),
my older engine. The new one replaces C99 with C++. It is a hobby project. I
work on it in my spare time.

## C with classes

I write C with classes. Simple over clever. If I need a loop, I write a loop.

The build uses `-fno-exceptions -fno-rtti`. Errors are values:

```cpp
enum class ParsedResult : u32 { Ok, CvarArity, EmptyGroup, NoMemory, TooMany, BadArgv };
```

Cost: more lines. Less standard library.

## Pointers

I am not afraid of raw pointers. I want two answers for each one:

- Who owns it? Who frees it?
- If I only borrow it, how long is it valid?

```cpp
// argv is kept as a pointer, not copied. it has to stay valid
// from start() to the last run_commands().
bool start(int argc, const char *const *argv);
```

Cost: the compiler does not check it. A broken promise is a dangling pointer.
ASAN is my net.

I use RAII for one thing only: cleanup on every exit path. `AppCore` shuts the
engine down in its destructor. That is all.

## Static initialization

A system is a class with static storage, hidden in one `.cpp`. The rest of the
engine sees an interface and a global pointer:

```cpp
// log_system.h
class LogSystem { /* interface */ };
extern LogSystem *log_system;

// log_system.cpp
class LogSystemLocal : public LogSystem { /* code */ };

LogSystemLocal log_system_local;
LogSystem     *log_system = &log_system_local;
```

`cmd_system` is the same.

No heap. No `new`. A test can swap the pointer.

Cost: it is global state. It only works because the engine is single threaded.

## Header over cpp

Small things go in the header: constants, inline functions, small classes. I
read one file and I see everything.

Cost: a header change rebuilds every includer. Compile time grows.

I still use a `.cpp` when the code is big, when it needs heavy includes, or
when I want to hide it. `LogSystemLocal` above is one.

## Cap everything

Every container and string has a maximum, even the dynamic ones. A string is a
buffer that counts its NUL. It gets cut, it never grows.

```cpp
#ifndef ZOD_NGINE2_ARGS_CAP_INIT
    #define ZOD_NGINE2_ARGS_CAP_INIT (16u)
#endif
```

I always know the memory layout and the worst case. The engine prints its own
budget: `memory 118984 / 164352 bytes`. A terminal app sits at about 4.5 MB.

Cost: I have to pick the numbers. A cap too small means a refused request. So
every cap is a define.

## Tweak with define

Those defines live in one header. The build forces it into every file with
`-include`. An app tunes the engine without editing it.

Cost: the library and the app must use the same tweak. If not, the class
layouts differ and it still compiles. In Ngine2 each demo builds its own copy
of the library. More variants to test.

## enum or enum class

`enum class` by default. Plain `enum` when I want bitwise operations:

```cpp
enum EngineFlag : u32 { ENGINE_FLAG_HELP = 1u << 0, ENGINE_FLAG_VERSION = 1u << 1 };
```

I use an enum instead of a `bool` parameter. `LogFile::None` reads better than
`false`.

## struct or class

`class` when I want inheritance. `struct` for the rest.

Tip: a struct with `operator()` is a small callable. No `std::function`.

```cpp
struct StderrCvarChanged {
    void operator()();
};
```

## The result: a small app

Here is how an app looks with these rules. The demo is a CLI tool. The UI part
of the engine is still in progress, so every screenshot here is a terminal.

An app has three files: `main.cpp`, `config.h` and `command.h`.

### Start

`main()` fills one config struct and calls one function. The engine does the
rest: arguments, cvars, log, commands.

![main.cpp of the cli demo](../assets/ngine2-0/demo-cli-main.png)

### Flags

An app declares its own flags in a table. The help text is part of the table.

![flags.h of the cli demo](../assets/ngine2-0/demo-cli-flags.png)

### Config

The tweak header holds the caps. This demo builds its own copy of the library
with it.

![config.h of the cli demo](../assets/ngine2-0/demo-cli-config.png)

### Commands

A command is a class and one global object. Including the header registers it.
There is no init list.

![echo command, header](../assets/ngine2-0/demo-command-header.png)

![echo command, body](../assets/ngine2-0/demo-command-body.png)

### Run it

![make cli and make run-cli](../assets/ngine2-0/start-make.png)

The help comes from the flag table:

![--help output](../assets/ngine2-0/cli-help.png)

A startup command, and a bad argument:

![--command echo](../assets/ngine2-0/result-cli-command.png)

![unknown flag](../assets/ngine2-0/result-cli-error.png)

The same engine as a stdin shell, with cvars and commands from the command
line:

![stdin shell](../assets/ngine2-0/result-stdin-shell.png)

And as an interactive terminal shell:

![tty shell](../assets/ngine2-0/tty-shell.png)

## Tips

- Say who owns it. Document every borrowed pointer.
- Cap everything. Make the cap a define.
- Return a result. Return early.
- `enum class` first. Plain `enum` only for flags.
- One thread until you can show you need more.
- Print your memory. A number you can see is easier to keep small.
- Every rule here has a cost. Keep it while it pays.
