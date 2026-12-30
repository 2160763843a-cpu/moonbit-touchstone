///|
/// Serialize the network as Touchstone 2.0 or 2.1 text with keyword header
/// lines, optional `[Mixed-Mode Order]`, optional `[Begin Information]` /
/// `[End Information]`, and an optional `[Noise Data]` section.
///
/// The output contains `[Version] 2.1` when `self.version == V2_1` (or
/// `[Version] 2.0` otherwise), the option line
/// (`# <unit> <kind> <format> R <z0>`), `[Number of Ports]`,
/// `[Number of Frequencies]`, optional `[Number of Noise Frequencies]`
/// (emitted only for single-ended 2-port networks with noise data),
/// `[Reference]` (all per-port reference impedances),
/// `[Matrix Format] {Full|Lower|Upper}`, `[Two-Port Data Order] 21_12`
/// for 2-port `Full` networks, optional `[Mixed-Mode Order]`, optional
/// `[Begin Information]` / `[End Information]`, `[Network Data]`, the data
/// records, optional `[Noise Data]` rows, and `[End]`.
/// Data records are written in physical units (unnormalized for
/// `Y`/`Z`/`H`/`G` per Touchstone 2.0/2.1) using the standard `11 21 12 22`
/// 2-port order, row-major for 3+ ports (Full), and row-wise triangular
/// including the diagonal for Lower/Upper (which assumes a symmetric
/// matrix and omits the other triangle). Noise rows are
/// `freq nf_min_db |gamma_opt| angle_deg rn_ohms` (physical ohms) in the
/// selected frequency unit. The output can be read back with `parse_s1p` /
/// `parse_s2p` / `parse_s3p` / `parse_s4p` / `parse_touchstone` /
/// `parse_touchstone_auto`, round-tripping version `2.1`, triangular
/// layouts, noise parameters, per-port reference impedances,
/// `[Mixed-Mode Order]`, and `[Begin Information]` metadata.
///
/// As with `to_touchstone`, `DB` format writes zero magnitude as
/// `-300` dB and non-finite numbers as `0`. For explicit validation of
/// disallowed metadata (e.g. non-positive/mismatched per-port reference
/// impedances or invalid mixed-mode pairings), use
/// `to_touchstone_v2_checked`.
pub fn Network::to_touchstone_v2(
  self : Network,
  format~ : DataFormat = RI,
  unit~ : FreqUnit = GHz,
  matrix_format~ : MatrixFormat = Full,
) -> String {
  let target_version = if self.version == V2_1 { V2_1 } else { V2_0 }
  format_touchstone_v2(self, format, unit, matrix_format, target_version)
}

///|
/// Validate network metadata and serialize as Touchstone 2.0 or 2.1 text.
///
/// Returns `Err` for disallowed Touchstone 2.0/2.1 configurations:
/// - invalid port count (`< 1` or `> MAX_PORTS`) or empty/mismatched
///   frequency/matrix counts or wrong matrix dimensions;
/// - non-positive or non-finite `z0` or per-port `reference_impedances`,
///   or non-empty `reference_impedances` whose length differs from `ports`;
/// - `H`/`G` parameters on non-2-port networks;
/// - invalid `[Mixed-Mode Order]` (port coverage/pairing mismatch, `H`/`G`
///   parameters, or differing reference impedances within a differential
///   port pair);
/// - non-2.x `version` (`V1_0` or `V1_1`);
/// - `[Begin Information]` keys containing `[`, `]`, or newline characters.
///
/// When `version` is omitted, networks with `self.version == V2_1` emit
/// `[Version] 2.1` and all others emit `[Version] 2.0`.
pub fn Network::to_touchstone_v2_checked(
  self : Network,
  format~ : DataFormat = RI,
  unit~ : FreqUnit = GHz,
  matrix_format~ : MatrixFormat = Full,
  version? : TouchstoneVersion,
) -> Result[String, String] {
  let target_version = match version {
    Some(V2_0) => V2_0
    Some(V2_1) => V2_1
    Some(other) =>
      return Err(
        "to_touchstone_v2_checked requires version V2_0 or V2_1, got \{other.name()}",
      )
    None => if self.version == V2_1 { V2_1 } else { V2_0 }
  }
  if self.ports < 1 || self.ports > MAX_PORTS {
    return Err("unsupported port count \{self.ports}: expected 1..\{MAX_PORTS}")
  }
  match self.kind {
    H | G if self.ports != 2 =>
      return Err(
        "\{self.kind.name()} parameters are only defined for 2-port networks",
      )
    _ => ()
  }
  if self.freqs.length() == 0 {
    return Err("cannot write Touchstone 2.x file with zero frequency points")
  }
  if self.freqs.length() != self.matrices.length() {
    return Err(
      "frequency count (\{self.freqs.length()}) does not match matrix count (\{self.matrices.length()})",
    )
  }
  for i, f in self.freqs {
    if f < 0.0 || !f.is_finite() {
      return Err(
        "frequency at index \{i} must be finite and non-negative, got \{f}",
      )
    }
  }
  for i, matrix in self.matrices {
    if matrix.length() != self.ports {
      return Err(
        "matrix at index \{i} has \{matrix.length()} rows, expected \{self.ports}",
      )
    }
    for row in matrix {
      if row.length() != self.ports {
        return Err(
          "matrix at index \{i} has a row of length \{row.length()}, expected \{self.ports}",
        )
      }
    }
  }
  if self.z0 <= 0.0 || !self.z0.is_finite() {
    return Err(
      "reference impedance z0 must be positive and finite, got \{self.z0}",
    )
  }
  let refs = if self.reference_impedances.length() == 0 {
    Array::make(self.ports, self.z0)
  } else if self.reference_impedances.length() != self.ports {
    return Err(
      "per-port [Reference] impedance count (\{self.reference_impedances.length()}) does not match ports (\{self.ports})",
    )
  } else {
    self.reference_impedances
  }
  for i, value in refs {
    if value <= 0.0 || !value.is_finite() {
      return Err(
        "per-port [Reference] impedance for port \{i + 1} must be positive and finite, got \{value}",
      )
    }
  }
  if self.mixed_mode_order.length() > 0 {
    match self.kind {
      S | Y | Z => ()
      H | G =>
        return Err(
          "[Mixed-Mode Order] is only supported for S, Y, or Z parameters (got \{self.kind.name()})",
        )
    }
    match validate_mixed_mode_order(self.mixed_mode_order, self.ports) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
    match validate_mixed_mode_references(self.mixed_mode_order, refs) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
  }
  let mut seen_keyed_info = false
  for entry in self.information {
    let (key, value) = entry
    let trimmed = key.trim()
    if trimmed.contains("[") ||
      trimmed.contains("]") ||
      trimmed.contains("\n") ||
      trimmed.contains("\r") {
      return Err(
        "invalid [Begin Information] key '\{key}': keys must not contain '[', ']', or newlines",
      )
    }
    if trimmed.length() == 0 {
      if seen_keyed_info {
        return Err(
          "invalid [Begin Information] layout: free-form (empty-key) line cannot appear after a keyed entry",
        )
      }
      if value.trim().has_prefix("[") {
        return Err(
          "invalid [Begin Information] free-form line: cannot start with '['",
        )
      }
    } else {
      seen_keyed_info = true
      for val_line in value.split("\n") {
        if val_line.trim().has_prefix("[") {
          return Err(
            "invalid [Begin Information] value for '\{key}': continuation lines cannot start with '['",
          )
        }
      }
    }
  }
  Ok(format_touchstone_v2(self, format, unit, matrix_format, target_version))
}

///|
fn format_touchstone_v2(
  self : Network,
  format : DataFormat,
  unit : FreqUnit,
  matrix_format : MatrixFormat,
  target_version : TouchstoneVersion,
) -> String {
  let builder = StringBuilder()
  builder.write_string("[Version] \{target_version.name()}\n")
  builder.write_string(
    "# \{unit.name()} \{self.kind.name()} \{format_name(format)} R \{format_number(self.z0)}\n",
  )
  builder.write_string("[Number of Ports] \{self.ports}\n")
  builder.write_string("[Number of Frequencies] \{self.point_count()}\n")
  let write_noise = self.ports == 2 &&
    !self.is_mixed_mode() &&
    self.noise.length() > 0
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
  if self.mixed_mode_order.length() > 0 {
    builder.write_string("[Mixed-Mode Order]")
    for desc in self.mixed_mode_order {
      builder.write_string(" \{desc.name()}")
    }
    builder.write_string("\n")
  }
  if self.information.length() > 0 {
    builder.write_string("[Begin Information]\n")
    for entry in self.information {
      let (key, value) = entry
      let trimmed_key = key.trim().to_owned()
      if trimmed_key.length() == 0 {
        builder.write_string("\{value}\n")
      } else if value.length() == 0 {
        builder.write_string("[\{trimmed_key}]\n")
      } else if value.contains("\n") {
        builder.write_string("[\{trimmed_key}]\n\{value}\n")
      } else {
        builder.write_string("[\{trimmed_key}] \{value}\n")
      }
    }
    builder.write_string("[End Information]\n")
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
      // Touchstone 2.0/2.1 stores physical effective noise resistance Rn in ohms.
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
