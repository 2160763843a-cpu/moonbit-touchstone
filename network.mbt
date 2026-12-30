///|
/// Which kind of network parameters a `Network` stores.
///
/// - `S`: scattering parameters, dimensionless, referenced to `z0`.
/// - `Y`: admittance parameters, in siemens.
/// - `Z`: impedance parameters, in ohms.
/// - `H`: hybrid parameters (2-port only): `H11` in ohms, `H12` and
///   `H21` dimensionless, `H22` in siemens.
/// - `G`: inverse hybrid parameters (2-port only): `G11` in siemens,
///   `G12` and `G21` dimensionless, `G22` in ohms.
#derive(Debug, Eq)
pub(all) enum ParamKind {
  S
  Y
  Z
  H
  G
}

///|
/// Short uppercase name of a parameter kind: `"S"`, `"Y"`, `"Z"`, `"H"`
/// or `"G"`.
pub fn ParamKind::name(self : ParamKind) -> String {
  match self {
    S => "S"
    Y => "Y"
    Z => "Z"
    H => "H"
    G => "G"
  }
}

///|
/// Touchstone specification version of a parsed or constructed network.
///
/// - `V1_0`: Touchstone 1.0 (single reference impedance on the option line).
/// - `V1_1`: Touchstone 1.1 (per-port reference resistances on the option line,
///   defined by TSIRD 5.1 in the Touchstone 2.1 specification).
/// - `V2_0`: Touchstone 2.0 (`[Version] 2.0`).
/// - `V2_1`: Touchstone 2.1 (`[Version] 2.1`).
#derive(Debug, Eq)
pub(all) enum TouchstoneVersion {
  V1_0
  V1_1
  V2_0
  V2_1
}

///|
/// Touchstone specification version string (`"1.0"`, `"1.1"`, `"2.0"`, or
/// `"2.1"`).
pub fn TouchstoneVersion::name(self : TouchstoneVersion) -> String {
  match self {
    V1_0 => "1.0"
    V1_1 => "1.1"
    V2_0 => "2.0"
    V2_1 => "2.1"
  }
}

///|
/// One row of Touchstone noise parameters for a 2-port device, parsed
/// either from a Touchstone 1.0 trailing noise block or a Touchstone 2.0
/// `[Noise Data]` section.
///
/// - `freq`: frequency in Hz.
/// - `nf_min_db`: minimum noise figure in dB.
/// - `gamma_opt`: optimum source reflection coefficient (magnitude and
///   angle in the file, stored here as a complex value).
/// - `rn_normalized`: equivalent noise resistance normalized to the
///   reference impedance (`Rn / z0`). Touchstone 1.0 files already store
///   `Rn / R`; Touchstone 2.0 `[Noise Data]` stores physical `Rn` in ohms
///   and is normalized by `z0` on parse (and converted back to ohms by
///   `to_touchstone_v2`).
#derive(Debug)
pub(all) struct NoiseParams {
  freq : Double
  nf_min_db : Double
  gamma_opt : Complex
  rn_normalized : Double
}

///|
/// A frequency-swept network-parameter dataset, as parsed from a
/// Touchstone file.
///
/// - `ports`: number of ports (any N >= 1; 1-port, 2-port and N-port
///   Touchstone files are supported).
/// - `z0`: nominal reference impedance in ohms (port 1 reference; equal to
///   every entry of `reference_impedances` for the common case).
/// - `kind`: whether `matrices` holds S, Y, Z, H or G parameters (stored
///   in physical units: ohms/siemens for Z/Y/H/G).
/// - `reference_impedances`: per-port reference impedances in ohms. Files
///   without a Touchstone 2.0 `[Reference]` line store `z0` repeated for
///   each port; `[Reference]` values (including differing per-port
///   values) are preserved here and written back by
///   `to_touchstone_v2`.
/// - `freqs`: frequency points in Hz, in file order.
/// - `matrices`: one `ports x ports` row-major matrix per frequency point,
///   so `matrices[i][row][col]` is the parameter at `freqs[i]` for the
///   response at port `row + 1` due to excitation at port `col + 1`.
///   For a 2-port S matrix this is `[[S11, S12], [S21, S22]]`.
/// - `noise`: noise parameters from a Touchstone 1.0 trailing noise block
///   or a Touchstone 2.0/2.1 `[Noise Data]` section, empty when the file
///   has none. Operations that change the reference impedance or parameter
///   kind drop it, since the stored values are tied to the original `z0`.
/// - `version`: Touchstone specification version (`V1_0`, `V1_1`, `V2_0`,
///   or `V2_1`) detected during parsing. `to_touchstone_v2` emits
///   `[Version] 2.1` when `version == V2_1` and `[Version] 2.0` otherwise.
/// - `information`: metadata key-value pairs parsed from a Touchstone
///   2.0/2.1 `[Begin Information]` / `[End Information]` section (empty
///   when absent). Free-form lines without a keyword or key-value
///   separator are stored with an empty key `""`. Round-tripped by
///   `to_touchstone_v2`.
/// - `mixed_mode_order`: port descriptors from a Touchstone 2.0/2.1
///   `[Mixed-Mode Order]` section (empty for conventional single-ended
///   networks). When non-empty, `matrices` are stored in that mixed-mode
///   row/column order and `to_single_ended` / `mixed_mode_at` /
///   `to_touchstone_v2` preserve and convert it.
#derive(Debug)
pub(all) struct Network {
  ports : Int32
  z0 : Double
  kind : ParamKind
  freqs : Array[Double]
  matrices : Array[Array[Array[Complex]]]
  noise : Array[NoiseParams]
  reference_impedances : Array[Double]
  version : TouchstoneVersion
  information : Array[(String, String)]
  mixed_mode_order : Array[MixedModeDescriptor]
}

///|
/// Whether the network stores mixed-mode data (`mixed_mode_order` is
/// non-empty) rather than conventional single-ended parameters.
pub fn Network::is_mixed_mode(self : Network) -> Bool {
  self.mixed_mode_order.length() > 0
}

///|
/// Look up the first metadata value matching `key` (case-insensitive) in
/// `self.information`, or `None` if absent.
pub fn Network::information_get(self : Network, key : String) -> String? {
  let target = key.trim().to_upper()
  for entry in self.information {
    let (k, v) = entry
    if k.trim().to_upper() == target {
      return Some(v)
    }
  }
  None
}

///|
/// Whether all per-port reference impedances are equal (or absent).
/// Operations that assume a single shared reference impedance use this to
/// reject networks parsed from files with differing `[Reference]` values.
pub fn Network::has_uniform_reference(self : Network) -> Bool {
  if self.reference_impedances.length() == 0 {
    return true
  }
  let first = self.reference_impedances[0]
  for value in self.reference_impedances {
    if value != first {
      return false
    }
  }
  true
}

///|
/// Number of frequency points in the dataset.
pub fn Network::point_count(self : Network) -> Int32 {
  self.freqs.length()
}

///|
/// Frequency in Hz at point `index`, or `None` if out of range.
pub fn Network::freq_at(self : Network, index : Int32) -> Double? {
  self.freqs.get(index)
}

///|
/// Parameter matrix at frequency point `index` (row-major,
/// `matrix[row][col]`), or `None` if out of range.
pub fn Network::matrix_at(
  self : Network,
  index : Int32,
) -> Array[Array[Complex]]? {
  self.matrices.get(index)
}

///|
/// Single parameter value at frequency point `index`, response port
/// `row + 1`, excitation port `col + 1` (both 0-based), or `None` if any
/// index is out of range. For example `param_at(i, 1, 0)` is S21.
pub fn Network::param_at(
  self : Network,
  index : Int32,
  row : Int32,
  col : Int32,
) -> Complex? {
  match self.matrices.get(index) {
    Some(matrix) =>
      match matrix.get(row) {
        Some(r) => r.get(col)
        None => None
      }
    None => None
  }
}

///|
/// Lowest frequency in Hz, or `None` for an empty dataset.
pub fn Network::freq_min(self : Network) -> Double? {
  let mut result : Double? = None
  for f in self.freqs {
    match result {
      None => result = Some(f)
      Some(current) => if f < current { result = Some(f) }
    }
  }
  result
}

///|
/// Highest frequency in Hz, or `None` for an empty dataset.
pub fn Network::freq_max(self : Network) -> Double? {
  let mut result : Double? = None
  for f in self.freqs {
    match result {
      None => result = Some(f)
      Some(current) => if f > current { result = Some(f) }
    }
  }
  result
}
