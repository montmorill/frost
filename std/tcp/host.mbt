// Host-side implementation of the Frost TCP standard library module. It backs
// `TcpStream` and `TcpListener` with the native sys/socket FFI layer in
// `amistozy/frost/std/sys/socket`; see the async notes in the README for why
// MoonBit's async sockets cannot back synchronous host FFI callbacks.

///|

///|
/// The last socket error reported by the sys/socket layer, as Frost
/// diagnostics text.
fn socket_error_message() -> String {
  if @socket.last_error() != 0 {
    @utf8.decode_lossy(@socket.error_message())
  } else {
    "socket error"
  }
}

///|
/// Open a blocking TCP connection with the raw sys/socket calls: resolve the
/// address, create a stream socket, connect, and enable `TCP_NODELAY`.
fn tcp_connect(host : String, port : Int32) -> (Int64, String?) {
  let addr = @socket.resolve(@utf8.encode(host), port, false)
  if addr.length() == 0 {
    return (-1, Some(socket_error_message()))
  }
  let handle = @socket.socket(
    @socket.addr_family(addr),
    @socket.sock_stream(),
    @socket.ipproto_tcp(),
  )
  if handle < 0 {
    return (-1, Some(socket_error_message()))
  }
  if @socket.connect(handle, addr) != 0 {
    let message = socket_error_message()
    ignore(@socket.close(handle))
    return (-1, Some(message))
  }
  ignore(
    @socket.setsockopt_int(
      handle,
      @socket.ipproto_tcp(),
      @socket.tcp_nodelay(),
      1,
    ),
  )
  (handle, None)
}

///|
/// Bind and listen on a blocking TCP socket with the raw sys/socket calls:
/// resolve a passive address, create a stream socket, set `SO_REUSEADDR`, bind
/// and listen.
fn tcp_listen(host : String, port : Int32) -> (Int64, String?) {
  let addr = @socket.resolve(@utf8.encode(host), port, true)
  if addr.length() == 0 {
    return (-1, Some(socket_error_message()))
  }
  let handle = @socket.socket(
    @socket.addr_family(addr),
    @socket.sock_stream(),
    @socket.ipproto_tcp(),
  )
  if handle < 0 {
    return (-1, Some(socket_error_message()))
  }
  if @socket.setsockopt_int(
      handle,
      @socket.sol_socket(),
      @socket.so_reuseaddr(),
      1,
    ) !=
    0 {
    let message = socket_error_message()
    ignore(@socket.close(handle))
    return (-1, Some(message))
  }
  if @socket.bind(handle, addr) != 0 {
    let message = socket_error_message()
    ignore(@socket.close(handle))
    return (-1, Some(message))
  }
  if @socket.listen(handle, 16) != 0 {
    let message = socket_error_message()
    ignore(@socket.close(handle))
    return (-1, Some(message))
  }
  (handle, None)
}

///|
/// One connected TCP stream: the OS socket handle, the textual peer address,
/// receive buffer, EOF and closed state.
priv struct TcpStream {
  address : String
  handle : Int64
  mut incoming : String
  mut closed : Bool
  mut eof : Bool
}

///|
fn TcpStream::new(address : String, handle : Int64) -> TcpStream {
  { address, handle, incoming: "", closed: false, eof: false, }
}

///|
fn TcpStream::write(self : TcpStream, text : String) -> String? {
  let data = @utf8.encode(text)
  let flags = @socket.msg_nosignal()
  let mut sent = 0
  while sent < data.length() {
    let chunk = data.clamped_view(start=sent, end=data.length()).to_owned()
    let written = @socket.send(self.handle, chunk, flags)
    if written <= 0 {
      if @socket.last_error() != 0 {
        return Some(socket_error_message())
      }
      return Some("send returned no progress")
    }
    sent += written
  }
  None
}

///|
/// Read one line, filling `incoming` from the socket as needed. Answers `Some`
/// with the line without its line ending, or `None` at end of stream.
fn TcpStream::read_line(self : TcpStream) -> (String?, String?) {
  for ;; {
    match self.incoming.find("\n") {
      Some(index) => {
        let raw = self.incoming[:index]
        let line = match raw.strip_suffix("\r") {
          Some(stripped) => stripped.to_owned()
          None => raw.to_owned()
        }
        self.incoming = self.incoming[index + 1:].to_owned()
        return (Some(line), None)
      }
      None => {
        if self.eof {
          if self.incoming.is_empty() {
            return (None, None)
          }
          let line = self.incoming
          self.incoming = ""
          return (Some(line), None)
        }
        let chunk = @socket.recv(self.handle, 4096, 0)
        if @socket.last_error() != 0 {
          return (None, Some(socket_error_message()))
        }
        if chunk.length() == 0 {
          self.eof = true
        } else {
          self.incoming = self.incoming + @utf8.decode_lossy(chunk)
        }
      }
    }
  }
}

///|
fn TcpStream::close(self : TcpStream) -> Unit {
  if !self.closed {
    self.closed = true
    ignore(@socket.close(self.handle))
  }
}

///|
/// Split `host:port` at the last colon; answers the host and the port number.
/// Port zero is only accepted when `allow_zero` is set (for `listen`).
fn parse_address_parts(address : String, allow_zero : Bool) -> (String, Int32)? {
  let mut split = -1
  let mut index = address.length() - 1
  while index >= 0 {
    if address.get_char(index) is Some(':') {
      split = index
      break
    }
    index -= 1
  }
  if split <= 0 || split >= address.length() - 1 {
    return None
  }
  let host = address[:split]
  let port_text = address[split + 1:]
  let mut port = 0
  for i in 0..<port_text.length() {
    guard port_text.get_char(i) is Some(c) && c >= '0' && c <= '9' else {
      return None
    }
    port = port * 10 + (c.to_int() - '0'.to_int())
    if port > 65535 {
      return None
    }
  }
  if port == 0 && !allow_zero {
    return None
  }
  Some((host.to_owned(), port))
}

///|
/// Parse a `host:port` address for `connect`; port zero is rejected.
fn parse_address(address : String) -> (String, Int32)? {
  parse_address_parts(address, false)
}

///|
/// Parse a `host:port` address for `listen`; port zero asks the OS for a free
/// port.
fn parse_listen_address(address : String) -> (String, Int32)? {
  parse_address_parts(address, true)
}

///|
/// Wrap a `TcpStream` as a Frost env object with `$address` and the native
/// methods `&write`, `&read_line`, `&close` and `&is_closed`.
fn make_tcp_stream(stream : TcpStream) -> @frost.Value {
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
        match stream.write(text) {
          Some(message) => raise call.error("tcp.write: \{message}")
          None => @frost.Value::nil()
        }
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
        let (line, failure) = stream.read_line()
        match (line, failure) {
          (Some(line), _) => @frost.Value::from_string(line)
          (None, Some(message)) => raise call.error("tcp.read_line: \{message}")
          (None, None) => @frost.Value::nil()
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
/// Foreign function `tcp.connect`: open a blocking stream to `host:port`
/// through the OS socket API.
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
  guard parse_address(address) is Some((host, port)) else {
    raise call.error("tcp.connect expects host:port")
  }
  let (handle, failure) = tcp_connect(host, port)
  match failure {
    Some(message) => raise call.error("tcp.connect: \{message}")
    None => make_tcp_stream(TcpStream::new(address, handle))
  }
}

///|
/// One listening TCP socket: the OS listener handle, the bound textual address
/// and closed state.
priv struct TcpListener {
  address : String
  handle : Int64
  mut closed : Bool
}

///|
fn TcpListener::new(address : String, handle : Int64) -> TcpListener {
  { address, handle, closed: false, }
}

///|
fn TcpListener::close(self : TcpListener) -> Unit {
  if !self.closed {
    self.closed = true
    ignore(@socket.close(self.handle))
  }
}

///|
/// Wrap a `TcpListener` as a Frost env object with `$address` and the native
/// methods `&accept`, `&close` and `&is_closed`.
fn make_tcp_listener(listener : TcpListener) -> @frost.Value {
  @frost.Value::from_env([
    ("$address", @frost.Value::from_string(listener.address)),
  ]).with_fields([
    (
      "&accept",
      @frost.Value::from_native_method("accept", call => {
        guard !listener.closed else {
          raise call.error("tcp.accept: listener is closed")
        }
        guard call.argument(0) is None else {
          raise call.error("tcp.accept takes no arguments")
        }
        let handle = @socket.accept(listener.handle)
        if handle < 0 {
          raise call.error("tcp.accept: \{socket_error_message()}")
        }
        ignore(
          @socket.setsockopt_int(
            handle,
            @socket.ipproto_tcp(),
            @socket.tcp_nodelay(),
            1,
          ),
        )
        let peer_addr = @socket.getpeername(handle)
        if peer_addr.length() == 0 {
          let message = socket_error_message()
          ignore(@socket.close(handle))
          raise call.error("tcp.accept: \{message}")
        }
        let peer_text = @socket.addr_text(peer_addr)
        if peer_text.length() == 0 {
          let message = socket_error_message()
          ignore(@socket.close(handle))
          raise call.error("tcp.accept: \{message}")
        }
        make_tcp_stream(TcpStream::new(@utf8.decode_lossy(peer_text), handle))
      }),
    ),
    (
      "&close",
      @frost.Value::from_native_method("close", call => {
        guard call.argument(0) is None else {
          raise call.error("tcp.close takes no arguments")
        }
        listener.close()
        @frost.Value::nil()
      }),
    ),
    (
      "&is_closed",
      @frost.Value::from_native_method("is_closed", call => {
        guard call.argument(0) is None else {
          raise call.error("tcp.is_closed takes no arguments")
        }
        @frost.Value::from_bool(listener.closed)
      }),
    ),
  ])
}

///|
/// Foreign function `tcp.listen`: bind and listen on `host:port` through the
/// OS socket API. Port zero asks the OS for a free port; the listener answers
/// its actual `$address`.
fn host_tcp_listen(
  call : @frost.NativeCall,
) -> @frost.Value raise @frost.FrostError {
  let address = match call.argument(0) {
    Some(value) =>
      match value.as_string() {
        Some(address) => address
        None => raise call.error("tcp.listen expects an address string")
      }
    None => raise call.error("tcp.listen expects an address string")
  }
  guard parse_listen_address(address) is Some((host, port)) else {
    raise call.error("tcp.listen expects host:port")
  }
  let (handle, failure) = tcp_listen(host, port)
  match failure {
    Some(message) => raise call.error("tcp.listen: \{message}")
    None => {
      let actual_port = if port == 0 {
        let local_addr = @socket.getsockname(handle)
        if @socket.last_error() != 0 {
          let message = socket_error_message()
          ignore(@socket.close(handle))
          raise call.error("tcp.listen: \{message}")
        }
        @socket.addr_port(local_addr)
      } else {
        port
      }
      if actual_port < 0 {
        let message = socket_error_message()
        ignore(@socket.close(handle))
        raise call.error("tcp.listen: \{message}")
      }
      make_tcp_listener(TcpListener::new("\{host}:\{actual_port}", handle))
    }
  }
}

///|
/// Register the `tcp.connect` and `tcp.listen` foreign symbols on `interpreter`.
/// `tcp.connect` answers a `TcpStream` host object (`$address`, `&write`,
/// `&read_line`, `&close`, `&is_closed`); `tcp.listen` answers a `TcpListener`
/// host object (`$address`, `&accept`, `&close`, `&is_closed`) whose `accept`
/// answers a `TcpStream`.
pub fn register_tcp(interpreter : @frost.Interpreter) -> Unit {
  interpreter.define_foreign("tcp.connect", host_tcp_connect)
  interpreter.define_foreign("tcp.listen", host_tcp_listen)
}
