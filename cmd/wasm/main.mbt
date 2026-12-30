///|
let input_sb : StringBuilder = StringBuilder()

///|
let title_sb : StringBuilder = StringBuilder()

///|
let output_json : Ref[Bytes] = Ref(b"")

///|
let output_svg : Ref[Bytes] = Ref(b"")

///|
let output_error : Ref[Bytes] = Ref(b"")

///|
fn set_error(msg : String) -> Int32 {
  output_json.val = b""
  output_svg.val = b""
  output_error.val = @utf8.encode(msg)
  1
}

///|
fn hex_digit(n : Int32) -> Char {
  let d = n & 0xF
  if d < 10 {
    (48 + d).unsafe_to_char()
  } else {
    (87 + d).unsafe_to_char()
  }
}

///|
fn write_json_str(sb : StringBuilder, s : String) -> Unit {
  sb.write_char('"')
  for ch in s {
    match ch {
      '"' => sb.write_string("\\\"")
      '\\' => sb.write_string("\\\\")
      '\n' => sb.write_string("\\n")
      '\r' => sb.write_string("\\r")
      '\t' => sb.write_string("\\t")
      _ => {
        let code = ch.to_int()
        if code < 0x20 {
          sb.write_string("\\u00")
          sb.write_char(hex_digit(code >> 4))
          sb.write_char(hex_digit(code))
        } else {
          sb.write_char(ch)
        }
      }
    }
  }
  sb.write_char('"')
}

///|
fn write_json_num(sb : StringBuilder, v : Double) -> Unit {
  if v.is_finite() {
    sb.write_string(v.to_string())
  } else {
    sb.write_string("null")
  }
}

///|
fn escape_xml(text : String) -> String {
  let b = StringBuilder()
  for ch in text {
    match ch {
      '&' => b.write_string("&amp;")
      '<' => b.write_string("&lt;")
      '>' => b.write_string("&gt;")
      '"' => b.write_string("&quot;")
      '\'' => b.write_string("&apos;")
      _ => {
        let code = ch.to_int()
        if code < 0x20 && ch != '\t' && ch != '\n' && ch != '\r' {
          b.write_char(' ')
        } else {
          b.write_char(ch)
        }
      }
    }
  }
  b.to_string()
}

///|
fn svg_num(value : Double) -> String {
  @touchstone.format_fixed(value, 2)
}

///|
fn marker_indices(n : Int32) -> Array[Int32] {
  let result : Array[Int32] = []
  if n <= 0 {
    return result
  }
  if n <= 6 {
    for i in 0..<n {
      result.push(i)
    }
    return result
  }
  let segments = 5
  for k in 0..<=segments {
    let idx = k * (n - 1) / segments
    if result.length() == 0 || result[result.length() - 1] != idx {
      result.push(idx)
    }
  }
  result
}

///|
/// Render port-1 S11 trajectory as a standalone Smith chart SVG string.
fn render_smith_svg(
  s : @touchstone.Network,
  title : String,
) -> Result[String, String] {
  let n = s.point_count()
  if n <= 0 {
    return Err("cannot render Smith chart SVG: network has no frequency points")
  }
  for i in 0..<n {
    let g = s.matrices[i][0][0]
    if !g.re.is_finite() || !g.im.is_finite() || !s.freqs[i].is_finite() {
      return Err(
        "cannot render Smith chart SVG: non-finite data at frequency index \{i}",
      )
    }
  }
  let width = 620.0
  let height = 660.0
  let cx = 310.0
  let cy = 310.0
  let radius = 236.0
  let b = StringBuilder()
  b.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  b.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \{svg_num(width)} \{svg_num(height)}\" role=\"img\" aria-label=\"Smith Chart S11\">\n",
  )
  b.write_string("  <title>Smith Chart - \{escape_xml(title)}</title>\n")
  b.write_string("  <defs>\n")
  b.write_string("    <clipPath id=\"smith-clip\">\n")
  b.write_string(
    "      <circle cx=\"\{svg_num(cx)}\" cy=\"\{svg_num(cy)}\" r=\"\{svg_num(radius)}\"/>\n",
  )
  b.write_string("    </clipPath>\n")
  b.write_string("  </defs>\n")
  b.write_string(
    "  <rect x=\"0\" y=\"0\" width=\"620\" height=\"660\" rx=\"12\" fill=\"#ffffff\"/>\n",
  )
  b.write_string(
    "  <text x=\"\{svg_num(cx)}\" y=\"28\" text-anchor=\"middle\" font-family=\"system-ui, sans-serif\" font-size=\"14\" font-weight=\"600\" fill=\"#0f172a\">Smith Chart (S11): \{escape_xml(title)}</text>\n",
  )
  b.write_string(
    "  <circle cx=\"\{svg_num(cx)}\" cy=\"\{svg_num(cy)}\" r=\"\{svg_num(radius)}\" fill=\"#f8fafc\" stroke=\"#334155\" stroke-width=\"1.5\"/>\n",
  )
  b.write_string("  <g class=\"smith-grid\" clip-path=\"url(#smith-clip)\">\n")
  b.write_string(
    "    <line x1=\"\{svg_num(cx - radius)}\" y1=\"\{svg_num(cy)}\" x2=\"\{svg_num(cx + radius)}\" y2=\"\{svg_num(cy)}\" stroke=\"#94a3b8\" stroke-width=\"1\"/>\n",
  )
  let r_values : Array[(Double, String)] = [
    (0.2, "0.2"),
    (0.5, "0.5"),
    (1.0, "1"),
    (2.0, "2"),
    (5.0, "5"),
  ]
  for entry in r_values {
    let (r_val, _) = entry
    let r_cx = cx + radius * (r_val / (r_val + 1.0))
    let r_rad = radius / (r_val + 1.0)
    let stroke = if r_val == 1.0 { "#64748b" } else { "#cbd5e1" }
    let sw = if r_val == 1.0 { "1.1" } else { "0.9" }
    b.write_string(
      "    <circle cx=\"\{svg_num(r_cx)}\" cy=\"\{svg_num(cy)}\" r=\"\{svg_num(r_rad)}\" fill=\"none\" stroke=\"\{stroke}\" stroke-width=\"\{sw}\"/>\n",
    )
  }
  let x_values : Array[(Double, String)] = [
    (0.2, "0.2"),
    (0.5, "0.5"),
    (1.0, "1"),
    (2.0, "2"),
    (5.0, "5"),
  ]
  for entry in x_values {
    let (x_val, _) = entry
    let x_rad = radius / x_val
    let x_cx = cx + radius
    let stroke = if x_val == 1.0 { "#64748b" } else { "#cbd5e1" }
    let sw = if x_val == 1.0 { "1.1" } else { "0.9" }
    b.write_string(
      "    <circle cx=\"\{svg_num(x_cx)}\" cy=\"\{svg_num(cy - x_rad)}\" r=\"\{svg_num(x_rad)}\" fill=\"none\" stroke=\"\{stroke}\" stroke-width=\"\{sw}\"/>\n",
    )
    b.write_string(
      "    <circle cx=\"\{svg_num(x_cx)}\" cy=\"\{svg_num(cy + x_rad)}\" r=\"\{svg_num(x_rad)}\" fill=\"none\" stroke=\"\{stroke}\" stroke-width=\"\{sw}\"/>\n",
    )
  }
  b.write_string("  </g>\n")
  b.write_string(
    "  <circle cx=\"\{svg_num(cx)}\" cy=\"\{svg_num(cy)}\" r=\"\{svg_num(radius)}\" fill=\"none\" stroke=\"#334155\" stroke-width=\"1.5\"/>\n",
  )
  b.write_string(
    "  <g class=\"smith-labels\" font-family=\"system-ui, sans-serif\" font-size=\"10\" fill=\"#475569\">\n",
  )
  for entry in r_values {
    let (r_val, label) = entry
    let u = (r_val - 1.0) / (r_val + 1.0)
    let lx = cx + radius * u + 3.0
    let ly = cy - 4.0
    b.write_string(
      "    <text x=\"\{svg_num(lx)}\" y=\"\{svg_num(ly)}\">\{escape_xml(label)}</text>\n",
    )
  }
  let label_rad = radius + 16.0
  for entry in x_values {
    let (x_val, label) = entry
    let x2 = x_val * x_val
    let u = (x2 - 1.0) / (x2 + 1.0)
    let v = 2.0 * x_val / (x2 + 1.0)
    let pos_x = cx + label_rad * u
    let pos_y = cy - label_rad * v + 3.0
    let neg_y = cy + label_rad * v + 3.0
    b.write_string(
      "    <text x=\"\{svg_num(pos_x)}\" y=\"\{svg_num(pos_y)}\" text-anchor=\"middle\">+j\{escape_xml(label)}</text>\n",
    )
    b.write_string(
      "    <text x=\"\{svg_num(pos_x)}\" y=\"\{svg_num(neg_y)}\" text-anchor=\"middle\">-j\{escape_xml(label)}</text>\n",
    )
  }
  b.write_string("  </g>\n")
  let path_d = StringBuilder()
  for i in 0..<n {
    let g = s.matrices[i][0][0]
    let px = cx + radius * g.re
    let py = cy - radius * g.im
    if i == 0 {
      path_d.write_string("M \{svg_num(px)} \{svg_num(py)}")
    } else {
      path_d.write_string(" L \{svg_num(px)} \{svg_num(py)}")
    }
  }
  b.write_string(
    "  <path class=\"smith-trace\" d=\"\{path_d.to_string()}\" fill=\"none\" stroke=\"#2563eb\" stroke-width=\"2.3\" stroke-linejoin=\"round\" stroke-linecap=\"round\"/>\n",
  )
  let markers = marker_indices(n)
  b.write_string("  <g class=\"smith-markers\">\n")
  for idx in markers {
    let g = s.matrices[idx][0][0]
    let freq = s.freqs[idx]
    let px = cx + radius * g.re
    let py = cy - radius * g.im
    let fill = if idx == 0 {
      "#16a34a"
    } else if idx == n - 1 {
      "#dc2626"
    } else {
      "#2563eb"
    }
    let dot_r = if idx == 0 || idx == n - 1 { "4.6" } else { "3.3" }
    let freq_label = @touchstone.format_freq(freq)
    let rl = @touchstone.return_loss_db(g)
    let vswr_val = @touchstone.vswr(g)
    let tooltip = "\{freq_label}: S11=\{@touchstone.format_fixed(g.re, 4)} + \{@touchstone.format_fixed(g.im, 4)}i, RL=\{@touchstone.format_fixed(rl, 2)} dB, VSWR=\{@touchstone.format_fixed(vswr_val, 2)}"
    b.write_string(
      "    <circle class=\"smith-marker\" cx=\"\{svg_num(px)}\" cy=\"\{svg_num(py)}\" r=\"\{dot_r}\" fill=\"\{fill}\" stroke=\"#ffffff\" stroke-width=\"1.2\"><title>\{escape_xml(tooltip)}</title></circle>\n",
    )
    let label_dx = if g.re >= 0.0 { 7.0 } else { -7.0 }
    let anchor = if g.re >= 0.0 { "start" } else { "end" }
    let label_dy = if idx == 0 {
      -7.0
    } else if idx == n - 1 {
      13.0
    } else {
      -6.0
    }
    b.write_string(
      "    <text x=\"\{svg_num(px + label_dx)}\" y=\"\{svg_num(py + label_dy)}\" text-anchor=\"\{anchor}\" font-family=\"system-ui, sans-serif\" font-size=\"10\" fill=\"\{fill}\">\{escape_xml(freq_label)}</text>\n",
    )
  }
  b.write_string("  </g>\n")
  let port0_z0 = match s.reference_impedances.get(0) {
    Some(value) => value
    None => s.z0
  }
  let start_label = @touchstone.format_freq(s.freqs[0])
  let end_label = @touchstone.format_freq(s.freqs[n - 1])
  let footer = "Start (green): \{start_label} | End (red): \{end_label} | Points: \{n} | Z0: \{@touchstone.format_fixed(port0_z0, 1)} ohm"
  b.write_string(
    "  <text x=\"\{svg_num(cx)}\" y=\"626\" text-anchor=\"middle\" font-family=\"system-ui, sans-serif\" font-size=\"11\" fill=\"#334155\">\{escape_xml(footer)}</text>\n",
  )
  b.write_string("</svg>\n")
  Ok(b.to_string())
}

///|
fn build_analysis_json(
  raw : @touchstone.Network,
  s : @touchstone.Network,
) -> String {
  let sb = StringBuilder()
  sb.write_string("{\"ports\":\{s.ports},\"kind\":")
  write_json_str(sb, raw.kind.name())
  sb.write_string(",\"version\":")
  write_json_str(sb, raw.version.name())
  sb.write_string(",\"z0\":")
  write_json_num(sb, s.z0)
  sb.write_string(",\"point_count\":\{s.point_count()}")
  sb.write_string(",\"noise_count\":\{raw.noise.length()}")
  let (fmin_hz, fmax_hz, fmin_str, fmax_str) = match
    (s.freq_min(), s.freq_max()) {
    (Some(lo), Some(hi)) =>
      (lo, hi, @touchstone.format_freq(lo), @touchstone.format_freq(hi))
    _ => (0.0, 0.0, "-", "-")
  }
  sb.write_string(",\"freq_min_hz\":")
  write_json_num(sb, fmin_hz)
  sb.write_string(",\"freq_max_hz\":")
  write_json_num(sb, fmax_hz)
  sb.write_string(",\"freq_min_str\":")
  write_json_str(sb, fmin_str)
  sb.write_string(",\"freq_max_str\":")
  write_json_str(sb, fmax_str)
  match s.diagnose_passivity() {
    Ok(rep) => {
      let p_str = if rep.passed { "true" } else { "false" }
      sb.write_string(",\"passive\":\{p_str},\"worst_sigma_max\":")
      write_json_num(sb, rep.worst_max_singular_value)
    }
    Err(_) => sb.write_string(",\"passive\":null,\"worst_sigma_max\":null")
  }
  sb.write_string(",\"points\":[")
  for i in 0..<s.point_count() {
    if i > 0 {
      sb.write_char(',')
    }
    let f = s.freqs[i]
    let s11 = s.matrices[i][0][0]
    let rl = @touchstone.return_loss_db(s11)
    let vswr_val = @touchstone.vswr(s11)
    sb.write_string("{\"freq_hz\":")
    write_json_num(sb, f)
    sb.write_string(",\"freq_str\":")
    write_json_str(sb, @touchstone.format_freq(f))
    sb.write_string(",\"s11_re\":")
    write_json_num(sb, s11.re)
    sb.write_string(",\"s11_im\":")
    write_json_num(sb, s11.im)
    sb.write_string(",\"s11_abs\":")
    write_json_num(sb, s11.abs())
    sb.write_string(",\"rl_db\":")
    write_json_num(sb, rl)
    sb.write_string(",\"vswr\":")
    write_json_num(sb, vswr_val)
    if s.ports == 2 {
      let s21 = s.matrices[i][1][0]
      let il = @touchstone.insertion_loss_db(s21)
      sb.write_string(",\"s21_abs\":")
      write_json_num(sb, s21.abs())
      sb.write_string(",\"il_db\":")
      write_json_num(sb, il)
    } else {
      sb.write_string(",\"s21_abs\":null,\"il_db\":null")
    }
    sb.write_char('}')
  }
  sb.write_string("]}")
  sb.to_string()
}

///|
#export_name("ts_reset_input")
pub fn ts_reset_input() -> Unit {
  input_sb.reset()
  title_sb.reset()
  output_error.val = b""
}

///|
#export_name("ts_push_input_char")
pub fn ts_push_input_char(code_point : Int32) -> Unit {
  if code_point.to_char() is Some(ch) {
    input_sb.write_char(ch)
  }
}

///|
#export_name("ts_push_title_char")
pub fn ts_push_title_char(code_point : Int32) -> Unit {
  if code_point.to_char() is Some(ch) {
    title_sb.write_char(ch)
  }
}

///|
/// Parse buffered Touchstone text (`ports_hint > 0` forces port count;
/// `ports_hint <= 0` auto-detects), compute S-parameter RF metrics JSON and
/// Smith chart SVG. Returns `0` on success, `1` on error.
#export_name("ts_analyze")
pub fn ts_analyze(ports_hint : Int32) -> Int32 {
  let source = input_sb.to_string()
  let raw_title = title_sb.to_string()
  let title = if raw_title.length() > 0 { raw_title } else { "Touchstone S11" }
  let parsed = if ports_hint > 0 {
    @touchstone.parse_touchstone(source, ports_hint)
  } else {
    @touchstone.parse_touchstone_auto(source)
  }
  let raw = match parsed {
    Ok(n) => n
    Err(message) => return set_error(message)
  }
  let s = match raw.to_s() {
    Ok(n) => n
    Err(message) => return set_error(message)
  }
  let svg = match render_smith_svg(s, title) {
    Ok(v) => v
    Err(message) => return set_error(message)
  }
  let json = build_analysis_json(raw, s)
  output_json.val = @utf8.encode(json)
  output_svg.val = @utf8.encode(svg)
  output_error.val = b""
  0
}

///|
#export_name("ts_get_json_len")
pub fn ts_get_json_len() -> Int32 {
  output_json.val.length()
}

///|
#export_name("ts_get_json_byte")
pub fn ts_get_json_byte(index : Int32) -> Int32 {
  if index >= 0 && index < output_json.val.length() {
    output_json.val[index].to_int()
  } else {
    0
  }
}

///|
#export_name("ts_get_svg_len")
pub fn ts_get_svg_len() -> Int32 {
  output_svg.val.length()
}

///|
#export_name("ts_get_svg_byte")
pub fn ts_get_svg_byte(index : Int32) -> Int32 {
  if index >= 0 && index < output_svg.val.length() {
    output_svg.val[index].to_int()
  } else {
    0
  }
}

///|
#export_name("ts_get_error_len")
pub fn ts_get_error_len() -> Int32 {
  output_error.val.length()
}

///|
#export_name("ts_get_error_byte")
pub fn ts_get_error_byte(index : Int32) -> Int32 {
  if index >= 0 && index < output_error.val.length() {
    output_error.val[index].to_int()
  } else {
    0
  }
}
