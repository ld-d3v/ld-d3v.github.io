---
title: "Ngine2 - #1 - Architecture"
subtitle: The components of Ngine2, how they connect, and what each one solves
author: Loc Dao
date: 2026-12-31
category: articles
summary: An overview of Ngine2's architecture, inspired by the Quake 3 and Doom 3 engines from id Software. Which components exist, how they connect, and what each one is for.
---

Ngine2 is a small game engine core written in C++. Its design is inspired by
the Quake 3 and Doom 3 engines from id Software, whose public source code is a
good place to learn how a real engine is organized.

This post is an overview: which components exist, how they connect, and what
problem each one solves.

## Tech stack

- **Compiler:** tested on gcc, clang, and mingw. Support for msvc is limited.
- **C++ standard:** C++17.
- **zod-corelib:** C99 and C++11.
- **Build tools:** CMake, Meson, and Make. The same library builds with all
  three, and Make is the entry point that runs the others
  (`make meson-test`, `make cmake-test`).
- **Dependencies:** none, for now.

## The big picture

![Ngine2 components](../assets/ngine2-1/overview.png)

Each layer only talks to the layer directly below it. The engine is built on
`zod-corelib`, a C library I wrote to learn data structures and low-level
programming.

## The components

### Event queue

Everything from outside the engine arrives as an event: a line typed into the
console, a quit request from the operating system, or an event the app
creates. An event is exactly 64 bytes: a kind, a source, flags, and a payload
of up to 48 bytes. Larger data travels as a pointer with a function that
releases it.

This puts input, signals, and commands into one ordered stream, with no
allocation on the way.

The queue has a fixed number of slots, 256 by default. When it is full, a push
is refused. The producer must not retry the same pointer, because the queue
has already released it.

```cpp
struct Event {
    _4byte       kind;
    _4byte       source;
    _4byte       flags;
    _4byte       payload_size;
    EventPayload payload;  // fixed 48 bytes
};

static_assert(sizeof(Event) == 64);
static_assert(std::is_trivially_copyable_v<Event>);
```

### Event loop

On every pass the loop polls the event queue, advances the simulation in
fixed steps called ticks, and calls the app's `render`.

There are two versions, because a "fixed step" means different things in
different programs. Take a tick period of 10 ms and a loop that stalls from
20 ms to 60 ms:

```
real time   0    10   20   30   40   50   60   70 ms

Paced:           1    1              1    1      4 ticks, 30 ms behind
Accum:           1    1              4    1      7 ticks, caught up
```

`PacedEventLoop` runs one tick per pass and ignores real time, so the same
input gives the same run. It fits replays, servers, and tools.
`AccumEventLoop` measures real time and runs as many ticks as needed to catch
up. It also lets the renderer run faster than the simulation, for example a
60 Hz simulation on a 144 Hz screen. An app picks one when it is built.

Both have a cost. Paced does not catch up after a stall: the world stays
behind, and only the `late` counter shows it. Accum does catch up, but the
number of ticks per pass depends on frame timing, so it is the wrong choice
when every step must repeat exactly.

An app plugs into the loop with three functions:

```cpp
class Game : public EventLoopClient {
public:
    EventResult handle_event(const Event &e) override;  // one polled event
    void        update(u64 dt_ns) override;             // one tick
    void        render(f32 alpha) override;             // blend between two ticks
};
```

#### The time budget

Every pass has a budget: the time between two deadlines. All the work of the
game has to fit in it: the math, the simulation, and the rendering, plus
polling events. Whatever is left over, the loop waits. So the faster the code,
the more of the budget is free for other things. Two settings decide the size
of the budget:

```cpp
loop.tick_hz    = 144;  // simulation rate: one tick every 6.94 ms
loop.target_fps = 0;    // pass rate, 0 is uncapped (Accum only)
```

In the paced loop one pass is one tick, so the budget is `1 / tick_hz`. In the
accumulating loop the budget is `1 / target_fps`, and the simulation catches
up on the side.

For example, with `target_fps = 60` the budget is 1 / 60 = 16.67 ms. To run
smoothly at 60 fps, the math, the simulation, and the rendering together must
take less than 16.67 ms.

### Journal

In record mode, the journal writes every event the loop polls into a file. In
replay mode, it feeds that file back instead of live input. This makes a bug
reproducible: you replay the events that caused it.

```cpp
EventLoopConfig loop;
loop.journal = JournalMode::Record;  // or JournalMode::Replay
```

The journal demo runs a small counter that changes on every event. I record
one run, replay it, and compare a hash of the final state:

```
$ make run-journal ARGS="--record"
state: counter=5089480124699355937 events=99 notes=9 ticks=300 hash=b19ab537037ff986
$ make run-journal ARGS="--replay"
state: counter=5089480124699355937 events=99 notes=9 ticks=300 hash=b19ab537037ff986
```

The file is binary. A small Python tool decodes it. Each line is one event:

```
journal version 1
# game_time_ns idle kind source flags payload
0 33333332 0 USER+0 0 - hex 07
1 83333330 0 USER+1 0 - hex 03
2 133333328 0 USER+1 0 - hex 05
3 183333326 0 USER+1 0 - hex 04
```

`idle` counts the passes since the game time last changed. `USER+0` is the
event kind, as an offset from the first user kind.

A journal records only events, not time. If you replay at another `tick_hz`,
an event can land up to one tick off, but the order stays exact. A recording
also stops at 500 MB.

### Command buffer and command system

The command buffer is a queue of text lines that run in order. It can also
wait a number of frames between two lines. The command system holds the
registry of commands, parses each line, and runs the matching command.

A command is a class with one global object, and including its header
registers it. The library registers nothing itself, so an app only gets the
commands it includes.

A startup flag, a config file, and the console all go through the same text
commands. Here is a trimmed `log` command from the demo app:

```cpp
NGINE2_CMD(log, "write a log line", "log <debug|info|warn|error> <text>") {
    char text[LOG_TEXT_CAP];

    if (args.count() < 3 || args.rest(2, text, sizeof(text)) != zod::cmd::Result::Ok) {
        log_warn(DEMO_CATEGORY, "usage: %s", help());
        return CMD_BAD_LINE;
    }

    if (strcmp(args.at(1), "warn") == 0) {
        log_warn(DEMO_CATEGORY, "%s", text);
        return CMD_OK;
    }
    // debug, info and error work the same way

    return CMD_BAD_LINE;
}
```

A line runs only when all of it is valid. One wrong
argument logs the usage, returns an error code, and does nothing.

Because everything is a command, loading a config file is a command too.
`exec` reads a file of statements and runs each one. Here `config.cfg` sets a
cvar and prints a line:

```
$ cat config.cfg
demo_seed 42;
echo loaded from config;

$ make run-cli ARGS="--command exec config.cfg --command cvarinfo demo_seed"
[info] cmd (echo.cpp:12): loaded from config
[info] cvar (cvarinfo.cpp:43): demo_seed = 42 (modified)
```

### Cvar system

A cvar ("console variable") is a named setting, such as a tick rate or a
seed. It has a type, a default, an optional range, and flags. It lets you tune
behavior without recompiling, and it records where a value came from.

```cpp
static zod::cvar::Int demo_seed("demo_seed", 1, CVAR_ARCHIVE, 0, 1000000,
                                "seed of the demo job");
```

Flags decide who may change a cvar. Each flag lists the allowed sources, and a
cvar must pass the rule of every flag it has:

```cpp
inline constexpr CvarFlagRule CVAR_FLAG_RULES[] = {
    { CVAR_ROM, CVAR_SRC_CODE },  // only engine code
    { CVAR_READONLY, 0 },         // nobody, not even code
};
```

The cvar area has a fixed size of 16 KB, so the number of cvars has a limit.
An app can change it in its config header. Also, a cvar set in an `exec`'d
file wins over the same name given with `--cvar`, because the file's values
arrive one pass later.

### Log system

The log system collects messages from every component, echoes them to the
console, and writes them to a file. Later they will also go to a graphical
console. When a fixed-size container is full, the engine refuses the request
and logs why, instead of failing silently.

```cpp
log_warn("net", "connect to %s failed", host);
```

### App shell

The app shell starts the components in order, parses the command-line
arguments, runs startup commands, and shuts everything down. An app's `main()`
fills in a config struct and calls one function.

```cpp
int main(int argc, char **argv) {
    Game game;

    app::ShellConfig config;
    config.client = &game;

    return app::run_shell(config, argc, argv);
}
```

## In progress

The core works. These layers come next.

![Planned layers](../assets/ngine2-1/planned.png)

- **Input.** Keyboard, mouse, and other devices from multiple platforms,
  behind one interface.
- **Graphics.** A front end describes a frame as a list of instructions. A
  back end reads the list and renders it to the user. Only a back end touches
  a graphics API such as OpenGL.
- **Asset file system.** Loading game files through one interface.
- **Audio and animation.** Not started.

## Apps I want to build

These apps decide what the engine needs. I add a layer only when one of them
requires it.

- **zod-graphcal.** A console-based graphical calculator with college-level
  math and matrix calculation.
- **zod-memview.** A real-time memory tracker for any app that uses
  `zod-corelib`.
- **A 2D shooting game.**

## Next

The next post will probably be about how I manage memory, or about the event
queue in more detail.

## References

- [zod-memview](https://github.com/lukedaoo/zod-memview): a toy version of
  memview. It includes an amalgamated version of
  [zod-corelib](https://github.com/lukedaoo/zod-memview/tree/main/thirdparty/zod-corelib).
- [Quake III Arena](https://github.com/id-Software/Quake-III-Arena): source
  code from id Software.
- [Doom 3 BFG Edition](https://github.com/id-Software/DOOM-3-BFG): source
  code from id Software.
