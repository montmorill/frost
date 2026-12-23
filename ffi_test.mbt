// Blackbox tests for the host FFI: building and inspecting values, installing
// host functions and values, calling back into Frost and calling Frost from the
// host.

///|
/// Evaluate `source` expecting a runtime error, and answer its message and
/// position.
fn ffi_runtime_error(
  interpreter : @frost.Interpreter,
  source : String,
) -> (String, @frost.Position) raise {
  let value = interpreter.eval(source) catch {
    @frost.RuntimeError(position, message) => return (message, position)
    @frost.SyntaxError(_, message) =>
      fail("expected a runtime error, got syntax: \{message}")
    @frost.IncompleteInput(message) =>
      fail("expected a runtime error, got incomplete: \{message}")
  }
  fail("expected a runtime error, got \{value.display()}")
}

///|
test "host values convert both ways" {
  assert_true(@frost.Value::nil().is_nil())
  assert_eq(@frost.Value::nil().as_bool(), None)
  assert_eq(@frost.Value::from_bool(true).as_bool(), Some(true))
  assert_eq(@frost.Value::from_bool(false).as_bool(), Some(false))
  assert_eq(@frost.Value::from_number(2.5).as_number(), Some(2.5))
  assert_eq(@frost.Value::from_number(2.5).display(), "2.5")
  assert_eq(@frost.Value::from_string("hi").as_string(), Some("hi"))
  assert_eq(@frost.Value::from_string("hi").display(), "hi")
  let vector = @frost.Value::from_vector([
    @frost.Value::from_number(1.0),
    @frost.Value::from_string("x"),
  ])
  assert_eq(vector.display(), "@{1, x}")
  assert_eq(vector.as_vector().unwrap().length(), 2)
  assert_true(@frost.Value::from_number(1.0).as_vector() is None)
  // A later entry for the same key wins, and the map is sorted by key.
  let map = @frost.Value::from_map([
    ("b", @frost.Value::from_number(2.0)),
    ("a", @frost.Value::from_number(1.0)),
    ("b", @frost.Value::from_number(3.0)),
  ])
  assert_eq(map.display(), "#{a: 1, b: 3}")
  let entries = map.as_map().unwrap()
  assert_eq(entries.length(), 2)
  assert_eq(entries[0].0, "a")
  assert_eq(entries[0].1.as_number(), Some(1.0))
  assert_eq(entries[1].1.as_number(), Some(3.0))
  assert_true(@frost.Value::from_string("x").as_map() is None)
}

///|
test "host values carry fields without changing their payload" {
  let tagged = @frost.Value::from_number(7.0).with_fields([
    ("$label", @frost.Value::from_string("seven")),
  ])
  assert_eq(tagged.type_name(), "number")
  assert_eq(tagged.display(), "7")
  assert_eq(tagged.get_field("$label").unwrap().as_string(), Some("seven"))
  assert_eq(
    tagged
    .with_fields([("$label", @frost.Value::from_string("other"))])
    .get_field("$label")
    .unwrap()
    .as_string(),
    Some("other"),
  )
  // `nil` cannot carry a scope, so fields on it build a pure env.
  let env = @frost.Value::nil().with_fields([
    ("$x", @frost.Value::from_number(1.0)),
  ])
  assert_eq(env.type_name(), "env")
  assert_eq(env.get_field("$x").unwrap().as_number(), Some(1.0))
  assert_true(@frost.Value::from_number(1.0).get_field("$x") is None)
}

///|
test "host functions run from Frost" {
  let interpreter = @frost.Interpreter::new()
  interpreter.define_function("add", call => {
    match (call.argument(0), call.argument(1)) {
      (Some(left), Some(right)) =>
        match (left.as_number(), right.as_number()) {
          (Some(a), Some(b)) => @frost.Value::from_number(a + b)
          _ => raise call.error("add expects numbers")
        }
      _ => raise call.error("add expects two arguments")
    }
  })
  interpreter.define_function("twice", call => {
    match call.argument(0) {
      Some(value) =>
        if value.as_number() is Some(number) {
          @frost.Value::from_number(number * 2.0)
        } else {
          raise call.error("twice expects a number")
        }
      None => raise call.error("twice expects a number")
    }
  })
  assert_eq(interpreter.eval("add(2, 3)").display(), "5")
  // Reading a host function as a value wraps it in a callable value.
  assert_eq(interpreter.eval("$f = &add; $f.call(4, 5)").display(), "9")
  // A host function works as a higher-order callback.
  assert_eq(interpreter.eval("@{1, 2, 3}.map(&twice)").display(), "@{2, 4, 6}")
  let (message, _) = ffi_runtime_error(interpreter, "add(\"a\", 1)")
  assert_eq(message, "add expects numbers")
  let (message, _) = ffi_runtime_error(interpreter, "add(1)")
  assert_eq(message, "add expects two arguments")
}

///|
test "host values are visible to Frost and reachable from the host" {
  let interpreter = @frost.Interpreter::new()
  interpreter.define_value("answer", @frost.Value::from_number(42.0))
  assert_eq(interpreter.eval("$answer + 1").display(), "43")
  assert_eq(interpreter.get_value("answer").unwrap().as_number(), Some(42.0))
  assert_true(interpreter.get_value("missing") is None)
  // A later definition replaces the earlier binding.
  interpreter.define_value("answer", @frost.Value::from_number(7.0))
  assert_eq(interpreter.eval("$answer").display(), "7")
  // A program may shadow a host value; the host can replace the program's
  // binding afterwards.
  ignore(interpreter.eval("$answer = 0"))
  assert_eq(interpreter.get_value("answer").unwrap().as_number(), Some(0.0))
  interpreter.define_value("answer", @frost.Value::from_number(9.0))
  assert_eq(interpreter.eval("$answer").display(), "9")
  ignore(
    interpreter.eval(
      "$e = { $x = 1 }; $xs = @{1, 2}; $s = \"hi\"; $m = #{\"a\": 1}",
    ),
  )
  assert_eq(interpreter.get_value("e").unwrap().type_name(), "env")
  assert_eq(
    interpreter.get_value("xs").unwrap().as_vector().unwrap().length(),
    2,
  )
  assert_eq(interpreter.get_value("s").unwrap().as_string(), Some("hi"))
  assert_eq(interpreter.get_value("m").unwrap().as_map().unwrap().length(), 1)
}

///|
test "host errors report at the call site" {
  let interpreter = @frost.Interpreter::new()
  interpreter.define_function("explode", call => raise call.error("boom"))
  let (message, position) = ffi_runtime_error(interpreter, "explode")
  assert_eq(message, "boom")
  assert_eq(position.line(), 1)
  assert_eq(position.column(), 1)
  // The same error propagates when the host function runs as a callback.
  let (message, _) = ffi_runtime_error(
    interpreter, "@{1}.map { $x -> explode }",
  )
  assert_eq(message, "boom")
}

///|
test "native functions invoke Frost callbacks" {
  let interpreter = @frost.Interpreter::new()
  interpreter.define_function("apply", call => {
    let arguments = call.arguments()
    guard arguments.length() == 2 else {
      raise call.error("apply expects two arguments")
    }
    call.invoke(arguments[0], [arguments[1]])
  })
  assert_eq(interpreter.eval("apply({ $x -> $x + 1 }, 41)").display(), "42")
  assert_eq(
    interpreter
    .eval("@{1, 2}.map { $x -> apply({ $y -> $y * 10 }, $x) }")
    .display(),
    "@{10, 20}",
  )
  // An error raised by the called-back Frost function propagates unchanged.
  let (message, _) = ffi_runtime_error(interpreter, "apply({ $x -> 1 / 0 }, 1)")
  assert_true(message.contains("division by zero"))
}

///|
test "host calls Frost functions and callables" {
  let interpreter = @frost.Interpreter::new()
  ignore(interpreter.eval("double($x) = $x * 2; $triple = { $x -> $x * 3 }"))
  let doubled = interpreter.call("double", [@frost.Value::from_number(21.0)])
  assert_eq(doubled.as_number(), Some(42.0))
  // get_function wraps a raw definition as a callable value.
  let double_fn = interpreter.get_function("double").unwrap()
  assert_true(double_fn.is_callable())
  assert_eq(
    interpreter
    .call_value(double_fn, [@frost.Value::from_number(5.0)])
    .as_number(),
    Some(10.0),
  )
  // get_value returns a lambda value the host can call.
  let triple = interpreter.get_value("triple").unwrap()
  assert_true(triple.is_callable())
  assert_eq(
    interpreter.call_value(triple, [@frost.Value::from_number(4.0)]).as_number(),
    Some(12.0),
  )
  assert_true(interpreter.get_function("missing") is None)
  // Builtins are reachable through the factory fallback.
  assert_true(interpreter.get_function("length") is Some(_))
}

///|
test "host builds native function values" {
  let increment = @frost.Value::from_native("increment", call => {
    match call.argument(0) {
      Some(value) =>
        if value.as_number() is Some(number) {
          @frost.Value::from_number(number + 1.0)
        } else {
          raise call.error("increment expects a number")
        }
      None => raise call.error("increment expects a number")
    }
  })
  assert_true(increment.is_callable())
  let interpreter = @frost.Interpreter::new()
  interpreter.define_value("increment", increment)
  assert_eq(interpreter.eval("@{1, 2}.map($increment)").display(), "@{2, 3}")
  ignore(interpreter.eval("apply($f, $x) = $f.call($x)"))
  let result = interpreter.call("apply", [
    increment,
    @frost.Value::from_number(41.0),
  ])
  assert_eq(result.as_number(), Some(42.0))
  assert_eq(
    interpreter
    .call_value(increment, [@frost.Value::from_number(1.0)])
    .as_number(),
    Some(2.0),
  )
  let (message, _) = ffi_runtime_error(interpreter, "$increment.call(\"x\")")
  assert_eq(message, "increment expects a number")
}

///|
test "host env methods receive their object" {
  let interpreter = @frost.Interpreter::new()
  let object = @frost.Value::from_env([("$x", @frost.Value::from_number(5.0))]).with_fields([
      (
        "&read_x",
        @frost.Value::from_native_method("read_x", call => {
          match call.receiver().get_field("$x") {
            Some(value) => value
            None => raise call.error("read_x expected an env with $x")
          }
        }),
      ),
    ],
  )
  interpreter.define_value("object", object)
  assert_eq(interpreter.eval("$object.read_x").display(), "5")
  assert_eq(interpreter.eval("$m = $object.&read_x; $m.call").display(), "5")
}

///|
test "Frost looks up foreign functions with ffi" {
  let interpreter = @frost.Interpreter::new()
  interpreter.define_foreign("math.add", call => {
    match (call.argument(0), call.argument(1)) {
      (Some(left), Some(right)) =>
        match (left.as_number(), right.as_number()) {
          (Some(a), Some(b)) => @frost.Value::from_number(a + b)
          _ => raise call.error("math.add expects numbers")
        }
      _ => raise call.error("math.add expects two arguments")
    }
  })
  assert_eq(
    interpreter.eval("&add = ffi(\"math.add\"); add(20, 22)").display(),
    "42",
  )
  assert_eq(interpreter.eval("ffi(\"math.add\").call(1, 2)").display(), "3")
  let (message, _) = ffi_runtime_error(interpreter, "ffi(\"missing\")")
  assert_eq(message, "unknown foreign function `missing`")
  let (message, _) = ffi_runtime_error(interpreter, "ffi(1)")
  assert_eq(message, "`ffi` expects a string, got number")
  let (message, _) = ffi_runtime_error(interpreter, "ffi")
  assert_eq(message, "`ffi` expects 1 argument(s), got 0")
  // A later registration replaces what later lookups answer.
  interpreter.define_foreign("answer", _ => @frost.Value::from_number(1.0))
  assert_eq(interpreter.eval("ffi(\"answer\").call").display(), "1")
  interpreter.define_foreign("answer", _ => @frost.Value::from_number(2.0))
  assert_eq(interpreter.eval("ffi(\"answer\").call").display(), "2")
}

///|
test "foreign functions invoke callbacks and report call positions" {
  let interpreter = @frost.Interpreter::new()
  interpreter.define_foreign("apply", call => {
    let arguments = call.arguments()
    guard arguments.length() == 2 else {
      raise call.error("apply expects two arguments")
    }
    call.invoke(arguments[0], [arguments[1]])
  })
  interpreter.define_foreign("explode", call => raise call.error("boom"))
  assert_eq(
    interpreter
    .eval("&apply = ffi(\"apply\"); apply({ $x -> $x * 2 }, 21)")
    .display(),
    "42",
  )
  assert_eq(
    interpreter
    .eval(
      "&apply = ffi(\"apply\"); @{1, 2}.map { $x -> apply({ $y -> $y + 10 }, $x) }",
    )
    .display(),
    "@{11, 12}",
  )
  ignore(interpreter.eval("&explode = ffi(\"explode\")"))
  let (message, position) = ffi_runtime_error(interpreter, "explode")
  assert_eq(message, "boom")
  assert_eq(position.line(), 1)
  assert_eq(position.column(), 1)
}

///|
test "extern declarations link host foreign functions" {
  let interpreter = @frost.Interpreter::new()
  interpreter.define_foreign("math.add", call => {
    match (call.argument(0), call.argument(1)) {
      (Some(left), Some(right)) =>
        match (left.as_number(), right.as_number()) {
          (Some(a), Some(b)) => @frost.Value::from_number(a + b)
          _ => raise call.error("math.add expects numbers")
        }
      _ => raise call.error("math.add expects two arguments")
    }
  })
  assert_eq(
    interpreter.eval("extern add($a, $b) = \"math.add\"; add(20, 22)").display(),
    "42",
  )
  // The declaration binds an ordinary `&add`, reachable as a callable value.
  assert_eq(interpreter.eval("&add.call(1, 2)").display(), "3")
  // A later host registration is what a later declaration sees.
  interpreter.define_foreign("answer", _ => @frost.Value::from_number(1.0))
  assert_eq(
    interpreter.eval("extern answer = \"answer\"; answer").display(),
    "1",
  )
  interpreter.define_foreign("answer", _ => @frost.Value::from_number(2.0))
  assert_eq(
    interpreter.eval("extern answer = \"answer\"; answer").display(),
    "2",
  )
  // An empty parameter list can also be written `()`.
  assert_eq(
    interpreter.eval("extern answer() = \"answer\"; answer").display(),
    "2",
  )
}

///|
test "extern declarations check arity and missing symbols" {
  let interpreter = @frost.Interpreter::new()
  interpreter.define_foreign("math.add", call => {
    match (call.argument(0), call.argument(1)) {
      (Some(left), Some(right)) =>
        match (left.as_number(), right.as_number()) {
          (Some(a), Some(b)) => @frost.Value::from_number(a + b)
          _ => raise call.error("math.add expects numbers")
        }
      _ => raise call.error("math.add expects two arguments")
    }
  })
  let (message, position) = ffi_runtime_error(
    interpreter, "extern add($a, $b) = \"math.add\"; add(1)",
  )
  assert_eq(message, "`add` expects 2 argument(s), got 1")
  assert_eq(position.line(), 1)
  assert_eq(position.column(), 34)
  let (message, _) = ffi_runtime_error(
    interpreter, "extern add($a, $b) = \"math.add\"; add(1, 2, 3)",
  )
  assert_eq(message, "`add` expects 2 argument(s), got 3")
  let (message, position) = ffi_runtime_error(
    interpreter, "extern nope($x) = \"missing\"",
  )
  assert_eq(message, "unknown foreign function `missing`")
  assert_eq(position.line(), 1)
  assert_eq(position.column(), 1)
  // A declaration inside a block is local to the block.
  interpreter.define_foreign("inc", call => {
    match call.argument(0) {
      Some(value) =>
        match value.as_number() {
          Some(number) => @frost.Value::from_number(number + 1.0)
          None => raise call.error("inc expects a number")
        }
      None => raise call.error("inc expects one argument")
    }
  })
  assert_eq(
    interpreter.eval("{ extern inc($x) = \"inc\"; inc(1) }").display(),
    "2",
  )
  let (message, _) = ffi_runtime_error(interpreter, "inc(1)")
  assert_eq(message, "cannot call a value of type nil")
}

///|
test "pure foreign functions link and convert like callback ones" {
  let interpreter = @frost.Interpreter::new()
  interpreter.define_foreign_pure("math.double", call => {
    match call.argument(0) {
      Some(value) =>
        match value.as_number() {
          Some(number) => @frost.Value::from_number(number * 2.0)
          None => raise call.error("math.double expects a number")
        }
      None => raise call.error("math.double expects a number")
    }
  })
  assert_eq(
    interpreter
    .eval("extern double($x) = \"math.double\"; double(21)")
    .display(),
    "42",
  )
  assert_eq(interpreter.eval("ffi(\"math.double\").call(21)").display(), "42")
  let (message, _) = ffi_runtime_error(
    interpreter, "extern double($x) = \"math.double\"; double(21, 1)",
  )
  assert_eq(message, "`double` expects 1 argument(s), got 2")
  // A later registration replaces the function and its shape.
  interpreter.define_foreign("math.double", call => {
    match call.argument(0) {
      Some(value) =>
        match value.as_number() {
          Some(number) => @frost.Value::from_number(number + 1.0)
          None => raise call.error("math.double expects a number")
        }
      None => raise call.error("math.double expects a number")
    }
  })
  assert_eq(
    interpreter
    .eval("extern double($x) = \"math.double\"; double(21)")
    .display(),
    "22",
  )
}
