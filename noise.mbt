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

///|
/// 2x2 Hermitian noise correlation matrices of a 2-port network at reference
/// impedance `z0` (T0 = 290 K).
///
/// - `chain`: normalized chain (ABCD) noise correlation matrix
///   `C_A = <[vn, in]^T [vn*, in*]> / (4 k T0 df)`:
///   `[[Rn, (Fmin - 1)/2 - Rn * Yopt*], [(Fmin - 1)/2 - Rn * Yopt, Rn * |Yopt|^2]]`,
///   where `Rn = rn_normalized * z0` and
///   `Yopt = (1 - Gamma_opt) / (z0 * (1 + Gamma_opt))`.
///   Noise factor for any passive source admittance `Ys = Gs + j*Bs` is
///   recovered exactly via `F(Ys) = 1 + [Ys, 1] C_A [Ys, 1]^H / Gs`.
/// - `wave`: optional normalized noise-wave correlation matrix
///   `C_S = <c c^H> / (k T0 df) = 4 * T * C_A * T^H` with
///   `T = (1 / (2*sqrt(z0))) * [[1 - S11, -z0*(1 + S11)], [-S21, -z0*S21]]`.
///   Populated when a 2x2 S matrix is provided; by Bosma's theorem a
///   passive 2-port at T0 satisfies `C_S = I - S S^H`.
/// - `physically_realizable`: whether `C_A` is positive semidefinite
///   (`Fmin >= 1`, `Rn >= 0`, `Gopt >= 0`, and Haus-Adler / Lange
///   inequality `4 * Rn * Gopt >= Fmin - 1` within `1e-12`).
#derive(Debug)
pub(all) struct NoiseCorrelationMatrix {
  chain : Array[Array[Complex]]
  wave : Array[Array[Complex]]?
  physically_realizable : Bool
}

///|
/// Construct the 2x2 Hermitian chain noise correlation matrix `C_A` (and,
/// when `s_matrix` is supplied, the noise-wave correlation matrix `C_S`)
/// from Touchstone noise parameters (`Fmin`, `Gamma_opt`, `Rn/z0`) at
/// reference impedance `z0` ohms.
///
/// Errors for non-positive/non-finite `z0`, non-finite or negative
/// `rn_normalized`, singular `Gamma_opt = -1`, or malformed `s_matrix`.
pub fn NoiseParams::correlation_matrix(
  self : NoiseParams,
  z0 : Double,
  s_matrix? : Array[Array[Complex]],
) -> Result[NoiseCorrelationMatrix, String] {
  if z0 <= 0.0 || !z0.is_finite() {
    return Err("reference impedance must be positive and finite, got \{z0}")
  }
  if !self.nf_min_db.is_finite() ||
    !self.rn_normalized.is_finite() ||
    !self.gamma_opt.re.is_finite() ||
    !self.gamma_opt.im.is_finite() {
    return Err("noise parameters must be finite")
  }
  if self.rn_normalized < 0.0 {
    return Err(
      "normalized noise resistance must be non-negative, got \{self.rn_normalized}",
    )
  }
  let one_plus_opt = Complex::one() + self.gamma_opt
  if one_plus_opt.abs() < 1.0e-300 {
    return Err("noise parameters are singular: Gamma_opt = -1")
  }
  let fmin = @math.pow(10.0, self.nf_min_db / 10.0)
  let rn = self.rn_normalized * z0
  let y_opt = ((Complex::one() - self.gamma_opt) / one_plus_opt).div_real(z0)
  let half_excess = 0.5 * (fmin - 1.0)
  let c00 = Complex::real(rn)
  let c01 = Complex::real(half_excess) - y_opt.conj().scale(rn)
  let c10 = c01.conj()
  let c11 = Complex::real(rn * y_opt.abs_sq())
  let chain = [[c00, c01], [c10, c11]]
  let physically_realizable = fmin >= 1.0 - 1.0e-12 &&
    y_opt.re >= -1.0e-12 &&
    4.0 * rn * y_opt.re + 1.0e-12 >= fmin - 1.0
  let wave : Array[Array[Complex]]? = match s_matrix {
    None => None
    Some(s) => {
      if !is_two_by_two(s) {
        return Err("noise wave correlation matrix requires a 2x2 S matrix")
      }
      for row in s {
        for value in row {
          if !value.re.is_finite() || !value.im.is_finite() {
            return Err("S matrix entries must be finite")
          }
        }
      }
      let inv_two_sqrt_z0 = 0.5 / @math.pow(z0, 0.5)
      let one = Complex::one()
      let s11 = s[0][0]
      let s21 = s[1][0]
      let t = [
        [
          (one - s11).scale(inv_two_sqrt_z0),
          (one + s11).scale(-z0 * inv_two_sqrt_z0),
        ],
        [s21.scale(-inv_two_sqrt_z0), s21.scale(-z0 * inv_two_sqrt_z0)],
      ]
      let th = [
        [t[0][0].conj(), t[1][0].conj()],
        [t[0][1].conj(), t[1][1].conj()],
      ]
      Some(matrix_scale(matrix_mul(matrix_mul(t, chain), th), 4.0))
    }
  }
  Ok({ chain, wave, physically_realizable, })
}

///|
/// Construct the noise correlation matrices (`chain` and `wave`) of a
/// 2-port single-ended network at `freq_hz` from its stored noise
/// parameters and S matrix (interpolated at `freq_hz` if needed).
///
/// Errors for non-2-port, mixed-mode, or non-uniform-reference networks,
/// missing noise data at `freq_hz`, or frequencies outside the swept range.
pub fn Network::noise_correlation_at(
  self : Network,
  freq_hz : Double,
) -> Result[NoiseCorrelationMatrix, String] {
  if self.ports != 2 {
    return Err("noise correlation matrix requires a 2-port network")
  }
  if self.is_mixed_mode() {
    return Err(
      "noise correlation matrix requires single-ended parameters; call to_single_ended() first",
    )
  }
  if !self.has_uniform_reference() {
    return Err(
      "noise correlation matrix requires a uniform reference impedance",
    )
  }
  let params = match self.noise_params_at(freq_hz) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let s_net = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let s_mat = match s_net.interpolate_at(freq_hz) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  params.correlation_matrix(s_net.z0, s_matrix=s_mat)
}

///|
/// Multi-stage Friis total linear noise factor for a cascade of stages
/// specified as `(noise_factor_linear, available_gain_linear)` pairs:
/// `F_total = F_1 + (F_2 - 1)/G_1 + (F_3 - 1)/(G_1 * G_2) + ...`.
///
/// Requires at least one stage, finite `F_i >= 1.0`, and finite `G_i > 0.0`
/// (returning explicit errors on empty input, unphysical `F_i < 1`, or
/// zero/negative gains that would divide by zero).
pub fn friis_noise_factor(
  stages : Array[(Double, Double)],
) -> Result[Double, String] {
  if stages.length() == 0 {
    return Err("Friis noise calculation requires at least one stage")
  }
  for i, stage in stages {
    let (f, g) = stage
    if !f.is_finite() || f < 1.0 {
      return Err("stage \{i} noise factor must be finite and >= 1.0, got \{f}")
    }
    if !g.is_finite() || g <= 0.0 {
      return Err(
        "stage \{i} available gain must be positive and finite, got \{g}",
      )
    }
  }
  let mut total_f = stages[0].0
  let mut cum_gain = stages[0].1
  for i in 1..<stages.length() {
    let (fi, gi) = stages[i]
    total_f = total_f + (fi - 1.0) / cum_gain
    cum_gain = cum_gain * gi
    if !total_f.is_finite() || !cum_gain.is_finite() || cum_gain <= 0.0 {
      return Err(
        "Friis noise calculation overflowed or underflowed at stage \{i}",
      )
    }
  }
  Ok(total_f)
}

///|
/// Multi-stage Friis total noise figure in dB for stages given as
/// `(noise_figure_db, available_gain_db)` pairs. Requires finite
/// `noise_figure_db >= 0` and finite `available_gain_db`.
pub fn friis_noise_figure_db(
  stages_db : Array[(Double, Double)],
) -> Result[Double, String] {
  if stages_db.length() == 0 {
    return Err("Friis noise calculation requires at least one stage")
  }
  let linear : Array[(Double, Double)] = []
  for i, stage in stages_db {
    let (nf_db, gain_db) = stage
    if !nf_db.is_finite() || nf_db < 0.0 {
      return Err(
        "stage \{i} noise figure (dB) must be finite and >= 0, got \{nf_db}",
      )
    }
    if !gain_db.is_finite() {
      return Err("stage \{i} gain (dB) must be finite, got \{gain_db}")
    }
    linear.push(
      (@math.pow(10.0, nf_db / 10.0), @math.pow(10.0, gain_db / 10.0)),
    )
  }
  let total_f = match friis_noise_factor(linear) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  Ok(10.0 * @math.log10(total_f))
}

///|
/// Per-stage details from a multi-stage Friis cascaded noise analysis.
#derive(Debug)
pub(all) struct CascadeNoiseStage {
  stage_index : Int32
  source_gamma : Complex
  output_gamma : Complex
  noise_factor : Double
  noise_figure_db : Double
  available_gain : Double
  available_gain_db : Double
  cumulative_noise_factor : Double
}

///|
/// Result of a multi-stage Friis cascaded noise analysis across 2-port
/// networks at `freq_hz` for initial source reflection `gamma_s`.
#derive(Debug)
pub(all) struct CascadeNoiseResult {
  freq_hz : Double
  total_noise_factor : Double
  total_noise_figure_db : Double
  total_available_gain : Double
  total_available_gain_db : Double
  stages : Array[CascadeNoiseStage]
}

///|
/// Perform multi-stage cascaded noise analysis across `networks` at
/// `freq_hz` with initial source reflection coefficient `gamma_s`, using
/// Friis's formula with exact inter-stage impedance mismatch propagation:
///
/// For each stage `i`, the driving source reflection is `Gamma_{s,i}`
/// (`Gamma_{s,0} = gamma_s`, `Gamma_{s,i+1} = Gamma_{out,i} = S22_i +
/// S12_i * S21_i * Gamma_{s,i} / (1 - S11_i * Gamma_{s,i})`). Each stage's
/// linear noise factor `F_i(Gamma_{s,i})` and available power gain
/// `G_{A,i}(Gamma_{s,i})` are combined as
/// `F_total = F_0 + sum_{i>=1} (F_i - 1) / prod_{k<i} G_{A,k}`.
///
/// Every network must be a single-ended 2-port sharing the same uniform
/// reference impedance `z0` and containing noise parameters at `freq_hz`.
/// Errors for empty `networks`, mismatched `z0`, `|gamma_s| >= 1`,
/// unstable intermediate reflection `|Gamma_out| >= 1`, or zero available
/// gain before a subsequent stage.
pub fn cascade_noise_analysis(
  networks : Array[Network],
  freq_hz : Double,
  gamma_s : Complex,
) -> Result[CascadeNoiseResult, String] {
  if networks.length() == 0 {
    return Err("cascade noise analysis requires at least one 2-port network")
  }
  if !freq_hz.is_finite() || freq_hz < 0.0 {
    return Err("frequency must be finite and non-negative, got \{freq_hz}")
  }
  if !gamma_s.re.is_finite() || !gamma_s.im.is_finite() {
    return Err("source reflection coefficient must be finite")
  }
  if gamma_s.abs_sq() >= 1.0 {
    return Err("source reflection coefficient must satisfy |gamma_s| < 1")
  }
  let base_z0 = networks[0].z0
  let z0_tol = if base_z0 > 1.0 { base_z0 * 1.0e-9 } else { 1.0e-9 }
  let stages : Array[CascadeNoiseStage] = []
  let mut cur_gamma = gamma_s
  let mut total_f = 0.0
  let mut cum_gain = 1.0
  let one = Complex::one()
  for i, net in networks {
    if net.ports != 2 {
      return Err("stage \{i} must be a 2-port network, got \{net.ports}-port")
    }
    if net.is_mixed_mode() {
      return Err(
        "stage \{i} is mixed-mode; call to_single_ended() before cascade noise analysis",
      )
    }
    if !net.has_uniform_reference() {
      return Err("stage \{i} requires a uniform reference impedance")
    }
    if (net.z0 - base_z0).abs() > z0_tol {
      return Err(
        "stage \{i} reference impedance (\{net.z0} ohm) does not match stage 0 (\{base_z0} ohm)",
      )
    }
    let s_net = match net.to_s() {
      Ok(v) => v
      Err(message) => return Err("stage \{i}: \{message}")
    }
    let s = match s_net.interpolate_at(freq_hz) {
      Ok(v) => v
      Err(message) => return Err("stage \{i}: \{message}")
    }
    let params = match net.noise_params_at(freq_hz) {
      Ok(v) => v
      Err(message) => return Err("stage \{i}: \{message}")
    }
    let fi = match params.noise_factor(cur_gamma) {
      Ok(v) => v
      Err(message) => return Err("stage \{i}: \{message}")
    }
    if !fi.is_finite() || fi <= 0.0 {
      return Err("stage \{i} noise factor is not positive and finite (\{fi})")
    }
    let ga = match available_gain(s, cur_gamma) {
      Ok(v) => v
      Err(message) => return Err("stage \{i}: \{message}")
    }
    let input_denom = one - s[0][0] * cur_gamma
    let gamma_out = s[1][1] + s[0][1] * s[1][0] * cur_gamma / input_denom
    if i == 0 {
      total_f = fi
    } else {
      if cum_gain <= 0.0 || !cum_gain.is_finite() {
        return Err(
          "stage \{i}: preceding cumulative available gain is zero or non-finite",
        )
      }
      total_f = total_f + (fi - 1.0) / cum_gain
    }
    if i + 1 < networks.length() && ga <= 0.0 {
      return Err(
        "stage \{i} has zero available gain (S21 = 0), blocking subsequent stages",
      )
    }
    cum_gain = cum_gain * ga
    let ga_db = if ga == 0.0 {
      -@double.infinity
    } else {
      10.0 * @math.log10(ga)
    }
    stages.push({
      stage_index: i,
      source_gamma: cur_gamma,
      output_gamma: gamma_out,
      noise_factor: fi,
      noise_figure_db: 10.0 * @math.log10(fi),
      available_gain: ga,
      available_gain_db: ga_db,
      cumulative_noise_factor: total_f,
    })
    cur_gamma = gamma_out
  }
  if !total_f.is_finite() || total_f <= 0.0 {
    return Err("total noise factor is not positive and finite (\{total_f})")
  }
  let total_gain_db = if cum_gain == 0.0 {
    -@double.infinity
  } else {
    10.0 * @math.log10(cum_gain)
  }
  Ok({
    freq_hz,
    total_noise_factor: total_f,
    total_noise_figure_db: 10.0 * @math.log10(total_f),
    total_available_gain: cum_gain,
    total_available_gain_db: total_gain_db,
    stages,
  })
}
