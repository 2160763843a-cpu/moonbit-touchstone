///|
/// Convert this network to another parameter kind (`S`, `Y`, `Z`, `H` or
/// `G`), keeping frequencies and reference impedance. H and G are only
/// defined for 2-port networks. Returns an error if a required matrix
/// inversion is singular or a conversion denominator vanishes (for
/// example the Z matrix of an ideal through connection does not exist).
pub fn Network::to_kind(
  self : Network,
  kind : ParamKind,
) -> Result[Network, String] {
  if self.kind == kind {
    return Ok(self)
  }
  if self.is_mixed_mode() {
    match kind {
      S | Y | Z => ()
      H | G =>
        return Err(
          "cannot convert mixed-mode network to \{kind.name()} parameters (only S, Y, and Z are supported)",
        )
    }
    let se = match self.to_single_ended() {
      Ok(v) => v
      Err(message) => return Err(message)
    }
    let converted = match se.to_kind(kind) {
      Ok(v) => v
      Err(message) => return Err(message)
    }
    return converted.to_mixed_mode(self.mixed_mode_order)
  }
  if !self.has_uniform_reference() {
    return Err(
      "cannot convert parameter kind: per-port reference impedances are only supported for S-parameter data",
    )
  }
  let matrices : Array[Array[Array[Complex]]] = []
  for i, matrix in self.matrices {
    match convert_matrix(matrix, self.kind, kind, self.z0) {
      Ok(converted) => matrices.push(converted)
      Err(message) =>
        return Err(
          "cannot convert \{self.kind.name()} to \{kind.name()} at frequency point \{i} (\{self.freqs[i]} Hz): \{message}",
        )
    }
  }
  Ok({ ..self, kind, matrices, noise: [], })
}

///|
/// Convert to S parameters referenced to `self.z0`.
pub fn Network::to_s(self : Network) -> Result[Network, String] {
  self.to_kind(S)
}

///|
/// Convert to Y (admittance) parameters in siemens.
pub fn Network::to_y(self : Network) -> Result[Network, String] {
  self.to_kind(Y)
}

///|
/// Convert to Z (impedance) parameters in ohms.
pub fn Network::to_z(self : Network) -> Result[Network, String] {
  self.to_kind(Z)
}

///|
/// Convert to H (hybrid) parameters, 2-port networks only.
pub fn Network::to_h(self : Network) -> Result[Network, String] {
  self.to_kind(H)
}

///|
/// Convert to G (inverse hybrid) parameters, 2-port networks only.
pub fn Network::to_g(self : Network) -> Result[Network, String] {
  self.to_kind(G)
}

///|
/// Convert a single parameter matrix between S/Y/Z/H/G kinds.
/// `z0` is the reference impedance in ohms. S/Y/Z formulas use normalized
/// matrices `z = Z / z0` and `y = Y * z0`:
/// `S = (z - I)(z + I)^-1`, `z = (I + S)(I - S)^-1`,
/// `S = (I - y)(I + y)^-1`, `y = (I - S)(I + S)^-1`.
/// H and G are 2-port only; H/G↔Z/Y conversions are performed through S
/// so every pair of kinds is supported.
pub fn convert_matrix(
  matrix : Array[Array[Complex]],
  from : ParamKind,
  to : ParamKind,
  z0 : Double,
) -> Result[Array[Array[Complex]], String] {
  let n = matrix.length()
  if n == 0 {
    return Err("parameter matrix must be a non-empty square matrix")
  }
  for row in matrix {
    if row.length() != n {
      return Err(
        "parameter matrix must be square with equal row lengths (ragged matrix)",
      )
    }
  }
  if z0 <= 0.0 || !z0.is_finite() {
    return Err("reference impedance must be positive and finite, got \{z0}")
  }
  if from == to {
    return Ok(matrix)
  }
  let identity = identity_matrix(n)
  match (from, to) {
    (S, Z) => {
      // z = (I + S)(I - S)^-1, then un-normalize.
      let inv = match matrix_inverse(matrix_sub(identity, matrix)) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(matrix_scale(matrix_mul(matrix_add(identity, matrix), inv), z0))
    }
    (Z, S) => {
      let z = matrix_scale(matrix, 1.0 / z0)
      let inv = match matrix_inverse(matrix_add(z, identity)) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(matrix_mul(matrix_sub(z, identity), inv))
    }
    (S, Y) => {
      // y = (I - S)(I + S)^-1, then un-normalize.
      let inv = match matrix_inverse(matrix_add(identity, matrix)) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(matrix_scale(matrix_mul(matrix_sub(identity, matrix), inv), 1.0 / z0))
    }
    (Y, S) => {
      let y = matrix_scale(matrix, z0)
      let inv = match matrix_inverse(matrix_add(identity, y)) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(matrix_mul(matrix_sub(identity, y), inv))
    }
    (Z, Y) | (Y, Z) => matrix_inverse(matrix)
    (S, H) => s_to_h(matrix, z0)
    (H, S) => h_to_s(matrix, z0)
    (S, G) => s_to_g(matrix, z0)
    (G, S) => g_to_s(matrix, z0)
    (H, G) | (G, H) => {
      if !is_two_by_two(matrix) {
        return Err("H/G parameters are only defined for 2-port networks")
      }
      // G is the 2x2 matrix inverse of H (and vice versa) in physical units;
      // use the unit-invariant 2x2 inverse so mixed ohm/siemens entries do not
      // trigger false singularity across row scales.
      invert_two_by_two(matrix)
    }
    (H, Z) | (H, Y) | (G, Z) | (G, Y) => {
      let s = match convert_matrix(matrix, from, S, z0) {
        Ok(v) => v
        Err(message) => return Err(message)
      }
      convert_matrix(s, S, to, z0)
    }
    (Z, H) | (Y, H) | (Z, G) | (Y, G) => {
      let s = match convert_matrix(matrix, from, S, z0) {
        Ok(v) => v
        Err(message) => return Err(message)
      }
      convert_matrix(s, S, to, z0)
    }
    _ => Err("unsupported parameter conversion")
  }
}

///|
/// Convert a 2-port S matrix to its ABCD (chain) matrix, referenced to
/// `z0` ohms. The ABCD matrix relates port voltages/currents as
/// `[V1; I1] = [[A, B], [C, D]] [V2; -I2]`, which makes cascading a
/// plain matrix multiplication. Errors when `S21` is zero (no
/// transmission), where the ABCD representation does not exist.
pub fn s_to_abcd(
  s : Array[Array[Complex]],
  z0 : Double,
) -> Result[Array[Array[Complex]], String] {
  if !is_two_by_two(s) {
    return Err("ABCD parameters are only defined for a 2x2 2-port S matrix")
  }
  if z0 <= 0.0 || !z0.is_finite() {
    return Err("reference impedance must be positive and finite, got \{z0}")
  }
  let s11 = s[0][0]
  let s12 = s[0][1]
  let s21 = s[1][0]
  let s22 = s[1][1]
  if s21.abs() < 1.0e-300 {
    return Err("cannot convert to ABCD: S21 is zero (no transmission)")
  }
  let one = Complex::one()
  let denom = s21.scale(2.0)
  let a = ((one + s11) * (one - s22) + s12 * s21) / denom
  let b = ((one + s11) * (one + s22) - s12 * s21).scale(z0) / denom
  let c = ((one - s11) * (one - s22) - s12 * s21).div_real(z0) / denom
  let d = ((one - s11) * (one + s22) + s12 * s21) / denom
  Ok([[a, b], [c, d]])
}

///|
/// Convert a 2-port ABCD (chain) matrix back to an S matrix referenced
/// to `z0` ohms. Inverse of `s_to_abcd`.
pub fn abcd_to_s(
  abcd : Array[Array[Complex]],
  z0 : Double,
) -> Result[Array[Array[Complex]], String] {
  if !is_two_by_two(abcd) {
    return Err("ABCD parameters are only defined for a 2x2 2-port matrix")
  }
  if z0 <= 0.0 || !z0.is_finite() {
    return Err("reference impedance must be positive and finite, got \{z0}")
  }
  let a = abcd[0][0]
  let b = abcd[0][1]
  let c = abcd[1][0]
  let d = abcd[1][1]
  let b_over_z0 = b.div_real(z0)
  let c_times_z0 = c.scale(z0)
  let denom = a + b_over_z0 + c_times_z0 + d
  if denom.abs() < 1.0e-300 {
    return Err("cannot convert ABCD to S: denominator is zero")
  }
  let s11 = (a + b_over_z0 - c_times_z0 - d) / denom
  let s12 = (a * d - b * c).scale(2.0) / denom
  let s21 = Complex::real(2.0) / denom
  let s22 = (-a + b_over_z0 - c_times_z0 + d) / denom
  Ok([[s11, s12], [s21, s22]])
}

///|
/// Cascade two 2-port networks: the signal passes through `self` first,
/// then `other`. Both must share the same frequency points; if `other`
/// uses a different reference impedance it is renormalized to
/// `self.z0` first. The result is an S-parameter network at `self.z0`.
pub fn Network::cascade(
  self : Network,
  other : Network,
) -> Result[Network, String] {
  if self.ports != 2 || other.ports != 2 {
    return Err("cascade is only defined for 2-port networks")
  }
  if self.is_mixed_mode() || other.is_mixed_mode() {
    return Err(
      "cascade requires single-ended networks; call to_single_ended() first",
    )
  }
  if !self.has_uniform_reference() || !other.has_uniform_reference() {
    return Err("cascade requires uniform reference impedances")
  }
  if self.point_count() != other.point_count() {
    return Err(
      "cannot cascade: frequency point counts differ (\{self.point_count()} vs \{other.point_count()})",
    )
  }
  for i in 0..<self.point_count() {
    let f1 = self.freqs[i]
    let f2 = other.freqs[i]
    let tolerance = if f1 > 1.0 { f1 * 1.0e-9 } else { 1.0e-9 }
    if (f1 - f2).abs() > tolerance {
      return Err(
        "cannot cascade: frequency mismatch at point \{i} (\{f1} Hz vs \{f2} Hz); cascade does not interpolate automatically; use resample first",
      )
    }
  }
  let left = match self.to_s() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let right_result = if other.z0 == self.z0 {
    other.to_s()
  } else {
    other.renormalize(self.z0)
  }
  let right = match right_result {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let matrices : Array[Array[Array[Complex]]] = []
  let one = Complex::one()
  for i in 0..<left.point_count() {
    // Redheffer star product in the S domain: stays well-defined even
    // when S21 = 0 (open switches, isolators, transmission zeros), failing
    // only when the internal reflection loop is singular (1 - S22_A*S11_B = 0).
    let a = left.matrices[i]
    let b = right.matrices[i]
    let denom = one - a[1][1] * b[0][0]
    if denom.abs() <= 1.0e-12 {
      return Err(
        "cascade failed at point \{i}: singular internal reflection (1 - S22_left * S11_right = 0)",
      )
    }
    let s11 = a[0][0] + a[0][1] * b[0][0] * a[1][0] / denom
    let s12 = a[0][1] * b[0][1] / denom
    let s21 = b[1][0] * a[1][0] / denom
    let s22 = b[1][1] + b[1][0] * a[1][1] * b[0][1] / denom
    matrices.push([[s11, s12], [s21, s22]])
  }
  Ok({
    ports: 2,
    z0: left.z0,
    kind: S,
    freqs: left.freqs,
    matrices,
    noise: [],
    reference_impedances: [left.z0, left.z0],
    version: left.version,
    information: [],
    mixed_mode_order: [],
  })
}

///|
/// Re-reference the network to a new reference impedance `new_z0` ohms,
/// returning S parameters at the new impedance. The physical network is
/// unchanged; only the wave definition changes. For example a 100 ohm
/// load has S11 = 1/3 in a 50 ohm system and S11 = 0 renormalized to
/// 100 ohms. Uses the general N-port matrix formula
/// `S' = (S - Gamma I)(I - Gamma S)^-1` with
/// `Gamma = (new_z0 - old_z0)/(new_z0 + old_z0)` uniformly for all
/// port counts `N >= 1` (including 1-port opens and 2-port networks with
/// `S21 = 0`).
pub fn Network::renormalize(
  self : Network,
  new_z0 : Double,
) -> Result[Network, String] {
  if new_z0 <= 0.0 || !new_z0.is_finite() {
    return Err("new reference impedance must be positive, got \{new_z0}")
  }
  if self.is_mixed_mode() {
    return Err(
      "renormalize requires single-ended parameters; call to_single_ended() first",
    )
  }
  if !self.has_uniform_reference() {
    return Err("renormalize requires a uniform reference impedance")
  }
  let s_network = match self.to_s() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  if s_network.z0 == new_z0 {
    return Ok(s_network)
  }
  let matrices : Array[Array[Array[Complex]]] = []
  let gamma = (new_z0 - s_network.z0) / (new_z0 + s_network.z0)
  let n = s_network.ports
  let identity = identity_matrix(n)
  let gamma_identity = matrix_scale(identity, gamma)
  for i, matrix in s_network.matrices {
    let numerator = matrix_sub(matrix, gamma_identity)
    let denominator = matrix_sub(identity, matrix_scale(matrix, gamma))
    let converted = match matrix_inverse(denominator) {
      Ok(inv) => matrix_mul(numerator, inv)
      Err(m) => return Err("renormalize failed at point \{i}: \{m}")
    }
    matrices.push(converted)
  }
  Ok({
    ..s_network,
    z0: new_z0,
    matrices,
    noise: [],
    reference_impedances: Array::make(s_network.ports, new_z0),
  })
}

// ---------------------------------------------------------------------------
// Small dense complex-matrix helpers (internal).
// Matrices are row-major Array[Array[Complex]]; sizes here are 1x1 or 2x2,
// but the helpers are written generically so an N-port extension does not
// need to rewrite them.
// ---------------------------------------------------------------------------

///|
fn identity_matrix(n : Int32) -> Array[Array[Complex]] {
  Array::makei(n, fn(i) {
    Array::makei(n, fn(j) {
      if i == j {
        Complex::one()
      } else {
        Complex::zero()
      }
    })
  })
}

///|
fn matrix_add(
  a : Array[Array[Complex]],
  b : Array[Array[Complex]],
) -> Array[Array[Complex]] {
  a.mapi(fn(i, row) { row.mapi(fn(j, v) { v + b[i][j] }) })
}

///|
fn matrix_sub(
  a : Array[Array[Complex]],
  b : Array[Array[Complex]],
) -> Array[Array[Complex]] {
  a.mapi(fn(i, row) { row.mapi(fn(j, v) { v - b[i][j] }) })
}

///|
fn matrix_scale(
  a : Array[Array[Complex]],
  factor : Double,
) -> Array[Array[Complex]] {
  a.map(fn(row) { row.map(fn(v) { v.scale(factor) }) })
}

///|
fn matrix_mul(
  a : Array[Array[Complex]],
  b : Array[Array[Complex]],
) -> Array[Array[Complex]] {
  let n = a.length()
  Array::makei(n, fn(i) {
    Array::makei(n, fn(j) {
      let mut sum = Complex::zero()
      for k in 0..<n {
        sum = sum + a[i][k] * b[k][j]
      }
      sum
    })
  })
}

///|
/// Unit-invariant 2x2 complex matrix inverse. Used for mixed-unit matrices
/// such as H/G (ohm + siemens) and ABCD (1, ohm, siemens, 1) where `a00*a11`
/// and `a01*a10` are both dimensionless.
fn invert_two_by_two(
  m : Array[Array[Complex]],
) -> Result[Array[Array[Complex]], String] {
  if !is_two_by_two(m) {
    return Err("matrix must be 2x2")
  }
  for row in m {
    for value in row {
      if !value.re.is_finite() || !value.im.is_finite() {
        return Err("matrix entries must be finite")
      }
    }
  }
  let p1 = m[0][0] * m[1][1]
  let p2 = m[0][1] * m[1][0]
  let det = p1 - p2
  let scale = if p1.abs() > p2.abs() { p1.abs() } else { p2.abs() }
  if scale == 0.0 || det.abs() <= scale * 1.0e-12 {
    return Err("matrix is singular and cannot be inverted")
  }
  Ok([[m[1][1] / det, -m[0][1] / det], [-m[1][0] / det, m[0][0] / det]])
}

///|
/// Matrix inverse via Gauss-Jordan elimination with partial pivoting and
/// per-row relative singularity checks. Returns an error string for a
/// (numerically) singular matrix instead of panicking, so conversions of
/// degenerate networks fail gracefully.
fn matrix_inverse(
  a : Array[Array[Complex]],
) -> Result[Array[Array[Complex]], String] {
  let n = a.length()
  if n == 0 {
    return Err("matrix must be a non-empty square matrix")
  }
  let row_scales : Array[Double] = Array::make(n, 0.0)
  for i, row in a {
    if row.length() != n {
      return Err("matrix must be square with equal row lengths (ragged matrix)")
    }
    let mut row_max = 0.0
    for value in row {
      let mag = value.abs()
      if !mag.is_finite() {
        return Err("matrix entries must be finite")
      }
      if mag > row_max {
        row_max = mag
      }
    }
    if row_max == 0.0 {
      return Err("matrix is singular and cannot be inverted")
    }
    row_scales[i] = row_max
  }
  // Augmented matrix [a | I], mutated in place.
  let aug : Array[Array[Complex]] = Array::makei(n, fn(i) {
    Array::makei(2 * n, fn(j) {
      if j < n {
        a[i][j]
      } else if j - n == i {
        Complex::one()
      } else {
        Complex::zero()
      }
    })
  })
  for col in 0..<n {
    // Scaled partial pivot: pick the row maximizing |aug[row][col]| / row_scales[row].
    let mut pivot = col
    let mut pivot_abs = aug[col][col].abs()
    let mut pivot_rel = pivot_abs / row_scales[col]
    for row in (col + 1)..<n {
      let candidate = aug[row][col].abs()
      let candidate_rel = candidate / row_scales[row]
      if candidate_rel > pivot_rel {
        pivot = row
        pivot_abs = candidate
        pivot_rel = candidate_rel
      }
    }
    if pivot_rel <= 1.0e-12 || pivot_abs == 0.0 {
      return Err("matrix is singular and cannot be inverted")
    }
    if pivot != col {
      let tmp = aug[col]
      aug[col] = aug[pivot]
      aug[pivot] = tmp
      let tmp_scale = row_scales[col]
      row_scales[col] = row_scales[pivot]
      row_scales[pivot] = tmp_scale
    }
    let pivot_value = aug[col][col]
    for j in 0..<(2 * n) {
      aug[col][j] = aug[col][j] / pivot_value
    }
    for row in 0..<n {
      if row != col {
        let factor = aug[row][col]
        if factor.abs() > 0.0 {
          for j in 0..<(2 * n) {
            aug[row][j] = aug[row][j] - factor * aug[col][j]
          }
        }
      }
    }
  }
  Ok(Array::makei(n, fn(i) { Array::makei(n, fn(j) { aug[i][n + j] }) }))
}
