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
/// Convert frequency point `index` of a 4-port network to mixed-mode S
/// blocks. The network is converted to S parameters first if needed.
/// Errors for non-4-port networks or out-of-range indices.
pub fn Network::mixed_mode_at(
  self : Network,
  index : Int32,
) -> Result[MixedModeS, String] {
  if self.ports != 4 {
    return Err(
      "mixed-mode S parameters require a 4-port network, got \{self.ports}-port",
    )
  }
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
