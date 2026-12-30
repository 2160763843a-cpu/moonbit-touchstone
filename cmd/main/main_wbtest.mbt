///|
test "parse_cli_args handles demo, N-port .sNp, .ts, help and unknown extensions" {
  assert_true(parse_cli_args(["main.wasm"]) is Demo)
  assert_true(
    parse_cli_args(["main.wasm", "examples/series-resistor.s2p"])
    is File("examples/series-resistor.s2p", Some(2)),
  )
  assert_true(
    parse_cli_args(["node", "main.js", "LOAD.S1P"]) is File("LOAD.S1P", Some(1)),
  )
  assert_true(parse_cli_args(["main.wasm", "--help"]) is Help)
  assert_true(
    parse_cli_args(["main.wasm", "COUPLER.S4P"]) is File("COUPLER.S4P", Some(4)),
  )
  assert_true(
    parse_cli_args(["main.wasm", "board.s5p"]) is File("board.s5p", Some(5)),
  )
  assert_true(
    parse_cli_args(["main.wasm", "cable.S8P"]) is File("cable.S8P", Some(8)),
  )
  assert_true(
    parse_cli_args(["main.wasm", "filter.ts"]) is File("filter.ts", None),
  )
  assert_true(parse_cli_args(["main.wasm", "notes.txt"]) is Error(_))
  assert_true(parse_cli_args(["main.wasm", "no_extension"]) is Error(_))
  assert_true(
    parse_cli_args(["main.wasm", "smith", "examples/load-100ohm.s1p"])
    is SmithSvg("examples/load-100ohm.s1p", Some(1), None),
  )
  assert_true(
    parse_cli_args([
      "main.wasm", "smith", "examples/series-resistor.s2p", "-o", "out.svg",
    ])
    is SmithSvg("examples/series-resistor.s2p", Some(2), Some("out.svg")),
  )
  assert_true(
    parse_cli_args(["main.wasm", "smith", "--output", "out.svg", "filter.ts"])
    is SmithSvg("filter.ts", None, Some("out.svg")),
  )
  assert_true(parse_cli_args(["main.wasm", "smith", "--help"]) is Help)
  assert_true(parse_cli_args(["main.wasm", "smith"]) is Error(_))
  assert_true(
    parse_cli_args(["main.wasm", "smith", "examples/load-100ohm.s1p", "-o"])
    is Error(_),
  )
  assert_true(parse_cli_args(["main.wasm", "smith", "notes.txt"]) is Error(_))
  assert_true(
    parse_cli_args(["main.wasm", "smith", "--bogus", "a.s1p"]) is Error(_),
  )
  assert_true(
    parse_cli_args(["main.wasm", "smith", "a.s1p", "b.s1p"]) is Error(_),
  )
}

///|
/// Minimal strict XML well-formedness checker for generated SVG: verifies XML
/// declaration, balanced opening/closing/self-closing tags, valid attribute
/// quoting without raw `<`, and no unescaped `&` entities.
fn assert_well_formed_svg_xml(xml : String) -> Unit raise {
  assert_true(xml.has_prefix("<?xml version=\"1.0\" encoding=\"UTF-8\"?>"))
  let chars = xml.to_array()
  let n = chars.length()
  let stack : Array[String] = []
  let mut root_count = 0
  let mut i = 0
  while i < n {
    let ch = chars[i]
    if ch == '&' {
      let rest = xml[i:]
      assert_true(
        rest.has_prefix("&amp;") ||
        rest.has_prefix("&lt;") ||
        rest.has_prefix("&gt;") ||
        rest.has_prefix("&quot;") ||
        rest.has_prefix("&apos;"),
        msg="unescaped '&' in XML at offset \{i}",
      )
      i += 1
    } else if ch == '<' {
      if i + 1 < n && chars[i + 1] == '?' {
        // Processing instruction `<?...?>`
        i += 2
        while i + 1 < n && !(chars[i] == '?' && chars[i + 1] == '>') {
          i += 1
        }
        assert_true(i + 1 < n, msg="unclosed XML processing instruction")
        i += 2
      } else if i + 1 < n && chars[i + 1] == '/' {
        // Closing tag `</name>`
        i += 2
        let name_b = StringBuilder()
        while i < n && chars[i] != '>' {
          assert_true(chars[i] != '<', msg="raw '<' inside closing tag")
          name_b.write_char(chars[i])
          i += 1
        }
        assert_true(i < n && chars[i] == '>', msg="unclosed closing tag")
        let close_name = name_b.to_string().trim().to_owned()
        match stack.pop() {
          Some(open_name) =>
            assert_eq(
              close_name,
              open_name,
              msg="mismatched XML tag </\{close_name}> for <\{open_name}>",
            )
          None => fail("unexpected closing XML tag </\{close_name}>")
        }
        i += 1
      } else {
        // Opening or self-closing tag `<name ... [/]>`
        i += 1
        let name_b = StringBuilder()
        while i < n &&
              chars[i] != ' ' &&
              chars[i] != '\t' &&
              chars[i] != '\n' &&
              chars[i] != '\r' &&
              chars[i] != '/' &&
              chars[i] != '>' {
          assert_true(chars[i] != '<', msg="raw '<' inside tag name")
          name_b.write_char(chars[i])
          i += 1
        }
        let tag_name = name_b.to_string()
        assert_true(tag_name.length() > 0, msg="empty XML tag name")
        let mut self_closing = false
        let mut in_quote : Char? = None
        while i < n {
          let c = chars[i]
          match in_quote {
            Some(q) => {
              if c == q {
                in_quote = None
              } else if c == '<' {
                fail("raw '<' inside XML attribute value")
              } else if c == '&' {
                let rest = xml[i:]
                assert_true(
                  rest.has_prefix("&amp;") ||
                  rest.has_prefix("&lt;") ||
                  rest.has_prefix("&gt;") ||
                  rest.has_prefix("&quot;") ||
                  rest.has_prefix("&apos;"),
                  msg="unescaped '&' inside XML attribute at offset \{i}",
                )
              }
              i += 1
            }
            None =>
              if c == '"' || c == '\'' {
                in_quote = Some(c)
                i += 1
              } else if c == '/' && i + 1 < n && chars[i + 1] == '>' {
                self_closing = true
                i += 2
                break
              } else if c == '>' {
                i += 1
                break
              } else if c == '<' {
                fail("raw '<' inside XML start tag")
              } else {
                i += 1
              }
          }
        }
        assert_true(in_quote is None, msg="unclosed quote in XML tag")
        if stack.length() == 0 {
          root_count += 1
          assert_eq(tag_name, "svg")
        }
        if !self_closing {
          stack.push(tag_name)
        }
      }
    } else {
      i += 1
    }
  }
  assert_eq(root_count, 1)
  assert_eq(stack.length(), 0)
}

///|
test "smith SVG escapes XML special characters and rejects empty network" {
  let net = match
    @touchstone.parse_s1p("# GHz S RI R 50\n1.0 0.25 0.15\n2.0 -0.10 -0.40\n") {
    Ok(n) => n
    Err(message) => fail(message)
  }
  let svg = match render_smith_chart_svg(net, "dut<1>&\"a'b\".s1p") {
    Ok(s) => s
    Err(message) => fail(message)
  }
  assert_well_formed_svg_xml(svg)
  assert_true(svg.contains("dut&lt;1&gt;&amp;&quot;a&apos;b&quot;.s1p"))
  assert_true(svg.contains("<path class=\"smith-trace\" d=\"M "))
  assert_true(svg.contains(" L "))
  let empty : @touchstone.Network = {
    ports: 1,
    z0: 50.0,
    kind: @touchstone.ParamKind::S,
    freqs: [],
    matrices: [],
    noise: [],
    reference_impedances: [50.0],
    version: @touchstone.TouchstoneVersion::V1_0,
    information: [],
    mixed_mode_order: [],
  }
  assert_true(render_smith_chart_svg(empty, "empty.s1p") is Err(_))
}

///|
async test "smith SVG renders valid XML with grid, trace and markers on example files" {
  let s1p_text = @fs.read_text("examples/skrf-ring-slot-measured.s1p")
  let s1p_net = match @touchstone.parse_s1p(s1p_text) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  let svg1 = match
    render_smith_chart_svg(s1p_net, "examples/skrf-ring-slot-measured.s1p") {
    Ok(s) => s
    Err(message) => fail(message)
  }
  assert_well_formed_svg_xml(svg1)
  assert_true(svg1.contains("clip-path=\"url(#smith-clip)\""))
  assert_true(svg1.contains("<path class=\"smith-trace\" d=\"M "))
  assert_true(svg1.contains("class=\"smith-marker\""))
  assert_true(svg1.contains("75 GHz"))
  assert_true(svg1.contains("110 GHz"))
  assert_true(svg1.contains("Points: 101"))

  let s2p_text = @fs.read_text("examples/series-resistor.s2p")
  let s2p_net = match @touchstone.parse_s2p(s2p_text) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  let svg2 = match
    render_smith_chart_svg(s2p_net, "examples/series-resistor.s2p") {
    Ok(s) => s
    Err(message) => fail(message)
  }
  assert_well_formed_svg_xml(svg2)
  assert_true(svg2.contains("<path class=\"smith-trace\" d=\"M "))
  // 50 ohm series resistor has S11 = 1/3 => x = 310 + 240*(1/3) = 390.00, y = 320.00.
  assert_true(svg2.contains("M 390.00 320.00"))
}

///|
async test "parse real VNA example: skrf-ring-slot-measured.s1p" {
  let text = @fs.read_text("examples/skrf-ring-slot-measured.s1p")
  let network = match @touchstone.parse_s1p(text) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  assert_eq(network.ports, 1)
  assert_eq(network.point_count(), 101)
  assert_eq(network.z0, 50.0)
  match (network.freq_min(), network.freq_max()) {
    (Some(lo), Some(hi)) => {
      assert_true((lo - 75.0e9).abs() < 1.0e6)
      assert_true((hi - 110.0e9).abs() < 1.0e6)
    }
    _ => fail("missing frequency bounds")
  }
  match network.is_passive() {
    Ok(v) => assert_true(v)
    Err(message) => fail(message)
  }
  let mut min_rl = 1.0e9
  let mut max_rl = -1.0e9
  for i in 0..<network.point_count() {
    match network.return_loss_at(i) {
      Ok(rl) => {
        if rl < min_rl {
          min_rl = rl
        }
        if rl > max_rl {
          max_rl = rl
        }
      }
      Err(message) => fail(message)
    }
  }
  // Real WR-10 VNA ring slot antenna: RL spans ~0.75 dB to ~23.12 dB.
  assert_true(min_rl > 0.5 && min_rl < 1.0)
  assert_true(max_rl > 22.0 && max_rl < 24.0)
  // First S11 point matches scikit-rf 1.9.0 exactly.
  match network.param_at(0, 0, 0) {
    Some(s11) =>
      assert_true(
        s11.is_close(
          @touchstone.Complex::new(-0.067684517179, 0.659208635995),
          tolerance=1.0e-12,
        ),
      )
    None => fail("missing first S11")
  }
}

///|
async test "parse scikit-rf 2-port example: skrf-ring-slot.s2p" {
  let text = @fs.read_text("examples/skrf-ring-slot.s2p")
  let network = match @touchstone.parse_s2p(text) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  assert_eq(network.ports, 2)
  assert_eq(network.point_count(), 201)
  assert_eq(network.z0, 50.0)
  match (network.freq_min(), network.freq_max()) {
    (Some(lo), Some(hi)) => {
      assert_true((lo - 75.0e9).abs() < 1.0e6)
      assert_true((hi - 110.0e9).abs() < 1.0e6)
    }
    _ => fail("missing frequency bounds")
  }
  match network.is_passive() {
    Ok(v) => assert_true(v)
    Err(message) => fail(message)
  }
  match network.is_reciprocal() {
    Ok(v) => assert_true(v)
    Err(message) => fail(message)
  }
  let mut min_rl = 1.0e9
  let mut max_rl = -1.0e9
  let mut min_il = 1.0e9
  let mut max_il = -1.0e9
  for i in 0..<network.point_count() {
    match network.return_loss_at(i) {
      Ok(rl) => {
        if rl < min_rl {
          min_rl = rl
        }
        if rl > max_rl {
          max_rl = rl
        }
      }
      Err(message) => fail(message)
    }
    match network.insertion_loss_at(i) {
      Ok(il) => {
        if il < min_il {
          min_il = il
        }
        if il > max_il {
          max_il = il
        }
      }
      Err(message) => fail(message)
    }
  }
  // 2-port WR-10 ring slot: RL spans ~1.35..20.83 dB, IL spans ~0.20..5.85 dB.
  assert_true(min_rl > 1.0 && min_rl < 2.0)
  assert_true(max_rl > 20.0 && max_rl < 22.0)
  assert_true(min_il > 0.1 && min_il < 0.3)
  assert_true(max_il > 5.5 && max_il < 6.2)
}
