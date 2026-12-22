///|
/// A host function installed as `&add`: Frost calls it as `add(1, 2)`.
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
/// A host function that calls a Frost callback for each element of a vector:
/// `host_map({ $x -> $x * 2 }, @{1, 2, 3})`.
fn host_map(call : @frost.NativeCall) -> @frost.Value raise @frost.FrostError {
  guard call.argument(0) is Some(function) && call.argument(1) is Some(vector) else {
    raise call.error("host_map expects a function and a vector")
  }
  guard vector.as_vector() is Some(items) else {
    raise call.error("host_map expects a vector")
  }
  let mapped : Array[@frost.Value] = []
  for item in items {
    mapped.push(call.invoke(function, [item]))
  }
  @frost.Value::from_vector(mapped)
}

///|
/// A host object: an env carrying `$x` and `$y`, plus a native method `&sum`
/// that dot-calling hands the object as its receiver.
fn make_point(x : Double, y : Double) -> @frost.Value {
  @frost.Value::from_env([
    ("$x", @frost.Value::from_number(x)),
    ("$y", @frost.Value::from_number(y)),
  ]).with_fields([
    (
      "&sum",
      @frost.Value::from_native_method("sum", call => {
        let receiver = call.receiver()
        match (receiver.get_field("$x"), receiver.get_field("$y")) {
          (Some(x), Some(y)) =>
            match (x.as_number(), y.as_number()) {
              (Some(a), Some(b)) => @frost.Value::from_number(a + b)
              _ => raise call.error("point.sum expects number fields")
            }
          _ => raise call.error("point.sum expects $x and $y")
        }
      }),
    ),
  ])
}

///|
/// Run the host FFI example: install native functions and values, let Frost
/// call them, then call Frost back from the host.
fn main {
  let interpreter = @frost.Interpreter::new()

  // Host to Frost: bind `&add`, `&host_map`, `$greeting` and `$origin`.
  interpreter.define_function("add", host_add)
  interpreter.define_function("host_map", host_map)
  interpreter.define_value(
    "greeting",
    @frost.Value::from_string("hello from MoonBit"),
  )
  interpreter.define_value("origin", make_point(1.5, 2.5))

  let script =
    #|> "greeting: "($greeting);
    #|> "add: "(add(20, 22));
    #|> "point sum: "($origin.sum);
    #|> "host_map: "(host_map({ $x -> $x * 2 }, @{1, 2, 3}));
    #|double($x) = $x * 2;
    #|double(21)
  let result = interpreter.eval(script) catch {
    error => {
      println("frost error: \{error.message()}")
      return
    }
  }
  let output = interpreter.take_output()
  if !output.is_empty() {
    println(output.trim_end().to_owned())
  }
  println("script result: \{interpreter.display(result)}")

  // Host reads a value Frost produced.
  if interpreter.get_value("greeting") is Some(greeting) {
    println("host read greeting: \{greeting.as_string().unwrap()}")
  }

  // Frost to host: call `&double` by name, or hold it as a callable value.
  let doubled = interpreter.call("double", [@frost.Value::from_number(10.0)])
  println("host call double(10): \{doubled.as_number().unwrap()}")
  if interpreter.get_function("double") is Some(double) {
    let tripled = interpreter.call_value(double, [
      @frost.Value::from_number(3.0),
    ])
    println("host call_value double(3): \{tripled.as_number().unwrap()}")
  }

  // Host-built containers convert back to native data.
  let table = @frost.Value::from_map([
    ("one", @frost.Value::from_number(1.0)),
    ("two", @frost.Value::from_number(2.0)),
  ])
  for pair in table.as_map().unwrap() {
    let (key, value) = pair
    println("map entry: \{key} = \{value.as_number().unwrap()}")
  }
}
