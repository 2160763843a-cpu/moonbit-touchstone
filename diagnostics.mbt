///|
/// Per-frequency passivity diagnostic entry for an S-parameter sweep.
///
/// - `freq_hz`: frequency in Hz.
/// - `max_singular_value`: largest singular value `sigma_max(S)` at this
///   frequency point.
/// - `margin`: passivity margin `1.0 - max_singular_value` (`>= 0` for
///   strictly passive points, negative for active / violating points).
/// - `passed`: `max_singular_value <= 1.0 + tolerance`.
#derive(Debug)
pub(all) struct PassivityPoint {
  freq_hz : Double
  max_singular_value : Double
  margin : Double
  passed : Bool
}

///|
/// Structured passivity diagnostic report across all frequency points of a
/// network.
///
/// - `passed`: true iff every frequency point satisfies
///   `sigma_max(S) <= 1.0 + tolerance`.
/// - `points_checked`: total number of frequency points evaluated.
/// - `violation_count`: number of frequency points failing the passivity
///   bound.
/// - `worst_freq_hz`: frequency with the largest `max_singular_value`
///   (ties keep the first point in sweep order).
/// - `worst_max_singular_value`: largest `sigma_max(S)` across the sweep.
/// - `min_margin`: smallest passivity margin `1.0 - worst_max_singular_value`.
/// - `points`: per-frequency diagnostic entries in sweep order.
#derive(Debug)
pub(all) struct PassivityReport {
  passed : Bool
  points_checked : Int32
  violation_count : Int32
  worst_freq_hz : Double
  worst_max_singular_value : Double
  min_margin : Double
  points : Array[PassivityPoint]
}

///|
/// Causality diagnostic report for one S-parameter entry `matrix[row][col]`,
/// measured by the fraction of discrete IFFT impulse energy appearing at
/// negative times (wrapped indices `N/2 + 1 ..< N`, corresponding to
/// `t in (-T/2, 0)`).
///
/// - `row`, `col`: 0-based matrix indices checked.
/// - `total_energy`: `sum(impulse[k]^2)` over all `N` IFFT samples.
/// - `negative_time_energy`: `sum(impulse[k]^2)` over negative-time indices
///   `N/2 + 1 ..< N`.
/// - `negative_energy_ratio`: `negative_time_energy / total_energy` (`0.0`
///   when `total_energy == 0`, e.g. identically zero isolation).
/// - `max_ratio_threshold`: threshold used to evaluate `passed`.
/// - `passed`: `negative_energy_ratio <= max_ratio_threshold`.
///
/// Criterion and limitations:
/// - A strictly causal physical response has `h(t) = 0` for `t < 0`, so
///   `negative_energy_ratio` should be near 0 (typically `< 1%`, default
///   `0.01`). Non-causal time advances or severe phase-unwrapping / fitting
///   violations place significant energy at `t < 0`.
/// - Limitations: (1) finite-bandwidth truncation without windowing causes
///   symmetric Gibbs sinc sidelobes around `t = 0`, so causal responses with
///   strong energy directly at `t = 0` (such as an ideal zero-delay through)
///   leak energy into `t < 0`; (2) cyclic IFFT aliases causal delays beyond
///   `T/2 = 1/(2*freq_step_hz)` into negative times; (3) sweeps with
///   `f_min > 0` are zero-filled below `f_min`, adding low-frequency ringing.
#derive(Debug)
pub(all) struct CausalityReport {
  row : Int32
  col : Int32
  total_energy : Double
  negative_time_energy : Double
  negative_energy_ratio : Double
  max_ratio_threshold : Double
  passed : Bool
}

///|
/// Largest eigenvalue of an `m x m` real symmetric matrix via cyclic Jacobi
/// rotations. Mutates a working copy and returns the maximum diagonal entry
/// after convergence.
fn real_symmetric_max_eigenvalue(matrix : Array[Array[Double]]) -> Double {
  let m = matrix.length()
  let a : Array[Array[Double]] = Array::makei(m, fn(i) {
    Array::makei(m, fn(j) { matrix[i][j] })
  })
  let max_sweeps = 100
  for _ in 0..<max_sweeps {
    let mut max_off = 0.0
    let mut max_diag = 0.0
    for i in 0..<m {
      let d = a[i][i].abs()
      if d > max_diag {
        max_diag = d
      }
      for j in (i + 1)..<m {
        let v = a[i][j].abs()
        if v > max_off {
          max_off = v
        }
      }
    }
    if max_off <= 1.0e-15 * (if max_diag > 1.0 { max_diag } else { 1.0 }) {
      break
    }
    for p in 0..<m {
      for q in (p + 1)..<m {
        let apq = a[p][q]
        let scale = a[p][p].abs() + a[q][q].abs()
        if apq.abs() <= 1.0e-16 * (if scale > 1.0 { scale } else { 1.0 }) {
          continue
        }
        let app = a[p][p]
        let aqq = a[q][q]
        let tau = (aqq - app) / (2.0 * apq)
        let t = if tau >= 0.0 {
          1.0 / (tau + @math.hypot(1.0, tau))
        } else {
          -1.0 / (-tau + @math.hypot(1.0, tau))
        }
        let c = 1.0 / @math.hypot(1.0, t)
        let s = t * c
        a[p][p] = app - t * apq
        a[q][q] = aqq + t * apq
        a[p][q] = 0.0
        a[q][p] = 0.0
        for r in 0..<m {
          if r != p && r != q {
            let arp = a[r][p]
            let arq = a[r][q]
            let new_rp = c * arp - s * arq
            let new_rq = s * arp + c * arq
            a[r][p] = new_rp
            a[p][r] = new_rp
            a[r][q] = new_rq
            a[q][r] = new_rq
          }
        }
      }
    }
  }
  let mut max_eig = a[0][0]
  for i in 1..<m {
    if a[i][i] > max_eig {
      max_eig = a[i][i]
    }
  }
  max_eig
}

///|
/// Compute the largest singular value `sigma_max(matrix)` of any non-empty
/// square complex matrix.
///
/// Uses direct closed forms for 1x1 (`|s11|`) and 2x2 matrices, and scaled
/// Hermitian Gram matrix `H = (S/scale)^H (S/scale)` embedded into a `2N x 2N`
/// real symmetric matrix solved by cyclic Jacobi rotations for `N >= 3`
/// (avoiding overflow/underflow and converging cleanly even for degenerate
/// singular values). Errors for empty, ragged, or non-finite matrices.
pub fn max_singular_value(
  matrix : Array[Array[Complex]],
) -> Result[Double, String] {
  match validate_square_matrix(matrix, "matrix") {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let n = matrix.length()
  if n == 1 {
    return Ok(matrix[0][0].abs())
  }
  let mut scale = 0.0
  for row in matrix {
    for value in row {
      let mag = value.abs()
      if mag > scale {
        scale = mag
      }
    }
  }
  if scale == 0.0 {
    return Ok(0.0)
  }
  let inv_scale = 1.0 / scale
  let scaled : Array[Array[Complex]] = Array::makei(n, fn(i) {
    Array::makei(n, fn(j) { matrix[i][j].scale(inv_scale) })
  })
  // Build Hermitian Gram matrix H = scaled^H * scaled.
  let h : Array[Array[Complex]] = Array::makei(n, fn(i) {
    Array::makei(n, fn(j) {
      let mut sum = Complex::zero()
      for k in 0..<n {
        sum = sum + scaled[k][i].conj() * scaled[k][j]
      }
      sum
    })
  })
  if n == 2 {
    let a = h[0][0].re
    let b = h[1][1].re
    let off = h[0][1].abs()
    let lambda_max = 0.5 * (a + b + @math.hypot(a - b, 2.0 * off))
    let clamped = if lambda_max > 0.0 { lambda_max } else { 0.0 }
    return Ok(scale * @math.pow(clamped, 0.5))
  }
  // Embed N x N Hermitian H = A + jB into 2N x 2N real symmetric [[A, -B], [B, A]].
  let m = 2 * n
  let sym : Array[Array[Double]] = Array::makei(m, fn(_) { Array::make(m, 0.0) })
  for i in 0..<n {
    for j in 0..<n {
      let re = if i == j { h[i][j].re } else { 0.5 * (h[i][j].re + h[j][i].re) }
      let im = if i == j { 0.0 } else { 0.5 * (h[i][j].im - h[j][i].im) }
      sym[i][j] = re
      sym[i + n][j + n] = re
      sym[i][j + n] = -im
      sym[i + n][j] = im
    }
  }
  let lambda_max = real_symmetric_max_eigenvalue(sym)
  let clamped = if lambda_max > 0.0 { lambda_max } else { 0.0 }
  Ok(scale * @math.pow(clamped, 0.5))
}

///|
/// Run a structured per-frequency passivity diagnostic across the entire
/// sweep: evaluates `sigma_max(S)` at each frequency point, checks
/// `sigma_max(S) <= 1.0 + tolerance`, and reports the worst frequency point,
/// minimum passivity margin (`1.0 - sigma_max`), and violation count.
///
/// Converts non-S parameters to S first. Errors for empty sweeps, negative
/// or non-finite `tolerance`, or singular parameter conversion.
pub fn Network::diagnose_passivity(
  self : Network,
  tolerance~ : Double = 1.0e-9,
) -> Result[PassivityReport, String] {
  match validate_tolerance(tolerance) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  if self.point_count() == 0 {
    return Err("cannot diagnose passivity of an empty dataset")
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let points : Array[PassivityPoint] = []
  let mut violation_count : Int32 = 0
  let mut worst_sigma = -1.0
  let mut worst_freq = s.freqs[0]
  for i, matrix in s.matrices {
    let sigma = match max_singular_value(matrix) {
      Ok(v) => v
      Err(message) =>
        return Err("passivity diagnostic failed at point \{i}: \{message}")
    }
    let margin = 1.0 - sigma
    let point_passed = sigma <= 1.0 + tolerance
    if !point_passed {
      violation_count += 1
    }
    if sigma > worst_sigma {
      worst_sigma = sigma
      worst_freq = s.freqs[i]
    }
    points.push({
      freq_hz: s.freqs[i],
      max_singular_value: sigma,
      margin,
      passed: point_passed,
    })
  }
  Ok({
    passed: violation_count == 0,
    points_checked: points.length(),
    violation_count,
    worst_freq_hz: worst_freq,
    worst_max_singular_value: worst_sigma,
    min_margin: 1.0 - worst_sigma,
    points,
  })
}

///|
/// Diagnose causality of one S-parameter entry `matrix[row][col]` by
/// measuring the fraction of discrete IFFT impulse energy in negative time
/// (wrapped indices `N/2 + 1 ..< N`, i.e., `t in (-T/2, 0)`).
///
/// `max_negative_energy_ratio` (default `0.01`, i.e. 1%) sets the pass/fail
/// threshold and must lie in `[0.0, 1.0]`. Identically zero responses have
/// `total_energy == 0`, `negative_energy_ratio == 0.0`, and `passed == true`.
/// See `CausalityReport` for known finite-bandwidth and aliasing caveats.
pub fn Network::diagnose_causality(
  self : Network,
  row~ : Int32 = 0,
  col~ : Int32 = 0,
  freq_step_hz? : Double,
  max_negative_energy_ratio~ : Double = 0.01,
) -> Result[CausalityReport, String] {
  if !max_negative_energy_ratio.is_finite() ||
    max_negative_energy_ratio < 0.0 ||
    max_negative_energy_ratio > 1.0 {
    return Err(
      "max_negative_energy_ratio must be finite and in [0, 1], got \{max_negative_energy_ratio}",
    )
  }
  let td = match self.time_domain_response(row~, col~, freq_step_hz?) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let n = td.impulse.length()
  let half = n / 2
  let mut total_energy = 0.0
  let mut negative_time_energy = 0.0
  for i, value in td.impulse {
    let e = value * value
    total_energy += e
    if i > half {
      negative_time_energy += e
    }
  }
  let ratio = if total_energy == 0.0 {
    0.0
  } else {
    negative_time_energy / total_energy
  }
  Ok({
    row,
    col,
    total_energy,
    negative_time_energy,
    negative_energy_ratio: ratio,
    max_ratio_threshold: max_negative_energy_ratio,
    passed: ratio <= max_negative_energy_ratio,
  })
}
