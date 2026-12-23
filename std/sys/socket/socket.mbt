// Faithful MoonBit bindings for the socket calls translated by `stub.c`.
//
// Every operation follows the POSIX convention: it answers 0 or a
// non-negative count on success and -1 on failure, while `last_error` keeps
// the operating-system error code and `error_message` its readable text.
// Socket addresses travel as raw `sockaddr` bytes; `resolve`, the `addr_*`
// helpers and the `*_int` socket-option helpers are thin conveniences around
// the corresponding system calls.

///|
extern "C" fn frost_sys_socket(
  domain : Int32,
  kind : Int32,
  protocol : Int32,
) -> Int64 = "frost_sys_socket"

///|
#borrow(addr)
extern "C" fn frost_sys_connect(handle : Int64, addr : Bytes) -> Int32 = "frost_sys_connect"

///|
#borrow(addr)
extern "C" fn frost_sys_bind(handle : Int64, addr : Bytes) -> Int32 = "frost_sys_bind"

///|
extern "C" fn frost_sys_listen(handle : Int64, backlog : Int32) -> Int32 = "frost_sys_listen"

///|
extern "C" fn frost_sys_accept(handle : Int64) -> Int64 = "frost_sys_accept"

///|
#borrow(data)
extern "C" fn frost_sys_send(
  handle : Int64,
  data : Bytes,
  flags : Int32,
) -> Int32 = "frost_sys_send"

///|
extern "C" fn frost_sys_recv(
  handle : Int64,
  max_len : Int32,
  flags : Int32,
) -> Bytes = "frost_sys_recv"

///|
extern "C" fn frost_sys_shutdown(handle : Int64, how : Int32) -> Int32 = "frost_sys_shutdown"

///|
extern "C" fn frost_sys_close(handle : Int64) -> Int32 = "frost_sys_close"

///|
#borrow(value)
extern "C" fn frost_sys_setsockopt(
  handle : Int64,
  level : Int32,
  optname : Int32,
  value : Bytes,
) -> Int32 = "frost_sys_setsockopt"

///|
extern "C" fn frost_sys_setsockopt_int(
  handle : Int64,
  level : Int32,
  optname : Int32,
  value : Int32,
) -> Int32 = "frost_sys_setsockopt_int"

///|
extern "C" fn frost_sys_getsockopt(
  handle : Int64,
  level : Int32,
  optname : Int32,
  max_len : Int32,
) -> Bytes = "frost_sys_getsockopt"

///|
extern "C" fn frost_sys_getsockopt_int(
  handle : Int64,
  level : Int32,
  optname : Int32,
) -> Int32 = "frost_sys_getsockopt_int"

///|
#borrow(host)
extern "C" fn frost_sys_resolve(
  host : Bytes,
  port : Int32,
  passive : Int32,
) -> Bytes = "frost_sys_resolve"

///|
extern "C" fn frost_sys_getsockname(handle : Int64) -> Bytes = "frost_sys_getsockname"

///|
extern "C" fn frost_sys_getpeername(handle : Int64) -> Bytes = "frost_sys_getpeername"

///|
#borrow(addr)
extern "C" fn frost_sys_addr_family(addr : Bytes) -> Int32 = "frost_sys_addr_family"

///|
#borrow(addr)
extern "C" fn frost_sys_addr_port(addr : Bytes) -> Int32 = "frost_sys_addr_port"

///|
#borrow(addr)
extern "C" fn frost_sys_addr_text(addr : Bytes) -> Bytes = "frost_sys_addr_text"

///|
extern "C" fn frost_sys_last_error() -> Int32 = "frost_sys_last_error"

///|
extern "C" fn frost_sys_error_message() -> Bytes = "frost_sys_error_message"

///|
extern "C" fn frost_sys_af_unspec() -> Int32 = "frost_sys_af_unspec"

///|
extern "C" fn frost_sys_af_inet() -> Int32 = "frost_sys_af_inet"

///|
extern "C" fn frost_sys_af_inet6() -> Int32 = "frost_sys_af_inet6"

///|
extern "C" fn frost_sys_sock_stream() -> Int32 = "frost_sys_sock_stream"

///|
extern "C" fn frost_sys_sock_dgram() -> Int32 = "frost_sys_sock_dgram"

///|
extern "C" fn frost_sys_ipproto_tcp() -> Int32 = "frost_sys_ipproto_tcp"

///|
extern "C" fn frost_sys_ipproto_udp() -> Int32 = "frost_sys_ipproto_udp"

///|
extern "C" fn frost_sys_sol_socket() -> Int32 = "frost_sys_sol_socket"

///|
extern "C" fn frost_sys_so_reuseaddr() -> Int32 = "frost_sys_so_reuseaddr"

///|
extern "C" fn frost_sys_so_keepalive() -> Int32 = "frost_sys_so_keepalive"

///|
extern "C" fn frost_sys_so_rcvbuf() -> Int32 = "frost_sys_so_rcvbuf"

///|
extern "C" fn frost_sys_so_sndbuf() -> Int32 = "frost_sys_so_sndbuf"

///|
extern "C" fn frost_sys_tcp_nodelay() -> Int32 = "frost_sys_tcp_nodelay"

///|
extern "C" fn frost_sys_shut_rd() -> Int32 = "frost_sys_shut_rd"

///|
extern "C" fn frost_sys_shut_wr() -> Int32 = "frost_sys_shut_wr"

///|
extern "C" fn frost_sys_shut_rdwr() -> Int32 = "frost_sys_shut_rdwr"

///|
extern "C" fn frost_sys_msg_peek() -> Int32 = "frost_sys_msg_peek"

///|
extern "C" fn frost_sys_msg_nosignal() -> Int32 = "frost_sys_msg_nosignal"

///|
/// Domain constants.
pub fn af_unspec() -> Int32 {
  frost_sys_af_unspec()
}

///|
pub fn af_inet() -> Int32 {
  frost_sys_af_inet()
}

///|
pub fn af_inet6() -> Int32 {
  frost_sys_af_inet6()
}

///|
pub fn sock_stream() -> Int32 {
  frost_sys_sock_stream()
}

///|
pub fn sock_dgram() -> Int32 {
  frost_sys_sock_dgram()
}

///|
pub fn ipproto_tcp() -> Int32 {
  frost_sys_ipproto_tcp()
}

///|
pub fn ipproto_udp() -> Int32 {
  frost_sys_ipproto_udp()
}

///|
pub fn sol_socket() -> Int32 {
  frost_sys_sol_socket()
}

///|
pub fn so_reuseaddr() -> Int32 {
  frost_sys_so_reuseaddr()
}

///|
pub fn so_keepalive() -> Int32 {
  frost_sys_so_keepalive()
}

///|
pub fn so_rcvbuf() -> Int32 {
  frost_sys_so_rcvbuf()
}

///|
pub fn so_sndbuf() -> Int32 {
  frost_sys_so_sndbuf()
}

///|
pub fn tcp_nodelay() -> Int32 {
  frost_sys_tcp_nodelay()
}

///|
pub fn shut_rd() -> Int32 {
  frost_sys_shut_rd()
}

///|
pub fn shut_wr() -> Int32 {
  frost_sys_shut_wr()
}

///|
pub fn shut_rdwr() -> Int32 {
  frost_sys_shut_rdwr()
}

///|
pub fn msg_peek() -> Int32 {
  frost_sys_msg_peek()
}

///|
pub fn msg_nosignal() -> Int32 {
  frost_sys_msg_nosignal()
}

///|
/// `socket(domain, kind, protocol)`: create a socket and answer its handle,
/// or -1 on error.
pub fn socket(domain : Int32, kind : Int32, protocol : Int32) -> Int64 {
  frost_sys_socket(domain, kind, protocol)
}

///|
/// `connect(fd, addr)`: connect `fd` to the raw `sockaddr` bytes.
pub fn connect(fd : Int64, addr : Bytes) -> Int32 {
  frost_sys_connect(fd, addr)
}

///|
/// `bind(fd, addr)`: bind `fd` to the raw `sockaddr` bytes.
pub fn bind(fd : Int64, addr : Bytes) -> Int32 {
  frost_sys_bind(fd, addr)
}

///|
/// `listen(fd, backlog)`: start listening on a bound socket.
pub fn listen(fd : Int64, backlog : Int32) -> Int32 {
  frost_sys_listen(fd, backlog)
}

///|
/// `accept(fd)`: wait for and answer a connected socket handle, or -1.
pub fn accept(fd : Int64) -> Int64 {
  frost_sys_accept(fd)
}

///|
/// `send(fd, data, flags)`: one send call; answers the count sent or -1.
pub fn send(fd : Int64, data : Bytes, flags : Int32) -> Int32 {
  frost_sys_send(fd, data, flags)
}

///|
/// `recv(fd, max_len, flags)`: one receive call; answers the bytes received
/// (empty at end of stream or on error; check `last_error` for the latter).
pub fn recv(fd : Int64, max_len : Int32, flags : Int32) -> Bytes {
  frost_sys_recv(fd, max_len, flags)
}

///|
/// `shutdown(fd, how)`: shut down one or both halves of the connection.
pub fn shutdown(fd : Int64, how : Int32) -> Int32 {
  frost_sys_shutdown(fd, how)
}

///|
/// `close(fd)`: close the socket handle.
pub fn close(fd : Int64) -> Int32 {
  frost_sys_close(fd)
}

///|
/// `setsockopt(fd, level, optname, value)`: set a socket option from raw
/// option bytes.
pub fn setsockopt(
  fd : Int64,
  level : Int32,
  optname : Int32,
  value : Bytes,
) -> Int32 {
  frost_sys_setsockopt(fd, level, optname, value)
}

///|
/// `setsockopt` for an `Int32` option value.
pub fn setsockopt_int(
  fd : Int64,
  level : Int32,
  optname : Int32,
  value : Int32,
) -> Int32 {
  frost_sys_setsockopt_int(fd, level, optname, value)
}

///|
/// `getsockopt(fd, level, optname, max_len)`: get a socket option as raw
/// option bytes, or empty on error.
pub fn getsockopt(
  fd : Int64,
  level : Int32,
  optname : Int32,
  max_len : Int32,
) -> Bytes {
  frost_sys_getsockopt(fd, level, optname, max_len)
}

///|
/// `getsockopt` for an `Int32` option value, or -1 on error.
pub fn getsockopt_int(fd : Int64, level : Int32, optname : Int32) -> Int32 {
  frost_sys_getsockopt_int(fd, level, optname)
}

///|
/// Resolve `host:port` to raw `sockaddr` bytes with `getaddrinfo`; `passive`
/// asks for an address suitable for `bind`. Answers empty bytes on error.
pub fn resolve(host : Bytes, port : Int32, passive : Bool) -> Bytes {
  frost_sys_resolve(host, port, if passive { 1 } else { 0 })
}

///|
/// `getsockname(fd)`: the local address as raw `sockaddr` bytes.
pub fn getsockname(fd : Int64) -> Bytes {
  frost_sys_getsockname(fd)
}

///|
/// `getpeername(fd)`: the peer address as raw `sockaddr` bytes.
pub fn getpeername(fd : Int64) -> Bytes {
  frost_sys_getpeername(fd)
}

///|
/// The address family of raw `sockaddr` bytes, or -1.
pub fn addr_family(addr : Bytes) -> Int32 {
  frost_sys_addr_family(addr)
}

///|
/// The port of raw `sockaddr` bytes, or -1.
pub fn addr_port(addr : Bytes) -> Int32 {
  frost_sys_addr_port(addr)
}

///|
/// Format raw `sockaddr` bytes as `host:port` (IPv6 in brackets), or empty on
/// error.
pub fn addr_text(addr : Bytes) -> Bytes {
  frost_sys_addr_text(addr)
}

///|
/// The last operating-system error code (0 after a successful operation).
pub fn last_error() -> Int32 {
  frost_sys_last_error()
}

///|
/// The readable text of the last operating-system error, or empty.
pub fn error_message() -> Bytes {
  frost_sys_error_message()
}
