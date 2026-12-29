///|
/// Frequency unit for the Touchstone option line and data records.
/// Frequencies inside a `Network` are always stored in Hz; the unit only
/// affects how they are written out (and read in, see `parse_touchstone`).
#derive(Debug, Eq)
pub(all) enum FreqUnit {
  Hz
  KHz
  MHz
  GHz
}

///|
/// Option-line token for the unit: `"Hz"`, `"kHz"`, `"MHz"` or `"GHz"`.
pub fn FreqUnit::name(self : FreqUnit) -> String {
  match self {
    Hz => "Hz"
    KHz => "kHz"
    MHz => "MHz"
    GHz => "GHz"
  }
}

///|
/// How many Hz one unit represents: file frequency = Hz / scale.
pub fn FreqUnit::scale(self : FreqUnit) -> Double {
  match self {
    Hz => 1.0
    KHz => 1.0e3
    MHz => 1.0e6
    GHz => 1.0e9
  }
}

///|
/// Serialize the network back to Touchstone 1.0 text: an option line
/// (`# <unit> <kind> <format> R <z0>`) followed by one data record per
/// frequency point. 1-port files write `S11`; 2-port networks use the
/// special order `11 21 12 22` required by the specification; 3+ port
/// networks write the N*N matrix row-major, matching the parser.
/// Non-S parameters (`Y`/`Z`/`H`/`G`) are normalized by `z0` per the
/// Touchstone 1.0 specification. For 2-port networks with noise data
/// starting at or below the last network frequency, trailing Touchstone
/// 1.0 noise rows (`freq nf_min_db |gamma_opt| angle_deg rn_normalized`)
/// are appended.
///
/// In `DB` format a zero magnitude is written as `-300` dB (the true
/// value is negative infinity, which Touchstone cannot represent);
/// reading it back yields a magnitude of `1e-15`, effectively zero.
pub fn Network::to_touchstone(
  self : Network,
  format~ : DataFormat = RI,
  unit~ : FreqUnit = GHz,
) -> String {
  let builder = StringBuilder()
  builder.write_string(
    "# \{unit.name()} \{self.kind.name()} \{format_name(format)} R \{format_number(self.z0)}\n",
  )
  let scale = unit.scale()
  for i, matrix in self.matrices {
    builder.write_string(format_number(self.freqs[i] / scale))
    // File order: 1-port [11]; 2-port [11, 21, 12, 22]; 3+ ports row-major.
    let order = touchstone_data_order(self.ports)
    for (row, col) in order {
      let entry = normalize_v1_entry(
        matrix[row][col],
        self.kind,
        row,
        col,
        self.z0,
      )
      let (a, b) = complex_to_pair(entry, format)
      builder.write_string("  \{format_number(a)} \{format_number(b)}")
    }
    builder.write_string("\n")
  }
  if self.ports == 2 &&
    self.noise.length() > 0 &&
    self.freqs.length() > 0 &&
    self.noise[0].freq <= self.freqs[self.freqs.length() - 1] {
    for row in self.noise {
      let gamma_mag = row.gamma_opt.abs()
      let gamma_angle = row.gamma_opt.arg_deg()
      builder.write_string(
        "\{format_number(row.freq / scale)} \{format_number(row.nf_min_db)} \{format_number(gamma_mag)} \{format_number(gamma_angle)} \{format_number(row.rn_normalized)}\n",
      )
    }
  }
  builder.to_string()
}

///|
/// Normalize physical Y/Z/H/G entries by `z0` for Touchstone 1.0 output.
fn normalize_v1_entry(
  value : Complex,
  kind : ParamKind,
  row : Int32,
  col : Int32,
  z0 : Double,
) -> Complex {
  match kind {
    S => value
    Z => value.div_real(z0)
    Y => value.scale(z0)
    H =>
      if row == 0 && col == 0 {
        value.div_real(z0)
      } else if row == 1 && col == 1 {
        value.scale(z0)
      } else {
        value
      }
    G =>
      if row == 0 && col == 0 {
        value.scale(z0)
      } else if row == 1 && col == 1 {
        value.div_real(z0)
      } else {
        value
      }
  }
}

///|
/// Row/column pairs in Touchstone file order: 1-port `11`, 2-port
/// `11 21 12 22` (the historical special order), 3+ ports row-major.
fn touchstone_data_order(ports : Int32) -> Array[(Int32, Int32)] {
  let order : Array[(Int32, Int32)] = []
  if ports == 1 {
    order.push((0, 0))
  } else if ports == 2 {
    order.push((0, 0))
    order.push((1, 0))
    order.push((0, 1))
    order.push((1, 1))
  } else {
    for row in 0..<ports {
      for col in 0..<ports {
        order.push((row, col))
      }
    }
  }
  order
}

///|
fn format_name(format : DataFormat) -> String {
  match format {
    RI => "RI"
    MA => "MA"
    DB => "DB"
  }
}

///|
/// Inverse of `pair_to_complex` in parse.mbt.
fn complex_to_pair(value : Complex, format : DataFormat) -> (Double, Double) {
  match format {
    RI => (value.re, value.im)
    MA => (value.abs(), value.arg_deg())
    DB => {
      let magnitude = value.abs()
      let db = if magnitude == 0.0 {
        -300.0
      } else {
        20.0 * @math.log10(magnitude)
      }
      (db, value.arg_deg())
    }
  }
}

///|
/// Full-precision decimal for Touchstone output. Non-finite values
/// (which valid network data should not contain) are written as `0`
/// rather than producing an unparseable file.
fn format_number(value : Double) -> String {
  if value.is_finite() {
    value.to_string()
  } else {
    "0"
  }
}
