# Frost

A language with first-class environments, immutable data and UCS-style pattern matching.

Frost is small; this page covers only what sets it apart. [SPEC.md](SPEC.md) is
the normative specification, and [examples/](examples) holds runnable programs.

## Quick start

```text
moon run cmd/main -- examples/tour.frost   # run one example
moon run cmd/examples                      # run all examples
moon run examples/ffi                      # run the host FFI example
moon run examples/tcp --target native      # run the real TcpStream FFI example (native)
moon run cmd/main --target native -- examples/http.frost  # minimal HTTP server (native)

moon run cmd/main -- -e "1 + 2 * 3"        # evaluate and print
moon run cmd/main                          # start the REPL

moon test                                  # run the test suite
```

## First-class environments

An environment — a set of names bound to values — is an ordinary value. Every
value is a payload plus an optional scope, so fields, methods and namespaces are
just names attached to a value, and any value can carry them. `$x` reads a
value, `&f` reads a callable name, and a bare `f` calls it (with no arguments
when no parentheses follow).

Code runs in a frame around a subject (`self`). A dot opens a frame on its
receiver, and a block answers its last expression or, when it ends in bindings,
its subject with those names added to its scope. `self = value` and `[i] = value`
switch the subject; a dot on `nil` is transparent; a normal lookup checks the
block, the subject's scope, then the builtins, then `nil`, while `^` reads the
caller's names explicitly.

```frost
$x = 1;
$p = { $x = 10; $xs = @{1, 2} };

$p.$xs.[0] += 5;

> @{{ $x = 2; $x }, $x, $p.$xs, $p.{ $x }};
// @{2, 1, @{6, 2}, 10}

$n = nil;
$n.$x = 1;

> $n.type; // env: attaching a name to nil gives an env
```

### Dynamic functions and callable values

A plain call is dynamic: it extends the caller's frame with the parameters.
Reading a function as a value (`&f`) instead wraps it into a callable value
carrying the current value and scope snapshot with `&call` bound, so passing a
function around captures the scope where it was read. A lambda
`{ $x -> body }` is sugar for the current value with `call($x) = body`, and
`$e.{ $x -> body }` closes over `$e`. Trailing blocks become lambda arguments,
and `$x, $y <- f(a); rest` means `f(a) { $x, $y -> rest }`. Tail calls run in
constant stack space.

```frost
$x = 2;
foo = $x;
show = { $x = 42; foo };

> show; // 42: a direct call sees the caller's $x

$x = "global";
who = $x;
bar(&f) = { $x = "local"; f };

> bar(&who); // global: &who captured the scope where it was read

$e = { $x = 10 };
&g = $e.{ $y -> $x + $y };

> g(5); // 15: the dot lambda closed over $e
```

### Protocols are scope bindings

Display, equality and order, arithmetic, calls and indexing dispatch through
names in a value's scope: `str`, `key`, `add`/`sub`/`mul`/`div`/`mod`, `neg`,
`call`, `get` and `set`. Defining one of them in a scope extends the value
without any class or trait system.

```frost
$p = {
  $x = 1;
  str = "p("($x)")";
  add($o) = $x + $o;
  key = $x;
};

> @{$p, $p + 1, $p == 1, $p < 2}; // @{p(1), 2, true, true}

$base = { step = "base" };
$child = $base.{ step = "child" };

> $child.step; // child
```

## Immutable data

Values are immutable and collections are persistent. Update syntax rebuilds the
value along a path without mutating the old one. In a binding list every
right-hand side and path index sees the frame the statement started in, while
writes apply left to right, so updates compose.

```frost
$xs = @{1, 2, 3};
$ys = $xs.{[0] = [2], [2] = [0]};

> @{$xs, $ys}; // @{@{1, 2, 3}, @{3, 2, 1}}
```

## UCS-style pattern matching conditionals

`if`, `is` and `and` are split points that nest freely. Conditions are joined by
`and`; an `expr is pattern` atom captures for later conditions and the branch.
`else` follows the closing brace of its own split, and a nested split without
`else` falls through to the next enclosing branch. `if? <branch>; rest` uses the
rest of the block as fallback, and `if! <condition> [else fallback]; rest` runs
`rest` on success with captures in scope.

Patterns include literals, `$x`/`!$x` captures, vector patterns with `..$rest`,
map patterns with a trailing `..`, always-partial env patterns
`{ expr = pattern, ... }` whose fields evaluate in a frame on the matched value,
or-patterns `p1 | p2` with `(p with $x = expr)` defaults, and `as`. Literal,
vector and map patterns are pure structural checks and never run hooks.

```frost
describe($n) = if {
  $n < 0 then "negative";
  $n == 0 then "zero"
} else "positive";

> @{describe(-1), describe(0), describe(1)};
// @{negative, zero, positive}

$point = { $x = 2; $y = 3 };

> if $point is { $x, $y = $n, $x + $y = 5 } then $n else 0; // 3
```

```frost
parity($n) = if {
  $n < 0 then "negative";
  $n % 2 is { 0 then "even"; _ then "odd" }
};

> @{parity(-1), parity(0), parity(3)}; // @{negative, even, odd}

sign($n) = {
  if! $n < 0 else "non-negative";
  "negative"
};

> @{sign(-1), sign(1)}; // @{negative, non-negative}
```

## Modules are values

A module path is an expression: `./math` evaluates to the module's value, often
an environment namespace from a module ending in bindings. An env pattern
destructures it. Modules are cached per interpreter and cycles are errors.

```frost
// next to this script, math.frost exports $pi and &add
$math = ./math;

> $math.add(2, 3);

if! ./math is { $pi, &add };
> add(4, 5);
```

## Standard library

Frost's standard library lives under `std/`, one MoonBit package per module.
Each module directory pairs a `host.mbt` MoonBit host file with its
`<module>.frost` Frost interface, so the module path and the MoonBit package
name agree:

```text
std/
  math/              package `amistozy/frost/std/math`
    host.mbt         MoonBit host functions and register_math
    math.frost       Frost module: extern declarations and constants
  tcp/               package `amistozy/frost/std/tcp` (native only)
    host.mbt         TcpStream / TcpListener host objects and register_tcp
    tcp.frost        Frost module: tcp.connect and tcp.listen declarations
  sys/socket/        package `amistozy/frost/std/sys/socket` (native only)
    socket.mbt       faithful sys/socket.h bindings: socket/bind/listen/accept/
                     connect/send/recv/shutdown/setsockopt/getsockopt/...
    stub.c           POSIX/Winsock translation of those calls
```

The CLI registers the standard library hosts when it creates an interpreter:
`register_math` on every target, and `register_tcp` on native targets. Module
paths are `./std/math` and `./std/tcp`; for example:

```text
moon run cmd/main -- -e '$m = ./std/math; @{$m.$pi, $m.sin(0.5), $m.exp(1)}'
```

`math` exports `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `sinh`, `cosh`,
`tanh`, `asinh`, `acosh`, `atanh`, `exp`, `expm1`, `ln`, `ln_1p`, `log2`,
`log10`, `cbrt`, `atan2`, `pow`, `hypot`, and the constants `$pi` and `$e`.

`tcp` is a native-only host library: import `amistozy/frost/std/tcp` and call
`register_tcp(interpreter)` before loading `tcp.frost` or writing an `extern`
declaration for `tcp.connect` / `tcp.listen`. `connect` answers a `TcpStream`
env object (`$address`, `&write($text)`, `&read_line`, `&close`, `&is_closed`);
`listen` answers a `TcpListener` env object (`$address`, `&accept`, `&close`,
`&is_closed`) whose `accept` answers a connected `TcpStream`. `examples/tcp` is
the echo demo and `examples/http.frost` is a minimal HTTP server built on
`listen`.

## Host FFI

The host can install native functions and values, build and inspect Frost
values, call Frost functions, and call Frost callbacks from native code. A
complete runnable program is in `examples/ffi/main.mbt` (`moon run examples/ffi`).

```moonbit nocheck
///|
fn host_add(call : @frost.NativeCall) -> @frost.Value raise @frost.FrostError {
  match (call.argument(0), call.argument(1)) {
    (Some(left), Some(right)) =>
      match (left.as_number(), right.as_number()) {
        (Some(a), Some(b)) => @frost.Value::from_number(a + b)
        _ => raise call.error("add expects two numbers")
      }
    _ => raise call.error("add expects two arguments")
  }
}

///|
fn run_host() -> Unit raise @frost.FrostError {
  let interpreter = @frost.Interpreter::new()
  interpreter.define_function("add", host_add)
  interpreter.define_value("answer", @frost.Value::from_number(41))
  println(interpreter.display(interpreter.eval("add($answer, 1)"))) // 42
  let sum = interpreter.call("add", [
    @frost.Value::from_number(1),
    @frost.Value::from_number(2),
  ])
  println(sum.as_number()) // Some(3)
}
```

- `define_function(name, fn)` binds `&name` and `define_value(name, value)` binds
  `$name` in the interpreter's global frame; `get_function`/`get_value` read
  them back, and `call`/`call_value` invoke Frost from the host.
- `define_foreign(symbol, fn)` registers a native function under a foreign
  symbol. Frost links it declaratively with `extern f($a, $b) = "symbol"`, which
  binds `&f` when the declaration is evaluated and checks the declared arity at
  each call, or reaches it dynamically with `&f = ffi("symbol")`. Foreign
  symbols are a separate namespace from `&` names, and a later registration under
  the same symbol replaces what later declarations and `ffi` lookups see.
- `define_foreign_pure(symbol, fn)` registers the same way but promises `fn`
  reads only its arguments and receiver: it must not call `NativeCall::invoke`
  or depend on the frame a dot form opens. Calls to `extern`-linked functions
  from a pure symbol take the same fast path as `Pure` builtins.
- A `NativeCall` carries `arguments()`, `argument(index)`, `receiver()`,
  `position()`, `error(message)` and `invoke(function, args)`.
- Value constructors are `Value::nil`, `from_bool`, `from_number`, `from_string`,
  `from_vector`, `from_map`, `from_env`, `with_fields`, `from_native` and
  `from_native_method`; accessors are `as_bool`, `as_number`, `as_string`,
  `as_vector`, `as_map`, `get_field` and `is_callable`.

### Async and TCP

MoonBit's socket package (`moonbitlang/core/async/socket`) is asynchronous, and
the async runtime is single-threaded and cooperative. A host `NativeFn` is a
synchronous function, and MoonBit forbids calling an `async fn` from it. The
hidden `@async.run_async_main` entry can drive one async session from
synchronous code, but returning from it destroys the event loop and the
`IoHandle`s registered on it, so a `TcpStream` connection cannot survive across
separate host FFI calls (a second session fails on the old handle). Each FFI
call would also pay for a fresh event loop. Supporting async host functions
needs either an async-aware evaluator/FFI (`async` native functions with await
propagating through evaluation) or a resident event loop in another thread;
MoonBit's single-threaded runtime does not currently expose the latter as a
user API.

`std/tcp` therefore provides a real synchronous `TcpStream` / `TcpListener` FFI
on native targets. Under it, `std/sys/socket` is a thin, faithful translation of
`<sys/socket.h>` (`socket`, `bind`, `listen`, `accept`, `connect`, `send`,
`recv`, `shutdown`, `close`, `setsockopt`, `getsockopt`, `getsockname`,
`getpeername`, plus address helpers) over POSIX sockets and Winsock, with the
same 0/-1 and last-error convention. `examples/tcp` runs it against a loopback
echo server in a plain OS thread. `examples/ffi` keeps the in-memory loopback
version so it stays target-independent.

## License

Apache License 2.0. See [LICENSE](LICENSE).
