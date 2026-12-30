///|
/// Escape XML special characters so arbitrary titles, file paths, and labels
/// never break well-formed SVG/XML output. Control characters disallowed in
/// XML 1.0 (other than tab/LF/CR) are replaced with spaces.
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
/// Select indices to annotate with frequency markers along an `n`-point sweep:
/// always start (`0`) and end (`n - 1`), plus evenly spaced interior points
/// (all points when `n <= 6`, up to 6 markers for dense sweeps).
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
/// Render the port-1 `S11` reflection trajectory of `network` as a standalone
/// Smith chart SVG string (unit circle + constant-resistance circles +
/// constant-reactance arcs + `S11` trace `<path>` + frequency markers).
///
/// Non-S networks are converted to S parameters first. Empty networks or
/// non-finite `S11` points return `Err`.
fn render_smith_chart_svg(
  network : @touchstone.Network,
  title : String,
) -> Result[String, String] {
  let s = match network.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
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
  let height = 680.0
  let cx = 310.0
  let cy = 320.0
  let radius = 240.0
  let b = StringBuilder()
  b.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  b.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"620\" height=\"680\" viewBox=\"0 0 \{svg_num(width)} \{svg_num(height)}\">\n",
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
    "  <rect x=\"0\" y=\"0\" width=\"620\" height=\"680\" fill=\"#ffffff\"/>\n",
  )
  b.write_string(
    "  <text x=\"\{svg_num(cx)}\" y=\"30\" text-anchor=\"middle\" font-family=\"sans-serif\" font-size=\"15\" font-weight=\"bold\" fill=\"#0f172a\">Smith Chart (S11): \{escape_xml(title)}</text>\n",
  )
  // Unit circle fill & clipped impedance grid.
  b.write_string(
    "  <circle cx=\"\{svg_num(cx)}\" cy=\"\{svg_num(cy)}\" r=\"\{svg_num(radius)}\" fill=\"#f8fafc\" stroke=\"#334155\" stroke-width=\"1.5\"/>\n",
  )
  b.write_string("  <g class=\"smith-grid\" clip-path=\"url(#smith-clip)\">\n")
  // Real axis (x = 0).
  b.write_string(
    "    <line x1=\"\{svg_num(cx - radius)}\" y1=\"\{svg_num(cy)}\" x2=\"\{svg_num(cx + radius)}\" y2=\"\{svg_num(cy)}\" stroke=\"#94a3b8\" stroke-width=\"1\"/>\n",
  )
  // Constant-resistance circles: (u - r/(r+1))^2 + v^2 = (1/(r+1))^2.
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
  // Constant-reactance arcs: (u - 1)^2 + (v - 1/x)^2 = (1/x)^2, clipped to |Gamma| <= 1.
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
    // +jx (upper inductive half-plane)
    b.write_string(
      "    <circle cx=\"\{svg_num(x_cx)}\" cy=\"\{svg_num(cy - x_rad)}\" r=\"\{svg_num(x_rad)}\" fill=\"none\" stroke=\"\{stroke}\" stroke-width=\"\{sw}\"/>\n",
    )
    // -jx (lower capacitive half-plane)
    b.write_string(
      "    <circle cx=\"\{svg_num(x_cx)}\" cy=\"\{svg_num(cy + x_rad)}\" r=\"\{svg_num(x_rad)}\" fill=\"none\" stroke=\"\{stroke}\" stroke-width=\"\{sw}\"/>\n",
    )
  }
  b.write_string("  </g>\n")
  // Outer unit-circle border on top of grid lines.
  b.write_string(
    "  <circle cx=\"\{svg_num(cx)}\" cy=\"\{svg_num(cy)}\" r=\"\{svg_num(radius)}\" fill=\"none\" stroke=\"#334155\" stroke-width=\"1.5\"/>\n",
  )
  // Grid labels (resistance on real axis, reactance around unit circle).
  b.write_string(
    "  <g class=\"smith-labels\" font-family=\"sans-serif\" font-size=\"10\" fill=\"#475569\">\n",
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
  // S11 trace path.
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
    "  <path class=\"smith-trace\" d=\"\{path_d.to_string()}\" fill=\"none\" stroke=\"#1d4ed8\" stroke-width=\"2.2\" stroke-linejoin=\"round\" stroke-linecap=\"round\"/>\n",
  )
  // Frequency markers with tooltip metadata and concise labels.
  let markers = marker_indices(n)
  b.write_string("  <g class=\"smith-markers\">\n")
  for idx in markers {
    let g = s.matrices[idx][0][0]
    let freq = s.freqs[idx]
    let px = cx + radius * g.re
    let py = cy - radius * g.im
    let fill = if idx == 0 {
      "#15803d"
    } else if idx == n - 1 {
      "#dc2626"
    } else {
      "#1d4ed8"
    }
    let dot_r = if idx == 0 || idx == n - 1 { "4.5" } else { "3.2" }
    let freq_label = @touchstone.format_freq(freq)
    let rl = @touchstone.return_loss_db(g)
    let vswr_val = @touchstone.vswr(g)
    let tooltip = "\{freq_label}: S11=\{@touchstone.format_fixed(g.re, 4)} + \{@touchstone.format_fixed(g.im, 4)}i, RL=\{@touchstone.format_fixed(rl, 2)} dB, VSWR=\{@touchstone.format_fixed(vswr_val, 2)}"
    b.write_string(
      "    <circle class=\"smith-marker\" cx=\"\{svg_num(px)}\" cy=\"\{svg_num(py)}\" r=\"\{dot_r}\" fill=\"\{fill}\" stroke=\"#ffffff\" stroke-width=\"1\"><title>\{escape_xml(tooltip)}</title></circle>\n",
    )
    let label_dx = if g.re >= 0.0 { 7.0 } else { -7.0 }
    let anchor = if g.re >= 0.0 { "start" } else { "end" }
    let label_dy = if idx == 0 {
      -6.0
    } else if idx == n - 1 {
      12.0
    } else {
      -6.0
    }
    b.write_string(
      "    <text x=\"\{svg_num(px + label_dx)}\" y=\"\{svg_num(py + label_dy)}\" text-anchor=\"\{anchor}\" font-family=\"sans-serif\" font-size=\"10\" fill=\"\{fill}\">\{escape_xml(freq_label)}</text>\n",
    )
  }
  b.write_string("  </g>\n")
  // Footer legend.
  let port0_z0 = match s.reference_impedances.get(0) {
    Some(value) => value
    None => s.z0
  }
  let start_label = @touchstone.format_freq(s.freqs[0])
  let end_label = @touchstone.format_freq(s.freqs[n - 1])
  let footer = "Start (green): \{start_label} | End (red): \{end_label} | Points: \{n} | Z0: \{@touchstone.format_fixed(port0_z0, 1)} ohm"
  b.write_string(
    "  <text x=\"\{svg_num(cx)}\" y=\"640\" text-anchor=\"middle\" font-family=\"sans-serif\" font-size=\"11\" fill=\"#334155\">\{escape_xml(footer)}</text>\n",
  )
  b.write_string("</svg>\n")
  Ok(b.to_string())
}
