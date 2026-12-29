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
      let (a, b) = complex_to_pair(matrix[row][col], format)
      builder.write_string("  \{format_number(a)} \{format_number(b)}")
    }
    builder.write_string("\n")
  }
  builder.to_string()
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
