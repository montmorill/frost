///|
/// A host (native) function: it receives one call record and answers a Frost
/// value. Raising a `FrostError` turns into a runtime error at the position the
/// call was written at; `NativeCall::error` builds one for that position.
pub type NativeFn = (NativeCall) -> Value raise FrostError

///|
/// One registered foreign symbol: the host function and whether it promises to
/// read only its arguments and receiver (`Pure`) or may call back into Frost
/// (`Callback`).
priv struct ForeignEntry {
  handler : NativeFn
  shape : BuiltinShape
}

///|
/// The interpreter's foreign symbol table: host functions keyed by the symbol a
/// Frost `extern` declaration or `ffi(symbol)` lookup names. Entries carry the
/// native function and its shape; a callable value is built when a lookup needs
/// one.
type ForeignTable = @sorted_map.SortedMap[String, ForeignEntry]

///|
/// The empty foreign table an interpreter starts with.
let empty_foreign_table : ForeignTable = @sorted_map.SortedMap::empty()

///|
/// One call into a host function: the interpreter running it, the caller's
/// frame, the receiver, the arguments and the position of the call.
struct NativeCall {
  call : BuiltinCall
}

///|
/// The arguments the call wrote, in order. The array is a copy, so the host
/// may keep or change it.
pub fn NativeCall::arguments(self : NativeCall) -> Array[Value] {
  let count = self.call.arguments.length()
  let values : Array[Value] = Array(capacity=count)
  for index in 0..<count {
    values.push(self.call.arguments.at(index))
  }
  values
}

///|
/// The `index`th argument, or `None` when the call wrote fewer.
pub fn NativeCall::argument(self : NativeCall, index : Int32) -> Value? {
  if index >= 0 && index < self.call.arguments.length() {
    Some(self.call.arguments.at(index))
  } else {
    None
  }
}

///|
/// The value the call is about: the receiver of a dot call, or the current
/// `self` subject of a direct call — the same value a builtin reads.
pub fn NativeCall::receiver(self : NativeCall) -> Value {
  receiver_of(self.call)
}

///|
/// Where the call was written, for diagnostics.
pub fn NativeCall::position(self : NativeCall) -> Position {
  self.call.pos
}

///|
/// A runtime error anchored at this call, for a host function to raise or
/// return.
pub fn NativeCall::error(self : NativeCall, message : String) -> FrostError {
  eval_error(self.call.pos, message)
}

///|
/// Call a Frost function from a host function: `function` is any callable value
/// the host received (a callback argument, a value read from the interpreter),
/// and the call runs in the caller's frame the way a callback builtin would call
/// it. Errors raised by Frost propagate out of the host function unchanged.
pub fn NativeCall::invoke(
  self : NativeCall,
  function : Value,
  arguments : Array[Value],
) -> Value raise FrostError {
  call_function(
    self.call.interp,
    self.call.caller,
    function,
    arguments.copy(),
    self.call.pos,
  )
}

///|
/// A Frost `bool` value.
pub fn Value::from_bool(value : Bool) -> Value {
  Value::boolean(value)
}

///|
/// A Frost `number` value.
pub fn Value::from_number(value : Double) -> Value {
  Value::number(value)
}

///|
/// A Frost `string` value.
pub fn Value::from_string(value : String) -> Value {
  Value::string(value)
}

///|
/// A Frost `vector` value holding `items` in order.
pub fn Value::from_vector(items : Array[Value]) -> Value {
  Value::vector(@vector.from_array(items))
}

///|
/// A Frost `map` value with string keys. Entries are sorted by key and a later
/// entry for a key replaces an earlier one, like a map literal.
pub fn Value::from_map(entries : Array[(String, Value)]) -> Value {
  Value::map(@sorted_map.from_iter(entries.iter()))
}

///|
/// A pure env value whose scope binds `entries`. A key is a slot name as Frost
/// writes it: `$x` for a value field and `&f` for a function field. Entries are
/// sorted by key and a later entry for a slot replaces an earlier one.
pub fn Value::from_env(entries : Array[(String, Value)]) -> Value {
  Value::env(@sorted_map.from_iter(entries.iter()))
}

///|
/// The same value with `fields` added to its scope overlay, the way a dot block
/// binds names on a value. Attaching fields to `nil` produces a pure env value,
/// because `nil` never carries a scope. A later entry for a slot the value
/// already has replaces it; the payload is unchanged.
pub fn Value::with_fields(
  self : Value,
  fields : Array[(String, Value)],
) -> Value {
  let overlay = @sorted_map.from_iter(fields.iter())
  let scope = match self.scope {
    Some(existing) => existing.merge(overlay)
    None => overlay
  }
  self.with_scope(scope)
}

///|
/// Read a slot from the value's own scope overlay. `name` is a slot name as
/// `from_env` takes it (`$x`, `&f`). Data payloads and literal values have no
/// overlay of their own, so they answer `None`.
pub fn Value::get_field(self : Value, name : String) -> Value? {
  match self.scope {
    Some(table) => table.get(name)
    None => None
  }
}

///|
/// A callable value that runs `function` when called. It carries `&call` in an
/// otherwise empty scope, so it is a data value the host can pass to Frost,
/// return from a native function, or store in a vector or map.
pub fn Value::from_native(name : String, function : NativeFn) -> Value {
  callable_from_entry(native_entry(name, function))
}

///|
/// The callable value wrapping a raw function entry: the entry under `&call`
/// in an otherwise empty scope.
fn callable_from_entry(entry : Value) -> Value {
  Value::env(empty_env_table.insert("&call", entry))
}

///|
/// A raw function entry for an `&name` slot of an env built with `from_env` or
/// `with_fields`. Unlike `from_native`, it is not a standalone data value: it
/// is meant to sit in a field, where reading it wraps it in a callable value and
/// dot-calling it hands the env to the host function as its receiver.
pub fn Value::from_native_method(name : String, function : NativeFn) -> Value {
  native_entry(name, function)
}

///|
/// Wrap a host function as the raw function entry stored in a slot, the way a
/// builtin is stored. It runs as a callback builtin, so it always receives the
/// caller's frame and may call back into Frost.
fn native_entry(name : String, function : NativeFn) -> Value {
  native_entry_with_shape(name, function, Callback)
}

///|
/// Wrap a host function with the given builtin shape. A `Pure` entry runs on the
/// fast paths that skip the call record and dot frame, so its function must not
/// call back into Frost or depend on the frame a dot form would open.
fn native_entry_with_shape(
  name : String,
  function : NativeFn,
  shape : BuiltinShape,
) -> Value {
  Value::function(
    Builtin(name, shape, call => {
      let native : NativeCall = { call, }
      function(native)
    }),
  )
}

///|
/// The host-visible name of a bool, or `None` when the value has another
/// payload.
pub fn Value::as_bool(self : Value) -> Bool? {
  match self.payload {
    PBool(value) => Some(value)
    _ => None
  }
}

///|
/// The host-visible number, or `None` when the value has another payload.
pub fn Value::as_number(self : Value) -> Double? {
  match self.payload {
    PNumber(value) => Some(value)
    _ => None
  }
}

///|
/// The host-visible string, or `None` when the value has another payload.
pub fn Value::as_string(self : Value) -> String? {
  match self.payload {
    PString(value) => Some(value)
    _ => None
  }
}

///|
/// The elements of a vector as a fresh array, or `None` when the value has
/// another payload.
pub fn Value::as_vector(self : Value) -> Array[Value]? {
  match self.payload {
    PVector(VectorValue(items)) => Some(items.to_array())
    _ => None
  }
}

///|
/// The entries of a map in sorted key order as a fresh array, or `None` when
/// the value has another payload.
pub fn Value::as_map(self : Value) -> Array[(String, Value)]? {
  match self.payload {
    PMap(MapValue(entries)) => Some(entries.to_array())
    _ => None
  }
}

///|
/// Whether the value can be called: a raw function entry, or any value whose
/// scope binds `&call`.
pub fn Value::is_callable(self : Value) -> Bool {
  is_callable(self)
}

///|
/// Look a slot up in the interpreter's own frame first, then in the shared
/// builtin table.
fn lookup_slot(interp : Interpreter, slot : String) -> Value? {
  if interp.global.lookup(slot) is Some(value) {
    Some(value)
  } else {
    interp.initial.get(slot)
  }
}

///|
/// The value a host read sees: a raw function entry is wrapped in a callable
/// value over the current frame, the way reading a name in Frost wraps it.
fn readable_value(env : Env, value : Value) -> Value {
  if value.is_function() {
    env.subject.with_call(env.snapshot(), value)
  } else {
    value
  }
}

///|
/// Look a foreign symbol up in the interpreter's foreign table, reporting a
/// missing symbol at `pos`. `extern` declarations and the `ffi` builtin both
/// resolve symbols through here so they agree on what is registered and on how
/// a miss is reported.
fn Interpreter::lookup_foreign(
  self : Interpreter,
  symbol : String,
  pos : Position,
) -> ForeignEntry raise FrostError {
  guard self.foreigns.get(symbol) is Some(entry) else {
    raise eval_error(pos, "unknown foreign function `\{symbol}`")
  }
  entry
}

///|
/// Resolve an `extern` declaration: look `symbol` up in the interpreter's
/// foreign table, failing at the declaration when it is missing, and wrap the
/// host function so a call with a different argument count fails at the call
/// site. The wrapped entry is a raw function entry the declaration binds under
/// `&name`, the way `define_function` binds one.
fn foreign_entry(
  interp : Interpreter,
  name : String,
  symbol : String,
  arity : Int32,
  pos : Position,
) -> Value raise FrostError {
  let entry = interp.lookup_foreign(symbol, pos)
  Value::function(
    Builtin(name, entry.shape, call => {
      let count = call.arguments.length()
      if count != arity {
        arity_error(name, arity, count, call.pos)
      }
      let native : NativeCall = { call, }
      (entry.handler)(native)
    }),
  )
}

///|
/// Register a host function under a foreign symbol. Foreign symbols are a
/// separate namespace from Frost's `&` names: Frost reaches them through
/// `extern` declarations or the `ffi` builtin. A later registration under the
/// same symbol replaces what later declarations and `ffi` lookups see.
///
/// The function runs as a callback builtin, so it may call back into Frost with
/// `NativeCall::invoke` and sees the frame a dot form opened.
pub fn Interpreter::define_foreign(
  self : Interpreter,
  symbol : String,
  function : NativeFn,
) -> Unit {
  self.foreigns = self.foreigns.insert(symbol, {
    handler: function,
    shape: Callback,
  })
}

///|
/// Like `define_foreign`, but registers `function` as a pure foreign function:
/// it promises to read only its arguments and receiver, without calling
/// `NativeCall::invoke` or depending on the frame a dot form would open. Direct
/// and dot calls linked with an `extern` declaration then take the same fast
/// path as `Pure` builtins, skipping the call record and dot frame. A later
/// registration under the same symbol replaces the earlier one and its shape.
pub fn Interpreter::define_foreign_pure(
  self : Interpreter,
  symbol : String,
  function : NativeFn,
) -> Unit {
  self.foreigns = self.foreigns.insert(symbol, {
    handler: function,
    shape: Pure,
  })
}

///|
/// Bind a host function to `&name` in the interpreter's global frame. Frost
/// calls it as `name(...)`, reads it as `&name`, and a later call replaces the
/// binding; host functions are ordinary top-level functions, not builtins, so a
/// program can shadow them the same way.
pub fn Interpreter::define_function(
  self : Interpreter,
  name : String,
  function : NativeFn,
) -> Unit {
  self.global = self.global.bind("&\{name}", native_entry(name, function))
}

///|
/// Bind a host value to `$name` in the interpreter's global frame, for Frost to
/// read as `$name`. A later call replaces the binding.
pub fn Interpreter::define_value(
  self : Interpreter,
  name : String,
  value : Value,
) -> Unit {
  self.global = self.global.bind("$\{name}", value)
}

///|
/// The value currently bound to `$name`, after any evaluations the interpreter
/// ran, or `None` when no frame or builtin holds that slot. A raw function
/// entry is wrapped as a callable value.
pub fn Interpreter::get_value(self : Interpreter, name : String) -> Value? {
  match lookup_slot(self, "$\{name}") {
    Some(value) => Some(readable_value(self.global, value))
    None => None
  }
}

///|
/// The callable currently bound to `&name` (a Frost definition, a host
/// function or a builtin), wrapped as a value, or `None` when no slot holds
/// that name.
pub fn Interpreter::get_function(self : Interpreter, name : String) -> Value? {
  match lookup_slot(self, "&\{name}") {
    Some(value) => Some(readable_value(self.global, value))
    None => None
  }
}

///|
/// Call the callable bound to `&name` from the host. Arguments are positional;
/// the call runs in the interpreter's global frame, and an error raised by the
/// call propagates unchanged (a host-initiated call has no source position, so
/// positions the call reports point at line 1, column 1).
pub fn Interpreter::call(
  self : Interpreter,
  name : String,
  arguments : Array[Value],
) -> Value raise FrostError {
  let value = lookup_slot(self, "&\{name}").unwrap_or(Value::nil())
  call_function(self, self.global, value, arguments.copy(), Position::new(1, 1))
}

///|
/// Call a callable value from the host — for example a Frost function a native
/// function received, or a value returned by `get_value`. Arguments are
/// positional; errors raised by the call propagate unchanged.
pub fn Interpreter::call_value(
  self : Interpreter,
  function : Value,
  arguments : Array[Value],
) -> Value raise FrostError {
  call_function(
    self,
    self.global,
    function,
    arguments.copy(),
    Position::new(1, 1),
  )
}
