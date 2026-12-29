///|
/// Linear noise factor for an arbitrary source reflection coefficient
/// `gamma_s` (referenced to the same impedance as the noise parameters).
///
/// Uses the standard noise-parameter form
/// `F = Fmin + 4 * (Rn/Z0) * |Gamma_s - Gamma_opt|^2 / ((1 - |Gamma_s|^2) *
/// |1 + Gamma_opt|^2)`, where `Fmin = 10^(nf_min_db/10)` and
/// `Rn/Z0 = rn_normalized`. At `gamma_s = gamma_opt` this returns `Fmin`.
/// Errors for a non-finite input, `|gamma_s| >= 1`, or `gamma_opt = -1`.
pub fn NoiseParams::noise_factor(
  self : NoiseParams,
  gamma_s : Complex,
) -> Result[Double, String] {
  if !gamma_s.re.is_finite() || !gamma_s.im.is_finite() {
    return Err("source reflection coefficient must be finite")
  }
  if !self.nf_min_db.is_finite() ||
    !self.rn_normalized.is_finite() ||
    !self.gamma_opt.re.is_finite() ||
    !self.gamma_opt.im.is_finite() {
    return Err("noise parameters must be finite")
  }
  let gs2 = gamma_s.abs_sq()
  if gs2 >= 1.0 {
    return Err(
      "source reflection coefficient must satisfy |gamma_s| < 1 (got |gamma_s|^2 = \{gs2})",
    )
  }
  let one_plus_opt = Complex::one() + self.gamma_opt
  let opt_denom = one_plus_opt.abs_sq()
  if opt_denom < 1.0e-300 {
    return Err("noise parameters are singular: Gamma_opt = -1")
  }
  let diff = gamma_s - self.gamma_opt
  let fmin_linear = @math.pow(10.0, self.nf_min_db / 10.0)
  let extra = 4.0 *
    self.rn_normalized *
    diff.abs_sq() /
    ((1.0 - gs2) * opt_denom)
  Ok(fmin_linear + extra)
}

///|
/// Noise figure in dB for an arbitrary source reflection coefficient
/// `gamma_s`: `10*log10(noise_factor(gamma_s))`. At
/// `gamma_s = gamma_opt` the result is `nf_min_db`.
pub fn NoiseParams::noise_figure_db(
  self : NoiseParams,
  gamma_s : Complex,
) -> Result[Double, String] {
  let factor = match self.noise_factor(gamma_s) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  if factor <= 0.0 || !factor.is_finite() {
    return Err("noise factor is not positive and finite (\{factor})")
  }
  Ok(10.0 * @math.log10(factor))
}

///|
/// Available power gain (linear) of a 2-port S matrix for a source
/// reflection coefficient `gamma_s`. The output is conjugate matched, so
/// `G_A = (1 - |gamma_s|^2) / |1 - S11*gamma_s|^2 *
/// |S21|^2 / (1 - |Gamma_out|^2)`, with
/// `Gamma_out = S22 + S12*S21*gamma_s/(1 - S11*gamma_s)`.
/// Errors for non-2x2 input, `|gamma_s| >= 1`, `1 - S11*gamma_s = 0`, or
/// `|Gamma_out| >= 1` (no finite conjugate-matched load exists).
pub fn available_gain(
  s : Array[Array[Complex]],
  gamma_s : Complex,
) -> Result[Double, String] {
  if !is_two_by_two(s) {
    return Err("available gain requires a 2x2 S matrix")
  }
  if !gamma_s.re.is_finite() || !gamma_s.im.is_finite() {
    return Err("source reflection coefficient must be finite")
  }
  let gs2 = gamma_s.abs_sq()
  if gs2 >= 1.0 {
    return Err(
      "source reflection coefficient must satisfy |gamma_s| < 1 (got |gamma_s|^2 = \{gs2})",
    )
  }
  let s11 = s[0][0]
  let s12 = s[0][1]
  let s21 = s[1][0]
  let s22 = s[1][1]
  let one = Complex::one()
  let input_denom = one - s11 * gamma_s
  if input_denom.abs() < 1.0e-300 {
    return Err("available gain is undefined when 1 - S11*gamma_s = 0")
  }
  let gamma_out = s22 + s12 * s21 * gamma_s / input_denom
  let out_factor = 1.0 - gamma_out.abs_sq()
  if out_factor <= 1.0e-300 {
    return Err(
      "available gain is undefined: |Gamma_out| >= 1 (no conjugate-matched load)",
    )
  }
  let gain = (1.0 - gs2) * s21.abs_sq() / (input_denom.abs_sq() * out_factor)
  Ok(gain)
}

///|
/// Linear noise factor at `freq_hz` for source reflection coefficient
/// `gamma_s`, using the network's stored Touchstone 2.0 noise parameters.
/// The noise row must match `freq_hz` within the library's relative
/// frequency tolerance.
pub fn Network::noise_factor(
  self : Network,
  freq_hz : Double,
  gamma_s : Complex,
) -> Result[Double, String] {
  let params = match self.noise_params_at(freq_hz) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  params.noise_factor(gamma_s)
}

///|
/// Noise figure in dB at `freq_hz` for source reflection coefficient
/// `gamma_s`, using the stored noise parameters.
pub fn Network::noise_figure_db(
  self : Network,
  freq_hz : Double,
  gamma_s : Complex,
) -> Result[Double, String] {
  let params = match self.noise_params_at(freq_hz) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  params.noise_figure_db(gamma_s)
}

///|
/// Find the stored noise-parameter row at `freq_hz`. Errors when the
/// network has no noise data or no row matches within relative tolerance
/// `1e-9` (absolute `1e-9` Hz for frequencies at or below 1 Hz).
pub fn Network::noise_params_at(
  self : Network,
  freq_hz : Double,
) -> Result[NoiseParams, String] {
  if self.noise.length() == 0 {
    return Err("network has no noise parameters")
  }
  let tolerance = if freq_hz > 1.0 { freq_hz * 1.0e-9 } else { 1.0e-9 }
  for row in self.noise {
    if (row.freq - freq_hz).abs() <= tolerance {
      return Ok(row)
    }
  }
  Err("no noise parameters at \{freq_hz} Hz")
}

///|
/// Linear available power gain at frequency point `index` for source
/// reflection coefficient `gamma_s`. Requires a 2-port network; non-S
/// parameters are converted to S first.
pub fn Network::available_gain_at(
  self : Network,
  index : Int32,
  gamma_s : Complex,
) -> Result[Double, String] {
  if self.ports != 2 {
    return Err("available gain requires a 2-port network")
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  match s.matrix_at(index) {
    Some(matrix) => available_gain(matrix, gamma_s)
    None => Err("frequency point index \{index} out of range")
  }
}

///|
/// Available power gain in dB at frequency point `index` for source
/// reflection coefficient `gamma_s`.
pub fn Network::available_gain_db_at(
  self : Network,
  index : Int32,
  gamma_s : Complex,
) -> Result[Double, String] {
  let gain = match self.available_gain_at(index, gamma_s) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  if gain == 0.0 {
    return Ok(-@double.infinity)
  }
  if gain < 0.0 || !gain.is_finite() {
    return Err("available gain is not positive and finite (\{gain})")
  }
  Ok(10.0 * @math.log10(gain))
}
