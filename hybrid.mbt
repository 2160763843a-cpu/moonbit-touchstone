///|
/// Check that a matrix has the 2x2 shape required by two-port parameter
/// conversions.
fn is_two_by_two(matrix : Array[Array[Complex]]) -> Bool {
  match (matrix.get(0), matrix.get(1)) {
    (Some(row0), Some(row1)) => row0.length() == 2 && row1.length() == 2
    _ => false
  }
}

///|
/// Parse a valid two-port reference impedance.
fn check_hybrid_z0(z0 : Double) -> Result[Unit, String] {
  if z0 <= 0.0 || !z0.is_finite() {
    return Err("reference impedance must be positive and finite, got \{z0}")
  }
  Ok(())
}

///|
/// Convert a 2-port S matrix referenced to `z0` ohms to H (hybrid)
/// parameters: `H11` in ohms, `H12`/`H21` dimensionless and `H22` in
/// siemens. `H` relates `[V1; I2] = H [I1; V2]`.
/// Errors when the 2x2 denominator `(1-S11)(1+S22) + S12*S21` is zero
/// (for example an ideal open where finite H parameters do not exist).
pub fn s_to_h(
  s : Array[Array[Complex]],
  z0 : Double,
) -> Result[Array[Array[Complex]], String] {
  if !is_two_by_two(s) {
    return Err("H parameters are only defined for 2-port networks")
  }
  match check_hybrid_z0(z0) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let s11 = s[0][0]
  let s12 = s[0][1]
  let s21 = s[1][0]
  let s22 = s[1][1]
  let one = Complex::one()
  let denom = (one - s11) * (one + s22) + s12 * s21
  if denom.abs() < 1.0e-300 {
    return Err("cannot convert S to H: denominator is zero")
  }
  let h11 = (((one + s11) * (one + s22) - s12 * s21) / denom).scale(z0)
  let h12 = s12.scale(2.0) / denom
  let h21 = s21.scale(-2.0) / denom
  let h22 = (((one - s11) * (one - s22) - s12 * s21) / denom).div_real(z0)
  Ok([[h11, h12], [h21, h22]])
}

///|
/// Convert a 2-port H (hybrid) matrix referenced to `z0` ohms back to S
/// parameters. Inverse of `s_to_h`.
pub fn h_to_s(
  h : Array[Array[Complex]],
  z0 : Double,
) -> Result[Array[Array[Complex]], String] {
  if !is_two_by_two(h) {
    return Err("H parameters are only defined for 2-port networks")
  }
  match check_hybrid_z0(z0) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let h11 = h[0][0]
  let h12 = h[0][1]
  let h21 = h[1][0]
  let h22 = h[1][1]
  let one = Complex::one()
  let h11_n = h11.div_real(z0)
  let h22_n = h22.scale(z0)
  let denom = (one + h11_n) * (one + h22_n) - h12 * h21
  if denom.abs() < 1.0e-300 {
    return Err("cannot convert H to S: denominator is zero")
  }
  let s11 = ((h11_n - one) * (one + h22_n) - h12 * h21) / denom
  let s12 = h12.scale(2.0) / denom
  let s21 = h21.scale(-2.0) / denom
  let s22 = ((one + h11_n) * (one - h22_n) + h12 * h21) / denom
  Ok([[s11, s12], [s21, s22]])
}

///|
/// Convert a 2-port S matrix referenced to `z0` ohms to G (inverse
/// hybrid) parameters: `G11` in siemens, `G12`/`G21` dimensionless and
/// `G22` in ohms. `G` relates `[I1; V2] = G [V1; I2]`.
/// Errors when the 2x2 denominator `(1+S11)(1-S22) + S12*S21` is zero.
pub fn s_to_g(
  s : Array[Array[Complex]],
  z0 : Double,
) -> Result[Array[Array[Complex]], String] {
  if !is_two_by_two(s) {
    return Err("G parameters are only defined for 2-port networks")
  }
  match check_hybrid_z0(z0) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let s11 = s[0][0]
  let s12 = s[0][1]
  let s21 = s[1][0]
  let s22 = s[1][1]
  let one = Complex::one()
  let denom = (one + s11) * (one - s22) + s12 * s21
  if denom.abs() < 1.0e-300 {
    return Err("cannot convert S to G: denominator is zero")
  }
  let g11 = (((one - s11) * (one - s22) - s12 * s21) / denom).div_real(z0)
  let g12 = s12.scale(-2.0) / denom
  let g21 = s21.scale(2.0) / denom
  let g22 = (((one + s11) * (one + s22) - s12 * s21) / denom).scale(z0)
  Ok([[g11, g12], [g21, g22]])
}

///|
/// Convert a 2-port G (inverse hybrid) matrix referenced to `z0` ohms
/// back to S parameters. Inverse of `s_to_g`.
pub fn g_to_s(
  g : Array[Array[Complex]],
  z0 : Double,
) -> Result[Array[Array[Complex]], String] {
  if !is_two_by_two(g) {
    return Err("G parameters are only defined for 2-port networks")
  }
  match check_hybrid_z0(z0) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let g11 = g[0][0]
  let g12 = g[0][1]
  let g21 = g[1][0]
  let g22 = g[1][1]
  let one = Complex::one()
  let g11_n = g11.scale(z0)
  let g22_n = g22.div_real(z0)
  let denom = (one + g11_n) * (one + g22_n) - g12 * g21
  if denom.abs() < 1.0e-300 {
    return Err("cannot convert G to S: denominator is zero")
  }
  let s11 = ((one - g11_n) * (one + g22_n) + g12 * g21) / denom
  let s12 = g12.scale(-2.0) / denom
  let s21 = g21.scale(2.0) / denom
  let s22 = ((one + g11_n) * (g22_n - one) - g12 * g21) / denom
  Ok([[s11, s12], [s21, s22]])
}
