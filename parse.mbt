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
/// Options from the Touchstone option line (`# GHz S MA R 50`).
/// Defaults follow the Touchstone 1.0 specification: GHz, S parameters,
/// MA format, 50 ohm reference.
priv struct ParseOptions {
  mut freq_scale : Double // multiply file frequencies by this to get Hz
  mut kind : ParamKind
  mut format : DataFormat
  mut z0 : Double
}

///|
fn default_options() -> ParseOptions {
  { freq_scale: 1.0e9, kind: S, format: MA, z0: 50.0, }
}

///|
/// A whitespace-separated token together with its 1-based source line,
/// so parse errors can point at the offending line.
priv struct Token {
  text : String
  line : Int32
}

///|
/// Parse Touchstone 1.0 text for a network with `ports` ports (1 or 2).
///
/// Handles the option line (`# unit parameter format R impedance`, with
/// units Hz/kHz/MHz/GHz, parameters S/Y/Z and formats RI/MA/DB), `!`
/// comments anywhere on a line, and data records continued across lines.
/// Frequencies are converted to Hz. For 2-port files the value order is
/// `11 21 12 22` as required by the specification; the returned matrices
/// are row-major `[[P11, P12], [P21, P22]]`.
///
/// Returns `Err` with a message containing the 1-based line number for
/// malformed input; never panics on bad data.
pub fn parse_touchstone(
  text : String,
  ports : Int32,
) -> Result[Network, String] {
  if ports != 1 && ports != 2 {
    return Err(
      "unsupported port count \{ports}: v0.1.0 supports 1-port (.s1p) and 2-port (.s2p) files",
    )
  }
  let options = default_options()
  let mut seen_option_line = false
  let mut seen_data = false
  let tokens : Array[Token] = []
  let lines = Array::from_iter(text.split("\n"))
  for line_index, raw_line in lines {
    let line_no = line_index + 1
    // Strip `!` comments (whole-line or trailing).
    let without_comment = match raw_line.split_once("!") {
      Some((before, _)) => before
      None => raw_line
    }
    let line = without_comment.trim().to_owned()
    if line.length() == 0 {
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
      match parse_option_line(line, line_no, options) {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      continue
    }
    if line.has_prefix("[") {
      return Err(
        "line \{line_no}: Touchstone 2.0 keyword lines ([...]) are not supported in v0.1.0",
      )
    }
    seen_data = true
    for token in split_whitespace(line) {
      tokens.push({ text: token, line: line_no, })
    }
  }
  build_network(tokens, ports, options)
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
/// Parse Touchstone text, inferring the port count from the first data
/// record: 3 numbers means 1-port, 9 numbers means 2-port. Prefer
/// `parse_s1p` / `parse_s2p` when the file extension is known, because a
/// first record split across lines can make inference ambiguous.
pub fn parse_touchstone_auto(text : String) -> Result[Network, String] {
  // Count numeric tokens on the first data line.
  let lines = Array::from_iter(text.split("\n"))
  let mut first_data_tokens = 0
  for raw_line in lines {
    let without_comment = match raw_line.split_once("!") {
      Some((before, _)) => before
      None => raw_line
    }
    let line = without_comment.trim().to_owned()
    if line.length() == 0 || line.has_prefix("#") {
      continue
    }
    first_data_tokens = split_whitespace(line).length()
    break
  }
  if first_data_tokens == 3 {
    parse_touchstone(text, 1)
  } else if first_data_tokens >= 9 {
    parse_touchstone(text, 2)
  } else {
    Err(
      "cannot infer port count: first data line has \{first_data_tokens} values, expected 3 (.s1p) or 9 (.s2p); use parse_s1p/parse_s2p",
    )
  }
}

///|
/// Parse `# <unit> <parameter> <format> R <impedance>` into `options`.
/// Tokens are case-insensitive and may appear in the specification order;
/// unknown tokens are an error naming the line.
fn parse_option_line(
  line : String,
  line_no : Int32,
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
          } else {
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
        "line \{line_no}: unrecognized option '\{parts[index]}' (expected a frequency unit Hz/kHz/MHz/GHz, parameter S/Y/Z, format RI/MA/DB, or R <impedance>)",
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
/// A record is `1 + 2 * ports^2` numbers; records may span lines, which
/// is why tokenization happens before record assembly.
fn build_network(
  tokens : Array[Token],
  ports : Int32,
  options : ParseOptions,
) -> Result[Network, String] {
  let values_per_record = 1 + 2 * ports * ports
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
    // Value pairs in file order: 1-port [11]; 2-port [11, 21, 12, 22].
    let pairs : Array[Complex] = []
    for pair_index in 0..<(ports * ports) {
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
    let matrix = if ports == 1 {
      [[pairs[0]]]
    } else {
      // File order 11, 21, 12, 22 -> row-major [[11, 12], [21, 22]].
      [[pairs[0], pairs[2]], [pairs[1], pairs[3]]]
    }
    freqs.push(freq)
    matrices.push(matrix)
    index += values_per_record
  }
  Ok({ ports, z0: options.z0, kind: options.kind, freqs, matrices, })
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
