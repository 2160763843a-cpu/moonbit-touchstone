///|
/// Export the dataset as CSV text: a header row followed by one row per
/// frequency point. Columns are `freq_hz` then `<kind><row><col>_re` /
/// `_im` pairs in row-major order (for a 2-port S network:
/// `s11, s12, s21, s22`). Numbers use full double precision.
pub fn Network::to_csv(self : Network) -> String {
  let builder = StringBuilder()
  let prefix = self.kind.name().to_lower()
  builder.write_string("freq_hz")
  for row in 0..<self.ports {
    for col in 0..<self.ports {
      if self.ports >= 10 {
        builder.write_string(
          ",\{prefix}\{row + 1}_\{col + 1}_re,\{prefix}\{row + 1}_\{col + 1}_im",
        )
      } else {
        builder.write_string(
          ",\{prefix}\{row + 1}\{col + 1}_re,\{prefix}\{row + 1}\{col + 1}_im",
        )
      }
    }
  }
  builder.write_string("\n")
  for i, matrix in self.matrices {
    builder.write_string(json_number(self.freqs[i]))
    for row in matrix {
      for value in row {
        builder.write_string(
          ",\{json_number(value.re)},\{json_number(value.im)}",
        )
      }
    }
    builder.write_string("\n")
  }
  builder.to_string()
}

///|
/// Export the dataset as a JSON string with the shape:
/// `{"ports":2,"z0":50,"reference_impedances":[50,50],"kind":"S",
/// "points":[{"freq_hz":1e9,"matrix":[[{"re":0,"im":0},...],...]},...],
/// "noise":[{"freq_hz":1e9,"nf_min_db":1.5,"gamma_opt":{"re":0,"im":0},
/// "rn_normalized":0.18},...]}`.
/// Non-finite numbers (which valid Touchstone data should not contain)
/// are emitted as `null` to keep the output valid JSON.
pub fn Network::to_json(self : Network) -> String {
  let builder = StringBuilder()
  let refs = if self.reference_impedances.length() == self.ports {
    self.reference_impedances
  } else {
    Array::make(self.ports, self.z0)
  }
  builder.write_string(
    "{" +
    "\"ports\":\{self.ports},\"z0\":\{json_number(self.z0)},\"reference_impedances\":[",
  )
  for i, value in refs {
    if i > 0 {
      builder.write_string(",")
    }
    builder.write_string(json_number(value))
  }
  builder.write_string("],\"kind\":\"\{self.kind.name()}\",\"points\":[")
  for i, matrix in self.matrices {
    if i > 0 {
      builder.write_string(",")
    }
    builder.write_string(
      "{" + "\"freq_hz\":\{json_number(self.freqs[i])},\"matrix\":[",
    )
    for r, row in matrix {
      if r > 0 {
        builder.write_string(",")
      }
      builder.write_string("[")
      for c, value in row {
        if c > 0 {
          builder.write_string(",")
        }
        builder.write_string(
          "{" +
          "\"re\":\{json_number(value.re)},\"im\":\{json_number(value.im)}}",
        )
      }
      builder.write_string("]")
    }
    builder.write_string("]}")
  }
  builder.write_string("],\"noise\":[")
  for i, row in self.noise {
    if i > 0 {
      builder.write_string(",")
    }
    builder.write_string(
      "{" +
      "\"freq_hz\":\{json_number(row.freq)}," +
      "\"nf_min_db\":\{json_number(row.nf_min_db)}," +
      "\"gamma_opt\":{\"re\":\{json_number(row.gamma_opt.re)},\"im\":\{json_number(row.gamma_opt.im)}}," +
      "\"rn_normalized\":\{json_number(row.rn_normalized)}}",
    )
  }
  builder.write_string("]}")
  builder.to_string()
}

///|
/// Human-readable summary report: dataset metadata plus, for S-parameter
/// data (converting first if needed), a per-point table of return loss,
/// insertion loss (2-port only) and VSWR. At most 20 table rows are
/// shown; longer sweeps are truncated with a note.
pub fn Network::summary(self : Network) -> String {
  let builder = StringBuilder()
  builder.write_string(
    "Touchstone network: \{self.ports}-port \{self.kind.name()} parameters, reference impedance \{format_fixed(self.z0, 1)} ohm\n",
  )
  builder.write_string("Frequency points: \{self.point_count()}\n")
  match (self.freq_min(), self.freq_max()) {
    (Some(lo), Some(hi)) =>
      builder.write_string(
        "Frequency range: \{format_freq(lo)} to \{format_freq(hi)}\n",
      )
    _ => ()
  }
  match self.to_s() {
    Ok(s) =>
      if s.point_count() > 0 {
        builder.write_string("\n")
        if s.ports == 2 {
          builder.write_string(
            "freq          |S11|    RL(dB)   |S21|    IL(dB)   VSWR\n",
          )
        } else {
          builder.write_string("freq          |S11|    RL(dB)   VSWR\n")
        }
        let shown = if s.point_count() > 20 { 20 } else { s.point_count() }
        for i in 0..<shown {
          let s11 = s.matrices[i][0][0]
          let mut line = pad_right(format_freq(s.freqs[i]), 14) +
            pad_right(format_fixed(s11.abs(), 4), 9) +
            pad_right(format_fixed(return_loss_db(s11), 2), 9)
          if s.ports == 2 {
            let s21 = s.matrices[i][1][0]
            line = line +
              pad_right(format_fixed(s21.abs(), 4), 9) +
              pad_right(format_fixed(insertion_loss_db(s21), 2), 9)
          }
          line = line + format_fixed(vswr(s11), 3) + "\n"
          builder.write_string(line)
        }
        if s.point_count() > shown {
          builder.write_string("... (\{s.point_count() - shown} more points)\n")
        }
      }
    Err(_) =>
      builder.write_string(
        "(S-parameter metrics unavailable: conversion is singular)\n",
      )
  }
  builder.to_string()
}

///|
/// Format a frequency in Hz with an engineering unit, e.g. `2.45 GHz`.
pub fn format_freq(hz : Double) -> String {
  let magnitude = hz.abs()
  if magnitude >= 1.0e9 {
    "\{format_trimmed(hz / 1.0e9)} GHz"
  } else if magnitude >= 1.0e6 {
    "\{format_trimmed(hz / 1.0e6)} MHz"
  } else if magnitude >= 1.0e3 {
    "\{format_trimmed(hz / 1.0e3)} kHz"
  } else {
    "\{format_trimmed(hz)} Hz"
  }
}

///|
/// Format with a fixed number of decimal places, e.g. `format_fixed(1.5, 2)`
/// is `"1.50"`. Non-finite values render as `inf`, `-inf` or `nan`.
pub fn format_fixed(value : Double, decimals : Int32) -> String {
  if value.is_nan() {
    return "nan"
  }
  if value.is_pos_inf() {
    return "inf"
  }
  if value.is_neg_inf() {
    return "-inf"
  }
  let scale = @math.pow(10.0, decimals.to_double())
  let rounded = (value.abs() * scale).round()
  let int_part = (rounded / scale).floor()
  let frac_part = rounded - int_part * scale
  let sign = if value < 0.0 && rounded > 0.0 { "-" } else { "" }
  if decimals <= 0 {
    return sign + int_part.to_int64().to_string()
  }
  let mut frac = frac_part.to_int64().to_string()
  while frac.length() < decimals {
    frac = "0" + frac
  }
  sign + int_part.to_int64().to_string() + "." + frac
}

///|
/// Fixed-point with up to 6 decimals, trailing zeros trimmed.
fn format_trimmed(value : Double) -> String {
  let text = format_fixed(value, 6)
  if !text.contains(".") {
    return text
  }
  let mut result = text
  while result.has_suffix("0") {
    result = result[:result.length() - 1].to_owned()
  }
  if result.has_suffix(".") {
    result = result[:result.length() - 1].to_owned()
  }
  result
}

///|
/// Full-precision number for CSV/JSON; `null` for non-finite values.
fn json_number(value : Double) -> String {
  if value.is_finite() {
    value.to_string()
  } else {
    "null"
  }
}

///|
fn pad_right(text : String, width : Int32) -> String {
  let mut result = text
  while result.length() < width {
    result = result + " "
  }
  result
}
