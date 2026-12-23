// A runnable TcpStream host FFI example on native targets.
//
// The TcpStream host object and its blocking OS socket implementation live in
// `std/tcp`; this example only starts a loopback echo server and runs a Frost
// script against it.

///|
extern "C" fn frost_tcp_start_echo_server() -> Int32 = "frost_tcp_start_echo_server"

///|
/// Run the real `TcpStream` host FFI example against an in-process echo server.
fn main {
  let port = frost_tcp_start_echo_server()
  if port <= 0 {
    println("echo server failed")
    return
  }
  let interpreter = @frost.Interpreter::new()
  @std_tcp.register_tcp(interpreter)
  interpreter.define_value(
    "echo_addr",
    @frost.Value::from_string("127.0.0.1:\{port}"),
  )

  let script =
    #|extern tcp_connect($address) = "tcp.connect";
    #|$stream = tcp_connect($echo_addr);
    #|> "tcp peer: "($stream.$address);
    #|$stream.write("hello tcp\n");
    #|> "tcp line: "($stream.read_line);
    #|$stream.write("second line\n");
    #|> "tcp line: "($stream.read_line);
    #|$stream.close;
    #|> "tcp closed: "($stream.is_closed);
    #|"done"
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
}
