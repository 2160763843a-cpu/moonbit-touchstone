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
/// Options from the Touchstone option line (`# GHz S MA R 50`) and
/// Touchstone 2.0/2.1 keyword headers.
/// Defaults follow the Touchstone specification: GHz, S parameters,
/// MA format, 50 ohm reference.
priv struct ParseOptions {
  mut is_v2 : Bool
  mut version : TouchstoneVersion
  mut freq_scale : Double // multiply file frequencies by this to get Hz
  mut kind : ParamKind
  mut format : DataFormat
  mut z0 : Double
  // Touchstone 2.0/2.1: `[Reference]` overrides the option line's `R` value.
  mut reference_locked : Bool
  // Per-port values from a Touchstone 2.0/2.1 `[Reference]` section or
  // Touchstone 1.1 option line `R n1 ... np`, empty when absent.
  mut reference_impedances : Array[Double]
  // Touchstone 2.0/2.1 `[Two-Port Data Order]`: false = `21_12` (the 1.0
  // order 11 21 12 22), true = `12_21` (11 12 21 22).
  mut two_port_order_12_21 : Bool
  // Touchstone 2.0/2.1 `[Number of Frequencies]`, -1 when not declared.
  mut expected_frequencies : Int32
  mut expected_frequencies_line : Int32
  // Touchstone 2.0/2.1 `[Number of Noise Frequencies]`, -1 when not declared.
  mut expected_noise_frequencies : Int32
  mut expected_noise_frequencies_line : Int32
  // Touchstone 2.0/2.1 `[Matrix Format]` (Full/Lower/Upper).
  mut matrix_format : MatrixFormat
  // Touchstone 2.0/2.1 `[Begin Information]` / `[End Information]` entries.
  information : Array[(String, String)]
  // Touchstone 2.0/2.1 `[Mixed-Mode Order]` descriptors.
  mut mixed_mode_order : Array[MixedModeDescriptor]
  mut mixed_mode_line : Int32
  // Keyword presence and ordering flags for strict 2.0/2.1 validation.
  mut seen_version : Bool
  mut seen_option_line : Bool
  mut option_line_no : Int32
  mut seen_ports : Bool
  mut seen_two_port_order : Bool
  mut seen_expected_frequencies : Bool
  mut seen_expected_noise_frequencies : Bool
  mut seen_reference : Bool
  mut seen_matrix_format : Bool
  mut seen_mixed_mode_order : Bool
  mut seen_information : Bool
  mut seen_network_data : Bool
  mut seen_noise_data : Bool
  mut noise_data_line : Int32
  mut seen_end : Bool
}

///|
fn default_options() -> ParseOptions {
  {
    is_v2: false,
    version: V1_0,
    freq_scale: 1.0e9,
    kind: S,
    format: MA,
    z0: 50.0,
    reference_locked: false,
    reference_impedances: [],
    two_port_order_12_21: false,
    expected_frequencies: -1,
    expected_frequencies_line: 0,
    expected_noise_frequencies: -1,
    expected_noise_frequencies_line: 0,
    matrix_format: Full,
    information: [],
    mixed_mode_order: [],
    mixed_mode_line: 0,
    seen_version: false,
    seen_option_line: false,
    option_line_no: 0,
    seen_ports: false,
    seen_two_port_order: false,
    seen_expected_frequencies: false,
    seen_expected_noise_frequencies: false,
    seen_reference: false,
    seen_matrix_format: false,
    seen_mixed_mode_order: false,
    seen_information: false,
    seen_network_data: false,
    seen_noise_data: false,
    noise_data_line: 0,
    seen_end: false,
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
/// Multi-line header block currently accumulating continuation lines.
priv enum HeaderBlock {
  None
  Reference(Int32, Array[Token])
  MixedModeOrder(Int32, Array[Token])
  UnknownKeyword
}

///|
/// Parse Touchstone text for a network with `ports` ports (any N >= 1).
///
/// Supports Touchstone 1.0, 1.1 (TSIRD 5.1 per-port option-line
/// `R n1 ... np`), 2.0 (`[Version] 2.0`), and 2.1 (`[Version] 2.1`).
///
/// Handles the option line (`# unit parameter format R impedance`, with
/// units Hz/kHz/MHz/GHz, parameters S/Y/Z/H/G and formats RI/MA/DB; H/G
/// are only accepted for 2-port files), `!` comments anywhere on a line,
/// and data records continued across lines. Frequencies are converted to
/// Hz. For 1-port files the data is `S11`; for 2-port files the default
/// value order is `11 21 12 22` as required by the specification; for 3+
/// ports the N*N matrix is listed row-major (`S11 S12 ... S1N S21 ... SNN`),
/// possibly continued across lines. The returned matrices are row-major at
/// every frequency point.
///
/// Touchstone 1.0/1.1 files normalize non-S parameters (`Y`/`Z`/`H`/`G`)
/// by the reference impedance `R` (default 50 ohm), and 2-port files may
/// append trailing noise rows (5 values per row, normalized `Rn/R`,
/// starting where frequency drops to `<=` the preceding network
/// frequency); both are converted to physical units (`Y`/`Z`/`H`/`G`) and
/// `Network.noise`.
///
/// Touchstone 2.0 and 2.1 keyword lines are supported for N-port files
/// with strict keyword-order and duplicate validation:
/// - `[Version]` (`2.0` or `2.1`, required first non-comment line),
/// - `#` option line (required after `[Version]` and before
///   `[Number of Ports]`),
/// - `[Number of Ports]` (required first keyword after `#`),
/// - middle header keywords in any order after `[Number of Ports]` and
///   before `[Network Data]`: `[Number of Frequencies]`,
///   `[Number of Noise Frequencies]` (2-port only), `[Reference]` (single-
///   or multi-line positive real per-port resistances; complex values are
///   rejected per spec), `[Matrix Format]` (`Full`, `Lower`, or `Upper`),
///   `[Two-Port Data Order]` (`21_12` or `12_21`, 2-port only),
///   `[Mixed-Mode Order]` (single- or multi-line `S<p>` / `D<p1>,<p2>` /
///   `C<p1>,<p2>` descriptors for S/Y/Z data), and `[Begin Information]` /
///   `[End Information]` (preserved as key-value metadata in
///   `Network.information` and round-tripped by `to_touchstone_v2`),
/// - `[Network Data]` (physical units for `Y`/`Z`/`H`/`G`),
/// - optional `[Noise Data]` (2-port only, physical `Rn` in ohms
///   normalized by `z0`), and `[End]` (no non-comment content permitted
///   after `[End]` per TSIRD 4.1).
///
/// Unknown header keyword lines between `[Version]` and `[Network Data]`
/// (and any continuation lines before the next keyword) are skipped
/// without failing the parse so vendor or future 2.x extensions remain
/// readable; unknown keywords inside `[Network Data]` / `[Noise Data]`
/// return a line-numbered error.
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
  let mut seen_data = false
  let mut in_information = false
  let mut info_start_line = 0
  let mut info_current_key : String? = None
  let mut info_current_val = ""
  let mut in_noise_data = false
  let mut header_block : HeaderBlock = None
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
    if options.seen_end {
      return Err("line \{line_no}: unexpected content after [End]")
    }
    if in_information {
      if line.has_prefix("[") {
        let close = match line.find("]") {
          Some(index) => index
          None =>
            return Err(
              "line \{line_no}: information keyword line is missing its closing ']'",
            )
        }
        let raw_key = line[1:close].trim().to_owned()
        let key_upper = raw_key.to_upper()
        let rest = line[close + 1:].trim().to_owned()
        if raw_key.length() == 0 {
          return Err("line \{line_no}: empty information keyword '[]'")
        }
        if key_upper == "END INFORMATION" {
          if rest.length() > 0 {
            return Err(
              "line \{line_no}: [End Information] does not take arguments",
            )
          }
          match info_current_key {
            Some(k) => options.information.push((k, info_current_val))
            None => ()
          }
          info_current_key = None
          info_current_val = ""
          in_information = false
          continue
        }
        if key_upper == "BEGIN INFORMATION" {
          return Err("line \{line_no}: duplicate [Begin Information]")
        }
        if key_upper == "NETWORK DATA" ||
          key_upper == "NOISE DATA" ||
          key_upper == "END" {
          return Err(
            "line \{line_no}: unclosed [Begin Information] from line \{info_start_line} before [\{raw_key}]",
          )
        }
        match info_current_key {
          Some(k) => options.information.push((k, info_current_val))
          None => ()
        }
        info_current_key = Some(raw_key)
        info_current_val = rest
      } else {
        match info_current_key {
          Some(_) =>
            if info_current_val.length() == 0 {
              info_current_val = line
            } else {
              info_current_val = info_current_val + "\n" + line
            }
          None =>
            match split_info_kv(line) {
              Some((k, v)) => options.information.push((k, v))
              None => options.information.push(("", line))
            }
        }
      }
      continue
    }
    if line.has_prefix("[") {
      match flush_header_block(header_block, ports, options) {
        Ok(_) => header_block = None
        Err(message) => return Err(message)
      }
      match parse_keyword_line(line, line_no, ports, seen_data, options) {
        Ok(action) =>
          match action {
            EndFile => in_noise_data = false
            BeginInformation => {
              in_information = true
              info_start_line = line_no
              info_current_key = None
              info_current_val = ""
            }
            BeginReference(initial_tokens) =>
              header_block = Reference(line_no, initial_tokens)
            BeginMixedModeOrder(initial_tokens) =>
              header_block = MixedModeOrder(line_no, initial_tokens)
            UnknownHeaderKeyword => header_block = UnknownKeyword
            NoiseData => in_noise_data = true
            NetworkData => in_noise_data = false
            Header => ()
          }
        Err(message) => return Err(message)
      }
      continue
    }
    if line.has_prefix("#") {
      match flush_header_block(header_block, ports, options) {
        Ok(_) => header_block = None
        Err(message) => return Err(message)
      }
      if seen_data || options.seen_network_data {
        return Err("line \{line_no}: option line must appear before any data")
      }
      if options.seen_option_line {
        return Err("line \{line_no}: duplicate option line")
      }
      if options.is_v2 &&
        (options.seen_ports || has_seen_middle_header(options)) {
        return Err(
          "line \{line_no}: option line must appear immediately after [Version] and before [Number of Ports]",
        )
      }
      options.seen_option_line = true
      options.option_line_no = line_no
      match parse_option_line(line, line_no, ports, options) {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      continue
    }
    match header_block {
      Reference(_, ref_tokens) => {
        for tok in split_whitespace(line) {
          ref_tokens.push({ text: tok, line: line_no, })
        }
        continue
      }
      MixedModeOrder(_, mm_tokens) => {
        for tok in split_whitespace(line) {
          mm_tokens.push({ text: tok, line: line_no, })
        }
        continue
      }
      UnknownKeyword => continue
      None => ()
    }
    if options.is_v2 && !options.seen_network_data && !in_noise_data {
      return Err("line \{line_no}: unexpected data before [Network Data]")
    }
    if in_noise_data {
      for token in split_whitespace(line) {
        noise_tokens.push({ text: token, line: line_no, })
      }
      continue
    }
    seen_data = true
    let line_tokens = split_whitespace(line)
    // Touchstone 1.0/1.1 2-port noise parameters follow network data with no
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
  match flush_header_block(header_block, ports, options) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  if in_information {
    return Err(
      "line \{info_start_line}: unclosed [Begin Information] (missing [End Information])",
    )
  }
  if options.is_v2 {
    if !options.seen_option_line {
      return Err(
        "missing required '#' option line in Touchstone \{options.version.name()} file",
      )
    }
    if !options.seen_ports {
      return Err("missing required [Number of Ports] keyword")
    }
    if !options.seen_network_data {
      return Err("missing required [Network Data] keyword")
    }
    if !options.seen_end {
      return Err("missing required [End] keyword")
    }
    if options.seen_expected_noise_frequencies && !options.seen_noise_data {
      return Err(
        "line \{options.expected_noise_frequencies_line}: [Number of Noise Frequencies] declared without [Noise Data]",
      )
    }
    if options.seen_noise_data && !options.seen_expected_noise_frequencies {
      return Err(
        "line \{options.noise_data_line}: [Noise Data] requires [Number of Noise Frequencies]",
      )
    }
  }
  if options.mixed_mode_order.length() > 0 {
    match options.kind {
      S | Y | Z => ()
      H | G =>
        return Err(
          "line \{options.mixed_mode_line}: [Mixed-Mode Order] is only supported for S, Y, or Z parameters (got \{options.kind.name()})",
        )
    }
    let refs = if options.reference_impedances.length() == ports {
      options.reference_impedances
    } else {
      Array::make(ports, options.z0)
    }
    match validate_mixed_mode_references(options.mixed_mode_order, refs) {
      Ok(_) => ()
      Err(message) => return Err("line \{options.mixed_mode_line}: \{message}")
    }
  }
  if !options.is_v2 &&
    options.version == V1_1 &&
    options.kind != S &&
    options.reference_impedances.length() == ports {
    let first = options.reference_impedances[0]
    for value in options.reference_impedances {
      if value != first {
        return Err(
          "line \{options.option_line_no}: Touchstone 1.1 differing per-port reference resistances are only supported for S parameters",
        )
      }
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
/// Parse Touchstone text, inferring the port count from a Touchstone
/// 2.0/2.1 `[Number of Ports]` declaration when present, otherwise from the
/// first frequency record (its leading line with an odd token count plus
/// any immediately following continuation lines with even token counts,
/// totaling `1 + 2*N^2` tokens — e.g. 3 for `.s1p`, 9 for `.s2p`,
/// 7+6+6=19 for standard `.s3p`, 9+8+8+8=33 for standard `.s4p`).
pub fn parse_touchstone_auto(text : String) -> Result[Network, String] {
  let lines = Array::from_iter(text.split("\n"))
  let mut record_tokens = 0
  let mut started_record = false
  let mut in_information = false
  let mut seen_version = false
  for line_index, raw_line in lines {
    let line_no = line_index + 1
    if raw_line.length() > MAX_LINE_LENGTH {
      return Err(
        "line \{line_no}: line length \{raw_line.length()} exceeds maximum \{MAX_LINE_LENGTH} characters",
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
      if upper.has_prefix("[VERSION]") {
        seen_version = true
        continue
      }
      if upper.has_prefix("[BEGIN INFORMATION]") {
        in_information = true
        continue
      }
      if upper.has_prefix("[NUMBER OF PORTS]") {
        let rest = match line.find("]") {
          Some(close) => line[close + 1:].trim().to_owned()
          None => ""
        }
        match parse_positive_int(rest) {
          Some(declared) => return parse_touchstone(text, declared)
          None =>
            return Err(
              "line \{line_no}: invalid [Number of Ports] value '\{rest}'",
            )
        }
      }
      if started_record {
        break
      }
      continue
    }
    if seen_version {
      // Touchstone 2.0/2.1 file missing [Number of Ports] before data:
      // delegate so strict header validation reports the exact error.
      return parse_touchstone(text, 1)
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
  if seen_version {
    return parse_touchstone(text, 1)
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
/// What a Touchstone 2.0/2.1 keyword line asks the line loop to do next.
priv enum KeywordAction {
  Header // declaration consumed, keep reading the header
  BeginReference(Array[Token]) // `[Reference]` values may continue on later lines
  BeginMixedModeOrder(Array[Token]) // `[Mixed-Mode Order]` may continue on later lines
  UnknownHeaderKeyword // unknown header keyword skipped per forward-compat policy
  NetworkData // following lines are network data
  NoiseData // following lines are noise data
  BeginInformation // following lines are metadata until `[End Information]`
  EndFile // `[End]`: reject any subsequent non-comment content
}

///|
fn has_seen_middle_header(options : ParseOptions) -> Bool {
  options.seen_two_port_order ||
  options.seen_expected_frequencies ||
  options.seen_expected_noise_frequencies ||
  options.seen_reference ||
  options.seen_matrix_format ||
  options.seen_mixed_mode_order ||
  options.seen_information
}

///|
/// Finalize any active multi-line header block (`[Reference]` or
/// `[Mixed-Mode Order]`).
fn flush_header_block(
  block : HeaderBlock,
  ports : Int32,
  options : ParseOptions,
) -> Result[Unit, String] {
  match block {
    None | UnknownKeyword => Ok(())
    Reference(start_line, ref_tokens) =>
      match parse_reference_tokens(ref_tokens, start_line, ports) {
        Ok(refs) => {
          options.reference_impedances = refs
          options.z0 = refs[0]
          options.reference_locked = true
          Ok(())
        }
        Err(message) => Err(message)
      }
    MixedModeOrder(start_line, mm_tokens) =>
      match parse_mixed_mode_order_tokens(mm_tokens, start_line, ports) {
        Ok(order) => {
          options.mixed_mode_order = order
          options.mixed_mode_line = start_line
          Ok(())
        }
        Err(message) => Err(message)
      }
  }
}

///|
/// Parse one Touchstone 2.0/2.1 keyword line (`[Version] 2.1`, `[Reference]
/// 50 75`, ...) into `options`, enforcing spec keyword ordering,
/// duplicate-keyword checks, and declaration consistency.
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
  let raw_keyword = line[1:close].trim().to_owned()
  let keyword = raw_keyword.to_upper()
  let rest = line[close + 1:].trim().to_owned()
  if keyword.length() == 0 {
    return Err("line \{line_no}: empty keyword '[]'")
  }
  if keyword == "VERSION" {
    if options.seen_version {
      return Err("line \{line_no}: duplicate [Version]")
    }
    if options.seen_option_line ||
      seen_data ||
      options.seen_ports ||
      options.seen_network_data {
      return Err(
        "line \{line_no}: [Version] must be the first non-comment line in the file",
      )
    }
    if rest == "2.0" {
      options.is_v2 = true
      options.version = V2_0
      options.seen_version = true
      return Ok(Header)
    }
    if rest == "2.1" {
      options.is_v2 = true
      options.version = V2_1
      options.seen_version = true
      return Ok(Header)
    }
    return Err(
      "line \{line_no}: unsupported Touchstone version '\{rest}' (expected '2.0' or '2.1')",
    )
  }
  if !options.seen_version {
    return Err(
      "line \{line_no}: [\{raw_keyword}] is not permitted without [Version] 2.0 or 2.1 as the first non-comment line",
    )
  }
  let require_middle_header = fn(
    display_name : String,
  ) -> Result[Unit, String] {
    if options.seen_network_data || options.seen_noise_data || seen_data {
      Err(
        "line \{line_no}: [\{display_name}] must appear before [Network Data]",
      )
    } else if !options.seen_ports {
      Err(
        "line \{line_no}: [\{display_name}] must appear after [Number of Ports]",
      )
    } else {
      Ok(())
    }
  }
  match keyword {
    "END" => {
      if options.seen_end {
        return Err("line \{line_no}: duplicate [End]")
      }
      if !options.seen_network_data {
        return Err("line \{line_no}: [End] must appear after [Network Data]")
      }
      if rest.length() > 0 {
        return Err("line \{line_no}: [End] does not take arguments")
      }
      options.seen_end = true
      Ok(EndFile)
    }
    "BEGIN INFORMATION" => {
      if options.seen_information {
        return Err("line \{line_no}: duplicate [Begin Information]")
      }
      match require_middle_header("Begin Information") {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      if rest.length() > 0 {
        return Err(
          "line \{line_no}: [Begin Information] does not take arguments",
        )
      }
      options.seen_information = true
      Ok(BeginInformation)
    }
    "END INFORMATION" =>
      Err("line \{line_no}: [End Information] without [Begin Information]")
    "NETWORK DATA" => {
      if options.seen_network_data {
        return Err("line \{line_no}: duplicate [Network Data]")
      }
      if !options.seen_ports {
        return Err(
          "line \{line_no}: [Network Data] must appear after [Number of Ports]",
        )
      }
      if rest.length() > 0 {
        return Err("line \{line_no}: [Network Data] does not take arguments")
      }
      options.seen_network_data = true
      Ok(NetworkData)
    }
    "NOISE DATA" => {
      if options.seen_noise_data {
        return Err("line \{line_no}: duplicate [Noise Data]")
      }
      if !options.seen_network_data {
        return Err(
          "line \{line_no}: [Noise Data] must appear after [Network Data]",
        )
      }
      if ports != 2 {
        return Err(
          "line \{line_no}: [Noise Data] is only valid for 2-port files",
        )
      }
      if rest.length() > 0 {
        return Err("line \{line_no}: [Noise Data] does not take arguments")
      }
      options.seen_noise_data = true
      options.noise_data_line = line_no
      Ok(NoiseData)
    }
    "NUMBER OF PORTS" => {
      if options.seen_ports {
        return Err("line \{line_no}: duplicate [Number of Ports]")
      }
      if !options.seen_option_line {
        return Err(
          "line \{line_no}: [Number of Ports] must appear after the '#' option line",
        )
      }
      if options.seen_network_data || seen_data {
        return Err(
          "line \{line_no}: [Number of Ports] must appear before [Network Data]",
        )
      }
      if has_seen_middle_header(options) {
        return Err(
          "line \{line_no}: [Number of Ports] must be the first keyword after the option line",
        )
      }
      match parse_positive_int(rest) {
        Some(declared) if declared > MAX_PORTS =>
          Err(
            "line \{line_no}: [Number of Ports] \{declared} exceeds maximum \{MAX_PORTS}",
          )
        Some(declared) if declared == ports => {
          options.seen_ports = true
          Ok(Header)
        }
        Some(declared) =>
          Err(
            "line \{line_no}: file declares [Number of Ports] \{declared} but was parsed as \{ports}-port",
          )
        None =>
          Err("line \{line_no}: invalid [Number of Ports] value '\{rest}'")
      }
    }
    "NUMBER OF FREQUENCIES" => {
      if options.seen_expected_frequencies {
        return Err("line \{line_no}: duplicate [Number of Frequencies]")
      }
      match require_middle_header("Number of Frequencies") {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      match parse_positive_int(rest) {
        Some(count) if count > MAX_FREQUENCIES =>
          Err(
            "line \{line_no}: [Number of Frequencies] \{count} exceeds maximum \{MAX_FREQUENCIES}",
          )
        Some(count) => {
          options.seen_expected_frequencies = true
          options.expected_frequencies = count
          options.expected_frequencies_line = line_no
          Ok(Header)
        }
        None =>
          Err(
            "line \{line_no}: invalid [Number of Frequencies] value '\{rest}'",
          )
      }
    }
    "NUMBER OF NOISE FREQUENCIES" => {
      if options.seen_expected_noise_frequencies {
        return Err("line \{line_no}: duplicate [Number of Noise Frequencies]")
      }
      match require_middle_header("Number of Noise Frequencies") {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      if ports != 2 {
        return Err(
          "line \{line_no}: [Number of Noise Frequencies] is only valid for 2-port files",
        )
      }
      match parse_positive_int(rest) {
        Some(count) if count > MAX_NOISE_FREQUENCIES =>
          Err(
            "line \{line_no}: [Number of Noise Frequencies] \{count} exceeds maximum \{MAX_NOISE_FREQUENCIES}",
          )
        Some(count) => {
          options.seen_expected_noise_frequencies = true
          options.expected_noise_frequencies = count
          options.expected_noise_frequencies_line = line_no
          Ok(Header)
        }
        None =>
          Err(
            "line \{line_no}: invalid [Number of Noise Frequencies] value '\{rest}'",
          )
      }
    }
    "REFERENCE" => {
      if options.seen_reference {
        return Err("line \{line_no}: duplicate [Reference]")
      }
      match require_middle_header("Reference") {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      options.seen_reference = true
      let initial_tokens : Array[Token] = []
      for tok in split_whitespace(rest) {
        initial_tokens.push({ text: tok, line: line_no, })
      }
      Ok(BeginReference(initial_tokens))
    }
    "MATRIX FORMAT" => {
      if options.seen_matrix_format {
        return Err("line \{line_no}: duplicate [Matrix Format]")
      }
      match require_middle_header("Matrix Format") {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      let format = rest.to_upper()
      if format == "FULL" {
        options.seen_matrix_format = true
        options.matrix_format = Full
        Ok(Header)
      } else if format == "LOWER" {
        options.seen_matrix_format = true
        options.matrix_format = Lower
        Ok(Header)
      } else if format == "UPPER" {
        options.seen_matrix_format = true
        options.matrix_format = Upper
        Ok(Header)
      } else {
        Err(
          "line \{line_no}: invalid [Matrix Format] '\{rest}' (expected Full, Lower or Upper)",
        )
      }
    }
    "TWO-PORT DATA ORDER" => {
      if options.seen_two_port_order {
        return Err("line \{line_no}: duplicate [Two-Port Data Order]")
      }
      match require_middle_header("Two-Port Data Order") {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      if ports != 2 {
        return Err(
          "line \{line_no}: [Two-Port Data Order] is only valid for 2-port files",
        )
      }
      if rest == "21_12" {
        options.seen_two_port_order = true
        options.two_port_order_12_21 = false
        Ok(Header)
      } else if rest == "12_21" {
        options.seen_two_port_order = true
        options.two_port_order_12_21 = true
        Ok(Header)
      } else {
        Err(
          "line \{line_no}: invalid [Two-Port Data Order] '\{rest}' (expected 21_12 or 12_21)",
        )
      }
    }
    "MIXED-MODE ORDER" => {
      if options.seen_mixed_mode_order {
        return Err("line \{line_no}: duplicate [Mixed-Mode Order]")
      }
      match require_middle_header("Mixed-Mode Order") {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      options.seen_mixed_mode_order = true
      let initial_tokens : Array[Token] = []
      for tok in split_whitespace(rest) {
        initial_tokens.push({ text: tok, line: line_no, })
      }
      Ok(BeginMixedModeOrder(initial_tokens))
    }
    _ =>
      if options.seen_network_data || options.seen_noise_data {
        Err(
          "line \{line_no}: unknown keyword [\{raw_keyword}] is not permitted inside data sections",
        )
      } else {
        // Forward-compatibility policy: skip unknown header keywords
        // (between [Version] and [Network Data]) instead of failing the
        // entire parse; standardized metadata belongs in [Begin Information].
        Ok(UnknownHeaderKeyword)
      }
  }
}

///|
/// Parse a strictly positive ASCII integer (`>= 1`, `< 2^31`) with no
/// decimals, signs, or extra whitespace.
fn parse_positive_int(text : String) -> Int32? {
  if text.length() == 0 {
    return None
  }
  let mut acc : Int64 = 0
  for ch in text {
    if ch >= '0' && ch <= '9' {
      acc = acc * 10 + (ch.to_int() - '0'.to_int()).to_int64()
      if acc >= 2147483647 {
        return None
      }
    } else {
      return None
    }
  }
  if acc < 1 {
    None
  } else {
    Some(acc.to_int())
  }
}

///|
/// Split an unbracketed line inside `[Begin Information]` into a `key: value`
/// or `key = value` pair when the left-hand side is a clean key identifier.
fn split_info_kv(line : String) -> (String, String)? {
  let mut sep = -1
  let chars = line.to_array()
  for i, c in chars {
    if c == ':' || c == '=' {
      sep = i
      break
    }
  }
  if sep <= 0 {
    return None
  }
  let lhs = line[0:sep].trim().to_owned()
  let rhs = line[sep + 1:].trim().to_owned()
  if lhs.length() == 0 {
    return None
  }
  for c in lhs {
    let ok = (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '_' ||
      c == '-' ||
      c == '.' ||
      c == ' '
    if !ok {
      return None
    }
  }
  Some((lhs, rhs))
}

///|
/// Detect whether a non-numeric token looks like a complex literal
/// (e.g. `50+10j`, `50-5i`, `10j`).
fn looks_complex_token(text : String) -> Bool {
  let upper = text.to_upper()
  if upper == "RI" {
    return false
  }
  if !(upper.contains("I") || upper.contains("J")) {
    return false
  }
  for c in upper {
    if c >= '0' && c <= '9' {
      return true
    }
  }
  false
}

///|
/// Parse one `[Mixed-Mode Order]` token (`S<p>`, `D<p1>,<p2>`, `C<p1>,<p2>`).
fn parse_mixed_mode_descriptor(
  token : Token,
) -> Result[MixedModeDescriptor, String] {
  let upper = token.text.to_upper()
  if upper.length() < 2 {
    return Err(
      "line \{token.line}: invalid [Mixed-Mode Order] descriptor '\{token.text}' (expected S<p>, D<p1>,<p2>, or C<p1>,<p2>)",
    )
  }
  let prefix = upper[0:1]
  let body = upper[1:].to_owned()
  if prefix == "S" {
    match parse_positive_int(body) {
      Some(p) => Ok(SingleEnded(p))
      None =>
        Err(
          "line \{token.line}: invalid [Mixed-Mode Order] single-ended descriptor '\{token.text}'",
        )
    }
  } else if prefix == "D" || prefix == "C" {
    match body.split_once(",") {
      Some((left, right)) =>
        if right.contains(",") {
          Err(
            "line \{token.line}: invalid [Mixed-Mode Order] descriptor '\{token.text}' (multiple commas are not permitted)",
          )
        } else {
          match
            (
              parse_positive_int(left.to_owned()),
              parse_positive_int(right.to_owned()),
            ) {
            (Some(p1), Some(p2)) =>
              if p1 == p2 {
                Err(
                  "line \{token.line}: invalid [Mixed-Mode Order] descriptor '\{token.text}' (port pair must use two distinct ports)",
                )
              } else if prefix == "D" {
                Ok(Differential(p1, p2))
              } else {
                Ok(Common(p1, p2))
              }
            _ =>
              Err(
                "line \{token.line}: invalid [Mixed-Mode Order] descriptor '\{token.text}' (expected two positive port integers separated by a comma)",
              )
          }
        }
      None =>
        Err(
          "line \{token.line}: invalid [Mixed-Mode Order] descriptor '\{token.text}' (expected two port integers separated by a comma)",
        )
    }
  } else {
    Err(
      "line \{token.line}: invalid [Mixed-Mode Order] descriptor '\{token.text}' (expected S<p>, D<p1>,<p2>, or C<p1>,<p2>)",
    )
  }
}

///|
/// Parse and validate all accumulated `[Mixed-Mode Order]` tokens.
fn parse_mixed_mode_order_tokens(
  tokens : Array[Token],
  start_line : Int32,
  ports : Int32,
) -> Result[Array[MixedModeDescriptor], String] {
  if tokens.length() == 0 {
    return Err(
      "line \{start_line}: [Mixed-Mode Order] requires \{ports} port descriptors",
    )
  }
  let descriptors : Array[MixedModeDescriptor] = []
  for token in tokens {
    match parse_mixed_mode_descriptor(token) {
      Ok(desc) => descriptors.push(desc)
      Err(message) => return Err(message)
    }
  }
  match validate_mixed_mode_order(descriptors, ports) {
    Ok(_) => Ok(descriptors)
    Err(message) => Err("line \{start_line}: \{message}")
  }
}

///|
/// Parse accumulated `[Reference]` tokens: either one positive real
/// resistance per port (Touchstone 2.0/2.1 spec), or real/imaginary pairs
/// with zero imaginary part (compatibility). Complex/imaginary values are
/// rejected with an explicit line-numbered error per Touchstone 2.0/2.1.
fn parse_reference_tokens(
  tokens : Array[Token],
  start_line : Int32,
  ports : Int32,
) -> Result[Array[Double], String] {
  let values : Array[(Double, Int32)] = []
  for tok in tokens {
    match parse_number(tok.text) {
      Some(value) => values.push((value, tok.line))
      None =>
        if looks_complex_token(tok.text) {
          return Err(
            "line \{tok.line}: complex [Reference] impedance '\{tok.text}' is not supported by Touchstone 2.0/2.1 (only positive real resistances are permitted)",
          )
        } else {
          return Err(
            "line \{tok.line}: invalid [Reference] impedance '\{tok.text}'",
          )
        }
    }
  }
  let reals : Array[(Double, Int32)] = []
  if values.length() == ports {
    for entry in values {
      reals.push(entry)
    }
  } else if values.length() == 2 * ports {
    for port in 0..<ports {
      let (im_val, im_line) = values[2 * port + 1]
      if im_val != 0.0 {
        return Err(
          "line \{im_line}: complex [Reference] impedances are not supported by Touchstone 2.0/2.1 (port \{port + 1} has imaginary part \{im_val})",
        )
      }
      reals.push(values[2 * port])
    }
  } else {
    return Err(
      "line \{start_line}: [Reference] has \{values.length()} values, expected \{ports} (one per port) or \{2 * ports} (real/imaginary pairs)",
    )
  }
  let result : Array[Double] = []
  for entry in reals {
    let (value, val_line) = entry
    if value <= 0.0 || !value.is_finite() {
      return Err(
        "line \{val_line}: [Reference] impedance must be positive, got \{value}",
      )
    }
    result.push(value)
  }
  Ok(result)
}

///|
fn is_option_keyword(upper : String) -> Bool {
  upper == "HZ" ||
  upper == "KHZ" ||
  upper == "MHZ" ||
  upper == "GHZ" ||
  upper == "S" ||
  upper == "Y" ||
  upper == "Z" ||
  upper == "H" ||
  upper == "G" ||
  upper == "RI" ||
  upper == "MA" ||
  upper == "DB" ||
  upper == "R"
}

///|
/// Parse `# <unit> <parameter> <format> R <impedance>` (or Touchstone 1.1
/// `# <unit> <parameter> <format> R <n1> ... <np>`) into `options`.
/// Tokens are case-insensitive; unknown tokens return a line-numbered error.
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
  let mut seen_r = false
  while index < parts.length() {
    let token = parts[index].to_upper()
    if token == "HZ" {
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
      if seen_r {
        return Err("line \{line_no}: duplicate 'R' in option line")
      }
      seen_r = true
      if index + 1 >= parts.length() {
        return Err(
          "line \{line_no}: option line ends with 'R' but no impedance value",
        )
      }
      index += 1
      let r_values : Array[Double] = []
      let first_raw = parts[index]
      match parse_number(first_raw) {
        Some(value) =>
          if value <= 0.0 || !value.is_finite() {
            return Err(
              "line \{line_no}: reference impedance must be positive, got '\{first_raw}'",
            )
          } else {
            r_values.push(value)
          }
        None =>
          if looks_complex_token(first_raw) {
            return Err(
              "line \{line_no}: complex reference impedance '\{first_raw}' is not supported (only positive real resistances are permitted)",
            )
          } else {
            return Err(
              "line \{line_no}: invalid reference impedance '\{first_raw}'",
            )
          }
      }
      // Check for Touchstone 1.1 per-port R n1 ... np (TSIRD 5.1).
      while index + 1 < parts.length() {
        let next_raw = parts[index + 1]
        let next_upper = next_raw.to_upper()
        if is_option_keyword(next_upper) {
          if r_values.length() > 1 {
            return Err(
              "line \{line_no}: in Touchstone 1.1, per-port 'R n1 ... np' must be placed at the end of the option line",
            )
          }
          break
        }
        if options.is_v2 {
          return Err(
            "line \{line_no}: per-port option-line reference resistances are not permitted in Touchstone \{options.version.name()}; use [Reference] instead",
          )
        }
        index += 1
        match parse_number(next_raw) {
          Some(value) =>
            if value <= 0.0 || !value.is_finite() {
              return Err(
                "line \{line_no}: reference impedance must be positive, got '\{next_raw}'",
              )
            } else {
              r_values.push(value)
            }
          None =>
            if looks_complex_token(next_raw) {
              return Err(
                "line \{line_no}: complex reference impedance '\{next_raw}' is not supported (only positive real resistances are permitted)",
              )
            } else {
              return Err(
                "line \{line_no}: invalid reference impedance '\{next_raw}'",
              )
            }
        }
      }
      if r_values.length() == 1 {
        if !options.reference_locked {
          options.z0 = r_values[0]
        }
      } else {
        if r_values.length() != ports {
          return Err(
            "line \{line_no}: Touchstone 1.1 option line 'R' has \{r_values.length()} values, expected \{ports} (one per port)",
          )
        }
        options.version = V1_1
        options.reference_impedances = r_values
        options.z0 = r_values[0]
      }
    } else {
      return Err(
        "line \{line_no}: unrecognized option '\{parts[index]}' (expected a frequency unit Hz/kHz/MHz/GHz, parameter S/Y/Z/H/G, format RI/MA/DB, or R <impedance>)",
      )
    }
    index += 1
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
    if index > 0 && freq_token.line == tokens[index - 1].line {
      return Err(
        "line \{freq_token.line}: unexpected extra values on data line (expected \{values_per_record} numbers per \{ports}-port \{options.matrix_format.name()} record; check [Number of Ports])",
      )
    }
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
    if options.expected_frequencies_line > 0 {
      return Err(
        "line \{options.expected_frequencies_line}: [Number of Frequencies] declares \{options.expected_frequencies} frequency points but the data has \{freqs.length()}",
      )
    }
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
    version: options.version,
    information: options.information,
    mixed_mode_order: options.mixed_mode_order,
  })
}

///|
/// Turn the `[Noise Data]` token stream into noise-parameter rows.
/// Each row is five numbers on a single line: frequency, minimum noise
/// figure in dB, magnitude and angle (degrees) of the optimum source
/// reflection coefficient, and the equivalent noise resistance.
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
    if index > 0 && tokens[index].line == tokens[index - 1].line {
      return Err(
        "line \{tokens[index].line}: unexpected extra values on noise data line (expected 5 numbers per row)",
      )
    }
    if tokens[index].line != tokens[index + 4].line {
      return Err(
        "line \{tokens[index].line}: each noise parameter record must fit on a single line",
      )
    }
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
    // Touchstone 2.0/2.1 stores physical Rn in ohms; Touchstone 1.0/1.1 stores Rn/R.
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
    if options.expected_noise_frequencies_line > 0 {
      return Err(
        "line \{options.expected_noise_frequencies_line}: [Number of Noise Frequencies] declares \{options.expected_noise_frequencies} noise frequency points but the data has \{noise.length()}",
      )
    }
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
