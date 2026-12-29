///|
/// Serialize the network as Touchstone 2.0 text with keyword header
/// lines and an optional `[Noise Data]` section.
///
/// The output contains `[Version] 2.0`, the option line
/// (`# <unit> <kind> <format> R <z0>`), `[Number of Ports]`,
/// `[Number of Frequencies]`, optional `[Number of Noise Frequencies]`
/// (emitted only for 2-port networks with noise data), `[Reference]`,
/// `[Matrix Format] {Full|Lower|Upper}`, `[Two-Port Data Order] 21_12`
/// for 2-port `Full` networks, `[Network Data]`, the data records,
/// optional `[Noise Data]` rows, and `[End]`.
/// Data records are written in physical units (unnormalized for
/// `Y`/`Z`/`H`/`G` per Touchstone 2.0) using the standard `11 21 12 22`
/// 2-port order, row-major for 3+ ports (Full), and row-wise triangular
/// including the diagonal for Lower/Upper (which assumes a symmetric
/// matrix and omits the other triangle). Noise rows are
/// `freq nf_min_db |gamma_opt| angle_deg rn_ohms` (physical ohms) in the
/// selected frequency unit. The output can be read back with `parse_s1p` /
/// `parse_s2p` / `parse_s3p` / `parse_s4p` / `parse_touchstone`, including
/// Lower/Upper triangular layouts, noise parameters, and per-port
/// reference impedances.
///
/// As with `to_touchstone`, `DB` format writes zero magnitude as
/// `-300` dB and non-finite numbers as `0`.
pub fn Network::to_touchstone_v2(
  self : Network,
  format~ : DataFormat = RI,
  unit~ : FreqUnit = GHz,
  matrix_format~ : MatrixFormat = Full,
) -> String {
  let builder = StringBuilder()
  builder.write_string("[Version] 2.0\n")
  builder.write_string(
    "# \{unit.name()} \{self.kind.name()} \{format_name(format)} R \{format_number(self.z0)}\n",
  )
  builder.write_string("[Number of Ports] \{self.ports}\n")
  builder.write_string("[Number of Frequencies] \{self.point_count()}\n")
  let write_noise = self.ports == 2 && self.noise.length() > 0
  if write_noise {
    builder.write_string(
      "[Number of Noise Frequencies] \{self.noise.length()}\n",
    )
  }
  builder.write_string("[Reference]")
  let reference_impedances = if self.reference_impedances.length() == self.ports {
    self.reference_impedances
  } else {
    Array::make(self.ports, self.z0)
  }
  for value in reference_impedances {
    builder.write_string(" \{format_number(value)}")
  }
  builder.write_string("\n")
  builder.write_string("[Matrix Format] \{matrix_format.name()}\n")
  if self.ports == 2 && matrix_format == Full {
    builder.write_string("[Two-Port Data Order] 21_12\n")
  }
  builder.write_string("[Network Data]\n")
  let scale = unit.scale()
  for i, matrix in self.matrices {
    builder.write_string(format_number(self.freqs[i] / scale))
    let order = touchstone_data_order_for_format(self.ports, matrix_format)
    for (row, col) in order {
      let (a, b) = complex_to_pair(matrix[row][col], format)
      builder.write_string("  \{format_number(a)} \{format_number(b)}")
    }
    builder.write_string("\n")
  }
  if write_noise {
    builder.write_string("[Noise Data]\n")
    for row in self.noise {
      let gamma_mag = row.gamma_opt.abs()
      let gamma_angle = row.gamma_opt.arg_deg()
      // Touchstone 2.0 stores physical effective noise resistance Rn in ohms.
      let rn_ohms = row.rn_normalized * self.z0
      builder.write_string(
        "\{format_number(row.freq / scale)} \{format_number(row.nf_min_db)} \{format_number(gamma_mag)} \{format_number(gamma_angle)} \{format_number(rn_ohms)}\n",
      )
    }
  }
  builder.write_string("[End]\n")
  builder.to_string()
}

///|
/// Row/column emission order for the requested matrix format.
fn touchstone_data_order_for_format(
  ports : Int32,
  matrix_format : MatrixFormat,
) -> Array[(Int32, Int32)] {
  let order : Array[(Int32, Int32)] = []
  match matrix_format {
    Full => return touchstone_data_order(ports)
    Lower =>
      for row in 0..<ports {
        for col in 0..<(row + 1) {
          order.push((row, col))
        }
      }
    Upper =>
      for row in 0..<ports {
        for col in row..<ports {
          order.push((row, col))
        }
      }
  }
  order
}
