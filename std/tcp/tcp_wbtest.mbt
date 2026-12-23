// Whitebox tests for the TCP standard library host side.

///|
test "parse_address splits host and port" {
  guard parse_address("127.0.0.1:8080") is Some((host, port)) else {
    fail("expected an address")
  }
  assert_eq(host, "127.0.0.1")
  assert_eq(port, 8080)
  guard parse_address("localhost:80") is Some((host, port)) else {
    fail("expected an address")
  }
  assert_eq(host, "localhost")
  assert_eq(port, 80)
  assert_true(parse_address("no-port") is None)
  assert_true(parse_address(":80") is None)
  assert_true(parse_address("host:") is None)
  assert_true(parse_address("host:0") is None)
  assert_true(parse_address("host:65536") is None)
  assert_true(parse_address("host:http") is None)
  guard parse_listen_address("127.0.0.1:0") is Some((host, port)) else {
    fail("expected a listen address")
  }
  assert_eq(host, "127.0.0.1")
  assert_eq(port, 0)
  assert_true(parse_listen_address("host:65536") is None)
}

///|
fn tcp_runtime_error(
  interpreter : @frost.Interpreter,
  source : String,
) -> String raise {
  let value = interpreter.eval(source) catch {
    @frost.RuntimeError(_, message) => return message
    error => fail("expected a runtime error, got \{error.message()}")
  }
  fail("expected a runtime error, got \{value.display()}")
}

///|
test "tcp.connect reports malformed addresses" {
  let interpreter = @frost.Interpreter::new()
  register_tcp(interpreter)
  ignore(interpreter.eval("extern tcp_connect($a) = \"tcp.connect\";"))
  assert_eq(
    tcp_runtime_error(interpreter, "tcp_connect(\"bad\")"),
    "tcp.connect expects host:port",
  )
  assert_eq(
    tcp_runtime_error(interpreter, "tcp_connect(1)"),
    "tcp.connect expects an address string",
  )
  ignore(interpreter.eval("extern tcp_listen($a) = \"tcp.listen\";"))
  assert_eq(
    tcp_runtime_error(interpreter, "tcp_listen(\"bad\")"),
    "tcp.listen expects host:port",
  )
}
