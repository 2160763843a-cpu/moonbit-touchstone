///|
/// Data format of the value pairs in a Touchstone file.
///
/// - `RI`: real / imaginary parts.
/// - `MA`: magnitude / angle in degrees.
/// - `DB`: magnitude in dB (`20 * log10(|value|)`) / angle in degrees.
#derive(Debug, Eq)
pub(all) enum DataFormat {
  RI
  MA
  DB
}

///|
/// Touchstone 2.0 matrix storage layout: full N×N, lower triangular
/// (row-wise including diagonal; upper half reconstructed by symmetry),
/// or upper triangular (row-wise including diagonal; lower half by
/// symmetry).
#derive(Debug, Eq)
pub(all) enum MatrixFormat {
  Full
  Lower
  Upper
}

///|
/// Touchstone `[Matrix Format]` keyword spelling.
pub fn MatrixFormat::name(self : MatrixFormat) -> String {
  match self {
    Full => "Full"
    Lower => "Lower"
    Upper => "Upper"
  }
}

///|
/// Hard input limits for parsing (clear errors instead of unbounded work).
pub const MAX_PORTS : Int32 = 32

///|
pub const MAX_FREQUENCIES : Int32 = 1000000

///|
pub const MAX_NOISE_FREQUENCIES : Int32 = 1000000

///|
pub const MAX_LINE_LENGTH : Int32 = 65536

///|
/// Options from the Touchstone option line (`# GHz S MA R 50`).
/// Defaults follow the Touchstone 1.0 specification: GHz, S parameters,
/// MA format, 50 ohm reference.
priv struct ParseOptions {
  mut is_v2 : Bool
  mut freq_scale : Double // multiply file frequencies by this to get Hz
  mut kind : ParamKind
  mut format : DataFormat
  mut z0 : Double
  // Touchstone 2.0: `[Reference]` overrides the option line's `R` value.
  mut reference_locked : Bool
  // Per-port values from a Touchstone 2.0 `[Reference]` line, empty when
  // the line is absent (then z0 applies to every port).
  mut reference_impedances : Array[Double]
  // Touchstone 2.0 `[Two-Port Data Order]`: false = `21_12` (the 1.0
  // order 11 21 12 22), true = `12_21` (11 12 21 22).
  mut two_port_order_12_21 : Bool
  // Touchstone 2.0 `[Number of Frequencies]`, -1 when not declared.
  mut expected_frequencies : Int32
  // Touchstone 2.0 `[Number of Noise Frequencies]`, -1 when not declared.
  mut expected_noise_frequencies : Int32
  // Touchstone 2.0 `[Matrix Format]` (Full/Lower/Upper).
  mut matrix_format : MatrixFormat
}

///|
fn default_options() -> ParseOptions {
  {
    is_v2: false,
    freq_scale: 1.0e9,
    kind: S,
    format: MA,
    z0: 50.0,
    reference_locked: false,
    reference_impedances: [],
    two_port_order_12_21: false,
    expected_frequencies: -1,
    expected_noise_frequencies: -1,
    matrix_format: Full,
  }
}

///|
/// A whitespace-separated token together with its 1-based source line,
/// so parse errors can point at the offending line.
priv struct Token {
  text : String
  line : Int32
}

///|
/// Parse Touchstone text for a network with `ports` ports (any N >= 1).
///
/// Handles the option line (`# unit parameter format R impedance`, with
/// units Hz/kHz/MHz/GHz, parameters S/Y/Z/H/G and formats RI/MA/DB; H/G
/// are only accepted for 2-port files), `!`
/// comments anywhere on a line, and data records continued across lines.
/// Frequencies are converted to Hz. For 1-port files the data is `S11`;
/// for 2-port files the value order is `11 21 12 22` as required by the
/// specification; for 3+ ports the N*N matrix is listed row-major
/// (`S11 S12 ... S1N S21 ... SNN`), possibly continued across lines. The
/// returned matrices are row-major at every frequency point.
///
/// Touchstone 1.0 files normalize non-S parameters (`Y`/`Z`/`H`/`G`) by the
/// reference impedance `R` (default 50 ohm), and 2-port files may append
/// trailing noise rows (5 values per row, normalized `Rn/R`, starting where
/// frequency drops to `<=` the preceding network frequency); both are
/// converted to physical units (`Y`/`Z`/`H`/`G`) and `Network.noise`.
///
/// Touchstone 2.0 keyword lines are supported for N-port files:
/// `[Version]`, `[Number of Ports]`, `[Number of Frequencies]`,
/// `[Number of Noise Frequencies]`, `[Reference]` (one real impedance per
/// port, or real/imaginary pairs with zero imaginary part; differing
/// per-port values are preserved in `Network.reference_impedances`),
/// `[Matrix Format]` (`Full`, `Lower`, or `Upper`; triangular layouts are
/// row-wise including the diagonal and mirrored symmetrically),
/// `[Two-Port Data Order]` (`21_12` or `12_21`, 2-port only),
/// `[Network Data]`, `[Noise Data]` (parsed into `Network.noise`; physical
/// `Rn` in ohms normalized by `z0`), `[Begin Information]` /
/// `[End Information]` (skipped) and `[End]`. Touchstone 2.0 `Y`/`Z`/`H`/`G`
/// values are stored in unnormalized physical units. Declared port and
/// frequency counts are checked against the data.
///
/// Returns `Err` with a message containing the 1-based line number for
/// malformed input; never panics on bad data.
pub fn parse_touchstone(
  text : String,
  ports : Int32,
) -> Result[Network, String] {
  if ports < 1 {
    return Err("unsupported port count \{ports}: port count must be at least 1")
  }
  if ports > MAX_PORTS {
    return Err(
      "unsupported port count \{ports}: maximum supported is \{MAX_PORTS} ports",
    )
  }
  let options = default_options()
  let mut seen_option_line = false
  let mut seen_data = false
  let mut in_information = false
  let mut in_noise_data = false
  let tokens : Array[Token] = []
  let noise_tokens : Array[Token] = []
  let lines = Array::from_iter(text.split("\n"))
  for line_index, raw_line in lines {
    let line_no = line_index + 1
    if raw_line.length() > MAX_LINE_LENGTH {
      return Err(
        "line \{line_no}: line length \{raw_line.length()} exceeds maximum \{MAX_LINE_LENGTH} characters",
      )
    }
    // Strip `!` comments (whole-line or trailing).
    let without_comment = match raw_line.split_once("!") {
      Some((before, _)) => before
      None => raw_line
    }
    let line = without_comment.trim().to_owned()
    if line.length() == 0 {
      continue
    }
    if in_information {
      if line.to_upper().has_prefix("[END INFORMATION]") {
        in_information = false
      }
      continue
    }
    if line.has_prefix("[") {
      match parse_keyword_line(line, line_no, ports, seen_data, options) {
        Ok(action) =>
          match action {
            EndFile => break
            BeginInformation => in_information = true
            NoiseData => in_noise_data = true
            NetworkData => in_noise_data = false
            Header => ()
          }
        Err(message) => return Err(message)
      }
      continue
    }
    if in_noise_data {
      for token in split_whitespace(line) {
        noise_tokens.push({ text: token, line: line_no, })
      }
      continue
    }
    if line.has_prefix("#") {
      if seen_data {
        return Err("line \{line_no}: option line must appear before any data")
      }
      if seen_option_line {
        return Err("line \{line_no}: duplicate option line")
      }
      seen_option_line = true
      match parse_option_line(line, line_no, ports, options) {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      continue
    }
    seen_data = true
    let line_tokens = split_whitespace(line)
    // Touchstone 1.0 2-port noise parameters follow network data with no
    // keyword header and begin on the first record whose frequency is less
    // than or equal to the preceding network frequency.
    if !options.is_v2 &&
      ports == 2 &&
      tokens.length() >= 9 &&
      tokens.length() % 9 == 0 &&
      line_tokens.length() != 9 {
      match
        (
          parse_number(tokens[tokens.length() - 9].text),
          parse_number(line_tokens[0]),
        ) {
        (Some(prev_f), Some(cand_f)) =>
          if cand_f * options.freq_scale <= prev_f * options.freq_scale {
            in_noise_data = true
            for token in line_tokens {
              noise_tokens.push({ text: token, line: line_no, })
            }
            continue
          }
        _ => ()
      }
    }
    for token in line_tokens {
      tokens.push({ text: token, line: line_no, })
    }
  }
  build_network(tokens, noise_tokens, ports, options)
}

///|
/// Parse a 1-port Touchstone file (`.s1p`).
pub fn parse_s1p(text : String) -> Result[Network, String] {
  parse_touchstone(text, 1)
}

///|
/// Parse a 2-port Touchstone file (`.s2p`).
pub fn parse_s2p(text : String) -> Result[Network, String] {
  parse_touchstone(text, 2)
}

///|
/// Parse a 3-port Touchstone file (`.s3p`).
pub fn parse_s3p(text : String) -> Result[Network, String] {
  parse_touchstone(text, 3)
}

///|
/// Parse a 4-port Touchstone file (`.s4p`).
pub fn parse_s4p(text : String) -> Result[Network, String] {
  parse_touchstone(text, 4)
}

///|
/// Parse Touchstone text, inferring the port count from a Touchstone 2.0
/// `[Number of Ports]` declaration when present, otherwise from the first
/// frequency record (its leading line with an odd token count plus any
/// immediately following continuation lines with even token counts, totaling
/// `1 + 2*N^2` tokens — e.g. 3 for `.s1p`, 9 for `.s2p`, 7+6+6=19 for
/// standard `.s3p`, 9+8+8+8=33 for standard `.s4p`).
pub fn parse_touchstone_auto(text : String) -> Result[Network, String] {
  let lines = Array::from_iter(text.split("\n"))
  let mut record_tokens = 0
  let mut started_record = false
  let mut in_information = false
  for raw_line in lines {
    if raw_line.length() > MAX_LINE_LENGTH {
      return Err(
        "line length \{raw_line.length()} exceeds maximum \{MAX_LINE_LENGTH} characters",
      )
    }
    let without_comment = match raw_line.split_once("!") {
      Some((before, _)) => before
      None => raw_line
    }
    let line = without_comment.trim().to_owned()
    if line.length() == 0 || line.has_prefix("#") {
      continue
    }
    if in_information {
      if line.to_upper().has_prefix("[END INFORMATION]") {
        in_information = false
      }
      continue
    }
    if line.has_prefix("[") {
      let upper = line.to_upper()
      if upper.has_prefix("[BEGIN INFORMATION]") {
        in_information = true
        continue
      }
      if upper.has_prefix("[NUMBER OF PORTS]") {
        let rest = match line.find("]") {
          Some(close) => line[close + 1:].trim().to_owned()
          None => ""
        }
        match parse_count(rest) {
          Some(declared) => return parse_touchstone(text, declared)
          None => ()
        }
      }
      if started_record {
        break
      }
      continue
    }
    let count = split_whitespace(line).length()
    if !started_record {
      record_tokens = count
      started_record = true
      // A frequency record starts with 1 frequency + 2*k values (odd count).
      if count % 2 == 0 {
        break
      }
    } else if count % 2 == 0 {
      // Continuation lines carry 2*k values with no leading frequency (even).
      record_tokens += count
    } else {
      // Next frequency record (or trailing Touchstone 1.0 noise row) begins.
      break
    }
  }
  // A complete first record has 1 + 2*N^2 tokens; infer N when pair_count is N^2.
  if record_tokens >= 3 && (record_tokens - 1) % 2 == 0 {
    let pair_count = (record_tokens - 1) / 2
    let mut n = 1
    while n <= MAX_PORTS && n * n < pair_count {
      n += 1
    }
    if n <= MAX_PORTS && n * n == pair_count {
      return parse_touchstone(text, n)
    }
  }
  Err(
    "cannot infer port count: first data record has \{record_tokens} values, expected 3 (.s1p), 9 (.s2p), or 1+2*N^2 for an N-port record; use parse_touchstone(text, ports)",
  )
}

///|
/// What a Touchstone 2.0 keyword line asks the line loop to do next.
priv enum KeywordAction {
  Header // declaration consumed, keep reading the header
  NetworkData // following lines are network data
  NoiseData // following lines are noise data, skipped
  BeginInformation // following lines are free text, skipped
  EndFile // `[End]`: stop reading
}

///|
/// Parse one Touchstone 2.0 keyword line (`[Version] 2.0`, `[Reference]
/// 50 50`, ...) into `options`, checking declarations against `ports` and
/// whether data has already started.
fn parse_keyword_line(
  line : String,
  line_no : Int32,
  ports : Int32,
  seen_data : Bool,
  options : ParseOptions,
) -> Result[KeywordAction, String] {
  let close = match line.find("]") {
    Some(index) => index
    None =>
      return Err("line \{line_no}: keyword line is missing its closing ']'")
  }
  let keyword = line[1:close].trim().to_upper().to_owned()
  let rest = line[close + 1:].trim().to_owned()
  let header_only = () => {
    if seen_data {
      Err("line \{line_no}: [\{keyword}] must appear before any data")
    } else {
      Ok(())
    }
  }
  match keyword {
    "END" => Ok(EndFile)
    "BEGIN INFORMATION" => Ok(BeginInformation)
    "END INFORMATION" =>
      Err("line \{line_no}: [End Information] without [Begin Information]")
    "NETWORK DATA" => Ok(NetworkData)
    "NOISE DATA" => Ok(NoiseData)
    "VERSION" => {
      match header_only() {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      match parse_number(rest) {
        Some(version) if version == 2.0 => {
          options.is_v2 = true
          Ok(Header)
        }
        _ =>
          Err(
            "line \{line_no}: unsupported Touchstone version '\{rest}' (only [Version] 2.0 keyword files are supported)",
          )
      }
    }
    "NUMBER OF PORTS" => {
      match header_only() {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      match parse_count(rest) {
        Some(declared) if declared > MAX_PORTS =>
          Err(
            "line \{line_no}: [Number of Ports] \{declared} exceeds maximum \{MAX_PORTS}",
          )
        Some(declared) if declared == ports => Ok(Header)
        Some(declared) =>
          Err(
            "line \{line_no}: file declares [Number of Ports] \{declared} but was parsed as \{ports}-port",
          )
        None =>
          Err("line \{line_no}: invalid [Number of Ports] value '\{rest}'")
      }
    }
    "NUMBER OF FREQUENCIES" => {
      match header_only() {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      match parse_count(rest) {
        Some(count) if count > MAX_FREQUENCIES =>
          Err(
            "line \{line_no}: [Number of Frequencies] \{count} exceeds maximum \{MAX_FREQUENCIES}",
          )
        Some(count) => {
          options.expected_frequencies = count
          Ok(Header)
        }
        None =>
          Err(
            "line \{line_no}: invalid [Number of Frequencies] value '\{rest}'",
          )
      }
    }
    "NUMBER OF NOISE FREQUENCIES" => {
      match header_only() {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      match parse_count(rest) {
        Some(count) if count > MAX_NOISE_FREQUENCIES =>
          Err(
            "line \{line_no}: [Number of Noise Frequencies] \{count} exceeds maximum \{MAX_NOISE_FREQUENCIES}",
          )
        Some(count) => {
          options.expected_noise_frequencies = count
          Ok(Header)
        }
        None =>
          Err(
            "line \{line_no}: invalid [Number of Noise Frequencies] value '\{rest}'",
          )
      }
    }
    "REFERENCE" => {
      match header_only() {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      match parse_reference(rest, line_no, ports) {
        Ok(refs) => {
          options.reference_impedances = refs
          options.z0 = refs[0]
          options.reference_locked = true
          Ok(Header)
        }
        Err(message) => Err(message)
      }
    }
    "MATRIX FORMAT" => {
      match header_only() {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      let format = rest.to_upper()
      if format == "FULL" {
        options.matrix_format = Full
        Ok(Header)
      } else if format == "LOWER" {
        options.matrix_format = Lower
        Ok(Header)
      } else if format == "UPPER" {
        options.matrix_format = Upper
        Ok(Header)
      } else {
        Err(
          "line \{line_no}: invalid [Matrix Format] '\{rest}' (expected Full, Lower or Upper)",
        )
      }
    }
    "TWO-PORT DATA ORDER" => {
      match header_only() {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      if ports != 2 {
        return Err(
          "line \{line_no}: [Two-Port Data Order] is only valid for 2-port files",
        )
      }
      if rest == "21_12" {
        options.two_port_order_12_21 = false
        Ok(Header)
      } else if rest == "12_21" {
        options.two_port_order_12_21 = true
        Ok(Header)
      } else {
        Err(
          "line \{line_no}: invalid [Two-Port Data Order] '\{rest}' (expected 21_12 or 12_21)",
        )
      }
    }
    _ => Err("line \{line_no}: unsupported Touchstone 2.0 keyword [\{keyword}]")
  }
}

///|
/// Parse a non-negative integer count from a keyword value.
fn parse_count(text : String) -> Int32? {
  match parse_number(text) {
    Some(value) if value >= 0.0 &&
      value == value.trunc() &&
      value < 2147483647.0 => Some(value.to_int())
    _ => None
  }
}

///|
/// Parse `[Reference]` values: either one real impedance per port, or a
/// real/imaginary pair per port (with zero imaginary part). Differing
/// per-port real values are accepted and stored in
/// `Network.reference_impedances`.
fn parse_reference(
  rest : String,
  line_no : Int32,
  ports : Int32,
) -> Result[Array[Double], String] {
  let parts = split_whitespace(rest)
  let values : Array[Double] = []
  for part in parts {
    match parse_number(part) {
      Some(value) => values.push(value)
      None =>
        return Err("line \{line_no}: invalid [Reference] impedance '\{part}'")
    }
  }
  let reals : Array[Double] = []
  if values.length() == ports {
    for value in values {
      reals.push(value)
    }
  } else if values.length() == 2 * ports {
    for port in 0..<ports {
      if values[2 * port + 1] != 0.0 {
        return Err(
          "line \{line_no}: complex [Reference] impedances are not supported (port \{port + 1} has imaginary part \{values[2 * port + 1]})",
        )
      }
      reals.push(values[2 * port])
    }
  } else {
    return Err(
      "line \{line_no}: [Reference] has \{values.length()} values, expected \{ports} (one per port) or \{2 * ports} (real/imaginary pairs)",
    )
  }
  for value in reals {
    if value <= 0.0 {
      return Err(
        "line \{line_no}: [Reference] impedance must be positive, got \{value}",
      )
    }
  }
  Ok(reals)
}

///|
/// Parse `# <unit> <parameter> <format> R <impedance>` into `options`.
/// Tokens are case-insensitive and may appear in the specification order;
/// unknown tokens are an error naming the line.
fn parse_option_line(
  line : String,
  line_no : Int32,
  ports : Int32,
  options : ParseOptions,
) -> Result[Unit, String] {
  let parts = split_whitespace(line)
  // parts[0] is "#" possibly glued to the first token, e.g. "#GHz".
  let mut index = 0
  let mut first = parts[0]
  if first == "#" {
    index = 1
  } else {
    first = first[1:].to_owned()
    parts[0] = first
  }
  let mut expect_impedance = false
  while index < parts.length() {
    let token = parts[index].to_upper()
    if expect_impedance {
      match parse_number(parts[index]) {
        Some(value) =>
          if value <= 0.0 || !value.is_finite() {
            return Err(
              "line \{line_no}: reference impedance must be positive, got '\{parts[index]}'",
            )
          } else if !options.reference_locked {
            // A Touchstone 2.0 [Reference] line overrides `R <impedance>`.
            options.z0 = value
          }
        None =>
          return Err(
            "line \{line_no}: invalid reference impedance '\{parts[index]}'",
          )
      }
      expect_impedance = false
    } else if token == "HZ" {
      options.freq_scale = 1.0
    } else if token == "KHZ" {
      options.freq_scale = 1.0e3
    } else if token == "MHZ" {
      options.freq_scale = 1.0e6
    } else if token == "GHZ" {
      options.freq_scale = 1.0e9
    } else if token == "S" {
      options.kind = S
    } else if token == "Y" {
      options.kind = Y
    } else if token == "Z" {
      options.kind = Z
    } else if token == "H" {
      if ports != 2 {
        return Err(
          "line \{line_no}: H parameters are only defined for 2-port networks",
        )
      }
      options.kind = H
    } else if token == "G" {
      if ports != 2 {
        return Err(
          "line \{line_no}: G parameters are only defined for 2-port networks",
        )
      }
      options.kind = G
    } else if token == "RI" {
      options.format = RI
    } else if token == "MA" {
      options.format = MA
    } else if token == "DB" {
      options.format = DB
    } else if token == "R" {
      expect_impedance = true
    } else {
      return Err(
        "line \{line_no}: unrecognized option '\{parts[index]}' (expected a frequency unit Hz/kHz/MHz/GHz, parameter S/Y/Z/H/G, format RI/MA/DB, or R <impedance>)",
      )
    }
    index += 1
  }
  if expect_impedance {
    return Err(
      "line \{line_no}: option line ends with 'R' but no impedance value",
    )
  }
  Ok(())
}

///|
/// Turn the flat token stream into frequency points and matrices.
/// A record is `1 + 2 * pair_count` numbers where `pair_count` is
/// `ports^2` for Full or `ports*(ports+1)/2` for Lower/Upper; records may
/// span lines, which is why tokenization happens before record assembly.
fn build_network(
  tokens : Array[Token],
  noise_tokens : Array[Token],
  ports : Int32,
  options : ParseOptions,
) -> Result[Network, String] {
  let pair_count = match options.matrix_format {
    Full => ports * ports
    Lower | Upper => ports * (ports + 1) / 2
  }
  let values_per_record = 1 + 2 * pair_count
  match options.kind {
    H | G =>
      if ports != 2 {
        return Err(
          "\{options.kind.name()} parameters are only defined for 2-port networks",
        )
      }
    _ => ()
  }
  if tokens.length() == 0 {
    return Err("no data records found in Touchstone input")
  }
  if tokens.length() % values_per_record != 0 {
    let record_start = tokens.length() - tokens.length() % values_per_record
    return Err(
      "line \{tokens[record_start].line}: incomplete data record: expected \{values_per_record} numbers per \{ports}-port frequency point, but the file ends after \{tokens.length() % values_per_record}",
    )
  }
  let freqs : Array[Double] = []
  let matrices : Array[Array[Array[Complex]]] = []
  let mut index = 0
  while index < tokens.length() {
    let freq_token = tokens[index]
    let freq = match parse_number(freq_token.text) {
      Some(value) => value * options.freq_scale
      None =>
        return Err(
          "line \{freq_token.line}: invalid frequency '\{freq_token.text}'",
        )
    }
    if freq < 0.0 || !freq.is_finite() {
      return Err(
        "line \{freq_token.line}: frequency must be finite and non-negative, got '\{freq_token.text}'",
      )
    }
    // Value pairs in file order: Full uses 1-port [11], 2-port
    // [11, 21, 12, 22] and 3+ row-major; Lower/Upper use row-wise
    // triangular entries including the diagonal.
    let pairs : Array[Complex] = []
    for pair_index in 0..<pair_count {
      let a_token = tokens[index + 1 + 2 * pair_index]
      let b_token = tokens[index + 2 + 2 * pair_index]
      let a = match parse_number(a_token.text) {
        Some(value) => value
        None =>
          return Err("line \{a_token.line}: invalid number '\{a_token.text}'")
      }
      let b = match parse_number(b_token.text) {
        Some(value) => value
        None =>
          return Err("line \{b_token.line}: invalid number '\{b_token.text}'")
      }
      pairs.push(pair_to_complex(a, b, options.format))
    }
    let n = ports
    let matrix = match options.matrix_format {
      Full =>
        if n == 1 {
          [[pairs[0]]]
        } else if n == 2 {
          if options.two_port_order_12_21 {
            // Touchstone 2.0 [Two-Port Data Order] 12_21: file order is
            // already row-major 11, 12, 21, 22.
            [[pairs[0], pairs[1]], [pairs[2], pairs[3]]]
          } else {
            // File order 11, 21, 12, 22 -> row-major [[11, 12], [21, 22]].
            [[pairs[0], pairs[2]], [pairs[1], pairs[3]]]
          }
        } else {
          // Touchstone 3+ port Full files list the N*N matrix row-major.
          let m : Array[Array[Complex]] = Array::makei(n, fn(_) {
            Array::makei(n, fn(_) { Complex::zero() })
          })
          for row in 0..<n {
            for col in 0..<n {
              m[row][col] = pairs[row * n + col]
            }
          }
          m
        }
      Lower => {
        let m : Array[Array[Complex]] = Array::makei(n, fn(_) {
          Array::makei(n, fn(_) { Complex::zero() })
        })
        let mut p = 0
        for row in 0..<n {
          for col in 0..<(row + 1) {
            let value = pairs[p]
            m[row][col] = value
            m[col][row] = value
            p += 1
          }
        }
        m
      }
      Upper => {
        let m : Array[Array[Complex]] = Array::makei(n, fn(_) {
          Array::makei(n, fn(_) { Complex::zero() })
        })
        let mut p = 0
        for row in 0..<n {
          for col in row..<n {
            let value = pairs[p]
            m[row][col] = value
            m[col][row] = value
            p += 1
          }
        }
        m
      }
    }
    if freqs.length() >= MAX_FREQUENCIES {
      return Err(
        "line \{freq_token.line}: number of frequency points exceeds maximum \{MAX_FREQUENCIES}",
      )
    }
    let physical_matrix = if options.is_v2 {
      matrix
    } else {
      unnormalize_v1_matrix(matrix, options.kind, options.z0)
    }
    freqs.push(freq)
    matrices.push(physical_matrix)
    index += values_per_record
  }
  if options.expected_frequencies >= 0 &&
    freqs.length() != options.expected_frequencies {
    return Err(
      "[Number of Frequencies] declares \{options.expected_frequencies} frequency points but the data has \{freqs.length()}",
    )
  }
  let noise = match build_noise(noise_tokens, options) {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let reference_impedances = if options.reference_impedances.length() == ports {
    options.reference_impedances
  } else {
    Array::make(ports, options.z0)
  }
  Ok({
    ports,
    z0: options.z0,
    kind: options.kind,
    freqs,
    matrices,
    noise,
    reference_impedances,
  })
}

///|
/// Turn the `[Noise Data]` token stream into noise-parameter rows.
/// Each row is five numbers: frequency, minimum noise figure in dB,
/// magnitude and angle (degrees) of the optimum source reflection
/// coefficient, and the equivalent noise resistance normalized to the
/// reference impedance.
fn build_noise(
  tokens : Array[Token],
  options : ParseOptions,
) -> Result[Array[NoiseParams], String] {
  if tokens.length() % 5 != 0 {
    let record_start = tokens.length() - tokens.length() % 5
    return Err(
      "line \{tokens[record_start].line}: incomplete noise record: expected 5 numbers per noise frequency point, but the section ends after \{tokens.length() % 5}",
    )
  }
  let noise : Array[NoiseParams] = []
  let mut index = 0
  while index < tokens.length() {
    let values : Array[Double] = []
    for offset in 0..<5 {
      let token = tokens[index + offset]
      match parse_number(token.text) {
        Some(value) => values.push(value)
        None =>
          return Err("line \{token.line}: invalid noise value '\{token.text}'")
      }
    }
    let freq = values[0] * options.freq_scale
    if freq < 0.0 || !freq.is_finite() {
      return Err(
        "line \{tokens[index].line}: noise frequency must be finite and non-negative, got '\{tokens[index].text}'",
      )
    }
    if noise.length() >= MAX_NOISE_FREQUENCIES {
      return Err(
        "line \{tokens[index].line}: number of noise frequency points exceeds maximum \{MAX_NOISE_FREQUENCIES}",
      )
    }
    if values[4] < 0.0 {
      return Err(
        "line \{tokens[index + 4].line}: noise resistance must be non-negative, got '\{tokens[index + 4].text}'",
      )
    }
    // Touchstone 2.0 stores physical Rn in ohms; Touchstone 1.0 stores Rn/R.
    let rn_normalized = if options.is_v2 {
      values[4] / options.z0
    } else {
      values[4]
    }
    noise.push({
      freq,
      nf_min_db: values[1],
      gamma_opt: Complex::from_polar_deg(values[2], values[3]),
      rn_normalized,
    })
    index += 5
  }
  if options.expected_noise_frequencies >= 0 &&
    noise.length() != options.expected_noise_frequencies {
    return Err(
      "[Number of Noise Frequencies] declares \{options.expected_noise_frequencies} noise frequency points but the data has \{noise.length()}",
    )
  }
  Ok(noise)
}

///|
/// Un-normalize Touchstone 1.0 non-S parameter matrices to physical units
/// (ohms / siemens): Z_file = Z/R, Y_file = Y*R, H11_file = H11/R,
/// H22_file = H22*R, G11_file = G11*R, G22_file = G22/R.
fn unnormalize_v1_matrix(
  matrix : Array[Array[Complex]],
  kind : ParamKind,
  z0 : Double,
) -> Array[Array[Complex]] {
  match kind {
    S => matrix
    Z => matrix_scale(matrix, z0)
    Y => matrix_scale(matrix, 1.0 / z0)
    H =>
      [
        [matrix[0][0].scale(z0), matrix[0][1]],
        [matrix[1][0], matrix[1][1].div_real(z0)],
      ]
    G =>
      [
        [matrix[0][0].div_real(z0), matrix[0][1]],
        [matrix[1][0], matrix[1][1].scale(z0)],
      ]
  }
}

///|
fn pair_to_complex(a : Double, b : Double, format : DataFormat) -> Complex {
  match format {
    RI => { re: a, im: b, }
    MA => Complex::from_polar_deg(a, b)
    DB => Complex::from_polar_deg(@math.pow(10.0, a / 20.0), b)
  }
}

///|
/// Parse a decimal number, accepting Fortran-style `D` exponents that some
/// simulators emit (e.g. `1.0D+09`). Returns `None` for non-numbers and
/// non-finite results.
fn parse_number(text : String) -> Double? {
  let normalized = text
    .replace_all(old="D", new="E")
    .replace_all(old="d", new="e")
  let value = @string.parse_double(normalized) catch { _ => return None }
  if value.is_finite() {
    Some(value)
  } else {
    None
  }
}

///|
/// Split on runs of whitespace (space, tab, CR).
fn split_whitespace(line : String) -> Array[String] {
  let result : Array[String] = []
  let mut current = StringBuilder()
  let mut in_token = false
  for c in line {
    if c == ' ' || c == '\t' || c == '\r' {
      if in_token {
        result.push(current.to_string())
        current = StringBuilder()
        in_token = false
      }
    } else {
      current.write_char(c)
      in_token = true
    }
  }
  if in_token {
    result.push(current.to_string())
  }
  result
}
