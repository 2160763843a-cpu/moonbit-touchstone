// Whitebox tests for internal helpers: matrix inversion, tokenization,
// number parsing and angle wrapping.

///|
test "matrix_inverse known values" {
  let inverse = match
    matrix_inverse([
      [c_wb(2.0, 0.0), c_wb(0.0, 0.0)],
      [c_wb(0.0, 0.0), c_wb(4.0, 0.0)],
    ]) {
    Ok(m) => m
    Err(message) => fail(message)
  }
  assert_true(inverse[0][0].is_close(c_wb(0.5, 0.0), tolerance=1.0e-12))
  assert_true(inverse[1][1].is_close(c_wb(0.25, 0.0), tolerance=1.0e-12))
  // [[1, 2], [3, 4]]^-1 = [[-2, 1], [1.5, -0.5]]
  let inverse2 = match
    matrix_inverse([
      [c_wb(1.0, 0.0), c_wb(2.0, 0.0)],
      [c_wb(3.0, 0.0), c_wb(4.0, 0.0)],
    ]) {
    Ok(m) => m
    Err(message) => fail(message)
  }
  assert_true(inverse2[0][0].is_close(c_wb(-2.0, 0.0), tolerance=1.0e-12))
  assert_true(inverse2[0][1].is_close(c_wb(1.0, 0.0), tolerance=1.0e-12))
  assert_true(inverse2[1][0].is_close(c_wb(1.5, 0.0), tolerance=1.0e-12))
  assert_true(inverse2[1][1].is_close(c_wb(-0.5, 0.0), tolerance=1.0e-12))
}

///|
test "matrix_inverse singular" {
  match
    matrix_inverse([
      [c_wb(1.0, 0.0), c_wb(1.0, 0.0)],
      [c_wb(1.0, 0.0), c_wb(1.0, 0.0)],
    ]) {
    Ok(_) => fail("expected singular error")
    Err(_) => ()
  }
}

///|
test "split_whitespace handles tabs and runs of spaces" {
  assert_eq(split_whitespace("  a\t b   c "), ["a", "b", "c"])
  assert_eq(split_whitespace(""), [])
  assert_eq(split_whitespace("single"), ["single"])
}

///|
test "parse_number accepts D exponents, rejects junk" {
  assert_eq(parse_number("1.5"), Some(1.5))
  assert_eq(parse_number("-2.5e-3"), Some(-0.0025))
  assert_eq(parse_number("1.0D+09"), Some(1.0e9))
  assert_eq(parse_number("abc"), None)
  assert_eq(parse_number("1.0x"), None)
}

///|
test "pair_to_complex formats" {
  assert_true(pair_to_complex(0.3, -0.4, RI).is_close(c_wb(0.3, -0.4)))
  assert_true(
    pair_to_complex(1.0, 90.0, MA).is_close(c_wb(0.0, 1.0), tolerance=1.0e-12),
  )
  // 0 dB at 180 degrees is -1.
  assert_true(
    pair_to_complex(0.0, 180.0, DB).is_close(c_wb(-1.0, 0.0), tolerance=1.0e-12),
  )
}

///|
test "wrap_angle" {
  let pi = 3.141592653589793
  assert_true((wrap_angle(0.5) - 0.5).abs() < 1.0e-12)
  assert_true((wrap_angle(3.0 * pi) - pi).abs() < 1.0e-12)
  assert_true((wrap_angle(-3.0 * pi) + pi).abs() < 1.0e-12)
  assert_true(wrap_angle(2.0 * pi).abs() < 1.0e-12)
}

///|
test "format_trimmed" {
  assert_eq(format_trimmed(2.450000), "2.45")
  assert_eq(format_trimmed(500.0), "500")
  assert_eq(format_trimmed(0.000001), "0.000001")
}

///|
fn c_wb(re : Double, im : Double) -> Complex {
  Complex::new(re, im)
}
