///|
/// Amplifier stability figures for one 2-port S matrix.
///
/// - `k`: Rollett stability factor
///   `K = (1 - |S11|^2 - |S22|^2 + |Delta|^2) / (2 * |S12 * S21|)`.
/// - `delta_abs`: `|Delta|` where `Delta = S11 * S22 - S12 * S21`.
/// - `mu`: Edwards-Sinsky mu factor
///   `mu = (1 - |S11|^2) / (|S22 - Delta * conj(S11)| + |S12 * S21|)`;
///   larger mu means a larger stability margin.
/// - `unconditionally_stable`: `K > 1` and `|Delta| < 1`, the Rollett
///   criterion for stability with any passive source/load termination.
#derive(Debug)
pub(all) struct Stability {
  k : Double
  delta_abs : Double
  mu : Double
  unconditionally_stable : Bool
}

///|
/// Determinant of a 2-port S matrix: `Delta = S11 * S22 - S12 * S21`.
/// Errors for non-2-port matrices.
pub fn s_delta(s : Array[Array[Complex]]) -> Result[Complex, String] {
  if !is_two_by_two(s) {
    return Err("Delta is only defined for a 2x2 2-port S matrix")
  }
  Ok(s[0][0] * s[1][1] - s[0][1] * s[1][0])
}

///|
/// Rollett K factor and companion stability figures for a 2-port
/// S matrix. When there is no reverse or forward transmission
/// (`S12 * S21 = 0`, a unilateral device), K is positive infinity if
/// both ports are matched better than total reflection, matching the
/// limit of the formula.
pub fn stability(s : Array[Array[Complex]]) -> Result[Stability, String] {
  let delta = match s_delta(s) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let s11 = s[0][0]
  let s12 = s[0][1]
  let s21 = s[1][0]
  let s22 = s[1][1]
  let numerator = 1.0 - s11.abs_sq() - s22.abs_sq() + delta.abs_sq()
  let transmission = (s12 * s21).abs()
  let k = if transmission == 0.0 {
    if numerator > 0.0 {
      @double.infinity
    } else if numerator < 0.0 {
      -@double.infinity
    } else {
      0.0 / 0.0
    }
  } else {
    numerator / (2.0 * transmission)
  }
  let mu_num = 1.0 - s11.abs_sq()
  let mu_denominator = (s22 - delta * s11.conj()).abs() + transmission
  let mu = if mu_denominator == 0.0 {
    if mu_num > 0.0 {
      @double.infinity
    } else if mu_num < 0.0 {
      -@double.infinity
    } else {
      0.0 / 0.0
    }
  } else {
    mu_num / mu_denominator
  }
  let delta_abs = delta.abs()
  Ok({ k, delta_abs, mu, unconditionally_stable: k > 1.0 && delta_abs < 1.0, })
}

///|
/// Stability figures at frequency point `index` of a 2-port network.
/// The network is converted to S parameters first if needed.
pub fn Network::stability_at(
  self : Network,
  index : Int32,
) -> Result[Stability, String] {
  if self.ports != 2 {
    return Err("stability factors require a 2-port network")
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  match s.matrix_at(index) {
    Some(matrix) => stability(matrix)
    None => Err("frequency point index \{index} out of range")
  }
}
