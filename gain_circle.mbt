///|
/// A constant-gain circle in the complex reflection-coefficient plane.
#derive(Debug)
pub(all) struct GainCircle {
  center : Complex
  radius : Double
}

///|
/// Build a constant-gain circle for a 2-port S matrix and target gain in dB.
/// For the available-gain circle the variable is `Gamma_S` with
/// `a = S11, b = S22`; for the operating-power-gain circle the variable is
/// `Gamma_L` with `a = S22, b = S11`. Both solve the circle equation
/// derived from `G = |S21|^2 (1-|x|^2) / (|1-a*x|^2 - |b-Delta*x|^2)`.
fn gain_circle(
  s : Array[Array[Complex]],
  target_gain_db : Double,
  available : Bool,
) -> Result[GainCircle, String] {
  if !is_two_by_two(s) {
    return Err("gain circles require a 2x2 S matrix")
  }
  if !target_gain_db.is_finite() {
    return Err("target gain must be finite dB, got \{target_gain_db}")
  }
  let gain = @math.pow(10.0, target_gain_db / 10.0)
  if gain <= 0.0 || !gain.is_finite() {
    return Err("target gain must correspond to a positive finite linear gain")
  }
  let delta = match s_delta(s) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let s11 = s[0][0]
  let s21 = s[1][0]
  let s22 = s[1][1]
  let a = if available { s11 } else { s22 }
  let b = if available { s22 } else { s11 }
  let d0 = 1.0 - b.abs_sq()
  let d1 = -a + b.conj() * delta
  let d2 = a.abs_sq() - delta.abs_sq()
  let transmission_sq = s21.abs_sq()
  if transmission_sq < 1.0e-300 {
    return Err(
      "gain circle is undefined when S21 is zero (no forward transmission)",
    )
  }
  let denominator = gain * d2 + transmission_sq
  if denominator.abs() < 1.0e-300 {
    return Err("gain circle is undefined (denominator is zero)")
  }
  let c0 = gain * d0 - transmission_sq
  let b_term = d1.scale(gain)
  let b_sq = b_term.abs_sq()
  let ac0 = denominator * c0
  let discriminant = b_sq - ac0
  let scale = if b_sq > ac0.abs() { b_sq } else { ac0.abs() }
  let tolerance = if scale > 0.0 { scale * 1.0e-12 } else { 1.0e-300 }
  if discriminant < -tolerance {
    return Err(
      "target gain \{target_gain_db} dB cannot be achieved: no real gain circle",
    )
  }
  let radius_sq = if discriminant < 0.0 { 0.0 } else { discriminant }
  let radius = @math.pow(radius_sq, 0.5) / denominator.abs()
  let center = b_term.conj().scale(-1.0).div_real(denominator)
  Ok({ center, radius, })
}

///|
/// Available-gain circle in the `Gamma_S` plane for a target available gain
/// in dB. Returns the center and radius; errors for non-2x2 input, a
/// non-finite or non-positive target gain, or a target beyond the maximum
/// available gain (no real circle).
pub fn available_gain_circle(
  s : Array[Array[Complex]],
  target_gain_db : Double,
) -> Result[GainCircle, String] {
  gain_circle(s, target_gain_db, true)
}

///|
/// Operating-power-gain circle in the `Gamma_L` plane for a target power
/// gain in dB. Returns the center and radius; errors for non-2x2 input, a
/// non-finite or non-positive target gain, or a target for which no real
/// circle exists.
pub fn power_gain_circle(
  s : Array[Array[Complex]],
  target_gain_db : Double,
) -> Result[GainCircle, String] {
  gain_circle(s, target_gain_db, false)
}

///|
/// Available-gain circle at frequency point `index` of a 2-port network;
/// non-S parameters are converted to S first.
pub fn Network::available_gain_circle_at(
  self : Network,
  index : Int32,
  target_gain_db : Double,
) -> Result[GainCircle, String] {
  if self.ports != 2 {
    return Err("gain circles require a 2-port network")
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  match s.matrix_at(index) {
    Some(matrix) => available_gain_circle(matrix, target_gain_db)
    None => Err("frequency point index \{index} out of range")
  }
}

///|
/// Operating-power-gain circle at frequency point `index` of a 2-port
/// network; non-S parameters are converted to S first.
pub fn Network::power_gain_circle_at(
  self : Network,
  index : Int32,
  target_gain_db : Double,
) -> Result[GainCircle, String] {
  if self.ports != 2 {
    return Err("gain circles require a 2-port network")
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  match s.matrix_at(index) {
    Some(matrix) => power_gain_circle(matrix, target_gain_db)
    None => Err("frequency point index \{index} out of range")
  }
}
