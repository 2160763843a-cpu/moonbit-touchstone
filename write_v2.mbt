///|
/// Serialize the network as Touchstone 2.0 text with keyword header
/// lines and an optional `[Noise Data]` section.
///
/// The output contains `[Version] 2.0`, the option line
/// (`# <unit> <kind> <format> R <z0>`), `[Number of Ports]`,
/// `[Number of Frequencies]`, `[Number of Noise Frequencies]`,
/// `[Reference]`, `[Matrix Format] Full`, `[Two-Port Data Order] 21_12`
/// for 2-port networks, `[Network Data]`, the data records, optional
/// `[Noise Data]` rows, and `[End]`. Data records are written in the
/// standard `11 21 12 22` 2-port order; noise rows are
/// `freq nf_min_db |gamma_opt| angle_deg rn_normalized` in the selected
/// frequency unit. The output can be read back with `parse_s1p` /
/// `parse_s2p`, including the stored noise parameters.
///
/// As with `to_touchstone`, `DB` format writes zero magnitude as
/// `-300` dB and non-finite numbers as `0`.
pub fn Network::to_touchstone_v2(
  self : Network,
  format~ : DataFormat = RI,
  unit~ : FreqUnit = GHz,
) -> String {
  let builder = StringBuilder()
  builder.write_string("[Version] 2.0\n")
  builder.write_string(
    "# \{unit.name()} \{self.kind.name()} \{format_name(format)} R \{format_number(self.z0)}\n",
  )
  builder.write_string("[Number of Ports] \{self.ports}\n")
  builder.write_string("[Number of Frequencies] \{self.point_count()}\n")
  builder.write_string("[Number of Noise Frequencies] \{self.noise.length()}\n")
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
  builder.write_string("[Matrix Format] Full\n")
  if self.ports == 2 {
    builder.write_string("[Two-Port Data Order] 21_12\n")
  }
  builder.write_string("[Network Data]\n")
  let scale = unit.scale()
  for i, matrix in self.matrices {
    builder.write_string(format_number(self.freqs[i] / scale))
    let order : Array[(Int32, Int32)] = if self.ports == 1 {
      [(0, 0)]
    } else {
      [(0, 0), (1, 0), (0, 1), (1, 1)]
    }
    for (row, col) in order {
      let (a, b) = complex_to_pair(matrix[row][col], format)
      builder.write_string("  \{format_number(a)} \{format_number(b)}")
    }
    builder.write_string("\n")
  }
  if self.noise.length() > 0 {
    builder.write_string("[Noise Data]\n")
    for row in self.noise {
      let gamma_mag = row.gamma_opt.abs()
      let gamma_angle = row.gamma_opt.arg_deg()
      builder.write_string(
        "\{format_number(row.freq / scale)} \{format_number(row.nf_min_db)} \{format_number(gamma_mag)} \{format_number(gamma_angle)} \{format_number(row.rn_normalized)}\n",
      )
    }
  }
  builder.write_string("[End]\n")
  builder.to_string()
}
