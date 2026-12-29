///|
/// Worst-case result for one metric inside a frequency band.
///
/// - For return loss, `worst_value_db` is the minimum RL in the band and
///   `passed` means `min RL >= threshold`.
/// - For insertion loss, `worst_value_db` is the maximum IL in the band
///   and `passed` means `max IL <= threshold`.
#derive(Debug)
pub(all) struct BandMetric {
  worst_value_db : Double
  worst_freq_hz : Double
  passed : Bool
}

///|
/// Result of an in-band RL/IL compliance check.
///
/// `passed` is true only when every requested metric passes at every
/// stored frequency point inside the inclusive band. Each requested
/// metric reports its own worst point; an omitted threshold leaves the
/// corresponding field as `None`.
#derive(Debug)
pub(all) struct BandCheck {
  passed : Bool
  points_checked : Int32
  return_loss : BandMetric?
  insertion_loss : BandMetric?
}

///|
/// Check return-loss and/or insertion-loss limits over an inclusive
/// frequency band `[start_hz, stop_hz]`.
///
/// Only the network's stored frequency points inside the band are
/// evaluated (no synthetic edge points are added). `min_return_loss_db`
/// is the minimum acceptable return loss in dB; `max_insertion_loss_db`
/// is the maximum acceptable insertion loss in dB. At least one threshold
/// must be supplied. Insertion-loss checks require a 2-port network.
/// Networks stored as Y/Z/H/G are converted to S first.
///
/// The worst return-loss point is the frequency with the smallest RL;
/// the worst insertion-loss point is the frequency with the largest IL.
/// Ties keep the first point in sweep order. Errors are returned for an
/// invalid band, no in-band points, non-finite thresholds, or a failed
/// conversion to S parameters.
pub fn Network::check_band(
  self : Network,
  start_hz : Double,
  stop_hz : Double,
  min_return_loss_db? : Double,
  max_insertion_loss_db? : Double,
) -> Result[BandCheck, String] {
  if !start_hz.is_finite() || !stop_hz.is_finite() {
    return Err(
      "band limits must be finite, got \{start_hz} Hz and \{stop_hz} Hz",
    )
  }
  if start_hz > stop_hz {
    return Err("band start \{start_hz} Hz exceeds band stop \{stop_hz} Hz")
  }
  if min_return_loss_db is None && max_insertion_loss_db is None {
    return Err(
      "at least one of min_return_loss_db or max_insertion_loss_db is required",
    )
  }
  match min_return_loss_db {
    Some(value) =>
      if !value.is_finite() {
        return Err("min_return_loss_db must be finite, got \{value}")
      }
    None => ()
  }
  match max_insertion_loss_db {
    Some(value) =>
      if !value.is_finite() {
        return Err("max_insertion_loss_db must be finite, got \{value}")
      }
    None => ()
  }
  if max_insertion_loss_db is Some(_) && self.ports != 2 {
    return Err("insertion loss requires a 2-port network")
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let mut points_checked : Int32 = 0
  let mut worst_rl : Double? = None
  let mut worst_rl_freq = 0.0
  let mut worst_il : Double? = None
  let mut worst_il_freq = 0.0
  for i, freq in s.freqs {
    if freq >= start_hz && freq <= stop_hz {
      points_checked += 1
      if min_return_loss_db is Some(_) {
        let rl = return_loss_db(s.matrices[i][0][0])
        match worst_rl {
          None => {
            worst_rl = Some(rl)
            worst_rl_freq = freq
          }
          Some(current) =>
            if rl < current {
              worst_rl = Some(rl)
              worst_rl_freq = freq
            }
        }
      }
      if max_insertion_loss_db is Some(_) {
        let il = insertion_loss_db(s.matrices[i][1][0])
        match worst_il {
          None => {
            worst_il = Some(il)
            worst_il_freq = freq
          }
          Some(current) =>
            if il > current {
              worst_il = Some(il)
              worst_il_freq = freq
            }
        }
      }
    }
  }
  if points_checked == 0 {
    return Err(
      "no frequency points inside band \{start_hz} Hz to \{stop_hz} Hz",
    )
  }
  let return_loss : BandMetric? = match (min_return_loss_db, worst_rl) {
    (Some(threshold), Some(value)) =>
      Some({
        worst_value_db: value,
        worst_freq_hz: worst_rl_freq,
        passed: value >= threshold,
      })
    _ => None
  }
  let insertion_loss : BandMetric? = match (max_insertion_loss_db, worst_il) {
    (Some(threshold), Some(value)) =>
      Some({
        worst_value_db: value,
        worst_freq_hz: worst_il_freq,
        passed: value <= threshold,
      })
    _ => None
  }
  let mut passed = true
  match return_loss {
    Some(metric) => if !metric.passed { passed = false }
    None => ()
  }
  match insertion_loss {
    Some(metric) => if !metric.passed { passed = false }
    None => ()
  }
  Ok({ passed, points_checked, return_loss, insertion_loss, })
}
