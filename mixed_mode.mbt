///|
/// One port descriptor from a Touchstone 2.0/2.1 `[Mixed-Mode Order]`
/// declaration. Port numbers are 1-based single-ended port indices matching
/// Touchstone syntax:
///
/// - `SingleEnded(port)`: `S<port>`
/// - `Differential(pos, neg)`: `D<pos>,<neg>` (`neg` is the reference port)
/// - `Common(pos, neg)`: `C<pos>,<neg>` (`neg` is the reference port)
#derive(Debug, Eq)
pub(all) enum MixedModeDescriptor {
  SingleEnded(Int32)
  Differential(Int32, Int32)
  Common(Int32, Int32)
}

///|
/// Format a mixed-mode descriptor in Touchstone `[Mixed-Mode Order]`
/// syntax (`"S1"`, `"D1,2"`, `"C1,2"`).
pub fn MixedModeDescriptor::name(self : MixedModeDescriptor) -> String {
  match self {
    SingleEnded(p) => "S\{p}"
    Differential(p1, p2) => "D\{p1},\{p2}"
    Common(p1, p2) => "C\{p1},\{p2}"
  }
}

///|
/// Mixed-mode S-parameters of a 4-port single-ended network.
///
/// Single-ended ports are grouped into two differential pairs:
/// pair 1 = ports 1,2 and pair 2 = ports 3,4. Differential/common waves
/// are formed with `(a1 - a2)/sqrt(2)` and `(a1 + a2)/sqrt(2)`.
///
/// The four 2x2 blocks use the conventional mixed-mode ordering
/// `[D1, D2, C1, C2]`:
/// - `sdd`: differential-to-differential (Sdd11, Sdd12, Sdd21, Sdd22)
/// - `sdc`: common-to-differential (differential output from common input)
/// - `scd`: differential-to-common (common output from differential input)
/// - `scc`: common-to-common
#derive(Debug)
pub(all) struct MixedModeS {
  sdd : Array[Array[Complex]]
  sdc : Array[Array[Complex]]
  scd : Array[Array[Complex]]
  scc : Array[Array[Complex]]
}

///|
/// Check that a matrix has 4x4 shape.
fn is_four_by_four(matrix : Array[Array[Complex]]) -> Bool {
  if matrix.length() != 4 {
    return false
  }
  for row in matrix {
    if row.length() != 4 {
      return false
    }
  }
  true
}

///|
/// 4x4 orthonormal single-ended -> mixed-mode transformation for the
/// ordering [D1, D2, C1, C2].
fn mixed_mode_transform() -> Array[Array[Complex]] {
  let h = Complex::real(1.0 / @math.pow(2.0, 0.5))
  let nh = Complex::real(-1.0 / @math.pow(2.0, 0.5))
  let z = Complex::zero()
  [[h, nh, z, z], [z, z, h, nh], [h, h, z, z], [z, z, h, h]]
}

///|
/// Transpose a 4x4 matrix.
fn transpose_4x4(matrix : Array[Array[Complex]]) -> Array[Array[Complex]] {
  Array::makei(4, fn(i) { Array::makei(4, fn(j) { matrix[j][i] }) })
}

///|
/// Convert a 4-port single-ended S matrix into mixed-mode S blocks.
/// Port pairs are (1,2) and (3,4); the transform is normalized
/// `S_mm = T S T^T` with `T` the orthonormal differential/common-mode
/// matrix. Errors when the input is not 4x4.
pub fn s_to_mixed_mode(s : Array[Array[Complex]]) -> Result[MixedModeS, String] {
  if !is_four_by_four(s) {
    return Err("mixed-mode conversion requires a 4x4 single-ended S matrix")
  }
  let t = mixed_mode_transform()
  let mm = matrix_mul(matrix_mul(t, s), transpose_4x4(t))
  let sdd = [[mm[0][0], mm[0][1]], [mm[1][0], mm[1][1]]]
  let sdc = [[mm[0][2], mm[0][3]], [mm[1][2], mm[1][3]]]
  let scd = [[mm[2][0], mm[2][1]], [mm[3][0], mm[3][1]]]
  let scc = [[mm[2][2], mm[2][3]], [mm[3][2], mm[3][3]]]
  Ok({ sdd, sdc, scd, scc, })
}

///|
/// Assemble the four mixed-mode blocks into the 4x4 mixed-mode matrix
/// ordered [D1, D2, C1, C2]. Errors when any block is not 2x2.
pub fn MixedModeS::to_matrix(
  self : MixedModeS,
) -> Result[Array[Array[Complex]], String] {
  if !(is_two_by_two(self.sdd) &&
    is_two_by_two(self.sdc) &&
    is_two_by_two(self.scd) &&
    is_two_by_two(self.scc)) {
    return Err("mixed-mode S blocks must all be 2x2 matrices")
  }
  Ok([
    [self.sdd[0][0], self.sdd[0][1], self.sdc[0][0], self.sdc[0][1]],
    [self.sdd[1][0], self.sdd[1][1], self.sdc[1][0], self.sdc[1][1]],
    [self.scd[0][0], self.scd[0][1], self.scc[0][0], self.scc[0][1]],
    [self.scd[1][0], self.scd[1][1], self.scc[1][0], self.scc[1][1]],
  ])
}

///|
/// Convert mixed-mode S blocks back to a 4-port single-ended S matrix
/// using `S = T^T S_mm T`. Inverse of `s_to_mixed_mode`.
pub fn mixed_mode_to_s(
  mixed : MixedModeS,
) -> Result[Array[Array[Complex]], String] {
  let mm = match mixed.to_matrix() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let t = mixed_mode_transform()
  Ok(matrix_mul(matrix_mul(transpose_4x4(t), mm), t))
}

///|
/// Transpose an N x N matrix.
fn transpose_matrix(matrix : Array[Array[Complex]]) -> Array[Array[Complex]] {
  let n = matrix.length()
  Array::makei(n, fn(i) { Array::makei(n, fn(j) { matrix[j][i] }) })
}

///|
/// Validate a `[Mixed-Mode Order]` descriptor list for an N-port network
/// against the Touchstone 2.0/2.1 specification:
/// - `order.length() == ports` (`ports >= 1`),
/// - every port index is in `1..=ports` and differential/common pairs use
///   two distinct ports,
/// - each single-ended port appears either in exactly one `SingleEnded(p)`
///   descriptor or in one `Differential(p1, p2)` paired with one matching
///   `Common(p1, p2)`.
fn validate_mixed_mode_order(
  order : Array[MixedModeDescriptor],
  ports : Int32,
) -> Result[Unit, String] {
  if ports < 1 {
    return Err("mixed-mode order requires at least 1 port")
  }
  if order.length() != ports {
    return Err(
      "[Mixed-Mode Order] has \{order.length()} descriptors, expected \{ports}",
    )
  }
  let se_used : Array[Bool] = Array::make(ports, false)
  let diff_used : Array[Bool] = Array::make(ports, false)
  let comm_used : Array[Bool] = Array::make(ports, false)
  let diff_pairs : Array[(Int32, Int32)] = []
  let comm_pairs : Array[(Int32, Int32)] = []
  for desc in order {
    match desc {
      SingleEnded(p) => {
        if p < 1 || p > ports {
          return Err(
            "[Mixed-Mode Order] descriptor \{desc.name()} references port \{p} outside 1..\{ports}",
          )
        }
        if se_used[p - 1] || diff_used[p - 1] || comm_used[p - 1] {
          return Err(
            "[Mixed-Mode Order] port \{p} appears in conflicting or duplicate descriptors",
          )
        }
        se_used[p - 1] = true
      }
      Differential(p1, p2) => {
        if p1 < 1 || p1 > ports || p2 < 1 || p2 > ports {
          return Err(
            "[Mixed-Mode Order] descriptor \{desc.name()} references port outside 1..\{ports}",
          )
        }
        if p1 == p2 {
          return Err(
            "[Mixed-Mode Order] descriptor \{desc.name()} must pair two distinct ports",
          )
        }
        if se_used[p1 - 1] ||
          se_used[p2 - 1] ||
          diff_used[p1 - 1] ||
          diff_used[p2 - 1] {
          return Err(
            "[Mixed-Mode Order] descriptor \{desc.name()} reuses a port already assigned",
          )
        }
        diff_used[p1 - 1] = true
        diff_used[p2 - 1] = true
        diff_pairs.push((p1, p2))
      }
      Common(p1, p2) => {
        if p1 < 1 || p1 > ports || p2 < 1 || p2 > ports {
          return Err(
            "[Mixed-Mode Order] descriptor \{desc.name()} references port outside 1..\{ports}",
          )
        }
        if p1 == p2 {
          return Err(
            "[Mixed-Mode Order] descriptor \{desc.name()} must pair two distinct ports",
          )
        }
        if se_used[p1 - 1] ||
          se_used[p2 - 1] ||
          comm_used[p1 - 1] ||
          comm_used[p2 - 1] {
          return Err(
            "[Mixed-Mode Order] descriptor \{desc.name()} reuses a port already assigned",
          )
        }
        comm_used[p1 - 1] = true
        comm_used[p2 - 1] = true
        comm_pairs.push((p1, p2))
      }
    }
  }
  for pair in diff_pairs {
    let (p1, p2) = pair
    let mut matched = false
    for cpair in comm_pairs {
      if cpair.0 == p1 && cpair.1 == p2 {
        matched = true
        break
      }
    }
    if !matched {
      return Err(
        "[Mixed-Mode Order] differential descriptor D\{p1},\{p2} is missing matching common-mode descriptor C\{p1},\{p2}",
      )
    }
  }
  for cpair in comm_pairs {
    let (p1, p2) = cpair
    let mut matched = false
    for pair in diff_pairs {
      if pair.0 == p1 && pair.1 == p2 {
        matched = true
        break
      }
    }
    if !matched {
      return Err(
        "[Mixed-Mode Order] common-mode descriptor C\{p1},\{p2} is missing matching differential descriptor D\{p1},\{p2}",
      )
    }
  }
  for p in 0..<ports {
    if !(se_used[p] || (diff_used[p] && comm_used[p])) {
      return Err(
        "[Mixed-Mode Order] single-ended port \{p + 1} is not covered by any descriptor",
      )
    }
  }
  Ok(())
}

///|
/// Verify Touchstone 2.0/2.1 Condition 1: both single-ended ports forming
/// each differential/common pair must share the same reference resistance.
fn validate_mixed_mode_references(
  order : Array[MixedModeDescriptor],
  refs : Array[Double],
) -> Result[Unit, String] {
  for desc in order {
    match desc {
      Differential(p1, p2) =>
        if p1 >= 1 &&
          p1 <= refs.length() &&
          p2 >= 1 &&
          p2 <= refs.length() &&
          refs[p1 - 1] != refs[p2 - 1] {
          return Err(
            "[Mixed-Mode Order] pair D\{p1},\{p2} requires equal reference impedances for port \{p1} (\{refs[p1 - 1]} ohm) and port \{p2} (\{refs[p2 - 1]} ohm)",
          )
        }
      _ => ()
    }
  }
  Ok(())
}

///|
/// Build the N x N single-ended -> mixed-mode transformation matrix for
/// incident/reflected waves (S parameters), voltages (Z forward / Y inverse),
/// or currents (Y forward / Z inverse) per Touchstone 2.1 Appendix A.
fn mixed_mode_basis(
  order : Array[MixedModeDescriptor],
  diff_scale : Double,
  comm_scale : Double,
) -> Array[Array[Complex]] {
  let n = order.length()
  let z = Complex::zero()
  let one = Complex::one()
  let dp = Complex::real(diff_scale)
  let dn = Complex::real(-diff_scale)
  let cp = Complex::real(comm_scale)
  Array::makei(n, fn(row) {
    let entries : Array[Complex] = Array::make(n, z)
    match order[row] {
      SingleEnded(p) => entries[p - 1] = one
      Differential(p1, p2) => {
        entries[p1 - 1] = dp
        entries[p2 - 1] = dn
      }
      Common(p1, p2) => {
        entries[p1 - 1] = cp
        entries[p2 - 1] = cp
      }
    }
    entries
  })
}

///|
/// Convert a single-ended N x N S/Y/Z matrix to mixed-mode form in `order`
/// per Touchstone 2.1 Appendix A (eqs. S6, YZ7, YZ9, P18):
/// - S: `S_mm = T_S * S_std * T_S^T` (`diff = comm = 1/sqrt(2)`)
/// - Y: `Y_mm = T_I * Y_std * T_I^T` (`diff = 0.5, comm = 1.0`)
/// - Z: `Z_mm = T_V * Z_std * T_V^T` (`diff = 1.0, comm = 0.5`)
fn matrix_to_mixed_mode(
  matrix : Array[Array[Complex]],
  kind : ParamKind,
  order : Array[MixedModeDescriptor],
) -> Result[Array[Array[Complex]], String] {
  match validate_square_matrix(matrix, "\{kind.name()} matrix") {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  match validate_mixed_mode_order(order, matrix.length()) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let t = match kind {
    S => {
      let h = 1.0 / @math.pow(2.0, 0.5)
      mixed_mode_basis(order, h, h)
    }
    Y => mixed_mode_basis(order, 0.5, 1.0)
    Z => mixed_mode_basis(order, 1.0, 0.5)
    H | G =>
      return Err(
        "mixed-mode parameters are only defined for S, Y, or Z data (got \{kind.name()})",
      )
  }
  Ok(matrix_mul(matrix_mul(t, matrix), transpose_matrix(t)))
}

///|
/// Convert a mixed-mode N x N S/Y/Z matrix in `order` back to conventional
/// single-ended port order `1..N` per Touchstone 2.1 Appendix A (eqs. S5,
/// YZ8, YZ10, P17):
/// - S: `S_std = T_S^T * S_mm * T_S`
/// - Y: `Y_std = T_V^T * Y_mm * T_V`
/// - Z: `Z_std = T_I^T * Z_mm * T_I`
fn matrix_to_single_ended(
  matrix : Array[Array[Complex]],
  kind : ParamKind,
  order : Array[MixedModeDescriptor],
) -> Result[Array[Array[Complex]], String] {
  match validate_square_matrix(matrix, "\{kind.name()} matrix") {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  match validate_mixed_mode_order(order, matrix.length()) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let t = match kind {
    S => {
      let h = 1.0 / @math.pow(2.0, 0.5)
      mixed_mode_basis(order, h, h)
    }
    Y => mixed_mode_basis(order, 1.0, 0.5)
    Z => mixed_mode_basis(order, 0.5, 1.0)
    H | G =>
      return Err(
        "mixed-mode parameters are only defined for S, Y, or Z data (got \{kind.name()})",
      )
  }
  Ok(matrix_mul(matrix_mul(transpose_matrix(t), matrix), t))
}

///|
/// Convert an arbitrary N-port single-ended S matrix into mixed-mode form
/// ordered according to `order` (Touchstone 2.0/2.1 `[Mixed-Mode Order]`).
/// Supports generalized mixed-mode configurations mixing differential/common
/// pairs with single-ended ports (e.g. `[D1,2, S3, C1,2]`).
pub fn s_to_mixed_mode_ordered(
  s : Array[Array[Complex]],
  order : Array[MixedModeDescriptor],
) -> Result[Array[Array[Complex]], String] {
  matrix_to_mixed_mode(s, S, order)
}

///|
/// Convert an arbitrary N-port mixed-mode S matrix ordered according to
/// `order` back to conventional single-ended port order `1..N`. Inverse of
/// `s_to_mixed_mode_ordered`.
pub fn mixed_mode_ordered_to_s(
  mm : Array[Array[Complex]],
  order : Array[MixedModeDescriptor],
) -> Result[Array[Array[Complex]], String] {
  matrix_to_single_ended(mm, S, order)
}

///|
/// Convert this network to mixed-mode parameters ordered by `order`
/// (Touchstone 2.0/2.1 `[Mixed-Mode Order]`). Supports S, Y, and Z
/// parameters for any port count `N >= 1`, including generalized mixed-mode
/// configurations combining differential/common pairs and single-ended
/// ports. If the network is already mixed-mode, it is converted via
/// single-ended form to the requested `order`. For S parameters, both ports
/// in each differential/common pair must share the same reference
/// impedance. Noise parameters are dropped.
pub fn Network::to_mixed_mode(
  self : Network,
  order : Array[MixedModeDescriptor],
) -> Result[Network, String] {
  match self.kind {
    S | Y | Z => ()
    H | G =>
      return Err(
        "mixed-mode conversion is only defined for S, Y, or Z parameters (got \{self.kind.name()})",
      )
  }
  match validate_mixed_mode_order(order, self.ports) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let base = if self.is_mixed_mode() {
    match self.to_single_ended() {
      Ok(v) => v
      Err(message) => return Err(message)
    }
  } else {
    self
  }
  if base.kind == S {
    let refs = if base.reference_impedances.length() == base.ports {
      base.reference_impedances
    } else {
      Array::make(base.ports, base.z0)
    }
    match validate_mixed_mode_references(order, refs) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
  }
  let matrices : Array[Array[Array[Complex]]] = []
  for i, matrix in base.matrices {
    match matrix_to_mixed_mode(matrix, base.kind, order) {
      Ok(converted) => matrices.push(converted)
      Err(message) =>
        return Err(
          "mixed-mode conversion failed at frequency point \{i}: \{message}",
        )
    }
  }
  Ok({ ..base, matrices, noise: [], mixed_mode_order: order, })
}

///|
/// Convert a mixed-mode network (one with non-empty `mixed_mode_order`)
/// back to conventional single-ended port order `1..N`, clearing
/// `mixed_mode_order`. Supports S, Y, and Z parameters per Touchstone 2.1
/// Appendix A. Returns `Ok(self)` unchanged when already single-ended.
pub fn Network::to_single_ended(self : Network) -> Result[Network, String] {
  if !self.is_mixed_mode() {
    return Ok(self)
  }
  match self.kind {
    S | Y | Z => ()
    H | G =>
      return Err(
        "mixed-mode networks only support S, Y, or Z parameters (got \{self.kind.name()})",
      )
  }
  match validate_mixed_mode_order(self.mixed_mode_order, self.ports) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let matrices : Array[Array[Array[Complex]]] = []
  for i, matrix in self.matrices {
    match matrix_to_single_ended(matrix, self.kind, self.mixed_mode_order) {
      Ok(converted) => matrices.push(converted)
      Err(message) =>
        return Err(
          "single-ended conversion failed at frequency point \{i}: \{message}",
        )
    }
  }
  Ok({ ..self, matrices, mixed_mode_order: [], })
}

///|
/// Convert frequency point `index` of a 4-port network to mixed-mode S
/// blocks.
///
/// - For a conventional single-ended 4-port network, converts to S if
///   needed and transforms port pairs (1,2) and (3,4) into `[D1, D2, C1, C2]`.
/// - For a 4-port network already stored in mixed-mode form
///   (`mixed_mode_order` containing two differential/common pairs),
///   extracts the `sdd`, `sdc`, `scd`, `scc` 2x2 blocks directly in the
///   order of the two differential pairs without double-transforming.
///
/// Errors for non-4-port networks, mixed-mode networks that include
/// single-ended ports, or out-of-range indices.
pub fn Network::mixed_mode_at(
  self : Network,
  index : Int32,
) -> Result[MixedModeS, String] {
  if self.ports != 4 {
    return Err(
      "mixed-mode S parameters require a 4-port network, got \{self.ports}-port",
    )
  }
  if self.is_mixed_mode() {
    match validate_mixed_mode_order(self.mixed_mode_order, 4) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
    let diff_idx : Array[Int32] = []
    let diff_pairs : Array[(Int32, Int32)] = []
    for pos, desc in self.mixed_mode_order {
      match desc {
        Differential(p1, p2) => {
          diff_idx.push(pos)
          diff_pairs.push((p1, p2))
        }
        SingleEnded(_) =>
          return Err(
            "mixed_mode_at requires two differential/common pairs (found single-ended descriptor \{desc.name()})",
          )
        Common(_, _) => ()
      }
    }
    if diff_idx.length() != 2 {
      return Err("mixed_mode_at requires exactly two differential pairs")
    }
    let comm_idx : Array[Int32] = []
    for pair in diff_pairs {
      let (p1, p2) = pair
      let mut found = -1
      for pos, desc in self.mixed_mode_order {
        match desc {
          Common(c1, c2) if c1 == p1 && c2 == p2 => {
            found = pos
            break
          }
          _ => ()
        }
      }
      if found < 0 {
        return Err("missing common-mode pair C\{p1},\{p2} in mixed_mode_order")
      }
      comm_idx.push(found)
    }
    let s = if self.kind == S {
      self
    } else {
      match self.to_s() {
        Ok(v) => v
        Err(message) => return Err(message)
      }
    }
    match s.matrix_at(index) {
      Some(m) => {
        let d0 = diff_idx[0]
        let d1 = diff_idx[1]
        let c0 = comm_idx[0]
        let c1 = comm_idx[1]
        Ok({
          sdd: [[m[d0][d0], m[d0][d1]], [m[d1][d0], m[d1][d1]]],
          sdc: [[m[d0][c0], m[d0][c1]], [m[d1][c0], m[d1][c1]]],
          scd: [[m[c0][d0], m[c0][d1]], [m[c1][d0], m[c1][d1]]],
          scc: [[m[c0][c0], m[c0][c1]], [m[c1][c0], m[c1][c1]]],
        })
      }
      None => Err("frequency point index \{index} out of range")
    }
  } else {
    if !self.has_uniform_reference() {
      return Err("mixed-mode conversion requires a uniform reference impedance")
    }
    let s = match self.to_s() {
      Ok(v) => v
      Err(message) => return Err(message)
    }
    match s.matrix_at(index) {
      Some(matrix) => s_to_mixed_mode(matrix)
      None => Err("frequency point index \{index} out of range")
    }
  }
}

///|
/// Differential-pair RF metrics at a single frequency point, derived from
/// 4-port mixed-mode S parameters with differential reference `2 * z0` and
/// common-mode reference `z0 / 2` (Touchstone 2.0/2.1 Conditions 1 & 2).
///
/// - `freq_hz`: frequency in Hz.
/// - `z_diff`: input differential impedance
///   `2 * z0 * (1 + Sdd_pp) / (1 - Sdd_pp)` in ohms at the selected
///   differential port (`pair = 0` or `1`).
/// - `z_comm`: input common-mode impedance
///   `(z0 / 2) * (1 + Scc_pp) / (1 - Scc_pp)` in ohms at the selected
///   differential port.
/// - `cmrr_db`: Common-Mode Rejection Ratio
///   `20 * log10(|Sdd21| / |Sdc21|)` in dB (`+inf` for ideal zero mode
///   conversion `Sdc21 = 0` with `Sdd21 != 0`; `-inf` when `Sdd21 = 0`
///   and `Sdc21 != 0`).
#derive(Debug)
pub(all) struct DifferentialMetrics {
  freq_hz : Double
  z_diff : Complex
  z_comm : Complex
  cmrr_db : Double
}

///|
/// Differential input impedance in ohms from a differential reflection
/// coefficient `sdd` (`Sdd11` or `Sdd22`) and single-ended port reference
/// impedance `z0`: `Z_diff = 2 * z0 * (1 + sdd) / (1 - sdd)`.
/// Errors for non-positive/non-finite `z0` or open-circuit `sdd = 1`.
pub fn differential_impedance(
  sdd : Complex,
  z0 : Double,
) -> Result[Complex, String] {
  if z0 <= 0.0 || !z0.is_finite() {
    return Err("reference impedance must be positive and finite, got \{z0}")
  }
  input_impedance(sdd, 2.0 * z0)
}

///|
/// Common-mode input impedance in ohms from a common-mode reflection
/// coefficient `scc` (`Scc11` or `Scc22`) and single-ended port reference
/// impedance `z0`: `Z_comm = (z0 / 2) * (1 + scc) / (1 - scc)`.
/// Errors for non-positive/non-finite `z0` or open-circuit `scc = 1`.
pub fn common_mode_impedance(
  scc : Complex,
  z0 : Double,
) -> Result[Complex, String] {
  if z0 <= 0.0 || !z0.is_finite() {
    return Err("reference impedance must be positive and finite, got \{z0}")
  }
  input_impedance(scc, 0.5 * z0)
}

///|
/// Common-Mode Rejection Ratio (CMRR) in dB from 4-port mixed-mode S
/// blocks: `20 * log10(|Sdd21| / |Sdc21|)`.
///
/// - When `Sdc21 == 0` and `Sdd21 != 0` (ideal symmetric differential
///   pair), returns `Ok(+inf)`.
/// - When `Sdd21 == 0` and `Sdc21 != 0`, returns `Ok(-inf)`.
/// - When both `Sdd21 == 0` and `Sdc21 == 0` (0/0), returns `Err`.
/// - Malformed (non-2x2) or non-finite blocks return `Err`.
pub fn cmrr_db(mixed : MixedModeS) -> Result[Double, String] {
  if !(is_two_by_two(mixed.sdd) && is_two_by_two(mixed.sdc)) {
    return Err("CMRR requires 2x2 sdd and sdc mixed-mode blocks")
  }
  let sdd21 = mixed.sdd[1][0]
  let sdc21 = mixed.sdc[1][0]
  if !sdd21.re.is_finite() ||
    !sdd21.im.is_finite() ||
    !sdc21.re.is_finite() ||
    !sdc21.im.is_finite() {
    return Err("mixed-mode S parameters must be finite")
  }
  let num = sdd21.abs()
  let den = sdc21.abs()
  if num == 0.0 && den == 0.0 {
    return Err("CMRR is undefined when both Sdd21 and Sdc21 are zero")
  }
  if den == 0.0 {
    return Ok(@double.infinity)
  }
  if num == 0.0 {
    return Ok(-@double.infinity)
  }
  Ok(20.0 * @math.log10(num / den))
}

///|
/// Resolve the single-ended port reference impedance for differential pair
/// `pair` (`0` = pair 1, `1` = pair 2) of a 4-port network.
fn differential_pair_z0(self : Network, pair : Int32) -> Double {
  if self.is_mixed_mode() {
    let mut diff_seen = 0
    for desc in self.mixed_mode_order {
      match desc {
        Differential(p1, _) => {
          if diff_seen == pair {
            return match self.reference_impedances.get(p1 - 1) {
              Some(v) => v
              None => self.z0
            }
          }
          diff_seen += 1
        }
        _ => ()
      }
    }
  }
  self.z0
}

///|
/// Compute differential impedance, common-mode impedance, and CMRR (dB) at
/// frequency point `index` for differential port `pair` (`0` = input pair,
/// `1` = output pair; default `0`) of a 4-port network.
///
/// Works on both conventional single-ended 4-port networks (pairs `(1,2)`
/// and `(3,4)`) and 4-port networks already stored with `[Mixed-Mode Order]`
/// containing two differential/common pairs. Errors for non-4-port
/// networks, `pair` outside `{0, 1}`, out-of-range `index`, open-circuit
/// singularities (`Sdd = 1` or `Scc = 1`), or undefined `0/0` CMRR.
pub fn Network::differential_metrics_at(
  self : Network,
  index : Int32,
  pair~ : Int32 = 0,
) -> Result[DifferentialMetrics, String] {
  if pair != 0 && pair != 1 {
    return Err("differential pair index must be 0 or 1, got \{pair}")
  }
  let mixed = match self.mixed_mode_at(index) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let freq_hz = match self.freq_at(index) {
    Some(f) => f
    None => return Err("frequency point index \{index} out of range")
  }
  let pair_z0 = differential_pair_z0(self, pair)
  let z_diff = match differential_impedance(mixed.sdd[pair][pair], pair_z0) {
    Ok(v) => v
    Err(message) => return Err("differential impedance: \{message}")
  }
  let z_comm = match common_mode_impedance(mixed.scc[pair][pair], pair_z0) {
    Ok(v) => v
    Err(message) => return Err("common-mode impedance: \{message}")
  }
  let cmrr = match cmrr_db(mixed) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  Ok({ freq_hz, z_diff, z_comm, cmrr_db: cmrr, })
}

///|
/// Compute differential metrics (`z_diff`, `z_comm`, `cmrr_db`) across all
/// frequency points of a 4-port network for differential port `pair`
/// (`0` = input pair, `1` = output pair; default `0`). Converts non-S
/// parameters to S once up front.
pub fn Network::differential_metrics(
  self : Network,
  pair~ : Int32 = 0,
) -> Result[Array[DifferentialMetrics], String] {
  if self.ports != 4 {
    return Err(
      "differential metrics require a 4-port network, got \{self.ports}-port",
    )
  }
  if pair != 0 && pair != 1 {
    return Err("differential pair index must be 0 or 1, got \{pair}")
  }
  if self.point_count() == 0 {
    return Err("cannot compute differential metrics of an empty dataset")
  }
  let s = if self.kind == S {
    self
  } else {
    match self.to_s() {
      Ok(v) => v
      Err(message) => return Err(message)
    }
  }
  let results : Array[DifferentialMetrics] = []
  for i in 0..<s.point_count() {
    match s.differential_metrics_at(i, pair~) {
      Ok(m) => results.push(m)
      Err(message) =>
        return Err(
          "differential metrics failed at frequency point \{i} (\{s.freqs[i]} Hz): \{message}",
        )
    }
  }
  Ok(results)
}
