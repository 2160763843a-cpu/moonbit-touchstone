///|
/// Linearly interpolated parameter matrix at `freq_hz`, interpolating
/// each complex entry between the two surrounding frequency points.
///
/// The dataset frequencies must be strictly increasing (as in a normal
/// VNA sweep). An exact frequency-point hit returns that point's matrix
/// unchanged. Frequencies outside the swept range are an error:
/// extrapolation of measured S parameters is rarely meaningful, so the
/// caller must decide explicitly instead of getting silent guesses.
pub fn Network::interpolate_at(
  self : Network,
  freq_hz : Double,
) -> Result[Array[Array[Complex]], String] {
  let count = self.point_count()
  if count == 0 {
    return Err("cannot interpolate an empty dataset")
  }
  if !freq_hz.is_finite() {
    return Err("interpolation frequency must be finite, got \{freq_hz}")
  }
  for i in 1..<count {
    if self.freqs[i] <= self.freqs[i - 1] {
      return Err(
        "cannot interpolate: frequencies are not strictly increasing (point \{i - 1} is \{self.freqs[i - 1]} Hz, point \{i} is \{self.freqs[i]} Hz)",
      )
    }
  }
  let lo = self.freqs[0]
  let hi = self.freqs[count - 1]
  if freq_hz < lo || freq_hz > hi {
    return Err(
      "cannot interpolate at \{freq_hz} Hz: outside the swept range \{lo} Hz to \{hi} Hz (extrapolation is not supported)",
    )
  }
  if count == 1 {
    // Range check above already ensured freq_hz == the only point.
    return Ok(self.matrices[0])
  }
  // Find the segment [freqs[i], freqs[i + 1]] containing freq_hz.
  // Datasets here are small (VNA sweeps), a linear scan is fine and
  // keeps the code obviously correct.
  let mut segment = count - 2
  for i in 0..<(count - 1) {
    if freq_hz <= self.freqs[i + 1] {
      segment = i
      break
    }
  }
  if freq_hz == self.freqs[segment] {
    return Ok(self.matrices[segment])
  }
  if freq_hz == self.freqs[segment + 1] {
    return Ok(self.matrices[segment + 1])
  }
  let f0 = self.freqs[segment]
  let f1 = self.freqs[segment + 1]
  let t = (freq_hz - f0) / (f1 - f0)
  let a = self.matrices[segment]
  let b = self.matrices[segment + 1]
  Ok(
    a.mapi(fn(row, entries) {
      entries.mapi(fn(col, value) {
        // Complex linear interpolation: a + t * (b - a).
        value + (b[row][col] - value).scale(t)
      })
    }),
  )
}

///|
/// Single interpolated parameter value at `freq_hz`, response port
/// `row + 1`, excitation port `col + 1` (both 0-based).
/// See `interpolate_at` for the interpolation rules.
pub fn Network::param_interpolated_at(
  self : Network,
  freq_hz : Double,
  row : Int32,
  col : Int32,
) -> Result[Complex, String] {
  if row < 0 || row >= self.ports || col < 0 || col >= self.ports {
    return Err(
      "parameter index (\{row}, \{col}) out of range for a \{self.ports}-port network",
    )
  }
  match self.interpolate_at(freq_hz) {
    Ok(matrix) => Ok(matrix[row][col])
    Err(message) => Err(message)
  }
}

///|
/// Resample the network onto new frequency points (Hz) by linear
/// interpolation, keeping ports, reference impedance and parameter
/// kind. This is how datasets measured on different sweeps are aligned
/// before cascading or comparison. Every target frequency must lie
/// inside the swept range; see `interpolate_at`.
pub fn Network::resample(
  self : Network,
  freqs_hz : Array[Double],
) -> Result[Network, String] {
  for i in 1..<freqs_hz.length() {
    if freqs_hz[i] <= freqs_hz[i - 1] {
      return Err(
        "resample target frequencies must be strictly increasing (point \{i})",
      )
    }
  }
  let matrices : Array[Array[Array[Complex]]] = []
  for freq in freqs_hz {
    match self.interpolate_at(freq) {
      Ok(matrix) => matrices.push(matrix)
      Err(message) => return Err(message)
    }
  }
  Ok({ ..self, freqs: freqs_hz, matrices, })
}
