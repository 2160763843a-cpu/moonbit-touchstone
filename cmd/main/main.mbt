///|
/// Demo entry point: parse an embedded .s2p dataset (an ideal 50 ohm
/// series resistor, S11 = S22 = 1/3, S21 = S12 = 2/3), print its
/// summary report and CSV export, then show cascading and reference
/// impedance renormalization. Run with `moon run cmd/main`.
fn main {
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
