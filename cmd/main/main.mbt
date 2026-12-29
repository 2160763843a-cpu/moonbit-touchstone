///|
/// Command-line entry point.
///
/// - `moon run cmd/main` runs the embedded demo (ideal 50 ohm series
///   resistor): summary report, CSV export, cascade and renormalization.
/// - `moon run cmd/main -- path/to/file.s2p` (or `.s1p` / `.s3p` / `.s4p`)
///   reads a real Touchstone file, prints its summary report, CSV export
///   and Smith-chart CSV. The port count comes from the file extension.
async fn main {
  match select_touchstone_path(@env.args()) {
    Some(file) => run_file(file)
    None => run_demo()
  }
}

///|
/// Read, parse and report one Touchstone file from disk.
async fn run_file(path : String) -> Unit {
  let text = @fs.read_text(path) catch {
    _ => {
      println("error: cannot read file: \{path}")
      @env.exit(1)
    }
  }
  let lower = path.to_lower()
  let parsed = if lower.has_suffix(".s1p") {
    @touchstone.parse_s1p(text)
  } else if lower.has_suffix(".s2p") {
    @touchstone.parse_s2p(text)
  } else if lower.has_suffix(".s3p") {
    @touchstone.parse_s3p(text)
  } else if lower.has_suffix(".s4p") {
    @touchstone.parse_s4p(text)
  } else {
    @touchstone.parse_touchstone_auto(text)
  }
  let network = match parsed {
    Ok(n) => n
    Err(message) => {
      println("error: parse failed for \{path}: \{message}")
      @env.exit(1)
    }
  }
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
/// Pick the first command-line argument that names a Touchstone file
/// (`.s1p` / `.s2p` / `.s3p` / `.s4p`, case-insensitive), ignoring the
/// executable prefix and any other arguments. `None` means: run the
/// embedded demo.
fn select_touchstone_path(args : Array[String]) -> String? {
  for arg in args {
    let lower = arg.to_lower()
    if lower.has_suffix(".s1p") ||
      lower.has_suffix(".s2p") ||
      lower.has_suffix(".s3p") ||
      lower.has_suffix(".s4p") {
      return Some(arg)
    }
  }
  None
}
