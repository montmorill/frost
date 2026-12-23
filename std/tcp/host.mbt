// Host-side implementation of the Frost TCP standard library module. It backs
// `TcpStream` objects with blocking OS sockets through a native C stub; see
// `stub.c` and the async notes in the README for why MoonBit's async sockets
// cannot back synchronous host FFI callbacks.

///|
#borrow(host)
extern "C" fn frost_tcp_connect(host : Bytes, port : Int32) -> Int64 = "frost_tcp_connect"

///|
#borrow(data)
extern "C" fn frost_tcp_send(handle : Int64, data : Bytes) -> Int32 = "frost_tcp_send"

///|
extern "C" fn frost_tcp_recv(handle : Int64, max_len : Int32) -> Bytes = "frost_tcp_recv"

///|
extern "C" fn frost_tcp_close(handle : Int64) -> Unit = "frost_tcp_close"

///|
extern "C" fn frost_tcp_has_error() -> Int32 = "frost_tcp_has_error"

///|
extern "C" fn frost_tcp_last_error() -> Bytes = "frost_tcp_last_error"

///|
/// The last socket error reported by the stub, as Frost diagnostics text.
fn socket_error_message() -> String {
  if frost_tcp_has_error() != 0 {
    @utf8.decode_lossy(frost_tcp_last_error())
  } else {
    "socket error"
  }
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
  if frost_tcp_send(self.handle, data) < 0 {
    return Some(socket_error_message())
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
        let chunk = frost_tcp_recv(self.handle, 4096)
        if frost_tcp_has_error() != 0 {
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
    frost_tcp_close(self.handle)
  }
}

///|
/// Split `host:port` at the last colon; answers the host and the port number.
fn parse_address(address : String) -> (String, Int32)? {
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
  if port == 0 {
    return None
  }
  Some((host.to_owned(), port))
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
  let handle = frost_tcp_connect(@utf8.encode(host), port)
  if handle < 0 {
    raise call.error("tcp.connect: \{socket_error_message()}")
  }
  make_tcp_stream(TcpStream::new(address, handle))
}

///|
/// Register the `tcp.connect` foreign symbol on `interpreter`. The connection
/// answers a `TcpStream` host object with `$address` and the native methods
/// `&write`, `&read_line`, `&close` and `&is_closed`.
pub fn register_tcp(interpreter : @frost.Interpreter) -> Unit {
  interpreter.define_foreign("tcp.connect", host_tcp_connect)
}
