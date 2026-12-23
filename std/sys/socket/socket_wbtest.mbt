// Whitebox tests for the faithful sys/socket bindings.

///|
test "socket create and close" {
  let fd = socket(af_inet(), sock_stream(), ipproto_tcp())
  assert_true(fd >= 0)
  assert_eq(last_error(), 0)
  assert_eq(close(fd), 0)
}

///|
test "invalid socket reports the last error" {
  let fd = socket(-1, sock_stream(), 0)
  assert_true(fd < 0)
  assert_true(last_error() != 0)
  assert_true(error_message().length() > 0)
}

///|
test "resolve formats and parses a sockaddr" {
  let addr = resolve(b"127.0.0.1", 8080, false)
  assert_true(addr.length() > 0)
  assert_eq(addr_family(addr), af_inet())
  assert_eq(addr_port(addr), 8080)
  let text = addr_text(addr)
  assert_true(text.length() > 0)
  assert_eq(last_error(), 0)
}

///|
test "socket options round-trip" {
  let fd = socket(af_inet(), sock_stream(), ipproto_tcp())
  assert_true(fd >= 0)
  assert_eq(setsockopt_int(fd, sol_socket(), so_reuseaddr(), 1), 0)
  assert_eq(getsockopt_int(fd, sol_socket(), so_reuseaddr()), 1)
  let raw = getsockopt(fd, sol_socket(), so_reuseaddr(), 4)
  assert_true(raw.length() >= 4)
  assert_eq(last_error(), 0)
  assert_eq(close(fd), 0)
}
