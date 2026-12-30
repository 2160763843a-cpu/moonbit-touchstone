///|
/// Command-line entry point.
///
/// - `moon run cmd/main` runs the embedded demo (ideal 50 ohm series
///   resistor): summary report, CSV export, cascade and renormalization.
/// - `moon run cmd/main -- path/to/file.sNp` (e.g. `.s1p`, `.s2p`, `.s4p`,
///   `.s5p`, `.s8p`) or `.ts` reads a Touchstone file, prints its summary
///   report, CSV export and Smith-chart CSV. Unknown extensions return an
///   error with a non-zero exit code instead of falling back to the demo.
/// - `moon run cmd/main -- smith path/to/file.sNp [-o out.svg]` exports the
///   port-1 `S11` trace as a standalone Smith chart SVG (to stdout or `-o`).
async fn main {
  match parse_cli_args(@env.args()) {
    Demo => run_demo()
    Help => print_usage()
    File(path, ports) => run_file(path, ports)
    SmithSvg(path, ports, out_path) => run_smith_svg(path, ports, out_path)
    Error(message) => {
      println("error: \{message}")
      @env.exit(1)
    }
  }
}

///|
fn print_usage() -> Unit {
  println("Usage:")
  println(
    "  moon run cmd/main                                   Run embedded demo",
  )
  println(
    "  moon run cmd/main -- <file.sNp|file.ts>             Parse and report a Touchstone file",
  )
  println(
    "  moon run cmd/main -- smith <file> [-o <out.svg>]    Export S11 Smith chart SVG",
  )
}

///|
async fn read_and_parse_file(
  path : String,
  ports_opt : Int32?,
) -> @touchstone.Network {
  let text = @fs.read_text(path) catch {
    _ => {
      println("error: cannot read file: \{path}")
      @env.exit(1)
    }
  }
  let parsed = match ports_opt {
    Some(ports) => @touchstone.parse_touchstone(text, ports)
    None => @touchstone.parse_touchstone_auto(text)
  }
  match parsed {
    Ok(n) => n
    Err(message) => {
      println("error: parse failed for \{path}: \{message}")
      @env.exit(1)
    }
  }
}

///|
/// Read, parse and report one Touchstone file from disk.
async fn run_file(path : String, ports_opt : Int32?) -> Unit {
  let network = read_and_parse_file(path, ports_opt)
  println("File: \{path}")
  println(network.summary())
  println("CSV export:")
  println(network.to_csv())
  match network.smith_chart_csv() {
    Ok(csv) => {
      println("Smith chart CSV:")
      println(csv)
    }
    Err(message) => println("Smith chart export failed: \{message}")
  }
}

///|
/// Read a Touchstone file and export its port-1 S11 trajectory as a Smith
/// chart SVG either to stdout or to `out_path`.
async fn run_smith_svg(
  path : String,
  ports_opt : Int32?,
  out_path : String?,
) -> Unit {
  let network = read_and_parse_file(path, ports_opt)
  let svg = match render_smith_chart_svg(network, path) {
    Ok(content) => content
    Err(message) => {
      println("error: \{message}")
      @env.exit(1)
    }
  }
  match out_path {
    Some(target) => {
      @fs.write_text(target, svg, create_mode=CreateOrTruncate) catch {
        _ => {
          println("error: cannot write SVG file: \{target}")
          @env.exit(1)
        }
      }
      println(
        "Wrote Smith chart SVG (\{network.point_count()} points) to \{target}",
      )
    }
    None => println(svg)
  }
}

///|
/// Embedded demo: parse an ideal 50 ohm series resistor dataset
/// (S11 = S22 = 1/3, S21 = S12 = 2/3), print its summary report and
/// CSV export, then show cascading and reference impedance
/// renormalization.
fn run_demo() -> Unit {
  let text =
    #|! Ideal 50 ohm series resistor between 50 ohm ports
    #|# GHz S RI R 50
    #|0.5  0.333333333333 0  0.666666666667 0  0.666666666667 0  0.333333333333 0
    #|1.0  0.333333333333 0  0.666666666667 0  0.666666666667 0  0.333333333333 0
    #|2.0  0.333333333333 0  0.666666666667 0  0.666666666667 0  0.333333333333 0
  let network = match @touchstone.parse_s2p(text) {
    Ok(n) => n
    Err(message) => {
      println("parse failed: \{message}")
      return
    }
  }
  println(network.summary())
  println("CSV export:")
  println(network.to_csv())
  // Cascade the resistor with itself: a 100 ohm series resistor,
  // S21 = 100 / (100 + 100) = 0.5, insertion loss about 6.02 dB.
  match network.cascade(network) {
    Ok(cascaded) =>
      match cascaded.insertion_loss_at(1) {
        Ok(il) =>
          println(
            "Cascaded with itself (100 ohm series): insertion loss at 1 GHz = \{@touchstone.format_fixed(il, 2)} dB",
          )
        Err(message) => println("metrics failed: \{message}")
      }
    Err(message) => println("cascade failed: \{message}")
  }
  // Renormalize the 50 ohm reference to 75 ohms:
  // S11 becomes 0.25 and S21 becomes 0.75 for this network.
  match network.renormalize(75.0) {
    Ok(renormalized) =>
      match renormalized.param_at(1, 0, 0) {
        Some(s11) =>
          println(
            "Renormalized to 75 ohm: S11 at 1 GHz = \{@touchstone.format_fixed(s11.re, 4)} + \{@touchstone.format_fixed(s11.im, 4)}i",
          )
        None => println("renormalize failed: no data")
      }
    Err(message) => println("renormalize failed: \{message}")
  }
}

///|
priv enum CliAction {
  Demo
  Help
  File(String, Int32?)
  SmithSvg(String, Int32?, String?)
  Error(String)
}

///|
/// Extract port count from a Touchstone extension: `.s<N>p` (`N >= 1`)
/// yields `Ok(Some(N))`, `.ts` yields `Ok(None)` (auto-detect), and any
/// other extension returns an explicit error.
fn parse_touchstone_ext_ports(path : String) -> Result[Int32?, String] {
  let lower = path.to_lower()
  let parts = Array::from_iter(lower.split("."))
  if parts.length() >= 2 {
    let ext = parts[parts.length() - 1].to_owned()
    if !ext.contains("/") && !ext.contains("\\") {
      if ext == "ts" {
        return Ok(None)
      }
      if ext.length() >= 3 && ext.has_prefix("s") && ext.has_suffix("p") {
        let digits = ext[1:ext.length() - 1]
        let mut ports = 0
        let mut valid = digits.length() > 0
        for ch in digits {
          if ch >= '0' && ch <= '9' {
            if ports > 1000000 {
              valid = false
              break
            }
            ports = ports * 10 + (ch.to_int() - '0'.to_int())
          } else {
            valid = false
            break
          }
        }
        if valid && ports >= 1 {
          return Ok(Some(ports))
        }
      }
    }
  }
  Err(
    "unsupported file extension for '\{path}': expected .s<N>p (e.g. .s1p, .s2p, .s5p, .s8p) or .ts",
  )
}

///|
/// Parse command-line arguments (skipping executable and `node <script>`
/// prefixes). Empty user arguments run the demo; `-h`/`--help` prints
/// usage; `.s<N>p` / `.ts` runs file mode; unknown extensions error.
fn parse_cli_args(args : Array[String]) -> CliAction {
  let mut start = if args.length() > 0 { 1 } else { 0 }
  if args.length() >= 2 {
    let exe = args[0].to_lower()
    if exe == "node" ||
      exe.has_suffix("/node") ||
      exe.has_suffix("\\node") ||
      exe.has_suffix("node.exe") {
      start = 2
    }
  }
  let user_args : Array[String] = []
  for i in start..<args.length() {
    if args[i] != "--" {
      user_args.push(args[i])
    }
  }
  if user_args.length() == 0 {
    return Demo
  }
  for arg in user_args {
    if arg == "-h" || arg == "--help" {
      return Help
    }
  }
  if user_args[0] == "smith" {
    return parse_smith_subcommand(user_args)
  }
  let path = user_args[0]
  match parse_touchstone_ext_ports(path) {
    Ok(ports) => File(path, ports)
    Err(message) => Error(message)
  }
}

///|
fn parse_smith_subcommand(user_args : Array[String]) -> CliAction {
  let mut input_path : String? = None
  let mut output_path : String? = None
  let mut i = 1
  while i < user_args.length() {
    let arg = user_args[i]
    if arg == "-o" || arg == "--output" {
      if i + 1 >= user_args.length() {
        return Error("missing output path after '\{arg}'")
      }
      if output_path is Some(_) {
        return Error("duplicate output option '\{arg}'")
      }
      output_path = Some(user_args[i + 1])
      i += 2
    } else if arg.has_prefix("-") {
      return Error("unknown option '\{arg}' for smith subcommand")
    } else {
      if input_path is Some(_) {
        return Error("unexpected extra argument '\{arg}' for smith subcommand")
      }
      input_path = Some(arg)
      i += 1
    }
  }
  match input_path {
    None =>
      Error(
        "smith subcommand requires a Touchstone input file: smith <file.sNp|file.ts> [-o <out.svg>]",
      )
    Some(path) =>
      match parse_touchstone_ext_ports(path) {
        Ok(ports) => SmithSvg(path, ports, output_path)
        Err(message) => Error(message)
      }
  }
}
