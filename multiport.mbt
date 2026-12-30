///|
/// Validate that a matrix is non-empty square and (optionally) all entries
/// are finite, returning a descriptive error instead of panicking.
fn validate_square_matrix(
  matrix : Array[Array[Complex]],
  description : String,
) -> Result[Unit, String] {
  let n = matrix.length()
  if n == 0 {
    return Err("\{description} must be a non-empty square matrix")
  }
  for row in matrix {
    if row.length() != n {
      return Err(
        "\{description} must be square with equal row lengths (ragged matrix)",
      )
    }
  }
  for row in matrix {
    for value in row {
      if !value.re.is_finite() || !value.im.is_finite() {
        return Err("\{description} entries must be finite")
      }
    }
  }
  Ok(())
}

///|
/// Validate a non-negative finite tolerance for matrix property checks.
fn validate_tolerance(tolerance : Double) -> Result[Unit, String] {
  if !tolerance.is_finite() || tolerance < 0.0 {
    return Err("tolerance must be finite and non-negative, got \{tolerance}")
  }
  Ok(())
}

///|
/// Select an arbitrary subset of ports of a multi-port network, terminating
/// every unselected port in its reference impedance.
///
/// `ports` contains 0-based port indices in the desired order and must be
/// non-empty with unique in-range indices. For S-parameters with matched
/// terminations (`a` = 0 on unselected ports), the reduced subnetwork is the
/// principal submatrix `S[selected, selected]`; the result is returned as an
/// S-parameter `Network` with `ports = ports.length()`. Inputs in Y/Z are
/// converted to S first. Per-port reference impedances of the selected
/// ports are preserved; noise parameters are dropped.
pub fn Network::select_ports(
  self : Network,
  ports : Array[Int32],
) -> Result[Network, String] {
  if self.ports < 1 {
    return Err("select_ports requires a network with at least one port")
  }
  if self.is_mixed_mode() {
    return Err(
      "select_ports requires single-ended parameters; call to_single_ended() first",
    )
  }
  if ports.length() == 0 {
    return Err("select_ports requires at least one selected port")
  }
  for p in ports {
    if p < 0 || p >= self.ports {
      return Err(
        "selected port index \{p} out of range for a \{self.ports}-port network",
      )
    }
  }
  for i in 0..<ports.length() {
    for j in 0..<i {
      if ports[i] == ports[j] {
        return Err("selected port list contains duplicate index \{ports[i]}")
      }
    }
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let new_count = ports.length()
  let matrices : Array[Array[Array[Complex]]] = []
  for matrix in s.matrices {
    if matrix.length() != s.ports {
      return Err("network matrix shape does not match port count")
    }
    for row in matrix {
      if row.length() != s.ports {
        return Err("network matrix shape does not match port count")
      }
    }
    let sub : Array[Array[Complex]] = Array::makei(new_count, fn(i) {
      Array::makei(new_count, fn(j) { matrix[ports[i]][ports[j]] })
    })
    matrices.push(sub)
  }
  let refs : Array[Double] = []
  if s.reference_impedances.length() == s.ports {
    for p in ports {
      refs.push(s.reference_impedances[p])
    }
  } else {
    for _ in 0..<new_count {
      refs.push(s.z0)
    }
  }
  let z0 = if refs.length() > 0 { refs[0] } else { s.z0 }
  Ok({
    ports: new_count,
    z0,
    kind: S,
    freqs: s.freqs,
    matrices,
    noise: [],
    reference_impedances: refs,
    version: s.version,
    information: [],
    mixed_mode_order: [],
  })
}

///|
/// Reciprocity check for an N-port S matrix: `S[i][j] == S[j][i]` within
/// absolute `tolerance` for all port pairs. Accepts any non-empty square
/// matrix; ragged/empty/non-finite input returns an error.
pub fn is_reciprocal(
  s : Array[Array[Complex]],
  tolerance~ : Double = 1.0e-9,
) -> Result[Bool, String] {
  match validate_square_matrix(s, "S matrix") {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  match validate_tolerance(tolerance) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let n = s.length()
  for i in 0..<n {
    for j in (i + 1)..<n {
      if (s[i][j] - s[j][i]).abs() > tolerance {
        return Ok(false)
      }
    }
  }
  Ok(true)
}

///|
/// Check whether a complex Hermitian matrix is positive semidefinite using
/// a pivoted Cholesky/LDL elimination with the given absolute tolerance.
fn is_hermitian_psd(matrix : Array[Array[Complex]], tolerance : Double) -> Bool {
  let n = matrix.length()
  let a : Array[Array[Complex]] = Array::makei(n, fn(i) {
    Array::makei(n, fn(j) { matrix[i][j] })
  })
  let mut k = 0
  while k < n {
    let mut pivot = k
    let mut max_diag = a[k][k].re
    for i in (k + 1)..<n {
      let d = a[i][i].re
      if d > max_diag {
        max_diag = d
        pivot = i
      }
    }
    if max_diag < -tolerance {
      return false
    }
    if max_diag <= tolerance {
      for i in k..<n {
        for j in k..<n {
          if a[i][j].abs() > tolerance {
            return false
          }
        }
      }
      return true
    }
    if pivot != k {
      let tmp_row = a[k]
      a[k] = a[pivot]
      a[pivot] = tmp_row
      for row in a {
        let tmp = row[k]
        row[k] = row[pivot]
        row[pivot] = tmp
      }
    }
    let pivot_value = Complex::real(a[k][k].re)
    for i in (k + 1)..<n {
      for j in (k + 1)..<n {
        a[i][j] = a[i][j] - a[i][k] * a[k][j] / pivot_value
      }
    }
    k += 1
  }
  true
}

///|
/// Passivity check for an N-port S matrix: the matrix must satisfy
/// `I - S^H S >= 0` (all singular values <= 1) within absolute
/// `tolerance`. Accepts any non-empty square matrix; ragged/empty/non-finite
/// input returns an error.
pub fn is_passive(
  s : Array[Array[Complex]],
  tolerance~ : Double = 1.0e-9,
) -> Result[Bool, String] {
  match validate_square_matrix(s, "S matrix") {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  match validate_tolerance(tolerance) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let n = s.length()
  let p : Array[Array[Complex]] = Array::makei(n, fn(i) {
    Array::makei(n, fn(j) {
      let mut sum = Complex::zero()
      for k in 0..<n {
        sum = sum + s[k][i].conj() * s[k][j]
      }
      let identity = if i == j { Complex::one() } else { Complex::zero() }
      identity - sum
    })
  })
  Ok(is_hermitian_psd(p, tolerance))
}

///|
/// Reciprocity check for every frequency point of a network. Converts to
/// S parameters first if needed; returns `Ok(false)` as soon as any point
/// is non-reciprocal.
pub fn Network::is_reciprocal(
  self : Network,
  tolerance~ : Double = 1.0e-9,
) -> Result[Bool, String] {
  let s = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  for matrix in s.matrices {
    match is_reciprocal(matrix, tolerance~) {
      Ok(true) => ()
      Ok(false) => return Ok(false)
      Err(message) => return Err(message)
    }
  }
  Ok(true)
}

///|
/// Passivity check for every frequency point of a network. Converts to S
/// parameters first if needed; returns `Ok(false)` as soon as any point is
/// non-passive (singular value > 1 + tolerance).
pub fn Network::is_passive(
  self : Network,
  tolerance~ : Double = 1.0e-9,
) -> Result[Bool, String] {
  let s = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  for matrix in s.matrices {
    match is_passive(matrix, tolerance~) {
      Ok(true) => ()
      Ok(false) => return Ok(false)
      Err(message) => return Err(message)
    }
  }
  Ok(true)
}
