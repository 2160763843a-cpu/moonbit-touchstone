///|
/// A stability circle in the complex reflection-coefficient plane:
/// `|gamma - center| = radius`. For the input circle `gamma` is the source
/// reflection coefficient `Gamma_S`; for the output circle it is the load
/// reflection coefficient `Gamma_L`. `stable_inside` is `true` when the
/// stable region lies inside the circle (`|gamma - center| < radius`) and
/// `false` when the stable region lies outside (`|gamma - center| > radius`).
#derive(Debug)
pub(all) struct StabilityCircle {
  center : Complex
  radius : Double
  stable_inside : Bool
}

///|
/// Input (source-plane) and output (load-plane) stability circles of a
/// 2-port S matrix. See `input_stability_circle` /
/// `output_stability_circle` for the formulas.
#derive(Debug)
pub(all) struct StabilityCircles {
  input : StabilityCircle
  output : StabilityCircle
}

///|
/// Input stability circle in the `Gamma_S` plane for a 2-port S matrix:
/// `C_S = (S11 - Delta*S22*)* / (|S11|^2 - |Delta|^2)`,
/// `R_S = |S12*S21| / ||S11|^2 - |Delta|^2|`, with
/// `Delta = S11*S22 - S12*S21`.
/// Errors for non-2x2 input or when `|S11|^2 - |Delta|^2 = 0` (the circle
/// degenerates to a straight line / is undefined).
pub fn input_stability_circle(
  s : Array[Array[Complex]],
) -> Result[StabilityCircle, String] {
  if !is_two_by_two(s) {
    return Err("stability circles require a 2x2 S matrix")
  }
  let delta = match s_delta(s) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let s11 = s[0][0]
  let s12 = s[0][1]
  let s21 = s[1][0]
  let s22 = s[1][1]
  let s11_sq = s11.abs_sq()
  let delta_sq = delta.abs_sq()
  let denom = s11_sq - delta_sq
  let scale = if s11_sq > delta_sq { s11_sq } else { delta_sq }
  let tolerance = if scale > 0.0 { scale * 1.0e-12 } else { 1.0e-300 }
  if denom.abs() <= tolerance {
    return Err("input stability circle is undefined (|S11|^2 - |Delta|^2 = 0)")
  }
  let center = (s11 - delta * s22.conj()).conj().div_real(denom)
  let radius = (s12 * s21).abs() / denom.abs()
  Ok({ center, radius, stable_inside: denom < 0.0, })
}

///|
/// Output stability circle in the `Gamma_L` plane for a 2-port S matrix:
/// `C_L = (S22 - Delta*S11*)* / (|S22|^2 - |Delta|^2)`,
/// `R_L = |S12*S21| / ||S22|^2 - |Delta|^2|`, with
/// `Delta = S11*S22 - S12*S21`.
/// Errors for non-2x2 input or when `|S22|^2 - |Delta|^2 = 0`.
pub fn output_stability_circle(
  s : Array[Array[Complex]],
) -> Result[StabilityCircle, String] {
  if !is_two_by_two(s) {
    return Err("stability circles require a 2x2 S matrix")
  }
  let delta = match s_delta(s) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let s11 = s[0][0]
  let s12 = s[0][1]
  let s21 = s[1][0]
  let s22 = s[1][1]
  let s22_sq = s22.abs_sq()
  let delta_sq = delta.abs_sq()
  let denom = s22_sq - delta_sq
  let scale = if s22_sq > delta_sq { s22_sq } else { delta_sq }
  let tolerance = if scale > 0.0 { scale * 1.0e-12 } else { 1.0e-300 }
  if denom.abs() <= tolerance {
    return Err("output stability circle is undefined (|S22|^2 - |Delta|^2 = 0)")
  }
  let center = (s22 - delta * s11.conj()).conj().div_real(denom)
  let radius = (s12 * s21).abs() / denom.abs()
  Ok({ center, radius, stable_inside: denom < 0.0, })
}

///|
/// Compute both input and output stability circles for a 2-port S matrix.
pub fn stability_circles(
  s : Array[Array[Complex]],
) -> Result[StabilityCircles, String] {
  let input = match input_stability_circle(s) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let output = match output_stability_circle(s) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  Ok({ input, output, })
}

///|
/// Stability circles at frequency point `index` of a 2-port network.
/// The network is converted to S parameters first if needed.
pub fn Network::stability_circles_at(
  self : Network,
  index : Int32,
) -> Result[StabilityCircles, String] {
  if self.ports != 2 {
    return Err("stability circles require a 2-port network")
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  match s.matrix_at(index) {
    Some(matrix) => stability_circles(matrix)
    None => Err("frequency point index \{index} out of range")
  }
}
