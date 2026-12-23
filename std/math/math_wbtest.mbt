// Whitebox tests for the host side of the math standard library.

///|
fn math_interp() -> @frost.Interpreter {
  let interpreter = @frost.Interpreter::new()
  register_math(interpreter)
  interpreter
}

///|
fn math_decls() -> String {
  "extern sin($x) = \"math.sin\"; extern cos($x) = \"math.cos\"; extern asin($x) = \"math.asin\"; extern atan2($y, $x) = \"math.atan2\"; extern exp($x) = \"math.exp\"; extern ln($x) = \"math.ln\"; extern pow($x, $y) = \"math.pow\"; extern hypot($x, $y) = \"math.hypot\""
}

///|
test "math host functions compute values" {
  let interpreter = math_interp()
  ignore(interpreter.eval(math_decls()))
  assert_eq(interpreter.eval("sin(0)").display(), "0")
  assert_true(
    (interpreter.eval("sin(0.5)").as_number().unwrap() - 0.479425538604203).abs() <
    1.0e-12,
  )
  assert_true(
    (interpreter.eval("cos(0.5)").as_number().unwrap() - 0.8775825618903728).abs() <
    1.0e-12,
  )
  assert_true(
    (interpreter.eval("exp(ln(2))").as_number().unwrap() - 2.0).abs() < 1.0e-12,
  )
  assert_true(
    (interpreter.eval("pow(2, 10)").as_number().unwrap() - 1024.0).abs() <
    1.0e-9,
  )
  assert_true(
    (interpreter.eval("hypot(3, 4)").as_number().unwrap() - 5.0).abs() < 1.0e-12,
  )
  assert_true(
    (interpreter.eval("atan2(1, 1)").as_number().unwrap() - 0.7853981633974483).abs() <
    1.0e-12,
  )
}

///|
fn math_runtime_error(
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
test "math host functions report type and arity errors" {
  let interpreter = math_interp()
  ignore(interpreter.eval("extern sin($x) = \"math.sin\";"))
  assert_eq(
    math_runtime_error(interpreter, "sin(\"a\")"),
    "math.sin expects a number",
  )
  assert_eq(
    math_runtime_error(interpreter, "sin(1, 2)"),
    "`sin` expects 1 argument(s), got 2",
  )
}
