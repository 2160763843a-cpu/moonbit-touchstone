///|
/// Return loss in dB for a reflection coefficient `gamma` (usually S11):
/// `-20 * log10(|gamma|)`. A perfect match (`|gamma| = 0`) gives
/// positive infinity; `|gamma| = 0.1` gives exactly 20 dB.
pub fn return_loss_db(gamma : Complex) -> Double {
  let magnitude = gamma.abs()
  if magnitude == 0.0 {
    @double.infinity
  } else {
    -20.0 * @math.log10(magnitude)
  }
}

///|
/// Insertion loss in dB for a transmission coefficient (usually S21):
/// `-20 * log10(|s21|)`. An ideal through (`|s21| = 1`) gives 0 dB;
/// `|s21| = 0.5` gives about 6.02 dB.
pub fn insertion_loss_db(transmission : Complex) -> Double {
  let magnitude = transmission.abs()
  if magnitude == 0.0 {
    @double.infinity
  } else {
    -20.0 * @math.log10(magnitude)
  }
}

///|
/// Voltage standing wave ratio for a reflection coefficient `gamma`:
/// `(1 + |gamma|) / (1 - |gamma|)`. `|gamma| = 0.1` gives about 1.222;
/// total reflection (`|gamma| >= 1`) gives positive infinity.
pub fn vswr(gamma : Complex) -> Double {
  let magnitude = gamma.abs()
  if magnitude >= 1.0 {
    @double.infinity
  } else {
    (1.0 + magnitude) / (1.0 - magnitude)
  }
}

///|
/// Return loss in dB at frequency point `index`, from S11.
/// The network is converted to S parameters first if needed.
pub fn Network::return_loss_at(
  self : Network,
  index : Int32,
) -> Result[Double, String] {
  let s = match self.to_s() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  match s.param_at(index, 0, 0) {
    Some(s11) => Ok(return_loss_db(s11))
    None => Err("frequency point index \{index} out of range")
  }
}

///|
/// Insertion loss in dB at frequency point `index`, from S21.
/// Requires a 2-port network; converted to S parameters first if needed.
pub fn Network::insertion_loss_at(
  self : Network,
  index : Int32,
) -> Result[Double, String] {
  if self.ports != 2 {
    return Err("insertion loss requires a 2-port network")
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  match s.param_at(index, 1, 0) {
    Some(s21) => Ok(insertion_loss_db(s21))
    None => Err("frequency point index \{index} out of range")
  }
}

///|
/// VSWR at frequency point `index`, from S11.
/// The network is converted to S parameters first if needed.
pub fn Network::vswr_at(
  self : Network,
  index : Int32,
) -> Result[Double, String] {
  let s = match self.to_s() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  match s.param_at(index, 0, 0) {
    Some(s11) => Ok(vswr(s11))
    None => Err("frequency point index \{index} out of range")
  }
}

///|
/// Approximate group delay in seconds at frequency point `index`, from
/// the phase slope of S21: `tau = -d(phi)/d(omega)`. Uses a central
/// difference for interior points and a one-sided difference at the
/// ends, with phase differences unwrapped into `(-pi, pi]`. The result
/// is only meaningful when adjacent points are close enough that the
/// true phase step between them is below 180 degrees. Returns an error
/// when S21 is zero at either frequency point used by the difference,
/// since the phase of S21 = 0 is undefined.
pub fn Network::group_delay_at(
  self : Network,
  index : Int32,
) -> Result[Double, String] {
  if self.ports != 2 {
    return Err("group delay requires a 2-port network")
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  group_delay_on_s(s, index)
}

///|
fn group_delay_on_s(s : Network, index : Int32) -> Result[Double, String] {
  let count = s.point_count()
  if count < 2 {
    return Err("group delay requires at least 2 frequency points")
  }
  if index < 0 || index >= count {
    return Err("frequency point index \{index} out of range")
  }
  if index == 0 || index == count - 1 {
    let (lo, hi) = if index == 0 { (0, 1) } else { (count - 2, count - 1) }
    let s21_lo = s.matrices[lo][1][0]
    let s21_hi = s.matrices[hi][1][0]
    if s21_lo.abs() < 1.0e-300 || s21_hi.abs() < 1.0e-300 {
      return Err(
        "group delay is undefined when S21 is zero at points \{lo} or \{hi}",
      )
    }
    let delta_phase = wrap_angle(s21_hi.arg() - s21_lo.arg())
    let delta_omega = 2.0 * PI * (s.freqs[hi] - s.freqs[lo])
    if delta_omega == 0.0 {
      return Err("duplicate frequency points: group delay is undefined")
    }
    return Ok(-delta_phase / delta_omega)
  }
  let lo = index - 1
  let hi = index + 1
  let s21_lo = s.matrices[lo][1][0]
  let s21_mid = s.matrices[index][1][0]
  let s21_hi = s.matrices[hi][1][0]
  if s21_lo.abs() < 1.0e-300 ||
    s21_mid.abs() < 1.0e-300 ||
    s21_hi.abs() < 1.0e-300 {
    return Err("group delay is undefined when S21 is zero near point \{index}")
  }
  // Unwrap each adjacent step separately into (-pi, pi] so per-step phase
  // shifts between 90 and 180 degrees do not alias across the 2-step span.
  let phase_lo = s21_lo.arg()
  let phase_mid = s21_mid.arg()
  let phase_hi = s21_hi.arg()
  let delta_phase = wrap_angle(phase_mid - phase_lo) +
    wrap_angle(phase_hi - phase_mid)
  let delta_omega = 2.0 * PI * (s.freqs[hi] - s.freqs[lo])
  if delta_omega == 0.0 {
    return Err("duplicate frequency points: group delay is undefined")
  }
  Ok(-delta_phase / delta_omega)
}

///|
/// Group delay in seconds at every frequency point; see
/// `group_delay_at` for the approximation used.
pub fn Network::group_delays(self : Network) -> Result[Array[Double], String] {
  if self.ports != 2 {
    return Err("group delay requires a 2-port network")
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let result : Array[Double] = []
  for i in 0..<s.point_count() {
    match group_delay_on_s(s, i) {
      Ok(v) => result.push(v)
      Err(e) => return Err(e)
    }
  }
  Ok(result)
}

///|
/// Wrap an angle in radians into `(-pi, pi]`.
fn wrap_angle(angle : Double) -> Double {
  @math.atan2(@math.sin(angle), @math.cos(angle))
}
