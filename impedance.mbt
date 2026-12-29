///|
/// Input impedance in ohms from a reflection coefficient `gamma`
/// referenced to `z0` ohms: `Zin = z0 * (1 + gamma) / (1 - gamma)`.
///
/// Known values in a 50 ohm system: matched load `gamma = 0` gives
/// 50 ohms, a 100 ohm load (`gamma = 1/3`) gives 100 ohms, a short
/// (`gamma = -1`) gives 0. An open circuit (`gamma = 1`) has infinite
/// impedance and returns an error instead of infinity, so callers do
/// not silently propagate non-finite values into reports.
pub fn input_impedance(gamma : Complex, z0 : Double) -> Result[Complex, String] {
  if z0 <= 0.0 || !z0.is_finite() {
    return Err("reference impedance must be positive, got \{z0}")
  }
  let denominator = Complex::one() - gamma
  if denominator.abs() < 1.0e-300 {
    return Err("input impedance is infinite for gamma = 1 (open circuit)")
  }
  Ok(((Complex::one() + gamma) / denominator).scale(z0))
}

///|
/// Reflection coefficient of a load impedance `zin` (ohms) in a system
/// referenced to `z0` ohms: `gamma = (zin - z0) / (zin + z0)`.
/// Inverse of `input_impedance`. A 100 ohm load in a 50 ohm system
/// gives `gamma = 1/3`; a short gives `-1`; a matched load gives `0`.
pub fn reflection_coefficient(
  zin : Complex,
  z0 : Double,
) -> Result[Complex, String] {
  if z0 <= 0.0 || !z0.is_finite() {
    return Err("reference impedance must be positive, got \{z0}")
  }
  let z0_complex = Complex::real(z0)
  let denominator = zin + z0_complex
  if denominator.abs() < 1.0e-300 {
    return Err(
      "reflection coefficient is undefined for zin = -z0 (singular load)",
    )
  }
  Ok((zin - z0_complex) / denominator)
}

///|
/// Normalized impedance `zin / z0`, the quantity plotted on a Smith
/// chart's resistance/reactance grid. A 100 ohm load in a 50 ohm
/// system normalizes to `2 + 0i`.
pub fn normalized_impedance(zin : Complex, z0 : Double) -> Complex {
  zin.div_real(z0)
}

///|
/// Input impedance in ohms at frequency point `index`, looking into
/// port `port + 1` (0-based `port`, default port 1) with the other
/// port terminated in the reference impedance: this is
/// `z0 * (1 + Sii) / (1 - Sii)` from the diagonal S parameter.
/// The network is converted to S parameters first if needed.
pub fn Network::input_impedance_at(
  self : Network,
  index : Int32,
  port~ : Int32 = 0,
) -> Result[Complex, String] {
  if port < 0 || port >= self.ports {
    return Err(
      "port index \{port} out of range for a \{self.ports}-port network",
    )
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let port_z0 = match s.reference_impedances.get(port) {
    Some(value) => value
    None => s.z0
  }
  match s.param_at(index, port, port) {
    Some(gamma) => input_impedance(gamma, port_z0)
    None => Err("frequency point index \{index} out of range")
  }
}

///|
/// Smith-chart trajectory data as CSV text, one row per frequency
/// point: `freq_hz,gamma_re,gamma_im,zin_re,zin_im,znorm_re,znorm_im`
/// where `gamma` is S11, `zin` the input impedance in ohms looking
/// into port 1, and `znorm` the normalized impedance `zin / z0`.
/// Plotting `gamma_re`/`gamma_im` traces the reflection-coefficient
/// locus on the Smith chart; `znorm` feeds resistance/reactance grids.
/// Points where the impedance is infinite (S11 = 1, open circuit) get
/// `inf` impedance columns rather than aborting the whole export.
pub fn Network::smith_chart_csv(self : Network) -> Result[String, String] {
  let s = match self.to_s() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let builder = StringBuilder()
  builder.write_string(
    "freq_hz,gamma_re,gamma_im,zin_re,zin_im,znorm_re,znorm_im\n",
  )
  let port0_z0 = match s.reference_impedances.get(0) {
    Some(value) => value
    None => s.z0
  }
  for i, matrix in s.matrices {
    let gamma = matrix[0][0]
    let (zin_re, zin_im, znorm_re, znorm_im) = match
      input_impedance(gamma, port0_z0) {
      Ok(zin) => {
        let znorm = normalized_impedance(zin, port0_z0)
        (
          format_csv_number(zin.re),
          format_csv_number(zin.im),
          format_csv_number(znorm.re),
          format_csv_number(znorm.im),
        )
      }
      Err(_) => ("inf", "0", "inf", "0")
    }
    builder.write_string(
      "\{format_csv_number(s.freqs[i])},\{format_csv_number(gamma.re)},\{format_csv_number(gamma.im)},\{zin_re},\{zin_im},\{znorm_re},\{znorm_im}\n",
    )
  }
  Ok(builder.to_string())
}

///|
fn format_csv_number(value : Double) -> String {
  if value.is_finite() {
    value.to_string()
  } else if value.is_pos_inf() {
    "inf"
  } else if value.is_neg_inf() {
    "-inf"
  } else {
    "nan"
  }
}
