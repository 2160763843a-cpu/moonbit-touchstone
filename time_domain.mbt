///|
/// Time-domain response derived from a frequency-domain S-parameter
/// sweep. `dt` is the sample spacing in seconds; `impulse` and `step`
/// have the same length as `times`.
#derive(Debug)
pub(all) struct TimeDomainResponse {
  dt : Double
  times : Array[Double]
  impulse : Array[Double]
  step : Array[Double]
}

///|
/// Export the time-domain response as CSV with columns
/// `time_s,impulse,step`, one row per time sample.
pub fn TimeDomainResponse::to_csv(self : TimeDomainResponse) -> String {
  let builder = StringBuilder()
  builder.write_string("time_s,impulse,step\n")
  for i, time in self.times {
    builder.write_string(
      "\{format_number(time)},\{format_number(self.impulse[i])},\{format_number(self.step[i])}\n",
    )
  }
  builder.to_string()
}

///|
/// Hard upper bound on FFT size for `inverse_fft` and `time_domain_response`,
/// preventing `Int32` overflow and unbounded memory allocation.
pub const MAX_FFT_SIZE : Int32 = 65536

///|
/// Check whether `n` is a positive power of two.
fn is_power_of_two(n : Int32) -> Bool {
  if n <= 0 {
    return false
  }
  let mut value = n
  while value % 2 == 0 {
    value /= 2
  }
  value == 1
}

///|
/// Iterative in-place radix-2 inverse FFT (positive exponent, unscaled).
/// Input length must be a positive power of two.
fn inverse_fft_iterative(values : Array[Complex]) -> Array[Complex] {
  let n = values.length()
  let buf : Array[Complex] = Array::makei(n, fn(i) { values[i] })
  // Bit-reversal permutation.
  let mut j = 0
  for i in 1..<n {
    let mut bit = n / 2
    while j >= bit {
      j -= bit
      bit /= 2
    }
    j += bit
    if i < j {
      let tmp = buf[i]
      buf[i] = buf[j]
      buf[j] = tmp
    }
  }
  let mut len = 2
  while len <= n {
    let half = len / 2
    let step_angle = 2.0 * PI / len.to_double()
    let mut start = 0
    while start < n {
      for k in 0..<half {
        let twiddle = Complex::from_polar(1.0, step_angle * k.to_double())
        let u = buf[start + k]
        let v = twiddle * buf[start + k + half]
        buf[start + k] = u + v
        buf[start + k + half] = u - v
      }
      start += len
    }
    len *= 2
  }
  buf
}

///|
/// Inverse discrete Fourier transform of a complex spectrum:
/// `x[n] = (1/N) * sum_k X[k] * exp(+j*2*pi*k*n/N)`.
/// Only power-of-two lengths up to `MAX_FFT_SIZE` are supported; returns
/// an error for other lengths.
pub fn inverse_fft(spectrum : Array[Complex]) -> Result[Array[Complex], String] {
  let n = spectrum.length()
  if !is_power_of_two(n) {
    return Err("inverse FFT length must be a positive power of two, got \{n}")
  }
  if n > MAX_FFT_SIZE {
    return Err("inverse FFT length \{n} exceeds maximum \{MAX_FFT_SIZE}")
  }
  let transformed = inverse_fft_iterative(spectrum)
  let inv_n = 1.0 / n.to_double()
  Ok(Array::makei(n, fn(i) { transformed[i].scale(inv_n) }))
}

///|
/// Compute the impulse and step response of one S-parameter entry
/// `matrix[row][col]` by inverse FFT.
///
/// The sweep must have strictly increasing non-negative frequencies. A
/// uniform frequency grid with spacing `freq_step_hz` is used; when the
/// option is omitted the average spacing `(f_max-f_min)/(count-1)` is
/// used, which recovers the exact spacing of a uniform sweep. If the
/// source sweep is nonuniform, each uniform grid point inside the source
/// range is obtained by linear interpolation (`interpolate_at`); grid
/// points below the source's lowest frequency are zero-filled. Positive
/// frequencies are completed with conjugate negative frequencies
/// (`H[-f] = conj(H[f])`) before the radix-2 IFFT, so the impulse response
/// is real. The sample interval is `dt = 1/(N*freq_step_hz)` where `N` is
/// the FFT length, and the step response is the cumulative sum of the
/// impulse response. An ideal delay line peaks near its delay time; an
/// ideal through peaks at `t = 0`.
pub fn Network::time_domain_response(
  self : Network,
  row~ : Int32 = 0,
  col~ : Int32 = 0,
  freq_step_hz? : Double,
) -> Result[TimeDomainResponse, String] {
  if row < 0 || row >= self.ports || col < 0 || col >= self.ports {
    return Err(
      "parameter index (\{row}, \{col}) out of range for a \{self.ports}-port network",
    )
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let count = s.point_count()
  if count < 2 {
    return Err("time-domain response requires at least 2 frequency points")
  }
  for i in 1..<count {
    if s.freqs[i] <= s.freqs[i - 1] {
      return Err(
        "time-domain response requires strictly increasing frequencies (point \{i - 1} is \{s.freqs[i - 1]} Hz, point \{i} is \{s.freqs[i]} Hz)",
      )
    }
  }
  let f_min = s.freqs[0]
  let f_max = s.freqs[count - 1]
  if f_min < 0.0 || !f_min.is_finite() || !f_max.is_finite() {
    return Err("time-domain response requires finite non-negative frequencies")
  }
  if f_max <= 0.0 {
    return Err("time-domain response requires a positive maximum frequency")
  }
  let step = match freq_step_hz {
    Some(value) =>
      if value <= 0.0 || !value.is_finite() {
        return Err(
          "frequency step must be positive and finite, got \{value} Hz",
        )
      } else {
        value
      }
    None => (f_max - f_min) / (count - 1).to_double()
  }
  if step <= 0.0 || !step.is_finite() {
    return Err("frequency step must be positive and finite")
  }
  let ratio = f_max / step
  let max_k = (MAX_FFT_SIZE - 1) / 2
  if !ratio.is_finite() || ratio > max_k.to_double() + 1.0e-9 {
    return Err(
      "time-domain FFT size would exceed maximum \{MAX_FFT_SIZE} (f_max/freq_step_hz = \{ratio}); use a larger freq_step_hz",
    )
  }
  let k_max = if (ratio - ratio.round()).abs() < 1.0e-9 {
    ratio.round().to_int()
  } else {
    ratio.floor().to_int()
  }
  if k_max < 1 {
    return Err("frequency grid has no positive-frequency points")
  }
  if 2 * k_max + 1 > MAX_FFT_SIZE {
    return Err(
      "time-domain FFT size would exceed maximum \{MAX_FFT_SIZE}; use a larger freq_step_hz",
    )
  }
  let mut n = 1
  while n < 2 * k_max + 1 {
    n *= 2
  }
  let spectrum : Array[Complex] = Array::makei(n, fn(_) { Complex::zero() })
  let tol = if f_max > 1.0 { f_max * 1.0e-9 } else { 1.0e-9 }
  for k in 0..<(k_max + 1) {
    let f = k.to_double() * step
    if f >= f_min - tol && f <= f_max + tol {
      let query = if f < f_min { f_min } else if f > f_max { f_max } else { f }
      let value = match s.interpolate_at(query) {
        Ok(matrix) => matrix[row][col]
        Err(message) => return Err(message)
      }
      let sample = if k == 0 { Complex::new(value.re, 0.0) } else { value }
      spectrum[k] = sample
      if k >= 1 {
        spectrum[n - k] = sample.conj()
      }
    }
  }
  let samples = match inverse_fft(spectrum) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let dt = 1.0 / (n.to_double() * step)
  let times = Array::makei(n, fn(i) { i.to_double() * dt })
  let impulse = Array::makei(n, fn(i) { samples[i].re })
  let step_response : Array[Double] = Array::makei(n, fn(_) { 0.0 })
  let mut cumulative = 0.0
  for i in 0..<n {
    cumulative += impulse[i]
    step_response[i] = cumulative
  }
  Ok({ dt, times, impulse, step: step_response, })
}

///|
/// Time-Domain Reflectometry (TDR) impedance profile derived from the
/// port reflection step response `rho(t)` (`S[port][port]`) and port
/// reference impedance `z0`: `Z(t) = z0 * (1 + rho(t)) / (1 - rho(t))`.
///
/// - `dt`: time sample spacing in seconds.
/// - `z0`: reference impedance of the probed port in ohms.
/// - `velocity_m_per_s`: propagation velocity in m/s when provided.
/// - `times`: sample times in seconds (`0, dt, 2*dt, ...`).
/// - `distances`: one-way physical distance `d(t) = velocity * t / 2` in
///   meters when `velocity_m_per_s` is provided (accounting for round-trip
///   reflection travel time), or `None` otherwise.
/// - `step`: reflection step response `rho(t)` at each sample.
/// - `impedance`: apparent impedance `Z(t)` in ohms at each sample. At
///   open-circuit singularities (`|1 - rho| <= 1e-12`), `impedance[i]` is
///   `+inf` (or `-inf` if `1 + rho < 0`) rather than aborting the profile.
#derive(Debug)
pub(all) struct TdrProfile {
  dt : Double
  z0 : Double
  velocity_m_per_s : Double?
  times : Array[Double]
  distances : Array[Double]?
  step : Array[Double]
  impedance : Array[Double]
}

///|
/// Export the TDR impedance profile as CSV.
///
/// When `distances` is `None`, emits `time_s,step,impedance_ohm`.
/// When `distances` is `Some(_)`, emits
/// `time_s,distance_m,step,impedance_ohm`. Singular open-circuit points
/// render as `inf` / `-inf`.
pub fn TdrProfile::to_csv(self : TdrProfile) -> String {
  let builder = StringBuilder()
  match self.distances {
    Some(dists) => {
      builder.write_string("time_s,distance_m,step,impedance_ohm\n")
      for i, time in self.times {
        builder.write_string(
          "\{format_csv_number(time)},\{format_csv_number(dists[i])},\{format_csv_number(self.step[i])},\{format_csv_number(self.impedance[i])}\n",
        )
      }
    }
    None => {
      builder.write_string("time_s,step,impedance_ohm\n")
      for i, time in self.times {
        builder.write_string(
          "\{format_csv_number(time)},\{format_csv_number(self.step[i])},\{format_csv_number(self.impedance[i])}\n",
        )
      }
    }
  }
  builder.to_string()
}

///|
/// Compute the Time-Domain Reflectometry (TDR) impedance profile looking
/// into 0-based port `port` (default port 1).
///
/// Uses `time_domain_response(row=port, col=port, freq_step_hz?)` to obtain
/// the step response `rho(t)` and maps each sample to
/// `Z(t) = z0 * (1 + rho(t)) / (1 - rho(t))`, where `z0` is the port's
/// reference impedance (`reference_impedances[port]` or `self.z0`).
/// When `velocity_m_per_s` (propagation velocity in m/s, positive and
/// finite) is supplied, `distances` is populated with the one-way distance
/// `d(t) = velocity_m_per_s * t / 2`.
///
/// Note: accurate absolute impedance plateaus require low-frequency / DC
/// coverage in the sweep (missing frequencies below `f_min` are zero-filled
/// by `time_domain_response`) and a sweep spacing `freq_step_hz` small
/// enough that round-trip reflections fall before `T/2 = 1/(2*freq_step_hz)`.
/// Errors for mixed-mode networks (call `to_single_ended()` first),
/// out-of-range `port`, non-positive `z0`, non-positive/non-finite
/// `velocity_m_per_s`, or invalid frequency grids.
pub fn Network::tdr_profile(
  self : Network,
  port~ : Int32 = 0,
  freq_step_hz? : Double,
  velocity_m_per_s? : Double,
) -> Result[TdrProfile, String] {
  if self.is_mixed_mode() {
    return Err(
      "tdr_profile requires single-ended parameters; call to_single_ended() first",
    )
  }
  if port < 0 || port >= self.ports {
    return Err(
      "port index \{port} out of range for a \{self.ports}-port network",
    )
  }
  let port_z0 = match self.reference_impedances.get(port) {
    Some(value) => value
    None => self.z0
  }
  if port_z0 <= 0.0 || !port_z0.is_finite() {
    return Err(
      "port \{port + 1} reference impedance must be positive and finite, got \{port_z0}",
    )
  }
  match velocity_m_per_s {
    Some(v) =>
      if v <= 0.0 || !v.is_finite() {
        return Err(
          "propagation velocity must be positive and finite, got \{v} m/s",
        )
      }
    None => ()
  }
  let td = match self.time_domain_response(row=port, col=port, freq_step_hz?) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let n = td.times.length()
  let impedance : Array[Double] = Array::makei(n, fn(i) {
    let rho = td.step[i]
    let denom = 1.0 - rho
    if denom.abs() <= 1.0e-12 {
      let numer = 1.0 + rho
      if numer > 0.0 {
        @double.infinity
      } else if numer < 0.0 {
        -@double.infinity
      } else {
        0.0 / 0.0
      }
    } else {
      port_z0 * (1.0 + rho) / denom
    }
  })
  let distances : Array[Double]? = match velocity_m_per_s {
    Some(v) => Some(Array::makei(n, fn(i) { 0.5 * v * td.times[i] }))
    None => None
  }
  Ok({
    dt: td.dt,
    z0: port_z0,
    velocity_m_per_s,
    times: td.times,
    distances,
    step: td.step,
    impedance,
  })
}
