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
/// A foreign function looked up from Frost with `ffi("multiply")`.
fn host_multiply(
  call : @frost.NativeCall,
) -> @frost.Value raise @frost.FrostError {
  match (call.argument(0), call.argument(1)) {
    (Some(left), Some(right)) =>
      match (left.as_number(), right.as_number()) {
        (Some(a), Some(b)) => @frost.Value::from_number(a * b)
        _ => raise call.error("multiply expects two numbers")
      }
    _ => raise call.error("multiply expects two arguments")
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
/// A small loopback `TcpStream` host object used by the example: it records the
/// peer address, echoes bytes written to it into its receive buffer, hands back
/// one line at a time, and tracks whether it was closed. (MoonBit's real
/// sockets are asynchronous while FFI callbacks are synchronous, so the example
/// keeps the stream in memory.)
struct TcpStream {
  address : String
  mut incoming : String
  mut closed : Bool
}

///|
fn TcpStream::new(address : String) -> TcpStream {
  { address, incoming: "", closed: false, }
}

///|
fn TcpStream::write(self : TcpStream, text : String) -> Unit {
  // The loopback peer echoes every byte back, like a TCP echo server.
  self.incoming = self.incoming + text
}

///|
fn TcpStream::read_line(self : TcpStream) -> String? {
  guard self.incoming.find("\n") is Some(index) else { return None }
  let line_end = self.incoming[:index]
  let line = match line_end.strip_suffix("\r") {
    Some(stripped) => stripped
    None => line_end
  }
  self.incoming = self.incoming[index + 1:].to_owned()
  Some(line.to_owned())
}

///|
fn TcpStream::close(self : TcpStream) -> Unit {
  self.closed = true
}

///|
/// Wrap a `TcpStream` as a Frost env object with `$address` and the native
/// methods `&write`, `&read_line`, `&close` and `&is_closed`.
fn make_tcp_stream(address : String) -> @frost.Value {
  let stream = TcpStream::new(address)
  @frost.Value::from_env([
    ("$address", @frost.Value::from_string(stream.address)),
  ]).with_fields([
    (
      "&write",
      @frost.Value::from_native_method("write", call => {
        guard !stream.closed else {
          raise call.error("tcp.write: stream is closed")
        }
        let text = match call.argument(0) {
          Some(value) =>
            match value.as_string() {
              Some(text) => text
              None => raise call.error("tcp.write expects a string")
            }
          None => raise call.error("tcp.write expects a string")
        }
        stream.write(text)
        @frost.Value::nil()
      }),
    ),
    (
      "&read_line",
      @frost.Value::from_native_method("read_line", call => {
        guard !stream.closed else {
          raise call.error("tcp.read_line: stream is closed")
        }
        guard call.argument(0) is None else {
          raise call.error("tcp.read_line takes no arguments")
        }
        match stream.read_line() {
          Some(line) => @frost.Value::from_string(line)
          None => @frost.Value::nil()
        }
      }),
    ),
    (
      "&close",
      @frost.Value::from_native_method("close", call => {
        guard call.argument(0) is None else {
          raise call.error("tcp.close takes no arguments")
        }
        stream.close()
        @frost.Value::nil()
      }),
    ),
    (
      "&is_closed",
      @frost.Value::from_native_method("is_closed", call => {
        guard call.argument(0) is None else {
          raise call.error("tcp.is_closed takes no arguments")
        }
        @frost.Value::from_bool(stream.closed)
      }),
    ),
  ])
}

///|
/// Foreign function `ffi("tcp.connect")`: open a loopback stream to `host:port`.
fn host_tcp_connect(
  call : @frost.NativeCall,
) -> @frost.Value raise @frost.FrostError {
  let address = match call.argument(0) {
    Some(value) =>
      match value.as_string() {
        Some(address) => address
        None => raise call.error("tcp.connect expects an address string")
      }
    None => raise call.error("tcp.connect expects an address string")
  }
  guard address.contains(":") &&
    !address.has_prefix(":") &&
    !address.has_suffix(":") else {
    raise call.error("tcp.connect expects host:port")
  }
  make_tcp_stream(address)
}

///|
/// Run the host FFI example: install native functions and values, let Frost
/// call them, then call Frost back from the host.
fn main {
  let interpreter = @frost.Interpreter::new()

  // Host to Frost: bind `&add`, `&host_map`, `$greeting` and `$origin`.
  interpreter.define_function("add", host_add)
  interpreter.define_function("host_map", host_map)
  interpreter.define_foreign_pure("multiply", host_multiply)
  interpreter.define_foreign("tcp.connect", host_tcp_connect)
  interpreter.define_value(
    "greeting",
    @frost.Value::from_string("hello from MoonBit"),
  )
  interpreter.define_value("origin", make_point(1.5, 2.5))

  let script =
    #|extern multiply($a, $b) = "multiply";
    #|extern tcp_connect($address) = "tcp.connect";
    #|> "greeting: "($greeting);
    #|> "add: "(add(20, 22));
    #|> "ffi: "(multiply(6, 7));
    #|> "point sum: "($origin.sum);
    #|> "host_map: "(host_map({ $x -> $x * 2 }, @{1, 2, 3}));
    #|$stream = tcp_connect("127.0.0.1:8080");
    #|> "tcp peer: "($stream.$address);
    #|$stream.write("hello tcp\n");
    #|> "tcp line: "($stream.read_line);
    #|> "tcp eof: "($stream.read_line);
    #|$stream.close;
    #|> "tcp closed: "($stream.is_closed);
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
