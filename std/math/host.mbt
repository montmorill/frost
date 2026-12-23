// Host-side implementation of the Frost math standard library. The Frost
// module in `math.frost` links each function through an `extern` declaration;
// the host registers every symbol as a pure foreign function because none of
// these functions call back into Frost or read a dot frame.

///|
/// Build a one-argument pure foreign function that coerces its argument to a
/// number, passes it to `op`, and wraps the answer as a Frost number.
fn unary_foreign(symbol : String, op : (Double) -> Double) -> @frost.NativeFn {
  call => {
    match call.argument(0) {
      Some(value) =>
        match value.as_number() {
          Some(number) => @frost.Value::from_number(op(number))
          None => raise call.error("\{symbol} expects a number")
        }
      None => raise call.error("\{symbol} expects a number")
    }
  }
}

///|
/// Build a two-argument pure foreign function, validating both arguments as
/// numbers and reporting the symbol in every error.
fn binary_foreign(
  symbol : String,
  op : (Double, Double) -> Double,
) -> @frost.NativeFn {
  call => {
    match (call.argument(0), call.argument(1)) {
      (Some(left), Some(right)) =>
        match (left.as_number(), right.as_number()) {
          (Some(a), Some(b)) => @frost.Value::from_number(op(a, b))
          _ => raise call.error("\{symbol} expects two numbers")
        }
      _ => raise call.error("\{symbol} expects two numbers")
    }
  }
}

///|
/// Register the math foreign symbols on `interpreter`. Every symbol is pure:
/// these functions only read their numeric arguments and never call back into
/// Frost, so direct and dot calls take the pure fast path.
pub fn register_math(interpreter : @frost.Interpreter) -> Unit {
  let unary : Array[(String, (Double) -> Double)] = [
    ("math.sin", x => @cmath.sin(x)),
    ("math.cos", x => @cmath.cos(x)),
    ("math.tan", x => @cmath.tan(x)),
    ("math.asin", x => @cmath.asin(x)),
    ("math.acos", x => @cmath.acos(x)),
    ("math.atan", x => @cmath.atan(x)),
    ("math.sinh", x => @cmath.sinh(x)),
    ("math.cosh", x => @cmath.cosh(x)),
    ("math.tanh", x => @cmath.tanh(x)),
    ("math.asinh", x => @cmath.asinh(x)),
    ("math.acosh", x => @cmath.acosh(x)),
    ("math.atanh", x => @cmath.atanh(x)),
    ("math.exp", x => @cmath.exp(x)),
    ("math.expm1", x => @cmath.expm1(x)),
    ("math.ln", x => @cmath.ln(x)),
    ("math.ln_1p", x => @cmath.ln_1p(x)),
    ("math.log2", x => @cmath.log2(x)),
    ("math.log10", x => @cmath.log10(x)),
    ("math.cbrt", x => @cmath.cbrt(x)),
  ]
  for entry in unary {
    let (symbol, op) = entry
    interpreter.define_foreign_pure(symbol, unary_foreign(symbol, op))
  }
  let binary : Array[(String, (Double, Double) -> Double)] = [
    ("math.atan2", (y, x) => @cmath.atan2(y, x)),
    ("math.pow", (x, y) => @cmath.pow(x, y)),
    ("math.hypot", (x, y) => @cmath.hypot(x, y)),
  ]
  for entry in binary {
    let (symbol, op) = entry
    interpreter.define_foreign_pure(symbol, binary_foreign(symbol, op))
  }
}
