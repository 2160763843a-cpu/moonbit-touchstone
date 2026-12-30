// Blackbox tests against the public API (`@moonbit-touchstone`).
// Fixtures are networks with analytically known parameters:
// - 50 ohm series resistor in a 50 ohm system: S11 = S22 = 1/3,
//   S21 = S12 = 2/3, ABCD = [[1, 50], [0, 1]] (its Z matrix does not
//   exist, which the singular-conversion test relies on).
// - L network (50 ohm series, then 50 ohm shunt) at 50 ohm:
//   S = [[0.2, 0.4], [0.4, -0.2]], Z = [[100, 50], [50, 50]],
//   Y = [[0.02, -0.02], [-0.02, 0.04]].
// - 100 ohm load in a 50 ohm system: S11 = 1/3, Z = 100, Y = 0.01.
// - Ideal through: S = [[0, 1], [1, 0]], ABCD = identity.

///|
fn c(re : Double, im : Double) -> @moonbit-touchstone.Complex {
  @moonbit-touchstone.Complex::new(re, im)
}

///|
fn assert_close(
  actual : Double,
  expected : Double,
  tolerance : Double,
) -> Unit raise {
  assert_true(
    (actual - expected).abs() <= tolerance,
    msg="expected \{expected} +/- \{tolerance}, got \{actual}",
  )
}

///|
fn assert_complex_close(
  actual : @moonbit-touchstone.Complex,
  expected : @moonbit-touchstone.Complex,
  tolerance : Double,
) -> Unit raise {
  assert_true(
    actual.is_close(expected, tolerance~),
    msg="expected \{expected.re} + \{expected.im}i, got \{actual.re} + \{actual.im}i",
  )
}

///|
fn unwrap_network(
  result : Result[@moonbit-touchstone.Network, String],
) -> @moonbit-touchstone.Network raise {
  match result {
    Ok(network) => network
    Err(message) => fail(message)
  }
}

///|
fn series_resistor_text() -> String {
  (
    #|! 50 ohm series resistor
    #|# GHz S RI R 50
    #|1.0  0.3333333333333333 0  0.6666666666666666 0  0.6666666666666666 0  0.3333333333333333 0
  )
}

///|
fn l_network_text() -> String {
  "# GHz S RI R 50\n1.0  0.2 0  0.4 0  0.4 0  -0.2 0\n"
}

///|
fn through_text(z0 : Double) -> String {
  "# GHz S RI R \{z0}\n1.0  0 0  1 0  1 0  0 0\n"
}

///|
test "complex arithmetic" {
  let a = c(1.0, 2.0)
  let b = c(3.0, -1.0)
  assert_complex_close(a + b, c(4.0, 1.0), 1.0e-12)
  assert_complex_close(a - b, c(-2.0, 3.0), 1.0e-12)
  // (1+2i)(3-i) = 3 - i + 6i + 2 = 5 + 5i
  assert_complex_close(a * b, c(5.0, 5.0), 1.0e-12)
  // (5+5i)/(3-i) = 1+2i
  assert_complex_close(c(5.0, 5.0) / b, a, 1.0e-12)
  assert_complex_close(-a, c(-1.0, -2.0), 1.0e-12)
  assert_complex_close(a.conj(), c(1.0, -2.0), 1.0e-12)
  assert_complex_close(a.reciprocal(), c(0.2, -0.4), 1.0e-12)
  assert_complex_close(a.scale(2.0), c(2.0, 4.0), 1.0e-12)
}

///|
test "complex magnitude, phase and polar form" {
  let z = c(3.0, 4.0)
  assert_close(z.abs(), 5.0, 1.0e-12)
  assert_close(z.abs_sq(), 25.0, 1.0e-12)
  assert_close(c(0.0, 1.0).arg_deg(), 90.0, 1.0e-12)
  assert_close(c(-1.0, 0.0).arg(), 3.141592653589793, 1.0e-12)
  let polar = @moonbit-touchstone.Complex::from_polar_deg(2.0, 60.0)
  assert_complex_close(polar, c(1.0, 1.7320508075688772), 1.0e-12)
  assert_close(polar.abs(), 2.0, 1.0e-12)
  assert_close(polar.arg_deg(), 60.0, 1.0e-9)
}

///|
test "parse RI 2-port and value order 11 21 12 22" {
  // Distinct values verify the file order maps to [[11, 12], [21, 22]].
  let network = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n1.0  0.1 0.01  0.9 0.02  0.8 0.03  0.2 0.04\n",
    ),
  )
  assert_eq(network.ports, 2)
  assert_eq(network.z0, 50.0)
  assert_eq(network.kind, @moonbit-touchstone.ParamKind::S)
  assert_eq(network.point_count(), 1)
  assert_eq(network.freq_at(0), Some(1.0e9))
  assert_complex_close(
    network.param_at(0, 0, 0).unwrap(),
    c(0.1, 0.01),
    1.0e-12,
  )
  assert_complex_close(
    network.param_at(0, 1, 0).unwrap(),
    c(0.9, 0.02),
    1.0e-12,
  )
  assert_complex_close(
    network.param_at(0, 0, 1).unwrap(),
    c(0.8, 0.03),
    1.0e-12,
  )
  assert_complex_close(
    network.param_at(0, 1, 1).unwrap(),
    c(0.2, 0.04),
    1.0e-12,
  )
  assert_eq(network.param_at(0, 2, 0), None)
  assert_eq(network.matrix_at(5), None)
}

///|
test "parse MA and DB formats" {
  let ma = unwrap_network(
    @moonbit-touchstone.parse_s1p("# GHz S MA R 50\n1.0  0.5 90\n"),
  )
  assert_complex_close(ma.param_at(0, 0, 0).unwrap(), c(0.0, 0.5), 1.0e-12)
  // -20 dB magnitude is 0.1; angle -90 degrees gives -0.1i.
  let db = unwrap_network(
    @moonbit-touchstone.parse_s1p("# GHz S DB R 50\n1.0  -20 -90\n"),
  )
  assert_complex_close(db.param_at(0, 0, 0).unwrap(), c(0.0, -0.1), 1.0e-12)
}

///|
test "frequency units are converted to Hz" {
  let hz = unwrap_network(
    @moonbit-touchstone.parse_s1p("# Hz S RI R 50\n1500000000 0 0\n"),
  )
  assert_eq(hz.freq_at(0), Some(1.5e9))
  let khz = unwrap_network(
    @moonbit-touchstone.parse_s1p("# kHz S RI R 50\n1500000 0 0\n"),
  )
  assert_eq(khz.freq_at(0), Some(1.5e9))
  let mhz = unwrap_network(
    @moonbit-touchstone.parse_s1p("# MHz S RI R 50\n1500 0 0\n"),
  )
  assert_eq(mhz.freq_at(0), Some(1.5e9))
  let ghz = unwrap_network(
    @moonbit-touchstone.parse_s1p("# GHz S RI R 50\n1.5 0 0\n"),
  )
  assert_eq(ghz.freq_at(0), Some(1.5e9))
}

///|
test "option line defaults and case insensitivity" {
  // No option line: specification defaults are GHz, S, MA, R 50.
  let defaults = unwrap_network(@moonbit-touchstone.parse_s1p("2.0  0.5 0\n"))
  assert_eq(defaults.freq_at(0), Some(2.0e9))
  assert_eq(defaults.z0, 50.0)
  assert_complex_close(
    defaults.param_at(0, 0, 0).unwrap(),
    c(0.5, 0.0),
    1.0e-12,
  )
  let lower = unwrap_network(
    @moonbit-touchstone.parse_s1p("#ghz s ri r 75\n1.0  0.25 0\n"),
  )
  assert_eq(lower.z0, 75.0)
  assert_complex_close(lower.param_at(0, 0, 0).unwrap(), c(0.25, 0.0), 1.0e-12)
}

///|
test "comments and line continuations" {
  let text =
    #|! leading comment
    #|# GHz S RI R 50   ! trailing comment
    #|1.0  0.1 0  0.9 0
    #|     0.9 0  0.1 0   ! record continued on the next line
    #|2.0  0.2 0  0.8 0  0.8 0  0.2 0
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  assert_eq(network.point_count(), 2)
  assert_complex_close(network.param_at(0, 1, 1).unwrap(), c(0.1, 0.0), 1.0e-12)
  assert_complex_close(network.param_at(1, 0, 0).unwrap(), c(0.2, 0.0), 1.0e-12)
  assert_eq(network.freq_min(), Some(1.0e9))
  assert_eq(network.freq_max(), Some(2.0e9))
}

///|
test "parse errors carry line numbers" {
  let bad_number = @moonbit-touchstone.parse_s2p(
    "! comment\n# GHz S RI R 50\n1.0  0.1 0  oops 0  0.9 0  0.1 0\n",
  )
  match bad_number {
    Ok(_) => fail("expected parse error")
    Err(message) => assert_true(message.contains("line 3"), msg=message)
  }
  let incomplete = @moonbit-touchstone.parse_s2p(
    "# GHz S RI R 50\n1.0  0.1 0  0.9 0\n",
  )
  match incomplete {
    Ok(_) => fail("expected parse error")
    Err(message) => assert_true(message.contains("incomplete"), msg=message)
  }
  let bad_option = @moonbit-touchstone.parse_s1p("# GHz H RI R 50\n1.0 0 0\n")
  match bad_option {
    Ok(_) => fail("expected parse error")
    Err(message) => assert_true(message.contains("line 1"), msg=message)
  }
  let bad_version = @moonbit-touchstone.parse_s1p(
    "[Version] 3.0\n# GHz S RI R 50\n[Number of Ports] 1\n[Network Data]\n1.0 0 0\n[End]\n",
  )
  match bad_version {
    Ok(_) => fail("expected parse error")
    Err(message) => assert_true(message.contains("unsupported"), msg=message)
  }
  let empty = @moonbit-touchstone.parse_s1p("! only a comment\n")
  match empty {
    Ok(_) => fail("expected parse error")
    Err(_) => ()
  }
}

///|
test "parse_touchstone_auto infers port count" {
  let one = unwrap_network(
    @moonbit-touchstone.parse_touchstone_auto("# GHz S RI R 50\n1.0 0.1 0\n"),
  )
  assert_eq(one.ports, 1)
  let two = unwrap_network(
    @moonbit-touchstone.parse_touchstone_auto(series_resistor_text()),
  )
  assert_eq(two.ports, 2)
  match @moonbit-touchstone.parse_touchstone_auto("1.0 0.1 0 0.2\n") {
    Ok(_) => fail("expected inference error")
    Err(_) => ()
  }
}

///|
test "Touchstone 2.0 keyword header, reference and sections" {
  // [Reference] 75 75 overrides the option line's R 50; the information
  // and noise sections must not leak into the network data.
  let text =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Begin Information]
    #|measured on a VNA, do not parse 1 2 3
    #|[End Information]
    #|[Number of Frequencies] 1
    #|[Number of Noise Frequencies] 1
    #|[Reference] 75 75
    #|[Matrix Format] Full
    #|[Network Data]
    #|1.0  0.1 0  0.9 0  0.8 0  0.2 0
    #|[Noise Data]
    #|1.0  2.0 0.5 0.1 50
    #|[End]
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  assert_eq(network.point_count(), 1)
  assert_eq(network.z0, 75.0)
  // The [Noise Data] row is parsed, not skipped.
  assert_eq(network.noise.length(), 1)
  assert_eq(network.noise[0].freq, 1.0e9)
  assert_eq(network.noise[0].nf_min_db, 2.0)
  assert_complex_close(
    network.noise[0].gamma_opt,
    c(0.5 * 0.9999984769132877, 0.5 * 0.0017453283658983088),
    1.0e-12,
  )
  assert_close(network.noise[0].rn_normalized, 50.0 / 75.0, 1.0e-12)
  // Default 21_12 order: S21 = 0.9, S12 = 0.8.
  assert_complex_close(network.param_at(0, 1, 0).unwrap(), c(0.9, 0.0), 1.0e-12)
  assert_complex_close(network.param_at(0, 0, 1).unwrap(), c(0.8, 0.0), 1.0e-12)
  // parse_touchstone_auto trusts [Number of Ports].
  let auto = unwrap_network(@moonbit-touchstone.parse_touchstone_auto(text))
  assert_eq(auto.ports, 2)
  // Real/imaginary [Reference] pairs with zero imaginary parts work too.
  let paired = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "[Version] 2.0\n# GHz S RI R 50\n[Number of Ports] 1\n[Reference] 75 0\n[Network Data]\n1.0 0.25 0\n[End]\n",
    ),
  )
  assert_eq(paired.z0, 75.0)
}

///|
test "Touchstone 2.0 two-port data order 12_21" {
  let text =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Two-Port Data Order] 12_21
    #|[Network Data]
    #|1.0  0.1 0  0.8 0  0.9 0  0.2 0
    #|[End]
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  // 12_21 order: the second pair is S12 = 0.8, the third is S21 = 0.9.
  assert_complex_close(network.param_at(0, 0, 1).unwrap(), c(0.8, 0.0), 1.0e-12)
  assert_complex_close(network.param_at(0, 1, 0).unwrap(), c(0.9, 0.0), 1.0e-12)
}

///|
test "Touchstone 2.0 declaration mismatches are errors" {
  let wrong_ports = @moonbit-touchstone.parse_s1p(
    "[Version] 2.0\n[Number of Ports] 2\n1.0 0 0\n",
  )
  match wrong_ports {
    Ok(_) => fail("expected parse error")
    Err(message) =>
      assert_true(message.contains("Number of Ports"), msg=message)
  }
  let wrong_count = @moonbit-touchstone.parse_s1p(
    "[Version] 2.0\n[Number of Frequencies] 2\n# GHz S RI R 50\n1.0 0 0\n",
  )
  match wrong_count {
    Ok(_) => fail("expected parse error")
    Err(message) =>
      assert_true(message.contains("Number of Frequencies"), msg=message)
  }
  let invalid_reference = @moonbit-touchstone.parse_s2p(
    "[Version] 2.0\n[Reference] 0 75\n# GHz S RI R 50\n1.0 0 0 1 0 1 0 0 0\n",
  )
  match invalid_reference {
    Ok(_) => fail("expected parse error")
    Err(message) => assert_true(message.contains("Reference"), msg=message)
  }
  let bad_matrix_format = @moonbit-touchstone.parse_s2p(
    "[Version] 2.0\n[Matrix Format] Diagonal\n# GHz S RI R 50\n1.0 0 0 1 0 1 0 0 0\n",
  )
  match bad_matrix_format {
    Ok(_) => fail("expected parse error")
    Err(message) => assert_true(message.contains("Matrix Format"), msg=message)
  }
}

///|
test "1-port load: S to Z and Y" {
  // 100 ohm load: S11 = 1/3 in a 50 ohm system.
  let load = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0  0.3333333333333333 0\n",
    ),
  )
  let z = unwrap_network(load.to_z())
  assert_complex_close(z.param_at(0, 0, 0).unwrap(), c(100.0, 0.0), 1.0e-9)
  let y = unwrap_network(load.to_y())
  assert_complex_close(y.param_at(0, 0, 0).unwrap(), c(0.01, 0.0), 1.0e-12)
}

///|
test "2-port L network: S to Z and Y matrices" {
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(l_network_text()))
  let z = unwrap_network(network.to_z())
  assert_complex_close(z.param_at(0, 0, 0).unwrap(), c(100.0, 0.0), 1.0e-9)
  assert_complex_close(z.param_at(0, 0, 1).unwrap(), c(50.0, 0.0), 1.0e-9)
  assert_complex_close(z.param_at(0, 1, 0).unwrap(), c(50.0, 0.0), 1.0e-9)
  assert_complex_close(z.param_at(0, 1, 1).unwrap(), c(50.0, 0.0), 1.0e-9)
  let y = unwrap_network(network.to_y())
  assert_complex_close(y.param_at(0, 0, 0).unwrap(), c(0.02, 0.0), 1.0e-12)
  assert_complex_close(y.param_at(0, 0, 1).unwrap(), c(-0.02, 0.0), 1.0e-12)
  assert_complex_close(y.param_at(0, 1, 0).unwrap(), c(-0.02, 0.0), 1.0e-12)
  assert_complex_close(y.param_at(0, 1, 1).unwrap(), c(0.04, 0.0), 1.0e-12)
}

///|
test "S to Z to S and S to Y to S round trips" {
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(l_network_text()))
  let via_z = unwrap_network(unwrap_network(network.to_z()).to_s())
  let via_y = unwrap_network(unwrap_network(network.to_y()).to_s())
  for row in 0..<2 {
    for col in 0..<2 {
      let original = network.param_at(0, row, col).unwrap()
      assert_complex_close(
        via_z.param_at(0, row, col).unwrap(),
        original,
        1.0e-9,
      )
      assert_complex_close(
        via_y.param_at(0, row, col).unwrap(),
        original,
        1.0e-9,
      )
    }
  }
}

///|
test "parse Z-parameter file and convert to S" {
  // Z matrix of the L network in Touchstone 1.0 (normalized to R = 50),
  // file order 11 21 12 22: Z = [[100, 50], [50, 50]] -> z = [[2, 1], [1, 1]].
  let network = unwrap_network(
    @moonbit-touchstone.parse_s2p("# GHz Z RI R 50\n1.0  2 0  1 0  1 0  1 0\n"),
  )
  assert_eq(network.kind, @moonbit-touchstone.ParamKind::Z)
  let s = unwrap_network(network.to_s())
  assert_complex_close(s.param_at(0, 0, 0).unwrap(), c(0.2, 0.0), 1.0e-12)
  assert_complex_close(s.param_at(0, 1, 0).unwrap(), c(0.4, 0.0), 1.0e-12)
  assert_complex_close(s.param_at(0, 1, 1).unwrap(), c(-0.2, 0.0), 1.0e-12)
}

///|
test "ABCD conversion and round trip" {
  let network = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  let abcd = match
    @moonbit-touchstone.s_to_abcd(network.matrix_at(0).unwrap(), 50.0) {
    Ok(m) => m
    Err(message) => fail(message)
  }
  // Series 50 ohm element: [[1, 50], [0, 1]].
  assert_complex_close(abcd[0][0], c(1.0, 0.0), 1.0e-12)
  assert_complex_close(abcd[0][1], c(50.0, 0.0), 1.0e-9)
  assert_complex_close(abcd[1][0], c(0.0, 0.0), 1.0e-12)
  assert_complex_close(abcd[1][1], c(1.0, 0.0), 1.0e-12)
  let back = match @moonbit-touchstone.abcd_to_s(abcd, 50.0) {
    Ok(m) => m
    Err(message) => fail(message)
  }
  assert_complex_close(back[0][0], c(1.0 / 3.0, 0.0), 1.0e-12)
  assert_complex_close(back[1][0], c(2.0 / 3.0, 0.0), 1.0e-12)
}

///|
test "cascade: through with through, resistor with resistor" {
  let through = unwrap_network(
    @moonbit-touchstone.parse_s2p(through_text(50.0)),
  )
  let cascaded_through = unwrap_network(through.cascade(through))
  assert_complex_close(
    cascaded_through.param_at(0, 0, 0).unwrap(),
    c(0.0, 0.0),
    1.0e-12,
  )
  assert_complex_close(
    cascaded_through.param_at(0, 1, 0).unwrap(),
    c(1.0, 0.0),
    1.0e-12,
  )
  // Two 50 ohm series resistors make 100 ohm series: S11 = S21 = 0.5.
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  let cascaded = unwrap_network(resistor.cascade(resistor))
  assert_complex_close(
    cascaded.param_at(0, 0, 0).unwrap(),
    c(0.5, 0.0),
    1.0e-12,
  )
  assert_complex_close(
    cascaded.param_at(0, 1, 0).unwrap(),
    c(0.5, 0.0),
    1.0e-12,
  )
}

///|
test "cascade renormalizes mismatched reference impedance" {
  // A through defined at 75 ohm cascaded after a 50 ohm series resistor
  // must give back the resistor's own S parameters at 50 ohm.
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  let through75 = unwrap_network(
    @moonbit-touchstone.parse_s2p(through_text(75.0)),
  )
  let cascaded = unwrap_network(resistor.cascade(through75))
  assert_eq(cascaded.z0, 50.0)
  assert_complex_close(
    cascaded.param_at(0, 1, 0).unwrap(),
    c(2.0 / 3.0, 0.0),
    1.0e-12,
  )
}

///|
test "cascade rejects mismatched frequencies" {
  let a = unwrap_network(@moonbit-touchstone.parse_s2p(through_text(50.0)))
  let b = unwrap_network(
    @moonbit-touchstone.parse_s2p("# GHz S RI R 50\n2.0  0 0  1 0  1 0  0 0\n"),
  )
  match a.cascade(b) {
    Ok(_) => fail("expected cascade error")
    Err(message) => assert_true(message.contains("frequency"), msg=message)
  }
}

///|
test "renormalize reference impedance" {
  // 100 ohm load renormalized from 50 to 100 ohm: S11 becomes 0.
  let load = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0  0.3333333333333333 0\n",
    ),
  )
  let matched = unwrap_network(load.renormalize(100.0))
  assert_eq(matched.z0, 100.0)
  assert_complex_close(matched.param_at(0, 0, 0).unwrap(), c(0.0, 0.0), 1.0e-12)
  // Series 50 ohm resistor renormalized 50 -> 75 ohm: S11 = 0.25,
  // S21 = 0.75 (from the ABCD form [[1, 50], [0, 1]] at z0 = 75).
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  let renorm = unwrap_network(resistor.renormalize(75.0))
  assert_complex_close(renorm.param_at(0, 0, 0).unwrap(), c(0.25, 0.0), 1.0e-12)
  assert_complex_close(renorm.param_at(0, 1, 0).unwrap(), c(0.75, 0.0), 1.0e-12)
  match resistor.renormalize(-50.0) {
    Ok(_) => fail("expected renormalize error")
    Err(_) => ()
  }
}

///|
test "metrics with known values" {
  assert_close(@moonbit-touchstone.return_loss_db(c(0.1, 0.0)), 20.0, 1.0e-12)
  assert_close(
    @moonbit-touchstone.insertion_loss_db(c(0.5, 0.0)),
    6.020599913279624,
    1.0e-12,
  )
  assert_close(
    @moonbit-touchstone.vswr(c(0.1, 0.0)),
    1.2222222222222223,
    1.0e-12,
  )
  assert_true(@moonbit-touchstone.return_loss_db(c(0.0, 0.0)).is_pos_inf())
  assert_true(@moonbit-touchstone.vswr(c(1.0, 0.0)).is_pos_inf())
  assert_close(@moonbit-touchstone.vswr(c(0.0, 0.0)), 1.0, 1.0e-12)
}

///|
test "network metrics at a point" {
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  // |S11| = 1/3 -> RL = 9.5424 dB, VSWR = 2; |S21| = 2/3 -> IL = 3.5218 dB.
  match resistor.return_loss_at(0) {
    Ok(rl) => assert_close(rl, 9.542425094393248, 1.0e-9)
    Err(message) => fail(message)
  }
  match resistor.insertion_loss_at(0) {
    Ok(il) => assert_close(il, 3.5218251811136247, 1.0e-9)
    Err(message) => fail(message)
  }
  match resistor.vswr_at(0) {
    Ok(v) => assert_close(v, 2.0, 1.0e-12)
    Err(message) => fail(message)
  }
  match resistor.return_loss_at(99) {
    Ok(_) => fail("expected out-of-range error")
    Err(_) => ()
  }
}

///|
test "group delay of an ideal 1 ns delay line" {
  // S21 = exp(-j * 2pi * f * 1ns); MA angles are -360 * f_GHz degrees.
  let text =
    #|# GHz S MA R 50
    #|0.9  0 0  1 -324  1 -324  0 0
    #|1.0  0 0  1 -360  1 -360  0 0
    #|1.1  0 0  1 -396  1 -396  0 0
  let line = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  match line.group_delay_at(1) {
    Ok(tau) => assert_close(tau, 1.0e-9, 1.0e-15)
    Err(message) => fail(message)
  }
  match line.group_delays() {
    Ok(delays) => {
      assert_eq(delays.length(), 3)
      for tau in delays {
        assert_close(tau, 1.0e-9, 1.0e-15)
      }
    }
    Err(message) => fail(message)
  }
}

///|
test "singular conversion returns error instead of panicking" {
  // The Z matrix of an ideal through does not exist.
  let through = unwrap_network(
    @moonbit-touchstone.parse_s2p(through_text(50.0)),
  )
  match through.to_z() {
    Ok(_) => fail("expected singular conversion error")
    Err(message) => assert_true(message.contains("singular"), msg=message)
  }
}

///|
test "CSV and JSON export" {
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  let csv = resistor.to_csv()
  assert_true(
    csv.has_prefix(
      "freq_hz,s11_re,s11_im,s12_re,s12_im,s21_re,s21_im,s22_re,s22_im\n",
    ),
  )
  assert_true(csv.contains("1000000000,0.3333333333333333,0"))
  let json = resistor.to_json()
  assert_true(json.contains("\"ports\":2"))
  assert_true(json.contains("\"kind\":\"S\""))
  assert_true(json.contains("\"freq_hz\":1000000000"))
}

///|
test "summary report" {
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  let report = resistor.summary()
  assert_true(report.contains("2-port S parameters"))
  assert_true(report.contains("1 GHz"))
  assert_true(report.contains("9.54"))
  assert_true(report.contains("3.52"))
}

///|
test "number formatting helpers" {
  assert_eq(@moonbit-touchstone.format_freq(2.45e9), "2.45 GHz")
  assert_eq(@moonbit-touchstone.format_freq(500.0e6), "500 MHz")
  assert_eq(@moonbit-touchstone.format_freq(100.0e3), "100 kHz")
  assert_eq(@moonbit-touchstone.format_freq(50.0), "50 Hz")
  assert_eq(@moonbit-touchstone.format_fixed(1.5, 2), "1.50")
  assert_eq(@moonbit-touchstone.format_fixed(-0.125, 2), "-0.13")
  assert_eq(@moonbit-touchstone.format_fixed(2.0, 3), "2.000")
}

///|
test "touchstone write: RI round trip preserves values" {
  let network = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n" +
      "0.5  0.1 0.01  0.9 -0.02  0.8 0.03  0.2 -0.04\n" +
      "1.0  0.3333333333333333 0  0.6666666666666666 0  0.6666666666666666 0  0.3333333333333333 0\n",
    ),
  )
  let text = network.to_touchstone()
  assert_true(text.has_prefix("# GHz S RI R 50\n"))
  let reparsed = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  assert_eq(reparsed.point_count(), 2)
  assert_eq(reparsed.z0, 50.0)
  for i in 0..<2 {
    assert_close(reparsed.freqs[i], network.freqs[i], 1.0e-3)
    for row in 0..<2 {
      for col in 0..<2 {
        assert_complex_close(
          reparsed.param_at(i, row, col).unwrap(),
          network.param_at(i, row, col).unwrap(),
          1.0e-12,
        )
      }
    }
  }
}

///|
test "touchstone write: MA and DB formats and MHz unit round trip" {
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(l_network_text()))
  for
    format in [
      @moonbit-touchstone.DataFormat::MA,
      @moonbit-touchstone.DataFormat::DB,
    ] {
    let text = network.to_touchstone(
      format~,
      unit=@moonbit-touchstone.FreqUnit::MHz,
    )
    assert_true(text.contains("MHz S"))
    // 1 GHz written in MHz is 1000.
    assert_true(text.contains("\n1000 "))
    let reparsed = unwrap_network(@moonbit-touchstone.parse_s2p(text))
    assert_close(reparsed.freqs[0], 1.0e9, 1.0)
    // L network S = [[0.2, 0.4], [0.4, -0.2]] survives MA/DB encoding.
    assert_complex_close(
      reparsed.param_at(0, 0, 0).unwrap(),
      c(0.2, 0.0),
      1.0e-12,
    )
    assert_complex_close(
      reparsed.param_at(0, 1, 1).unwrap(),
      c(-0.2, 0.0),
      1.0e-12,
    )
  }
}

///|
test "touchstone write: 1-port load and kind preserved" {
  // 100 ohm load: S11 = 1/3 in a 50 ohm system.
  let network = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0  0.3333333333333333 0\n",
    ),
  )
  let text = network.to_touchstone(unit=@moonbit-touchstone.FreqUnit::Hz)
  assert_true(text.has_prefix("# Hz S RI R 50\n1000000000 "))
  let reparsed = unwrap_network(@moonbit-touchstone.parse_s1p(text))
  assert_complex_close(
    reparsed.param_at(0, 0, 0).unwrap(),
    c(1.0 / 3.0, 0.0),
    1.0e-12,
  )
  // A Z-parameter network writes its kind into the option line.
  let z_network = unwrap_network(network.to_z())
  assert_true(z_network.to_touchstone().contains(" Z RI "))
}

///|
test "interpolation: midpoint of two known points" {
  // S11 goes 0 -> 0.2+0.4i and S21 goes 1 -> 0.5 between 1 and 2 GHz,
  // so at 1.5 GHz linear interpolation gives exactly the averages.
  let network = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n" +
      "1.0  0 0  1 0  1 0  0 0\n" +
      "2.0  0.2 0.4  0.5 0  0.5 0  0.2 -0.4\n",
    ),
  )
  let mid = match network.interpolate_at(1.5e9) {
    Ok(matrix) => matrix
    Err(message) => fail(message)
  }
  assert_complex_close(mid[0][0], c(0.1, 0.2), 1.0e-12)
  assert_complex_close(mid[1][0], c(0.75, 0.0), 1.0e-12)
  assert_complex_close(mid[1][1], c(0.1, -0.2), 1.0e-12)
  // Quarter point: t = 0.25.
  match network.param_interpolated_at(1.25e9, 0, 0) {
    Ok(s11) => assert_complex_close(s11, c(0.05, 0.1), 1.0e-12)
    Err(message) => fail(message)
  }
  // Exact endpoints return the stored matrices unchanged.
  match network.param_interpolated_at(1.0e9, 1, 0) {
    Ok(s21) => assert_complex_close(s21, c(1.0, 0.0), 1.0e-12)
    Err(message) => fail(message)
  }
  match network.param_interpolated_at(2.0e9, 1, 0) {
    Ok(s21) => assert_complex_close(s21, c(0.5, 0.0), 1.0e-12)
    Err(message) => fail(message)
  }
}

///|
test "interpolation: resample onto a new sweep" {
  let network = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0  0 0\n2.0  0.2 0.4\n3.0  0.4 0.8\n",
    ),
  )
  let resampled = unwrap_network(network.resample([1.5e9, 2.0e9, 2.5e9]))
  assert_eq(resampled.point_count(), 3)
  assert_eq(resampled.ports, 1)
  assert_eq(resampled.z0, 50.0)
  assert_complex_close(
    resampled.param_at(0, 0, 0).unwrap(),
    c(0.1, 0.2),
    1.0e-12,
  )
  assert_complex_close(
    resampled.param_at(2, 0, 0).unwrap(),
    c(0.3, 0.6),
    1.0e-12,
  )
}

///|
test "interpolation: out of range and bad sweeps are errors" {
  let network = unwrap_network(
    @moonbit-touchstone.parse_s1p("# GHz S RI R 50\n1.0  0 0\n2.0  0.2 0.4\n"),
  )
  assert_true(network.interpolate_at(0.5e9) is Err(_))
  assert_true(network.interpolate_at(2.5e9) is Err(_))
  assert_true(network.resample([1.5e9, 3.0e9]) is Err(_))
  assert_true(network.param_interpolated_at(1.5e9, 0, 1) is Err(_))
  // Single point: exact hit works, anything else is out of range.
  let single = unwrap_network(
    @moonbit-touchstone.parse_s1p("# GHz S RI R 50\n1.0  0.1 0.2\n"),
  )
  match single.param_interpolated_at(1.0e9, 0, 0) {
    Ok(s11) => assert_complex_close(s11, c(0.1, 0.2), 1.0e-12)
    Err(message) => fail(message)
  }
  assert_true(single.interpolate_at(1.1e9) is Err(_))
  // Non-increasing sweep is rejected instead of dividing by zero.
  let backwards = unwrap_network(
    @moonbit-touchstone.parse_s1p("# GHz S RI R 50\n2.0  0 0\n1.0  0.2 0.4\n"),
  )
  assert_true(backwards.interpolate_at(1.5e9) is Err(_))
}

///|
test "impedance: known loads in a 50 ohm system" {
  // 100 ohm load: gamma = (100-50)/(100+50) = 1/3.
  match @moonbit-touchstone.reflection_coefficient(c(100.0, 0.0), 50.0) {
    Ok(gamma) => assert_complex_close(gamma, c(1.0 / 3.0, 0.0), 1.0e-12)
    Err(message) => fail(message)
  }
  // Inverse: gamma = 1/3 -> Zin = 50 * (4/3)/(2/3) = 100 ohm.
  match @moonbit-touchstone.input_impedance(c(1.0 / 3.0, 0.0), 50.0) {
    Ok(zin) => assert_complex_close(zin, c(100.0, 0.0), 1.0e-9)
    Err(message) => fail(message)
  }
  // Matched, short, and a reactive load Zin = 50 + 50i (gamma = 0.2+0.4i).
  match @moonbit-touchstone.input_impedance(c(0.0, 0.0), 50.0) {
    Ok(zin) => assert_complex_close(zin, c(50.0, 0.0), 1.0e-12)
    Err(message) => fail(message)
  }
  match @moonbit-touchstone.input_impedance(c(-1.0, 0.0), 50.0) {
    Ok(zin) => assert_complex_close(zin, c(0.0, 0.0), 1.0e-12)
    Err(message) => fail(message)
  }
  match @moonbit-touchstone.reflection_coefficient(c(50.0, 50.0), 50.0) {
    Ok(gamma) => assert_complex_close(gamma, c(0.2, 0.4), 1.0e-12)
    Err(message) => fail(message)
  }
  // Open circuit is an error, not infinity.
  assert_true(@moonbit-touchstone.input_impedance(c(1.0, 0.0), 50.0) is Err(_))
  // Normalized impedance of the 100 ohm load is exactly 2.
  assert_complex_close(
    @moonbit-touchstone.normalized_impedance(c(100.0, 0.0), 50.0),
    c(2.0, 0.0),
    1.0e-12,
  )
}

///|
test "impedance: network input impedance and Smith chart CSV" {
  // 100 ohm load sweep: S11 = 1/3 at every point.
  let load = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n0.5  0.3333333333333333 0\n1.0  0.3333333333333333 0\n",
    ),
  )
  match load.input_impedance_at(1) {
    Ok(zin) => assert_complex_close(zin, c(100.0, 0.0), 1.0e-9)
    Err(message) => fail(message)
  }
  assert_true(load.input_impedance_at(5) is Err(_))
  assert_true(load.input_impedance_at(0, port=1) is Err(_))
  // Series resistor 2-port: looking into port 1 with port 2 terminated
  // in 50 ohm gives 50 (series) + 50 (load) = 100 ohm.
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  match resistor.input_impedance_at(0) {
    Ok(zin) => assert_complex_close(zin, c(100.0, 0.0), 1.0e-9)
    Err(message) => fail(message)
  }
  match load.smith_chart_csv() {
    Ok(csv) => {
      assert_true(
        csv.has_prefix(
          "freq_hz,gamma_re,gamma_im,zin_re,zin_im,znorm_re,znorm_im\n",
        ),
      )
      // 1 GHz row: gamma = 1/3, Zin = 100, normalized = 2.
      assert_true(csv.contains("1000000000,0.3333333333333333,0,"))
      // Zin column is 100 ohm up to the truncated fixture digits.
      assert_true(csv.contains(",99.9999999999999"))
    }
    Err(message) => fail(message)
  }
}

///|
test "de-embed: removing a fixture recovers the device under test" {
  let fixture = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  let dut = unwrap_network(@moonbit-touchstone.parse_s2p(l_network_text()))
  // Measured = fixture before DUT; deembed_left recovers the L network
  // S = [[0.2, 0.4], [0.4, -0.2]].
  let measured_left = unwrap_network(fixture.cascade(dut))
  let recovered_left = unwrap_network(measured_left.deembed_left(fixture))
  assert_complex_close(
    recovered_left.param_at(0, 0, 0).unwrap(),
    c(0.2, 0.0),
    1.0e-9,
  )
  assert_complex_close(
    recovered_left.param_at(0, 1, 0).unwrap(),
    c(0.4, 0.0),
    1.0e-9,
  )
  assert_complex_close(
    recovered_left.param_at(0, 1, 1).unwrap(),
    c(-0.2, 0.0),
    1.0e-9,
  )
  // Measured = DUT before fixture; deembed_right recovers it too.
  let measured_right = unwrap_network(dut.cascade(fixture))
  let recovered_right = unwrap_network(measured_right.deembed_right(fixture))
  assert_complex_close(
    recovered_right.param_at(0, 0, 0).unwrap(),
    c(0.2, 0.0),
    1.0e-9,
  )
  assert_complex_close(
    recovered_right.param_at(0, 1, 0).unwrap(),
    c(0.4, 0.0),
    1.0e-9,
  )
  // De-embedding an ideal through changes nothing.
  let through = unwrap_network(
    @moonbit-touchstone.parse_s2p(through_text(50.0)),
  )
  let unchanged = unwrap_network(dut.deembed_left(through))
  assert_complex_close(
    unchanged.param_at(0, 1, 0).unwrap(),
    c(0.4, 0.0),
    1.0e-9,
  )
}

///|
test "de-embed: mismatched datasets are errors" {
  let dut = unwrap_network(@moonbit-touchstone.parse_s2p(l_network_text()))
  let other_freq = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n2.0  0.3333333333333333 0  0.6666666666666666 0  0.6666666666666666 0  0.3333333333333333 0\n",
    ),
  )
  assert_true(dut.deembed_left(other_freq) is Err(_))
  let load = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0  0.3333333333333333 0\n",
    ),
  )
  assert_true(dut.deembed_left(load) is Err(_))
  assert_true(load.deembed_right(dut) is Err(_))
}

///|
test "stability: L network known K, Delta and mu" {
  // L network S = [[0.2, 0.4], [0.4, -0.2]]:
  // Delta = 0.2*(-0.2) - 0.4*0.4 = -0.20
  // K = (1 - 0.04 - 0.04 + 0.04) / (2 * 0.16) = 0.96 / 0.32 = 3
  // mu = (1 - 0.04) / (|-0.2 - (-0.2 * 0.2)| + 0.16) = 0.96 / 0.32 = 3
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(l_network_text()))
  match network.stability_at(0) {
    Ok(figures) => {
      assert_close(figures.k, 3.0, 1.0e-12)
      assert_close(figures.delta_abs, 0.2, 1.0e-12)
      assert_close(figures.mu, 3.0, 1.0e-12)
      assert_true(figures.unconditionally_stable)
    }
    Err(message) => fail(message)
  }
  match
    @moonbit-touchstone.s_delta([
      [c(0.2, 0.0), c(0.4, 0.0)],
      [c(0.4, 0.0), c(-0.2, 0.0)],
    ]) {
    Ok(delta) => assert_complex_close(delta, c(-0.2, 0.0), 1.0e-12)
    Err(message) => fail(message)
  }
}

///|
test "stability: amplifier-like and unstable devices" {
  // Gain device S11 = S22 = 0.5, S21 = 2, S12 = 0.1:
  // Delta = 0.25 - 0.2 = 0.05
  // K = (1 - 0.25 - 0.25 + 0.0025) / (2 * 0.2) = 1.25625 -> stable.
  let amplifier = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n1.0  0.5 0  2 0  0.1 0  0.5 0\n",
    ),
  )
  match amplifier.stability_at(0) {
    Ok(figures) => {
      assert_close(figures.k, 1.25625, 1.0e-12)
      assert_close(figures.delta_abs, 0.05, 1.0e-12)
      assert_true(figures.unconditionally_stable)
    }
    Err(message) => fail(message)
  }
  // |S11| > 1 (negative resistance): K < 1, not unconditionally stable.
  let unstable = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n1.0  1.2 0  2 0  0.1 0  0.5 0\n",
    ),
  )
  match unstable.stability_at(0) {
    Ok(figures) => {
      assert_true(figures.k < 1.0)
      assert_true(!figures.unconditionally_stable)
    }
    Err(message) => fail(message)
  }
  // Unilateral device (S12 = 0) with matched ports: K is infinite.
  let unilateral = unwrap_network(
    @moonbit-touchstone.parse_s2p("# GHz S RI R 50\n1.0  0 0  2 0  0 0  0 0\n"),
  )
  match unilateral.stability_at(0) {
    Ok(figures) => {
      assert_true(figures.k.is_pos_inf())
      assert_true(figures.unconditionally_stable)
    }
    Err(message) => fail(message)
  }
  // 1-port networks and bad indices are errors.
  let load = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0  0.3333333333333333 0\n",
    ),
  )
  assert_true(load.stability_at(0) is Err(_))
  assert_true(amplifier.stability_at(9) is Err(_))
}

///|
test "noise data count mismatch and incomplete rows are errors" {
  let mismatch = "[Version] 2.0\n# GHz S RI R 50\n[Number of Ports] 2\n[Number of Noise Frequencies] 2\n[Network Data]\n1.0 0 0 1 0 0 0 0 0\n[Noise Data]\n1.0 1.5 0.3 45 0.4\n[End]\n"
  assert_true(@moonbit-touchstone.parse_s2p(mismatch) is Err(_))
  let incomplete = "[Version] 2.0\n# GHz S RI R 50\n[Number of Ports] 2\n[Network Data]\n1.0 0 0 1 0 0 0 0 0\n[Noise Data]\n1.0 1.5 0.3\n[End]\n"
  assert_true(@moonbit-touchstone.parse_s2p(incomplete) is Err(_))
  // Files without a noise section simply have an empty noise array.
  let plain = unwrap_network(
    @moonbit-touchstone.parse_s2p("# GHz S RI R 50\n1.0 0 0 1 0 0 0 0 0\n"),
  )
  assert_eq(plain.noise.length(), 0)
}

///|
test "degenerate networks error instead of panicking" {
  // Fully isolated 2-port (S11 = S22 = 1, S21 = S12 = 0):
  // cascading with itself has singular internal reflection (1 - S22*S11 = 0)
  // and de-embedding is non-invertible, while renormalization succeeds cleanly.
  let isolated = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n1.0  1 0  0 0  0 0  1 0\n2.0  1 0  0 0  0 0  1 0\n",
    ),
  )
  assert_true(isolated.cascade(isolated) is Err(_))
  let isolated_75 = unwrap_network(isolated.renormalize(75.0))
  assert_complex_close(
    isolated_75.param_at(0, 0, 0).unwrap(),
    c(1.0, 0.0),
    1.0e-12,
  )
  assert_true(isolated.deembed_left(isolated) is Err(_))
  // Ideal open 1-port renormalizes cleanly to S11 = 1 via the general formula.
  let open = unwrap_network(
    @moonbit-touchstone.parse_s1p("# GHz S RI R 50\n1.0  1 0\n"),
  )
  let open_75 = unwrap_network(open.renormalize(75.0))
  assert_complex_close(open_75.param_at(0, 0, 0).unwrap(), c(1.0, 0.0), 1.0e-12)
  // Resample targets must be strictly increasing.
  assert_true(isolated.resample([1.5e9, 1.2e9]) is Err(_))
  assert_true(isolated.resample([1.0e9, 1.0e9]) is Err(_))
  assert_true(isolated.resample([1.2e9, 1.5e9]) is Ok(_))
}

///|
test "H and G mixed parameters match analytic values" {
  // 50 ohm series resistor: H = [[50, 1], [-1, 0]],
  // G = H^-1 = [[0, -1], [1, 50]] in physical units.
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  let s = resistor.matrix_at(0).unwrap()
  let h = match @moonbit-touchstone.s_to_h(s, 50.0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_complex_close(h[0][0], c(50.0, 0.0), 1.0e-9)
  assert_complex_close(h[0][1], c(1.0, 0.0), 1.0e-9)
  assert_complex_close(h[1][0], c(-1.0, 0.0), 1.0e-9)
  assert_complex_close(h[1][1], c(0.0, 0.0), 1.0e-9)
  let g = match @moonbit-touchstone.s_to_g(s, 50.0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_complex_close(g[0][0], c(0.0, 0.0), 1.0e-9)
  assert_complex_close(g[0][1], c(-1.0, 0.0), 1.0e-9)
  assert_complex_close(g[1][0], c(1.0, 0.0), 1.0e-9)
  assert_complex_close(g[1][1], c(50.0, 0.0), 1.0e-9)
  // L network: H = [[50, 1], [-1, 0.02]],
  // G = [[0.01, -0.5], [0.5, 25]].
  let l_network = unwrap_network(
    @moonbit-touchstone.parse_s2p(l_network_text()),
  )
  match l_network.to_h() {
    Ok(h_network) => {
      assert_eq(h_network.kind, @moonbit-touchstone.ParamKind::H)
      assert_complex_close(
        h_network.param_at(0, 0, 0).unwrap(),
        c(50.0, 0.0),
        1.0e-9,
      )
      assert_complex_close(
        h_network.param_at(0, 0, 1).unwrap(),
        c(1.0, 0.0),
        1.0e-9,
      )
      assert_complex_close(
        h_network.param_at(0, 1, 0).unwrap(),
        c(-1.0, 0.0),
        1.0e-9,
      )
      assert_complex_close(
        h_network.param_at(0, 1, 1).unwrap(),
        c(0.02, 0.0),
        1.0e-9,
      )
    }
    Err(message) => fail(message)
  }
  match l_network.to_g() {
    Ok(g_network) => {
      assert_eq(g_network.kind, @moonbit-touchstone.ParamKind::G)
      assert_complex_close(
        g_network.param_at(0, 0, 0).unwrap(),
        c(0.01, 0.0),
        1.0e-9,
      )
      assert_complex_close(
        g_network.param_at(0, 0, 1).unwrap(),
        c(-0.5, 0.0),
        1.0e-9,
      )
      assert_complex_close(
        g_network.param_at(0, 1, 0).unwrap(),
        c(0.5, 0.0),
        1.0e-9,
      )
      assert_complex_close(
        g_network.param_at(0, 1, 1).unwrap(),
        c(25.0, 0.0),
        1.0e-9,
      )
    }
    Err(message) => fail(message)
  }
  // H <-> G is a plain matrix inverse in physical units.
  match
    @moonbit-touchstone.convert_matrix(
      h,
      @moonbit-touchstone.ParamKind::H,
      @moonbit-touchstone.ParamKind::G,
      50.0,
    ) {
    Ok(via_h) =>
      for row in 0..<2 {
        for col in 0..<2 {
          assert_complex_close(via_h[row][col], g[row][col], 1.0e-9)
        }
      }
    Err(message) => fail(message)
  }
}

///|
test "H and G conversions round trip complex S and reject singular cases" {
  let s = [[c(0.1, 0.2), c(0.3, -0.4)], [c(0.5, 0.1), c(-0.2, 0.05)]]
  let h = match @moonbit-touchstone.s_to_h(s, 50.0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  match @moonbit-touchstone.h_to_s(h, 50.0) {
    Ok(back) =>
      for row in 0..<2 {
        for col in 0..<2 {
          assert_complex_close(back[row][col], s[row][col], 1.0e-9)
        }
      }
    Err(message) => fail(message)
  }
  let g = match @moonbit-touchstone.s_to_g(s, 50.0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  match @moonbit-touchstone.g_to_s(g, 50.0) {
    Ok(back) =>
      for row in 0..<2 {
        for col in 0..<2 {
          assert_complex_close(back[row][col], s[row][col], 1.0e-9)
        }
      }
    Err(message) => fail(message)
  }
  // Round trip through H -> G -> S as well.
  match
    @moonbit-touchstone.convert_matrix(
      g,
      @moonbit-touchstone.ParamKind::G,
      @moonbit-touchstone.ParamKind::H,
      50.0,
    ) {
    Ok(h2) =>
      match @moonbit-touchstone.h_to_s(h2, 50.0) {
        Ok(back) =>
          for row in 0..<2 {
            for col in 0..<2 {
              assert_complex_close(back[row][col], s[row][col], 1.0e-9)
            }
          }
        Err(message) => fail(message)
      }
    Err(message) => fail(message)
  }
  // Ideal open (S = I) has no finite H parameters: denominator is zero.
  let open = [[c(1.0, 0.0), c(0.0, 0.0)], [c(0.0, 0.0), c(1.0, 0.0)]]
  assert_true(@moonbit-touchstone.s_to_h(open, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.s_to_g(open, 50.0) is Err(_))
  // Non-2x2 inputs are rejected instead of panicking.
  let bad = [[c(1.0, 0.0)], [c(0.0, 0.0)]]
  assert_true(@moonbit-touchstone.s_to_h(bad, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.g_to_s(bad, 50.0) is Err(_))
}

///|
test "Touchstone H option line parses, converts and writes back" {
  // Series 50 ohm resistor in Touchstone 1.0 H parameters (normalized to R = 50),
  // file order 11 21 12 22: H11/50 = 1, H21 = -1, H12 = 1, H22*50 = 0.
  let text =
    #|# GHz H RI R 50
    #|1.0  1 0  -1 0  1 0  0 0
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  assert_eq(network.kind, @moonbit-touchstone.ParamKind::H)
  assert_complex_close(
    network.param_at(0, 0, 0).unwrap(),
    c(50.0, 0.0),
    1.0e-12,
  )
  assert_complex_close(
    network.param_at(0, 1, 0).unwrap(),
    c(-1.0, 0.0),
    1.0e-12,
  )
  let s_network = unwrap_network(network.to_s())
  assert_complex_close(
    s_network.param_at(0, 0, 0).unwrap(),
    c(1.0 / 3.0, 0.0),
    1.0e-9,
  )
  assert_complex_close(
    s_network.param_at(0, 1, 0).unwrap(),
    c(2.0 / 3.0, 0.0),
    1.0e-9,
  )
  assert_true(network.to_touchstone().contains(" H RI "))
  // H/G are 2-port-only parameters.
  let bad_1port = @moonbit-touchstone.parse_s1p("# GHz H RI R 50\n1.0 50 0\n")
  assert_true(bad_1port is Err(_))
  let g_network = unwrap_network(network.to_g())
  let reparsed = unwrap_network(
    @moonbit-touchstone.parse_s2p(g_network.to_touchstone()),
  )
  assert_eq(reparsed.kind, @moonbit-touchstone.ParamKind::G)
  match reparsed.to_s() {
    Ok(back) =>
      assert_complex_close(
        back.param_at(0, 1, 0).unwrap(),
        c(2.0 / 3.0, 0.0),
        1.0e-9,
      )
    Err(message) => fail(message)
  }
}

///|
test "port reduction keeps the selected port with the other matched" {
  // L network S = [[0.2, 0.4], [0.4, -0.2]].
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(l_network_text()))
  match network.reduce_to_one_port() {
    Ok(reduced) => {
      assert_eq(reduced.ports, 1)
      assert_eq(reduced.kind, @moonbit-touchstone.ParamKind::S)
      assert_eq(reduced.z0, 50.0)
      assert_eq(reduced.point_count(), 1)
      assert_complex_close(
        reduced.param_at(0, 0, 0).unwrap(),
        c(0.2, 0.0),
        1.0e-12,
      )
    }
    Err(message) => fail(message)
  }
  match network.reduce_to_one_port(port=1) {
    Ok(reduced) =>
      assert_complex_close(
        reduced.param_at(0, 0, 0).unwrap(),
        c(-0.2, 0.0),
        1.0e-12,
      )
    Err(message) => fail(message)
  }
  // Reducing from Z parameters: Z = [[100, 50], [50, 50]] at z0 = 50.
  // With port 2 terminated in 50 ohm, Zin = 100 - 50*50/(50+50) = 75 ohm,
  // so the reduced S11 = (75 - 50)/(75 + 50) = 0.2.
  let z_network = unwrap_network(network.to_z())
  match z_network.reduce_to_one_port() {
    Ok(reduced) =>
      assert_complex_close(
        reduced.param_at(0, 0, 0).unwrap(),
        c(0.2, 0.0),
        1.0e-12,
      )
    Err(message) => fail(message)
  }
  // Same check through H parameters.
  let h_network = unwrap_network(network.to_h())
  match h_network.reduce_to_one_port(port=1) {
    Ok(reduced) =>
      assert_complex_close(
        reduced.param_at(0, 0, 0).unwrap(),
        c(-0.2, 0.0),
        1.0e-12,
      )
    Err(message) => fail(message)
  }
  // Only 2-port networks can be reduced, and port must be 0 or 1.
  let load = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0  0.3333333333333333 0\n",
    ),
  )
  assert_true(load.reduce_to_one_port() is Err(_))
  assert_true(network.reduce_to_one_port(port=2) is Err(_))
  assert_true(network.reduce_to_one_port(port=-1) is Err(_))
}

///|
test "in-band RL/IL check reports pass and worst points" {
  // |S11| = 0.1, 0.2, 0.5 -> RL = 20, 13.9794, 6.0206 dB.
  // |S21| = 0.9, 0.5, 0.25 -> IL = 0.9151, 6.0206, 12.0412 dB.
  let text =
    #|# GHz S RI R 50
    #|1.0  0.1 0  0.9 0  0.9 0  0.1 0
    #|2.0  0.2 0  0.5 0  0.5 0  0.2 0
    #|3.0  0.5 0  0.25 0  0.25 0  0.5 0
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  match
    network.check_band(
      1.0e9,
      2.0e9,
      min_return_loss_db=10.0,
      max_insertion_loss_db=8.0,
    ) {
    Ok(check) => {
      assert_true(check.passed)
      assert_eq(check.points_checked, 2)
      match check.return_loss {
        Some(metric) => {
          assert_true(metric.passed)
          assert_close(metric.worst_value_db, 13.979400086720377, 1.0e-12)
          assert_eq(metric.worst_freq_hz, 2.0e9)
        }
        None => fail("missing return loss result")
      }
      match check.insertion_loss {
        Some(metric) => {
          assert_true(metric.passed)
          assert_close(metric.worst_value_db, 6.020599913279624, 1.0e-12)
          assert_eq(metric.worst_freq_hz, 2.0e9)
        }
        None => fail("missing insertion loss result")
      }
    }
    Err(message) => fail(message)
  }
  // Tight RL threshold fails, IL still passes, worst point unchanged.
  match
    network.check_band(
      1.0e9,
      2.0e9,
      min_return_loss_db=15.0,
      max_insertion_loss_db=8.0,
    ) {
    Ok(check) => {
      assert_true(!check.passed)
      match check.return_loss {
        Some(metric) => assert_true(!metric.passed)
        None => fail("missing return loss result")
      }
      match check.insertion_loss {
        Some(metric) => assert_true(metric.passed)
        None => fail("missing insertion loss result")
      }
    }
    Err(message) => fail(message)
  }
  // Tight IL threshold fails; band includes 2 and 3 GHz, worst IL and RL
  // are now both at 3 GHz.
  match
    network.check_band(
      2.0e9,
      3.0e9,
      min_return_loss_db=5.0,
      max_insertion_loss_db=10.0,
    ) {
    Ok(check) => {
      assert_true(!check.passed)
      match check.return_loss {
        Some(metric) => {
          assert_true(metric.passed)
          assert_close(metric.worst_value_db, 6.020599913279624, 1.0e-12)
          assert_eq(metric.worst_freq_hz, 3.0e9)
        }
        None => fail("missing return loss result")
      }
      match check.insertion_loss {
        Some(metric) => {
          assert_true(!metric.passed)
          assert_close(metric.worst_value_db, 12.041199826559248, 1.0e-12)
          assert_eq(metric.worst_freq_hz, 3.0e9)
        }
        None => fail("missing insertion loss result")
      }
    }
    Err(message) => fail(message)
  }
  // Works through H parameters as well (converted to S internally).
  let h_network = unwrap_network(network.to_h())
  match
    h_network.check_band(
      1.0e9,
      2.0e9,
      min_return_loss_db=10.0,
      max_insertion_loss_db=8.0,
    ) {
    Ok(check) => assert_true(check.passed)
    Err(message) => fail(message)
  }
}

///|
test "in-band check handles 1-port RL only and rejects bad inputs" {
  // 1-port load with |S11| = 0.1, 0.2, 0.5 at 1, 2, 3 GHz.
  let load = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0 0.1 0\n2.0 0.2 0\n3.0 0.5 0\n",
    ),
  )
  match load.check_band(1.0e9, 2.0e9, min_return_loss_db=15.0) {
    Ok(check) => {
      assert_true(!check.passed)
      assert_eq(check.points_checked, 2)
      assert_true(check.insertion_loss is None)
      match check.return_loss {
        Some(metric) => {
          assert_true(!metric.passed)
          assert_close(metric.worst_value_db, 13.979400086720377, 1.0e-12)
          assert_eq(metric.worst_freq_hz, 2.0e9)
        }
        None => fail("missing return loss result")
      }
    }
    Err(message) => fail(message)
  }
  // Bad band, empty band, missing thresholds, non-finite threshold and
  // insertion loss on a 1-port are all explicit errors.
  assert_true(load.check_band(2.0e9, 1.0e9, min_return_loss_db=10.0) is Err(_))
  assert_true(load.check_band(4.0e9, 5.0e9, min_return_loss_db=10.0) is Err(_))
  assert_true(load.check_band(1.0e9, 2.0e9) is Err(_))
  // A finite but extreme threshold is valid; NaN/infinity is not.
  match load.check_band(1.0e9, 2.0e9, min_return_loss_db=-1.0e300) {
    Ok(check) => assert_true(check.passed)
    Err(message) => fail(message)
  }
  let nan = 0.0 / 0.0
  assert_true(load.check_band(1.0e9, 2.0e9, min_return_loss_db=nan) is Err(_))
  let infinity = 1.0 / 0.0
  assert_true(
    load.check_band(1.0e9, 2.0e9, min_return_loss_db=infinity) is Err(_),
  )
  assert_true(
    load.check_band(2.0e9, 1.0e9, max_insertion_loss_db=3.0) is Err(_),
  )
  assert_true(
    load.check_band(1.0e9, 2.0e9, max_insertion_loss_db=3.0) is Err(_),
  )
}

///|
fn assert_block_close(
  actual : Array[Array[@moonbit-touchstone.Complex]],
  expected : Array[Array[@moonbit-touchstone.Complex]],
  tolerance : Double,
) -> Unit raise {
  for row in 0..<2 {
    for col in 0..<2 {
      assert_complex_close(actual[row][col], expected[row][col], tolerance)
    }
  }
}

///|
test "mixed-mode S: matched differential pairs have pure Sdd and Scc" {
  let z = c(0.0, 0.0)
  let o = c(1.0, 0.0)
  // Two independent through connections: ports 1-3 and ports 2-4.
  let s = [[z, z, o, z], [z, z, z, o], [o, z, z, z], [z, o, z, z]]
  let mixed = match @moonbit-touchstone.s_to_mixed_mode(s) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let through_2x2 = [[z, o], [o, z]]
  let zero_2x2 = [[z, z], [z, z]]
  assert_block_close(mixed.sdd, through_2x2, 1.0e-12)
  assert_block_close(mixed.scc, through_2x2, 1.0e-12)
  assert_block_close(mixed.sdc, zero_2x2, 1.0e-12)
  assert_block_close(mixed.scd, zero_2x2, 1.0e-12)
  // Round trip back to the original single-ended 4x4 matrix.
  let back = match @moonbit-touchstone.mixed_mode_to_s(mixed) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  for row in 0..<4 {
    for col in 0..<4 {
      assert_complex_close(back[row][col], s[row][col], 1.0e-12)
    }
  }
}

///|
test "mixed-mode S: asymmetric coupling splits into Sdd/Sdc/Scd/Scc" {
  let z = c(0.0, 0.0)
  let o = c(1.0, 0.0)
  // Only S31 = 1 (port 3 output from port 1 input).
  // The orthonormal transform puts 0.5 in Sdd21, Sdc21, Scd21 and Scc21.
  let s = [[z, z, z, z], [z, z, z, z], [o, z, z, z], [z, z, z, z]]
  let mixed = match @moonbit-touchstone.s_to_mixed_mode(s) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let half = c(0.5, 0.0)
  let expected = [[z, z], [half, z]]
  assert_block_close(mixed.sdd, expected, 1.0e-12)
  assert_block_close(mixed.sdc, expected, 1.0e-12)
  assert_block_close(mixed.scd, expected, 1.0e-12)
  assert_block_close(mixed.scc, expected, 1.0e-12)
  // 4x4 mixed-mode matrix layout [D1, D2, C1, C2].
  let mm = match mixed.to_matrix() {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_complex_close(mm[1][0], half, 1.0e-12)
  assert_complex_close(mm[1][2], half, 1.0e-12)
  assert_complex_close(mm[3][0], half, 1.0e-12)
  assert_complex_close(mm[3][2], half, 1.0e-12)
  // Errors for invalid shapes and malformed blocks.
  assert_true(@moonbit-touchstone.s_to_mixed_mode([[z, z], [z, z]]) is Err(_))
  let ragged = [[z, z, z, z], [z, z, z, z], [z, z, z, z], [z, z, z]]
  assert_true(@moonbit-touchstone.s_to_mixed_mode(ragged) is Err(_))
  let bad_mixed : @moonbit-touchstone.MixedModeS = {
    sdd: [[z, z], [z, z]],
    sdc: [[z, z], [z, z]],
    scd: [[z, z], [z, z]],
    scc: [[z]],
  }
  assert_true(@moonbit-touchstone.mixed_mode_to_s(bad_mixed) is Err(_))
  // Network convenience method on a 4-port S network.
  let network : @moonbit-touchstone.Network = {
    ports: 4,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs: [1.0e9],
    matrices: [s],
    noise: [],
    reference_impedances: [50.0, 50.0, 50.0, 50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V1_0,
    information: [],
    mixed_mode_order: [],
  }
  match network.mixed_mode_at(0) {
    Ok(via_network) => assert_block_close(via_network.sdd, expected, 1.0e-12)
    Err(message) => fail(message)
  }
  assert_true(network.mixed_mode_at(2) is Err(_))
  let two_port = unwrap_network(@moonbit-touchstone.parse_s2p(l_network_text()))
  assert_true(two_port.mixed_mode_at(0) is Err(_))
}

///|
test "Touchstone 2.0 writer round-trips keywords, data and noise" {
  let text =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 1
    #|[Number of Noise Frequencies] 1
    #|[Reference] 75 75
    #|[Matrix Format] Full
    #|[Network Data]
    #|1.0  0.1 0  0.9 0  0.8 0  0.2 0
    #|[Noise Data]
    #|1.0  2.0 0.5 0.1 50
    #|[End]
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  let v2 = network.to_touchstone_v2()
  assert_true(
    v2.has_prefix("[Version] 2.0\n# GHz S RI R 75\n[Number of Ports] 2\n"),
  )
  assert_true(v2.contains("[Number of Frequencies] 1\n"))
  assert_true(v2.contains("[Number of Noise Frequencies] 1\n"))
  assert_true(v2.contains("[Reference] 75 75\n"))
  assert_true(v2.contains("[Matrix Format] Full\n"))
  assert_true(v2.contains("[Two-Port Data Order] 21_12\n"))
  assert_true(v2.contains("[Network Data]\n"))
  assert_true(v2.contains("[Noise Data]\n"))
  assert_true(v2.has_suffix("[End]\n"))
  let reparsed = unwrap_network(@moonbit-touchstone.parse_s2p(v2))
  assert_eq(reparsed.ports, 2)
  assert_eq(reparsed.z0, 75.0)
  assert_eq(reparsed.kind, @moonbit-touchstone.ParamKind::S)
  assert_eq(reparsed.point_count(), 1)
  assert_complex_close(
    reparsed.param_at(0, 0, 0).unwrap(),
    c(0.1, 0.0),
    1.0e-12,
  )
  assert_complex_close(
    reparsed.param_at(0, 1, 0).unwrap(),
    c(0.9, 0.0),
    1.0e-12,
  )
  assert_complex_close(
    reparsed.param_at(0, 0, 1).unwrap(),
    c(0.8, 0.0),
    1.0e-12,
  )
  assert_eq(reparsed.noise.length(), 1)
  assert_close(reparsed.noise[0].freq, 1.0e9, 1.0e-3)
  assert_close(reparsed.noise[0].nf_min_db, 2.0, 1.0e-12)
  assert_complex_close(
    reparsed.noise[0].gamma_opt,
    network.noise[0].gamma_opt,
    1.0e-9,
  )
  assert_close(reparsed.noise[0].rn_normalized, 50.0 / 75.0, 1.0e-12)
  // Non-default format and unit also round-trip.
  let ma_text = network.to_touchstone_v2(
    format=@moonbit-touchstone.DataFormat::MA,
    unit=@moonbit-touchstone.FreqUnit::MHz,
  )
  assert_true(ma_text.contains("# MHz S MA R 75\n"))
  let ma_back = unwrap_network(@moonbit-touchstone.parse_s2p(ma_text))
  assert_close(ma_back.freq_at(0).unwrap(), 1.0e9, 1.0e-3)
  assert_complex_close(ma_back.param_at(0, 1, 0).unwrap(), c(0.9, 0.0), 1.0e-9)
  assert_eq(ma_back.noise.length(), 1)
  // A network without noise omits [Number of Noise Frequencies] and [Noise Data].
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  let plain_v2 = resistor.to_touchstone_v2()
  assert_true(!plain_v2.contains("[Number of Noise Frequencies]"))
  assert_true(!plain_v2.contains("[Noise Data]\n"))
  let plain_back = unwrap_network(@moonbit-touchstone.parse_s2p(plain_v2))
  assert_eq(plain_back.noise.length(), 0)
  assert_complex_close(
    plain_back.param_at(0, 1, 0).unwrap(),
    c(2.0 / 3.0, 0.0),
    1.0e-12,
  )
  // 1-port v2 output has no two-port order line and parses back as .s1p.
  let load = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0  0.3333333333333333 0\n",
    ),
  )
  let load_v2 = load.to_touchstone_v2()
  assert_true(load_v2.contains("[Number of Ports] 1\n"))
  assert_true(!load_v2.contains("[Two-Port Data Order]"))
  let load_back = unwrap_network(@moonbit-touchstone.parse_s1p(load_v2))
  assert_complex_close(
    load_back.param_at(0, 0, 0).unwrap(),
    c(1.0 / 3.0, 0.0),
    1.0e-12,
  )
}

///|
test "noise figure uses Fmin, Gamma_opt and normalized Rn analytically" {
  let noise : @moonbit-touchstone.NoiseParams = {
    freq: 1.0e9,
    nf_min_db: 0.0,
    gamma_opt: c(0.5, 0.0),
    rn_normalized: 0.25,
  }
  // At Gamma_s = Gamma_opt the extra term vanishes: F = Fmin = 1 (0 dB).
  match noise.noise_factor(c(0.5, 0.0)) {
    Ok(factor) => assert_close(factor, 1.0, 1.0e-12)
    Err(message) => fail(message)
  }
  match noise.noise_figure_db(c(0.5, 0.0)) {
    Ok(nf) => assert_close(nf, 0.0, 1.0e-12)
    Err(message) => fail(message)
  }
  // Gamma_s = 0: F = 1 + 4*0.25*0.5^2 / (1 * 1.5^2) = 10/9.
  match noise.noise_factor(c(0.0, 0.0)) {
    Ok(factor) => assert_close(factor, 10.0 / 9.0, 1.0e-12)
    Err(message) => fail(message)
  }
  match noise.noise_figure_db(c(0.0, 0.0)) {
    Ok(nf) => assert_close(nf, 0.457574905606751, 1.0e-12)
    Err(message) => fail(message)
  }
  // Gamma_s = -0.5: F = 1 + 4*0.25*1^2 / (0.75 * 2.25) = 43/27.
  match noise.noise_factor(c(-0.5, 0.0)) {
    Ok(factor) => assert_close(factor, 43.0 / 27.0, 1.0e-12)
    Err(message) => fail(message)
  }
  // Passive source requires |Gamma_s| < 1; Gamma_opt = -1 is singular.
  assert_true(noise.noise_factor(c(1.0, 0.0)) is Err(_))
  assert_true(noise.noise_factor(c(1.1, 0.0)) is Err(_))
  let singular : @moonbit-touchstone.NoiseParams = {
    freq: 1.0e9,
    nf_min_db: 1.0,
    gamma_opt: c(-1.0, 0.0),
    rn_normalized: 0.1,
  }
  assert_true(singular.noise_factor(c(0.0, 0.0)) is Err(_))
}

///|
test "network noise figure reads stored noise data and missing rows error" {
  let text =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Reference] 75 75
    #|[Number of Noise Frequencies] 1
    #|[Network Data]
    #|1.0  0.1 0  0.9 0  0.8 0  0.2 0
    #|[Noise Data]
    #|1.0  2.0 0.5 0.1 50
    #|[End]
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  let params = match network.noise_params_at(1.0e9) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  match network.noise_figure_db(1.0e9, params.gamma_opt) {
    Ok(nf) => assert_close(nf, 2.0, 1.0e-9)
    Err(message) => fail(message)
  }
  match network.noise_factor(1.0e9, params.gamma_opt) {
    Ok(factor) => assert_close(factor, 1.5848931924611136, 1.0e-9)
    Err(message) => fail(message)
  }
  assert_true(network.noise_params_at(5.0e9) is Err(_))
  assert_true(network.noise_factor(5.0e9, c(0.0, 0.0)) is Err(_))
  let plain = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  assert_true(plain.noise_params_at(1.0e9) is Err(_))
  assert_true(plain.noise_figure_db(1.0e9, c(0.0, 0.0)) is Err(_))
}

///|
test "available gain matches hand calculations for matched and unilateral cases" {
  // 50 ohm series resistor: at Gamma_s = 0, G_A = (2/3)^2/(1-(1/3)^2) = 0.5.
  let resistor_s = [
    [c(1.0 / 3.0, 0.0), c(2.0 / 3.0, 0.0)],
    [c(2.0 / 3.0, 0.0), c(1.0 / 3.0, 0.0)],
  ]
  match @moonbit-touchstone.available_gain(resistor_s, c(0.0, 0.0)) {
    Ok(gain) => assert_close(gain, 0.5, 1.0e-12)
    Err(message) => fail(message)
  }
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  match resistor.available_gain_at(0, c(0.0, 0.0)) {
    Ok(gain) => assert_close(gain, 0.5, 1.0e-12)
    Err(message) => fail(message)
  }
  match resistor.available_gain_db_at(0, c(0.0, 0.0)) {
    Ok(db) => assert_close(db, -3.010299956639812, 1.0e-12)
    Err(message) => fail(message)
  }
  // Unilateral S = [[0.5, 0], [2, 0.5]]:
  // at Gamma_s = 0, G_A = 4/(1*(1-0.25)) = 16/3;
  // at Gamma_s = 0.5, G_A = (1-0.25)*4 / (0.75^2 * 0.75) = 64/9.
  let unilateral = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n1.0  0.5 0  2 0  0 0  0.5 0\n",
    ),
  )
  match unilateral.available_gain_at(0, c(0.0, 0.0)) {
    Ok(gain) => assert_close(gain, 16.0 / 3.0, 1.0e-12)
    Err(message) => fail(message)
  }
  match unilateral.available_gain_at(0, c(0.5, 0.0)) {
    Ok(gain) => assert_close(gain, 64.0 / 9.0, 1.0e-12)
    Err(message) => fail(message)
  }
  assert_true(
    @moonbit-touchstone.available_gain(resistor_s, c(1.0, 0.0)) is Err(_),
  )
  // S22 = 2 gives |Gamma_out| >= 1: no conjugate-matched load exists.
  let unstable_s = [[c(0.0, 0.0), c(0.0, 0.0)], [c(0.0, 0.0), c(2.0, 0.0)]]
  assert_true(
    @moonbit-touchstone.available_gain(unstable_s, c(0.0, 0.0)) is Err(_),
  )
  let load = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0  0.3333333333333333 0\n",
    ),
  )
  assert_true(load.available_gain_at(0, c(0.0, 0.0)) is Err(_))
  assert_true(resistor.available_gain_at(99, c(0.0, 0.0)) is Err(_))
}

///|
test "stability circles match hand-calculated centers and radii" {
  let z = c(0.0, 0.0)
  // S = [[0.5, 0.2], [0.5, 0]], Delta = -0.1.
  // Input:  denom = 0.25 - 0.01 = 0.24, C = 0.5/0.24 = 25/12,
  //         R = |0.1|/0.24 = 5/12.
  // Output: denom = 0 - 0.01 = -0.01, C = 0.05/(-0.01) = -5, R = 0.1/0.01 = 10.
  let s = [[c(0.5, 0.0), c(0.2, 0.0)], [c(0.5, 0.0), z]]
  match @moonbit-touchstone.stability_circles(s) {
    Ok(circles) => {
      assert_complex_close(circles.input.center, c(25.0 / 12.0, 0.0), 1.0e-12)
      assert_close(circles.input.radius, 5.0 / 12.0, 1.0e-12)
      assert_true(!circles.input.stable_inside)
      assert_complex_close(circles.output.center, c(-5.0, 0.0), 1.0e-12)
      assert_close(circles.output.radius, 10.0, 1.0e-12)
      assert_true(circles.output.stable_inside)
    }
    Err(message) => fail(message)
  }
  // Unilateral S = [[0.5, 0], [2, 0.5]]: Delta = 0.25,
  // each circle has radius 0 and center 1/0.5 = 2.
  let unilateral = [[c(0.5, 0.0), z], [c(2.0, 0.0), c(0.5, 0.0)]]
  match @moonbit-touchstone.stability_circles(unilateral) {
    Ok(circles) => {
      assert_complex_close(circles.input.center, c(2.0, 0.0), 1.0e-12)
      assert_close(circles.input.radius, 0.0, 1.0e-12)
      assert_complex_close(circles.output.center, c(2.0, 0.0), 1.0e-12)
      assert_close(circles.output.radius, 0.0, 1.0e-12)
    }
    Err(message) => fail(message)
  }
  // L network S = [[0.2, 0.4], [0.4, -0.2]] has |S11| = |Delta|:
  // input circle denominator is zero and must return an error.
  let l_network = unwrap_network(
    @moonbit-touchstone.parse_s2p(l_network_text()),
  )
  assert_true(
    @moonbit-touchstone.input_stability_circle(l_network.matrix_at(0).unwrap())
    is Err(_),
  )
  assert_true(l_network.stability_circles_at(0) is Err(_))
  assert_true(
    @moonbit-touchstone.stability_circles([[c(0.5, 0.0), c(0.2, 0.0)]])
    is Err(_),
  )
  // Working network path and index errors.
  let network = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n1.0  0.5 0  0.5 0  0.2 0  0 0\n",
    ),
  )
  match network.stability_circles_at(0) {
    Ok(circles) => {
      assert_complex_close(circles.input.center, c(25.0 / 12.0, 0.0), 1.0e-12)
      assert_close(circles.input.radius, 5.0 / 12.0, 1.0e-12)
    }
    Err(message) => fail(message)
  }
  assert_true(network.stability_circles_at(5) is Err(_))
  let load = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0  0.3333333333333333 0\n",
    ),
  )
  assert_true(load.stability_circles_at(0) is Err(_))
}

///|
test "Touchstone 2.0 per-port [Reference] parses and is preserved by v2" {
  let text =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 1
    #|[Reference] 50 75
    #|[Network Data]
    #|1.0  0.1 0  0.9 0  0.8 0  0.2 0
    #|[End]
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  assert_eq(network.z0, 50.0)
  assert_eq(network.reference_impedances.length(), 2)
  assert_eq(network.reference_impedances[0], 50.0)
  assert_eq(network.reference_impedances[1], 75.0)
  assert_true(!network.has_uniform_reference())
  // Data is still parsed in the normal 11 21 12 22 order.
  assert_complex_close(network.param_at(0, 1, 0).unwrap(), c(0.9, 0.0), 1.0e-12)
  let v2 = network.to_touchstone_v2()
  assert_true(v2.contains("[Reference] 50 75\n"))
  let back = unwrap_network(@moonbit-touchstone.parse_s2p(v2))
  assert_eq(back.reference_impedances[0], 50.0)
  assert_eq(back.reference_impedances[1], 75.0)
  // Real/imaginary pairs with zero imaginary parts also preserve per-port values.
  let paired = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "[Version] 2.0\n# GHz S RI R 50\n[Number of Ports] 2\n[Reference] 50 0 75 0\n[Network Data]\n1.0 0.1 0 0.9 0 0.8 0 0.2 0\n[End]\n",
    ),
  )
  assert_eq(paired.reference_impedances[0], 50.0)
  assert_eq(paired.reference_impedances[1], 75.0)
  // Uniform files default to z0 repeated for every port.
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  assert_eq(resistor.reference_impedances[0], 50.0)
  assert_eq(resistor.reference_impedances[1], 50.0)
  assert_true(resistor.has_uniform_reference())
  assert_true(resistor.to_touchstone_v2().contains("[Reference] 50 50\n"))
  // Operations that assume one common reference reject differing values.
  assert_true(network.to_y() is Err(_))
  assert_true(network.renormalize(75.0) is Err(_))
  assert_true(network.cascade(resistor) is Err(_))
  assert_true(network.to_touchstone_v2().contains("[Reference] 50 75\n"))
}

///|
fn make_s21_network(
  freqs : Array[Double],
  s21s : Array[@moonbit-touchstone.Complex],
) -> @moonbit-touchstone.Network {
  let z = c(0.0, 0.0)
  let matrices : Array[Array[Array[@moonbit-touchstone.Complex]]] = []
  for s21 in s21s {
    matrices.push([[z, z], [s21, z]])
  }
  {
    ports: 2,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs,
    matrices,
    noise: [],
    reference_impedances: [50.0, 50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V1_0,
    information: [],
    mixed_mode_order: [],
  }
}

///|
test "time-domain response peaks at delay and at t=0 for ideal through" {
  // 21 uniform points 0..2 GHz, step 0.1 GHz; N = 64, dt = 0.15625 ns.
  let freqs : Array[Double] = []
  let delayed : Array[@moonbit-touchstone.Complex] = []
  let through : Array[@moonbit-touchstone.Complex] = []
  for k in 0..<21 {
    let f = k.to_double() * 0.1e9
    freqs.push(f)
    let phase = -2.0 * 3.141592653589793 * f * 1.0e-9
    delayed.push(@moonbit-touchstone.Complex::from_polar(1.0, phase))
    through.push(c(1.0, 0.0))
  }
  let delay_network = make_s21_network(freqs, delayed)
  let delay_response = match delay_network.time_domain_response(row=1, col=0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let mut peak_index = 0
  let mut peak_abs = -1.0
  for i, value in delay_response.impulse {
    if value.abs() > peak_abs {
      peak_abs = value.abs()
      peak_index = i
    }
  }
  assert_true(peak_abs > 0.1)
  assert_true(
    (delay_response.times[peak_index] - 1.0e-9).abs() <=
    delay_response.dt + 1.0e-15,
  )
  assert_close(
    delay_response.step[delay_response.step.length() - 1],
    1.0,
    1.0e-9,
  )
  // CSV export has the expected header and one row per sample.
  let csv = delay_response.to_csv()
  assert_true(csv.has_prefix("time_s,impulse,step\n"))
  assert_true(csv.length() > 100)
  // Ideal through has its impulse peak exactly at t = 0.
  let through_response = match
    make_s21_network(freqs, through).time_domain_response(row=1, col=0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let mut through_peak = 0
  let mut through_abs = -1.0
  for i, value in through_response.impulse {
    if value.abs() > through_abs {
      through_abs = value.abs()
      through_peak = i
    }
  }
  assert_eq(through_peak, 0)
  assert_eq(through_response.times[0], 0.0)
  assert_close(
    through_response.step[through_response.step.length() - 1],
    1.0,
    1.0e-9,
  )
}

///|
test "time-domain response resamples nonuniform sweeps and validates input" {
  // Nonuniform 0..1 GHz sweep, delay 0.2 ns.
  let freqs = [
    0.0, 0.05e9, 0.12e9, 0.20e9, 0.31e9, 0.43e9, 0.58e9, 0.76e9, 1.0e9,
  ]
  let values : Array[@moonbit-touchstone.Complex] = []
  for f in freqs {
    let phase = -2.0 * 3.141592653589793 * f * 0.2e-9
    values.push(@moonbit-touchstone.Complex::from_polar(1.0, phase))
  }
  let network = make_s21_network(freqs, values)
  let response = match network.time_domain_response(row=1, col=0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let mut peak_index = 0
  let mut peak_abs = -1.0
  for i, value in response.impulse {
    if value.abs() > peak_abs {
      peak_abs = value.abs()
      peak_index = i
    }
  }
  assert_true(peak_abs > 0.1)
  assert_true((response.times[peak_index] - 0.2e-9).abs() <= 2.0 * response.dt)
  // Explicit step and input validation.
  match network.time_domain_response(row=1, col=0, freq_step_hz=0.125e9) {
    Ok(v) => assert_close(v.dt * 32.0, 1.0 / 0.125e9, 1.0e-18)
    Err(message) => fail(message)
  }
  assert_true(
    network.time_domain_response(row=1, col=0, freq_step_hz=-1.0) is Err(_),
  )
  assert_true(network.time_domain_response(row=2, col=0) is Err(_))
  let single = make_s21_network([1.0e9], [c(1.0, 0.0)])
  assert_true(single.time_domain_response(row=1, col=0) is Err(_))
  let backwards = make_s21_network([2.0e9, 1.0e9], [c(1.0, 0.0), c(1.0, 0.0)])
  assert_true(backwards.time_domain_response(row=1, col=0) is Err(_))
  // Basic inverse FFT checks.
  match
    @moonbit-touchstone.inverse_fft([
      c(1.0, 0.0),
      c(0.0, 0.0),
      c(0.0, 0.0),
      c(0.0, 0.0),
    ]) {
    Ok(v) => assert_complex_close(v[0], c(0.25, 0.0), 1.0e-12)
    Err(message) => fail(message)
  }
  assert_true(
    @moonbit-touchstone.inverse_fft([c(1.0, 0.0), c(0.0, 0.0), c(0.0, 0.0)])
    is Err(_),
  )
}

///|
test "gain circles match hand-calculated unilateral examples" {
  let z = c(0.0, 0.0)
  // Matched unilateral S = [[0, 0], [2, 0]]:
  // constant-gain circle radius sqrt(1 - G/4), centered at the origin.
  let matched = [[z, z], [c(2.0, 0.0), z]]
  match @moonbit-touchstone.available_gain_circle(matched, 0.0) {
    Ok(circle) => {
      assert_complex_close(circle.center, z, 1.0e-12)
      assert_close(circle.radius, 0.8660254037844386, 1.0e-12)
    }
    Err(message) => fail(message)
  }
  match @moonbit-touchstone.power_gain_circle(matched, 0.0) {
    Ok(circle) => {
      assert_complex_close(circle.center, z, 1.0e-12)
      assert_close(circle.radius, 0.8660254037844386, 1.0e-12)
    }
    Err(message) => fail(message)
  }
  // At the maximum gain 4 (6.0206 dB) the circle shrinks to a point.
  match @moonbit-touchstone.available_gain_circle(matched, 6.020599913279624) {
    Ok(circle) => {
      assert_complex_close(circle.center, z, 1.0e-12)
      assert_close(circle.radius, 0.0, 1.0e-12)
    }
    Err(message) => fail(message)
  }
  assert_true(
    @moonbit-touchstone.available_gain_circle(matched, 10.0) is Err(_),
  )
  // Unilateral S = [[0.5, 0], [2, 0.5]] at G = 16/3 (7.269987 dB):
  // available-gain circle center 0.4, radius 0.4; S is symmetric so the
  // power-gain circle is identical.
  let unilateral_s = [[c(0.5, 0.0), z], [c(2.0, 0.0), c(0.5, 0.0)]]
  let target_db = 7.269987279362624
  match @moonbit-touchstone.available_gain_circle(unilateral_s, target_db) {
    Ok(circle) => {
      assert_complex_close(circle.center, c(0.4, 0.0), 1.0e-9)
      assert_close(circle.radius, 0.4, 1.0e-9)
    }
    Err(message) => fail(message)
  }
  match @moonbit-touchstone.power_gain_circle(unilateral_s, target_db) {
    Ok(circle) => {
      assert_complex_close(circle.center, c(0.4, 0.0), 1.0e-9)
      assert_close(circle.radius, 0.4, 1.0e-9)
    }
    Err(message) => fail(message)
  }
  assert_true(
    @moonbit-touchstone.power_gain_circle(unilateral_s, 10.0) is Err(_),
  )
  assert_true(
    @moonbit-touchstone.available_gain_circle(matched, 0.0 / 0.0) is Err(_),
  )
  // Network convenience methods.
  let network = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n1.0  0.5 0  2 0  0 0  0.5 0\n",
    ),
  )
  match network.available_gain_circle_at(0, target_db) {
    Ok(circle) => {
      assert_complex_close(circle.center, c(0.4, 0.0), 1.0e-9)
      assert_close(circle.radius, 0.4, 1.0e-9)
    }
    Err(message) => fail(message)
  }
  match network.power_gain_circle_at(0, target_db) {
    Ok(circle) => assert_close(circle.radius, 0.4, 1.0e-9)
    Err(message) => fail(message)
  }
  assert_true(network.available_gain_circle_at(2, target_db) is Err(_))
  let load = unwrap_network(
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n1.0  0.3333333333333333 0\n",
    ),
  )
  assert_true(load.available_gain_circle_at(0, 0.0) is Err(_))
}

///|
test "ragged matrices return errors instead of panicking" {
  let z = c(0.0, 0.0)
  let ragged = [[c(1.0, 0.0), z], [z]]
  let empty : Array[Array[@moonbit-touchstone.Complex]] = []
  assert_true(
    @moonbit-touchstone.convert_matrix(
      ragged,
      @moonbit-touchstone.ParamKind::S,
      @moonbit-touchstone.ParamKind::Z,
      50.0,
    )
    is Err(_),
  )
  assert_true(
    @moonbit-touchstone.convert_matrix(
      ragged,
      @moonbit-touchstone.ParamKind::S,
      @moonbit-touchstone.ParamKind::S,
      50.0,
    )
    is Err(_),
  )
  assert_true(
    @moonbit-touchstone.convert_matrix(
      empty,
      @moonbit-touchstone.ParamKind::S,
      @moonbit-touchstone.ParamKind::Z,
      50.0,
    )
    is Err(_),
  )
  assert_true(@moonbit-touchstone.s_to_abcd(ragged, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.abcd_to_s(ragged, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.s_delta(ragged) is Err(_))
  assert_true(@moonbit-touchstone.stability(ragged) is Err(_))
  assert_true(@moonbit-touchstone.s_to_h(ragged, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.s_to_g(ragged, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.available_gain(ragged, z) is Err(_))
  assert_true(@moonbit-touchstone.stability_circles(ragged) is Err(_))
  assert_true(@moonbit-touchstone.available_gain_circle(ragged, 0.0) is Err(_))
  assert_true(@moonbit-touchstone.power_gain_circle(ragged, 0.0) is Err(_))
}

///|
test "group delay returns a defined error when S21 is zero" {
  let isolated = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n1.0  1 0  0 0  0 0  1 0\n2.0  1 0  0 0  0 0  1 0\n",
    ),
  )
  match isolated.group_delay_at(0) {
    Ok(_) => fail("expected group delay error for S21 = 0")
    Err(message) => assert_true(message.contains("S21"), msg=message)
  }
  assert_true(isolated.group_delays() is Err(_))
  // Only one of the two points used by the difference needs to be zero.
  let mixed = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n1.0  0 0  0 0  0 0  0 0\n2.0  0 0  0.5 0  0.5 0  0 0\n",
    ),
  )
  assert_true(mixed.group_delay_at(0) is Err(_))
  assert_true(mixed.group_delay_at(1) is Err(_))
}

///|
fn three_port_splitter_text() -> String {
  (
    #|! Ideal 3-port equal power divider with known S matrix.
    #|# GHz S RI R 50
    #|1.0  0 0  0.7071067811865476 0  0.7071067811865476 0  0.7071067811865476 0
    #|     0 0  0 0  0.7071067811865476 0  0 0  0 0
  )
}

///|
fn four_port_coupler_text() -> String {
  (
    #|! Ideal 4-port 90-degree directional coupler with complex entries.
    #|# GHz S RI R 50
    #|1.0  0 0  0 0  0 0.7071067811865476  0.7071067811865476 0
    #|     0 0  0 0  0.7071067811865476 0  0 0.7071067811865476
    #|     0 0.7071067811865476  0.7071067811865476 0  0 0  0 0
    #|     0.7071067811865476 0  0 0.7071067811865476  0 0  0 0
  )
}

///|
fn assert_coupler_matrix(
  network : @moonbit-touchstone.Network,
  tolerance : Double,
) -> Unit raise {
  let a = 0.7071067811865476
  let ja = c(0.0, a)
  let a0 = c(a, 0.0)
  let z = c(0.0, 0.0)
  let expected = [
    [z, z, ja, a0],
    [z, z, a0, ja],
    [ja, a0, z, z],
    [a0, ja, z, z],
  ]
  for row in 0..<4 {
    for col in 0..<4 {
      assert_complex_close(
        network.param_at(0, row, col).unwrap(),
        expected[row][col],
        tolerance,
      )
    }
  }
}

///|
test "Touchstone 1.0 N-port parsing: 3-port splitter and 5-port diagonal" {
  let splitter = unwrap_network(
    @moonbit-touchstone.parse_s3p(three_port_splitter_text()),
  )
  assert_eq(splitter.ports, 3)
  assert_eq(splitter.kind, @moonbit-touchstone.ParamKind::S)
  assert_eq(splitter.z0, 50.0)
  assert_eq(splitter.point_count(), 1)
  assert_eq(splitter.reference_impedances.length(), 3)
  let a = 0.7071067811865476
  let expected = [
    [c(0.0, 0.0), c(a, 0.0), c(a, 0.0)],
    [c(a, 0.0), c(0.0, 0.0), c(0.0, 0.0)],
    [c(a, 0.0), c(0.0, 0.0), c(0.0, 0.0)],
  ]
  for row in 0..<3 {
    for col in 0..<3 {
      assert_complex_close(
        splitter.param_at(0, row, col).unwrap(),
        expected[row][col],
        1.0e-12,
      )
    }
  }
  // Same matrix through generic parse_touchstone and one-line auto inference.
  let generic = unwrap_network(
    @moonbit-touchstone.parse_touchstone(three_port_splitter_text(), 3),
  )
  assert_eq(generic.ports, 3)
  let sb = StringBuilder()
  sb.write_string("# GHz S RI R 50\n1.0")
  for row in 0..<5 {
    for col in 0..<5 {
      if row == col {
        sb.write_string(" 1 0")
      } else {
        sb.write_string(" 0 0")
      }
    }
  }
  sb.write_string("\n")
  let five_text = sb.to_string()
  let five = unwrap_network(@moonbit-touchstone.parse_touchstone(five_text, 5))
  assert_eq(five.ports, 5)
  assert_eq(five.point_count(), 1)
  for i in 0..<5 {
    for j in 0..<5 {
      let expected_value = if i == j { c(1.0, 0.0) } else { c(0.0, 0.0) }
      assert_complex_close(
        five.param_at(0, i, j).unwrap(),
        expected_value,
        1.0e-12,
      )
    }
  }
  // 5-port v2 text round-trips too.
  let five_v2 = five.to_touchstone_v2()
  let five_back = unwrap_network(
    @moonbit-touchstone.parse_touchstone(five_v2, 5),
  )
  assert_eq(five_back.ports, 5)
  assert_complex_close(
    five_back.param_at(0, 4, 4).unwrap(),
    c(1.0, 0.0),
    1.0e-12,
  )
  assert_complex_close(
    five_back.param_at(0, 0, 4).unwrap(),
    c(0.0, 0.0),
    1.0e-12,
  )
  // One-line 3-port record infers 3 ports via parse_touchstone_auto.
  let one_line = "# GHz S RI R 50\n1.0  0 0  0.7071067811865476 0  0.7071067811865476 0  0.7071067811865476 0  0 0  0 0  0.7071067811865476 0  0 0  0 0\n"
  let auto = unwrap_network(@moonbit-touchstone.parse_touchstone_auto(one_line))
  assert_eq(auto.ports, 3)
}

///|
test "Touchstone 1.0/2.0 N-port 4-port coupler round trips" {
  let coupler = unwrap_network(
    @moonbit-touchstone.parse_s4p(four_port_coupler_text()),
  )
  assert_eq(coupler.ports, 4)
  assert_eq(coupler.reference_impedances.length(), 4)
  assert_coupler_matrix(coupler, 1.0e-12)
  // v1 write round-trip preserves row-major element values.
  let v1_back = unwrap_network(
    @moonbit-touchstone.parse_s4p(coupler.to_touchstone()),
  )
  assert_eq(v1_back.ports, 4)
  assert_coupler_matrix(v1_back, 1.0e-12)
  // Touchstone 2.0 N-port writer emits keyword header and round-trips.
  let v2 = coupler.to_touchstone_v2()
  assert_true(v2.contains("[Number of Ports] 4\n"))
  assert_true(v2.contains("[Number of Frequencies] 1\n"))
  assert_true(v2.contains("[Reference] 50 50 50 50\n"))
  assert_true(v2.contains("[Network Data]\n"))
  assert_true(!v2.contains("[Two-Port Data Order]"))
  let v2_back = unwrap_network(@moonbit-touchstone.parse_s4p(v2))
  assert_eq(v2_back.ports, 4)
  assert_coupler_matrix(v2_back, 1.0e-12)
  // Hand-written Touchstone 2.0 3-port header parses [Network Data].
  let v2_three =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 3
    #|[Number of Frequencies] 1
    #|[Reference] 50 50 50
    #|[Matrix Format] Full
    #|[Network Data]
    #|1.0  0 0  0.7071067811865476 0  0.7071067811865476 0  0.7071067811865476 0
    #|     0 0  0 0  0.7071067811865476 0  0 0  0 0
    #|[End]
  let three_v2 = unwrap_network(@moonbit-touchstone.parse_s3p(v2_three))
  assert_eq(three_v2.ports, 3)
  assert_eq(three_v2.point_count(), 1)
  assert_complex_close(
    three_v2.param_at(0, 1, 0).unwrap(),
    c(0.7071067811865476, 0.0),
    1.0e-12,
  )
}

///|
test "N-port port selection returns hand-checked principal subnetwork" {
  let coupler = unwrap_network(
    @moonbit-touchstone.parse_s4p(four_port_coupler_text()),
  )
  let a = 0.7071067811865476
  let a0 = c(a, 0.0)
  let ja = c(0.0, a)
  let z = c(0.0, 0.0)
  // Select ports [3, 1, 4] (0-based [2, 0, 3]) in that order.
  let sub = match coupler.select_ports([2, 0, 3]) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_eq(sub.ports, 3)
  assert_eq(sub.kind, @moonbit-touchstone.ParamKind::S)
  assert_eq(sub.z0, 50.0)
  assert_eq(sub.reference_impedances.length(), 3)
  let expected = [[z, ja, z], [ja, z, a0], [z, a0, z]]
  for row in 0..<3 {
    for col in 0..<3 {
      assert_complex_close(
        sub.param_at(0, row, col).unwrap(),
        expected[row][col],
        1.0e-12,
      )
    }
  }
  // Select ports [1, 2] of the 3-port splitter: [[0, a], [a, 0]].
  let splitter = unwrap_network(
    @moonbit-touchstone.parse_s3p(three_port_splitter_text()),
  )
  let sub2 = match splitter.select_ports([0, 1]) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_eq(sub2.ports, 2)
  let expected2 = [[z, a0], [a0, z]]
  for row in 0..<2 {
    for col in 0..<2 {
      assert_complex_close(
        sub2.param_at(0, row, col).unwrap(),
        expected2[row][col],
        1.0e-12,
      )
    }
  }
  let empty : Array[Int32] = []
  assert_true(splitter.select_ports(empty) is Err(_))
  assert_true(splitter.select_ports([0, 0]) is Err(_))
  assert_true(splitter.select_ports([0, 3]) is Err(_))
  assert_true(splitter.select_ports([-1]) is Err(_))
}

///|
test "N-port renormalization, reciprocity and passivity checks" {
  let splitter = unwrap_network(
    @moonbit-touchstone.parse_s3p(three_port_splitter_text()),
  )
  let coupler = unwrap_network(
    @moonbit-touchstone.parse_s4p(four_port_coupler_text()),
  )
  match splitter.is_reciprocal() {
    Ok(v) => assert_true(v)
    Err(message) => fail(message)
  }
  match splitter.is_passive() {
    Ok(v) => assert_true(v)
    Err(message) => fail(message)
  }
  match coupler.is_reciprocal() {
    Ok(v) => assert_true(v)
    Err(message) => fail(message)
  }
  match coupler.is_passive() {
    Ok(v) => assert_true(v)
    Err(message) => fail(message)
  }
  // Nonreciprocal passive 3-port: only S21 = 0.5.
  let nonreciprocal = unwrap_network(
    @moonbit-touchstone.parse_s3p(
      "# GHz S RI R 50\n1.0  0 0  0.5 0  0 0  0 0  0 0  0 0  0 0  0 0  0 0\n",
    ),
  )
  match nonreciprocal.is_reciprocal() {
    Ok(v) => assert_true(!v)
    Err(message) => fail(message)
  }
  match nonreciprocal.is_passive() {
    Ok(v) => assert_true(v)
    Err(message) => fail(message)
  }
  // Diagonal S11 = 1.2 is reciprocal but not passive.
  let active = unwrap_network(
    @moonbit-touchstone.parse_s3p(
      "# GHz S RI R 50\n1.0  1.2 0  0 0  0 0  0 0  0 0  0 0  0 0  0 0  0 0\n",
    ),
  )
  match active.is_reciprocal() {
    Ok(v) => assert_true(v)
    Err(message) => fail(message)
  }
  match active.is_passive() {
    Ok(v) => assert_true(!v)
    Err(message) => fail(message)
  }
  // N-port renormalization matrix formula: a 3-port matched network (S=0)
  // at 50 ohm becomes -0.2 * I at 75 ohm, and returns to zero at 50 ohm.
  let matched = unwrap_network(
    @moonbit-touchstone.parse_s3p(
      "# GHz S RI R 50\n1.0  0 0  0 0  0 0  0 0  0 0  0 0  0 0  0 0  0 0\n",
    ),
  )
  let renorm = match matched.renormalize(75.0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_eq(renorm.z0, 75.0)
  assert_eq(renorm.reference_impedances.length(), 3)
  for i in 0..<3 {
    for j in 0..<3 {
      let expected_value = if i == j { c(-0.2, 0.0) } else { c(0.0, 0.0) }
      assert_complex_close(
        renorm.param_at(0, i, j).unwrap(),
        expected_value,
        1.0e-12,
      )
    }
  }
  let back_to_50 = match renorm.renormalize(50.0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  for i in 0..<3 {
    for j in 0..<3 {
      assert_complex_close(
        back_to_50.param_at(0, i, j).unwrap(),
        c(0.0, 0.0),
        1.0e-12,
      )
    }
  }
  // 4-port coupler renormalization round-trip.
  let coupler_75 = match coupler.renormalize(75.0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_eq(coupler_75.z0, 75.0)
  let coupler_back = match coupler_75.renormalize(50.0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_coupler_matrix(coupler_back, 1.0e-9)
  // Matrix-level checks and shape errors.
  let s = splitter.matrix_at(0).unwrap()
  match @moonbit-touchstone.is_reciprocal(s) {
    Ok(v) => assert_true(v)
    Err(message) => fail(message)
  }
  match @moonbit-touchstone.is_passive(s) {
    Ok(v) => assert_true(v)
    Err(message) => fail(message)
  }
  let ragged = [[c(0.1, 0.0), c(0.2, 0.0)], [c(0.2, 0.0)]]
  assert_true(@moonbit-touchstone.is_reciprocal(ragged) is Err(_))
  assert_true(@moonbit-touchstone.is_passive(ragged) is Err(_))
}

///|
test "Touchstone 2.0 Lower/Upper triangular matrices parse and round trip" {
  let a = 0.7071067811865476
  let z = c(0.0, 0.0)
  let a0 = c(a, 0.0)
  let expected3 = [[z, a0, a0], [a0, z, z], [a0, z, z]]
  // 3-port splitter, lower triangle row-wise: [S11, S21, S22, S31, S32, S33].
  let lower3 =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 3
    #|[Number of Frequencies] 1
    #|[Reference] 50 50 50
    #|[Matrix Format] Lower
    #|[Network Data]
    #|1.0  0 0  0.7071067811865476 0  0 0  0.7071067811865476 0  0 0  0 0
    #|[End]
  // 3-port splitter, upper triangle row-wise: [S11, S12, S13, S22, S23, S33].
  let upper3 =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 3
    #|[Number of Frequencies] 1
    #|[Reference] 50 50 50
    #|[Matrix Format] Upper
    #|[Network Data]
    #|1.0  0 0  0.7071067811865476 0  0.7071067811865476 0  0 0  0 0  0 0
    #|[End]
  for text in [lower3, upper3] {
    let network = unwrap_network(@moonbit-touchstone.parse_s3p(text))
    assert_eq(network.ports, 3)
    for row in 0..<3 {
      for col in 0..<3 {
        assert_complex_close(
          network.param_at(0, row, col).unwrap(),
          expected3[row][col],
          1.0e-12,
        )
      }
    }
  }
  let splitter = unwrap_network(@moonbit-touchstone.parse_s3p(lower3))
  let lower_written = splitter.to_touchstone_v2(
    matrix_format=@moonbit-touchstone.MatrixFormat::Lower,
  )
  assert_true(lower_written.contains("[Matrix Format] Lower\n"))
  let lower_back = unwrap_network(@moonbit-touchstone.parse_s3p(lower_written))
  for row in 0..<3 {
    for col in 0..<3 {
      assert_complex_close(
        lower_back.param_at(0, row, col).unwrap(),
        expected3[row][col],
        1.0e-12,
      )
    }
  }
  let upper_written = splitter.to_touchstone_v2(
    matrix_format=@moonbit-touchstone.MatrixFormat::Upper,
  )
  assert_true(upper_written.contains("[Matrix Format] Upper\n"))
  let upper_back = unwrap_network(@moonbit-touchstone.parse_s3p(upper_written))
  for row in 0..<3 {
    for col in 0..<3 {
      assert_complex_close(
        upper_back.param_at(0, row, col).unwrap(),
        expected3[row][col],
        1.0e-12,
      )
    }
  }
  // 2-port triangular layout: Lower [S11, S21, S22] / Upper [S11, S12, S22].
  let lower2 =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 1
    #|[Matrix Format] Lower
    #|[Network Data]
    #|1.0  0.3333333333333333 0  0.6666666666666666 0  0.3333333333333333 0
    #|[End]
  let two_lower = unwrap_network(@moonbit-touchstone.parse_s2p(lower2))
  assert_complex_close(
    two_lower.param_at(0, 0, 1).unwrap(),
    c(2.0 / 3.0, 0.0),
    1.0e-12,
  )
  assert_complex_close(
    two_lower.param_at(0, 1, 0).unwrap(),
    c(2.0 / 3.0, 0.0),
    1.0e-12,
  )
  // 4-port coupler upper-triangle round trip.
  let coupler = unwrap_network(
    @moonbit-touchstone.parse_s4p(four_port_coupler_text()),
  )
  let coupler_upper = coupler.to_touchstone_v2(
    matrix_format=@moonbit-touchstone.MatrixFormat::Upper,
  )
  assert_true(coupler_upper.contains("[Matrix Format] Upper\n"))
  let coupler_back = unwrap_network(
    @moonbit-touchstone.parse_s4p(coupler_upper),
  )
  assert_coupler_matrix(coupler_back, 1.0e-12)
}

///|
test "input validation limits produce clear errors" {
  let too_many_ports = @moonbit-touchstone.parse_touchstone(
    "# GHz S RI R 50\n1.0 0 0\n",
    @moonbit-touchstone.MAX_PORTS + 1,
  )
  match too_many_ports {
    Ok(_) => fail("expected port count limit error")
    Err(message) => assert_true(message.contains("maximum"), msg=message)
  }
  let zero_ports = @moonbit-touchstone.parse_touchstone("", 0)
  match zero_ports {
    Ok(_) => fail("expected zero port error")
    Err(message) => assert_true(message.contains("at least 1"), msg=message)
  }
  let too_many_freq = @moonbit-touchstone.MAX_FREQUENCIES + 1
  let freq_text = "[Version] 2.0\n# GHz S RI R 50\n[Number of Ports] 1\n[Number of Frequencies] \{too_many_freq}\n[Network Data]\n1.0 0 0\n[End]\n"
  match @moonbit-touchstone.parse_s1p(freq_text) {
    Ok(_) => fail("expected frequency count limit error")
    Err(message) =>
      assert_true(
        message.contains("Number of Frequencies") && message.contains("maximum"),
        msg=message,
      )
  }
  let too_many_noise = @moonbit-touchstone.MAX_NOISE_FREQUENCIES + 1
  let noise_text = "[Version] 2.0\n# GHz S RI R 50\n[Number of Ports] 2\n[Number of Noise Frequencies] \{too_many_noise}\n[Network Data]\n1.0 0 0 1 0 1 0 0 0\n[End]\n"
  match @moonbit-touchstone.parse_s2p(noise_text) {
    Ok(_) => fail("expected noise frequency count limit error")
    Err(message) =>
      assert_true(
        message.contains("Number of Noise Frequencies") &&
        message.contains("maximum"),
        msg=message,
      )
  }
  let sb = StringBuilder()
  sb.write_string("# GHz S RI R 50\n! ")
  let limit = @moonbit-touchstone.MAX_LINE_LENGTH + 1
  for _ in 0..<limit {
    sb.write_string("a")
  }
  sb.write_string("\n1.0 0 0\n")
  match @moonbit-touchstone.parse_s1p(sb.to_string()) {
    Ok(_) => fail("expected line length limit error")
    Err(message) =>
      assert_true(
        message.contains("line length") || message.contains("maximum"),
        msg=message,
      )
  }
}

///|
test "independent scikit-rf reference values match MoonBit computations" {
  // Reference values were generated by tools/reference_check.py using
  // scikit-rf 1.9.0 and stored in evidence/reference.json; see
  // docs/VALIDATION.md (tolerance 1e-9).
  let s_a = [[c(0.20, 0.10), c(0.05, -0.03)], [c(0.75, 0.20), c(-0.10, 0.08)]]
  let s_b = [[c(-0.15, 0.05), c(0.10, 0.02)], [c(0.60, -0.15), c(0.25, -0.10)]]
  let network_a : @moonbit-touchstone.Network = {
    ports: 2,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs: [1.0e9],
    matrices: [s_a],
    noise: [],
    reference_impedances: [50.0, 50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V1_0,
    information: [],
    mixed_mode_order: [],
  }
  let network_b : @moonbit-touchstone.Network = {
    ports: 2,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs: [1.0e9],
    matrices: [s_b],
    noise: [],
    reference_impedances: [50.0, 50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V1_0,
    information: [],
    mixed_mode_order: [],
  }
  let expected_a_z = [
    [
      c(79.72310663450733, 15.630997853316767),
      c(6.49408521749993, -2.355105899063078),
    ],
    [
      c(82.67783119729344, 40.25645110242956),
      c(45.29196365726332, 6.505313374348857),
    ],
  ]
  let expected_a_y = [
    [
      c(0.01432437321963937, -0.0035132601692741032),
      c(-0.0016576521728431405, 0.0014866737543114867),
    ],
    [
      c(-0.029568511899906544, -0.002071609516644193),
      c(0.02571758758200881, -0.004934313208584102),
    ],
  ]
  let expected_b_z = [
    [
      c(43.532894651296736, 3.0709782232077227),
      c(12.553149339797047, 1.2299210418226698),
    ],
    [
      c(71.9939788940042, -25.848993537560393),
      c(90.91315518345175, -20.315113725628173),
    ],
  ]
  let expected_b_y = [
    [
      c(0.029834530496071675, -0.0030146606822564477),
      c(-0.003965125834591919, -0.0008733897001239846),
    ],
    [
      c(-0.02399939369952759, 0.005507229291049488),
      c(0.013796297901576235, 0.0026471157880345814),
    ],
  ]
  let expected_cascade = [
    [
      c(0.19410650954098999, 0.10419634917876965),
      c(0.005625862368536708, -0.0021189480892468394),
    ],
    [
      c(0.4853256814627814, -0.0007588843123026087),
      c(0.2439671916681146, -0.09449690824909804),
    ],
  ]
  let expected_a_renorm = [
    [
      c(0.006857591630360722, 0.102075238636108),
      c(0.05012124485487755, -0.02766515024092455),
    ],
    [
      c(0.7288048811054969, 0.22279065446893975),
      c(-0.2867887108165455, 0.07182986067156048),
    ],
  ]
  let expected_b_renorm = [
    [
      c(-0.32821720495776074, 0.044646066339841084),
      c(0.098555564407853, 0.018535727598746023),
    ],
    [
      c(0.5882819054244001, -0.15427536210418336),
      c(0.06340564291355832, -0.10736893945121814),
    ],
  ]
  assert_block_close(
    unwrap_network(network_a.to_z()).matrix_at(0).unwrap(),
    expected_a_z,
    1.0e-9,
  )
  assert_block_close(
    unwrap_network(network_a.to_y()).matrix_at(0).unwrap(),
    expected_a_y,
    1.0e-9,
  )
  assert_block_close(
    unwrap_network(network_b.to_z()).matrix_at(0).unwrap(),
    expected_b_z,
    1.0e-9,
  )
  assert_block_close(
    unwrap_network(network_b.to_y()).matrix_at(0).unwrap(),
    expected_b_y,
    1.0e-9,
  )
  assert_block_close(
    unwrap_network(network_a.cascade(network_b)).matrix_at(0).unwrap(),
    expected_cascade,
    1.0e-9,
  )
  assert_block_close(
    unwrap_network(network_a.renormalize(75.0)).matrix_at(0).unwrap(),
    expected_a_renorm,
    1.0e-9,
  )
  assert_block_close(
    unwrap_network(network_b.renormalize(75.0)).matrix_at(0).unwrap(),
    expected_b_renorm,
    1.0e-9,
  )
}

///|
test "gain circles: complex S matrix uses conjugated center and matches available_gain" {
  let z = c(0.0, 0.0)
  // Unilateral complex S11 = 0.5i, S21 = 2: max available gain is 16/3 (~7.27 dB)
  // at conjugate match Gamma_S = S11* = -0.5i.
  let unilateral_complex = [[c(0.0, 0.5), z], [c(2.0, 0.0), z]]
  let max_gain_db = 7.269987279362624
  match
    @moonbit-touchstone.available_gain_circle(unilateral_complex, max_gain_db) {
    Ok(circle) => {
      assert_complex_close(circle.center, c(0.0, -0.5), 1.0e-9)
      assert_close(circle.radius, 0.0, 1.0e-6)
      match
        @moonbit-touchstone.available_gain(unilateral_complex, circle.center) {
        Ok(g) => {
          let g_db = 10.0 * @math.log10(g)
          assert_close(g_db, max_gain_db, 1.0e-6)
        }
        Err(message) => fail(message)
      }
    }
    Err(message) => fail(message)
  }
  // General complex 2-port: every sampled point on available/power gain circles
  // must achieve the requested target gain.
  let s = [[c(0.2, 0.3), c(0.05, -0.08)], [c(1.8, -0.9), c(-0.15, 0.25)]]
  let target_db = 4.0
  let target_lin = @math.pow(10.0, target_db / 10.0)
  let ga_circle = match
    @moonbit-touchstone.available_gain_circle(s, target_db) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let gp_circle = match @moonbit-touchstone.power_gain_circle(s, target_db) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let s11 = s[0][0]
  let s12 = s[0][1]
  let s21 = s[1][0]
  let s22 = s[1][1]
  let one = c(1.0, 0.0)
  for angle in [0.0, 1.0, 2.5, 4.0] {
    let gs = ga_circle.center +
      @moonbit-touchstone.Complex::from_polar(ga_circle.radius, angle)
    match @moonbit-touchstone.available_gain(s, gs) {
      Ok(g) => assert_close(g, target_lin, 1.0e-9)
      Err(message) => fail(message)
    }
    let gl = gp_circle.center +
      @moonbit-touchstone.Complex::from_polar(gp_circle.radius, angle)
    let denom = one - s22 * gl
    let gamma_in = s11 + s12 * s21 * gl / denom
    let gp = (1.0 - gl.abs_sq()) *
      s21.abs_sq() /
      (denom.abs_sq() * (1.0 - gamma_in.abs_sq()))
    assert_close(gp, target_lin, 1.0e-9)
  }
}

///|
test "Touchstone 1.0 normalizes Y/Z/H/G by R while Touchstone 2.0 keeps physical units" {
  // L network at R = 50:
  // Z = [[100, 50], [50, 50]] ohm -> v1.0 normalized z = [[2, 1], [1, 1]]
  // Y = [[0.02, -0.02], [-0.02, 0.04]] S -> v1.0 normalized y = [[1, -1], [-1, 2]]
  // H = [[50, 1], [-1, 0.02]] -> v1.0 normalized h = [[1, 1], [-1, 1]]
  // G = [[0.01, -0.5], [0.5, 25]] -> v1.0 normalized g = [[0.5, -0.5], [0.5, 0.5]]
  let v1_z = unwrap_network(
    @moonbit-touchstone.parse_s2p("# GHz Z RI R 50\n1.0  2 0  1 0  1 0  1 0\n"),
  )
  assert_complex_close(v1_z.param_at(0, 0, 0).unwrap(), c(100.0, 0.0), 1.0e-9)
  assert_complex_close(v1_z.param_at(0, 0, 1).unwrap(), c(50.0, 0.0), 1.0e-9)
  let v1_z_s = unwrap_network(v1_z.to_s())
  assert_complex_close(v1_z_s.param_at(0, 0, 0).unwrap(), c(0.2, 0.0), 1.0e-9)
  let v1_z_back = unwrap_network(
    @moonbit-touchstone.parse_s2p(v1_z.to_touchstone()),
  )
  assert_complex_close(
    v1_z_back.param_at(0, 0, 0).unwrap(),
    c(100.0, 0.0),
    1.0e-9,
  )
  let v1_y = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz Y RI R 50\n1.0  1 0  -1 0  -1 0  2 0\n",
    ),
  )
  assert_complex_close(v1_y.param_at(0, 0, 0).unwrap(), c(0.02, 0.0), 1.0e-12)
  assert_complex_close(v1_y.param_at(0, 1, 1).unwrap(), c(0.04, 0.0), 1.0e-12)
  let v1_y_back = unwrap_network(
    @moonbit-touchstone.parse_s2p(v1_y.to_touchstone()),
  )
  assert_complex_close(
    v1_y_back.param_at(0, 1, 1).unwrap(),
    c(0.04, 0.0),
    1.0e-12,
  )
  let v1_h = unwrap_network(
    @moonbit-touchstone.parse_s2p("# GHz H RI R 50\n1.0  1 0  -1 0  1 0  1 0\n"),
  )
  assert_complex_close(v1_h.param_at(0, 0, 0).unwrap(), c(50.0, 0.0), 1.0e-9)
  assert_complex_close(v1_h.param_at(0, 1, 1).unwrap(), c(0.02, 0.0), 1.0e-12)
  let v1_h_back = unwrap_network(
    @moonbit-touchstone.parse_s2p(v1_h.to_touchstone()),
  )
  assert_complex_close(
    v1_h_back.param_at(0, 0, 0).unwrap(),
    c(50.0, 0.0),
    1.0e-9,
  )
  assert_complex_close(
    v1_h_back.param_at(0, 1, 1).unwrap(),
    c(0.02, 0.0),
    1.0e-12,
  )
  let v1_g = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz G RI R 50\n1.0  0.5 0  0.5 0  -0.5 0  0.5 0\n",
    ),
  )
  assert_complex_close(v1_g.param_at(0, 0, 0).unwrap(), c(0.01, 0.0), 1.0e-12)
  assert_complex_close(v1_g.param_at(0, 1, 1).unwrap(), c(25.0, 0.0), 1.0e-9)
  let v1_g_back = unwrap_network(
    @moonbit-touchstone.parse_s2p(v1_g.to_touchstone()),
  )
  assert_complex_close(
    v1_g_back.param_at(0, 1, 1).unwrap(),
    c(25.0, 0.0),
    1.0e-9,
  )
  // Touchstone 2.0 stores physical (unnormalized) Y/Z/H/G directly.
  let v2_z_text =
    #|[Version] 2.0
    #|# GHz Z RI R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 1
    #|[Reference] 50 50
    #|[Network Data]
    #|1.0  100 0  50 0  50 0  50 0
    #|[End]
  let v2_z = unwrap_network(@moonbit-touchstone.parse_s2p(v2_z_text))
  assert_complex_close(v2_z.param_at(0, 0, 0).unwrap(), c(100.0, 0.0), 1.0e-9)
  let v2_z_back = unwrap_network(
    @moonbit-touchstone.parse_s2p(v2_z.to_touchstone_v2()),
  )
  assert_complex_close(
    v2_z_back.param_at(0, 0, 0).unwrap(),
    c(100.0, 0.0),
    1.0e-9,
  )
}

///|
test "Touchstone 2.0 [Noise Data] Rn is physical ohms (unnormalized)" {
  let text =
    #|[Version] 2.0
    #|# GHz S MA R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 1
    #|[Number of Noise Frequencies] 1
    #|[Reference] 50 50
    #|[Network Data]
    #|1.0  0.15 -140  8.0 -28  0.02 5  0.14 20
    #|[Noise Data]
    #|1.0  0.0  0.5 0  12.5
    #|[End]
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  assert_eq(network.noise.length(), 1)
  // 12.5 ohm physical Rn in a 50 ohm system -> rn_normalized = 0.25.
  assert_close(network.noise[0].rn_normalized, 0.25, 1.0e-12)
  // F(Gamma_s=0) = 1 + 4 * 0.25 * 0.5^2 / (1 * 1.5^2) = 10/9.
  match network.noise_factor(1.0e9, c(0.0, 0.0)) {
    Ok(f) => assert_close(f, 10.0 / 9.0, 1.0e-12)
    Err(message) => fail(message)
  }
  let v2 = network.to_touchstone_v2()
  assert_true(v2.contains("12.5"), msg=v2)
  let back = unwrap_network(@moonbit-touchstone.parse_s2p(v2))
  assert_close(back.noise[0].rn_normalized, 0.25, 1.0e-12)
}

///|
test "Touchstone 1.0 .s2p trailing noise data parses with normalized Rn" {
  let text =
    #|! Touchstone 1.0 2-port LNA with trailing noise parameters
    #|# GHz S RI R 50
    #|1.0  0.1 0  0.9 0  0.05 0  0.2 0
    #|2.0  0.15 0  0.85 0  0.06 0  0.25 0
    #|! Noise section starts when frequency drops (<= previous frequency)
    #|1.0  1.5  0.3 45  0.18
    #|2.0  1.8  0.35 30  0.20
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  assert_eq(network.point_count(), 2)
  assert_eq(network.noise.length(), 2)
  assert_close(network.noise[0].freq, 1.0e9, 1.0e-3)
  assert_close(network.noise[0].nf_min_db, 1.5, 1.0e-12)
  assert_close(network.noise[0].rn_normalized, 0.18, 1.0e-12)
  assert_close(network.noise[1].freq, 2.0e9, 1.0e-3)
  assert_close(network.noise[1].rn_normalized, 0.20, 1.0e-12)
  // Single-point v1.0 .s2p with noise at the same frequency (f <= prev_f).
  let single_text = "# GHz S RI R 50\n1.0  0.1 0  0.9 0  0.05 0  0.2 0\n1.0  1.5  0.3 45  0.18\n"
  let single = unwrap_network(@moonbit-touchstone.parse_s2p(single_text))
  assert_eq(single.point_count(), 1)
  assert_eq(single.noise.length(), 1)
  assert_close(single.noise[0].rn_normalized, 0.18, 1.0e-12)
  // v1.0 writer preserves trailing noise rows and round-trips.
  let v1_out = network.to_touchstone()
  let v1_back = unwrap_network(@moonbit-touchstone.parse_s2p(v1_out))
  assert_eq(v1_back.point_count(), 2)
  assert_eq(v1_back.noise.length(), 2)
  assert_close(v1_back.noise[0].rn_normalized, 0.18, 1.0e-12)
}

///|
test "time_domain_response rejects excessive FFT size" {
  // f_max = 1 GHz, freq_step_hz = 10 kHz -> k_max = 100,000, requires N = 262,144
  // which exceeds MAX_FFT_SIZE and must return Err instead of OOM/overflow.
  let network = make_s21_network([0.0, 1.0e9], [c(1.0, 0.0), c(1.0, 0.0)])
  assert_true(
    network.time_domain_response(row=1, col=0, freq_step_hz=1.0e4) is Err(_),
  )
  // Extreme Int32-overflow ratio (previously infinite-looped when doubling n).
  let narrow = make_s21_network([5.9e9, 6.0e9], [c(1.0, 0.0), c(1.0, 0.0)])
  assert_true(
    narrow.time_domain_response(row=1, col=0, freq_step_hz=10.0) is Err(_),
  )
  assert_true(
    narrow.time_domain_response(row=1, col=0, freq_step_hz=1.0e-6) is Err(_),
  )
  assert_true(@moonbit-touchstone.MAX_FFT_SIZE == 65536)
}

///|
test "two-port APIs reject 3x2 non-square matrices" {
  let z = c(0.0, 0.0)
  let three_by_two = [
    [c(0.1, 0.0), c(0.2, 0.0)],
    [c(0.3, 0.0), c(0.4, 0.0)],
    [c(0.5, 0.0), c(0.6, 0.0)],
  ]
  assert_true(@moonbit-touchstone.s_to_abcd(three_by_two, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.abcd_to_s(three_by_two, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.s_to_h(three_by_two, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.h_to_s(three_by_two, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.s_to_g(three_by_two, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.g_to_s(three_by_two, 50.0) is Err(_))
  assert_true(@moonbit-touchstone.s_delta(three_by_two) is Err(_))
  assert_true(@moonbit-touchstone.stability(three_by_two) is Err(_))
  assert_true(@moonbit-touchstone.available_gain(three_by_two, z) is Err(_))
  assert_true(@moonbit-touchstone.stability_circles(three_by_two) is Err(_))
  assert_true(
    @moonbit-touchstone.available_gain_circle(three_by_two, 0.0) is Err(_),
  )
  assert_true(
    @moonbit-touchstone.power_gain_circle(three_by_two, 0.0) is Err(_),
  )
  let bad_mm : @moonbit-touchstone.MixedModeS = {
    sdd: three_by_two,
    sdc: [[z, z], [z, z]],
    scd: [[z, z], [z, z]],
    scc: [[z, z], [z, z]],
  }
  assert_true(bad_mm.to_matrix() is Err(_))
}

///|
test "renormalize handles 1-port open and 2-port S21=0; cascade handles S21=0 via Redheffer" {
  // 1-port ideal open (S11 = 1) remains S11 = 1 at any reference impedance.
  let open = unwrap_network(
    @moonbit-touchstone.parse_s1p("# GHz S RI R 50\n1.0  1 0\n"),
  )
  let open_75 = unwrap_network(open.renormalize(75.0))
  assert_complex_close(open_75.param_at(0, 0, 0).unwrap(), c(1.0, 0.0), 1.0e-12)
  // 2-port open switch (S21 = 0, S11 = 0.2, S22 = 0.3) renormalizes cleanly
  // via S' = (S - gamma*I)(I - gamma*S)^-1 with gamma = (75-50)/(75+50) = 0.2.
  let open_switch = unwrap_network(
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n1.0  0.2 0  0 0  0 0  0.3 0\n",
    ),
  )
  let sw_75 = unwrap_network(open_switch.renormalize(75.0))
  assert_complex_close(sw_75.param_at(0, 0, 0).unwrap(), c(0.0, 0.0), 1.0e-12)
  assert_complex_close(sw_75.param_at(0, 1, 0).unwrap(), c(0.0, 0.0), 1.0e-12)
  assert_complex_close(
    sw_75.param_at(0, 1, 1).unwrap(),
    c(0.1 / 0.94, 0.0),
    1.0e-12,
  )
  // Redheffer cascade supports S21 = 0 (open switch followed by series resistor).
  let resistor = unwrap_network(
    @moonbit-touchstone.parse_s2p(series_resistor_text()),
  )
  let cascaded = unwrap_network(open_switch.cascade(resistor))
  assert_complex_close(
    cascaded.param_at(0, 0, 0).unwrap(),
    c(0.2, 0.0),
    1.0e-12,
  )
  assert_complex_close(
    cascaded.param_at(0, 1, 0).unwrap(),
    c(0.0, 0.0),
    1.0e-12,
  )
  // S22 = B22 + B21*A22*B12 / (1 - A22*B11) = 1/3 + (2/3)*0.3*(2/3) / (1 - 0.1) = 13/27.
  assert_complex_close(
    cascaded.param_at(0, 1, 1).unwrap(),
    c(13.0 / 27.0, 0.0),
    1.0e-12,
  )
}

///|
test "complex division and reciprocal avoid overflow and underflow; near-singular inverse fails" {
  let small = c(1.0e-200, 2.0e-200)
  let huge = c(1.0e200, 2.0e200)
  assert_complex_close(small / small, c(1.0, 0.0), 1.0e-12)
  assert_complex_close(huge / huge, c(1.0, 0.0), 1.0e-12)
  assert_complex_close(small.reciprocal(), c(2.0e199, -4.0e199), 1.0e188)
  assert_complex_close(huge.reciprocal(), c(2.0e-201, -4.0e-201), 1.0e-212)
  // Perturbed ideal through: I - S has pivot ~1e-15 (numerically singular).
  let near_singular = [
    [c(1.0e-15, 0.0), c(1.0, 0.0)],
    [c(1.0, 0.0), c(0.0, 0.0)],
  ]
  assert_true(
    @moonbit-touchstone.convert_matrix(
      near_singular,
      @moonbit-touchstone.ParamKind::S,
      @moonbit-touchstone.ParamKind::Z,
      50.0,
    )
    is Err(_),
  )
}

///|
test "input_impedance_at uses per-port reference impedance" {
  let text =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 1
    #|[Reference] 50 75
    #|[Network Data]
    #|1.0  0.3333333333333333 0  0 0  0 0  0.3333333333333333 0
    #|[End]
  let network = unwrap_network(@moonbit-touchstone.parse_s2p(text))
  // Port 1 (z0 = 50): S11 = 1/3 -> Zin = 100 ohm.
  match network.input_impedance_at(0, port=0) {
    Ok(zin) => assert_complex_close(zin, c(100.0, 0.0), 1.0e-9)
    Err(message) => fail(message)
  }
  // Port 2 (z0 = 75): S22 = 1/3 -> Zin = 150 ohm.
  match network.input_impedance_at(0, port=1) {
    Ok(zin) => assert_complex_close(zin, c(150.0, 0.0), 1.0e-9)
    Err(message) => fail(message)
  }
}

///|
test "to_csv disambiguates 10+ ports, to_json preserves refs and noise, v2 omits unused noise header" {
  // 11-port network: S1,11 and S11,1 must have distinct CSV column headers.
  let n = 11
  let zero_mat = Array::makei(n, fn(_) {
    Array::makei(n, fn(_) { c(0.0, 0.0) })
  })
  let net11 : @moonbit-touchstone.Network = {
    ports: n,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs: [1.0e9],
    matrices: [zero_mat],
    noise: [],
    reference_impedances: Array::make(n, 50.0),
    version: @moonbit-touchstone.TouchstoneVersion::V1_0,
    information: [],
    mixed_mode_order: [],
  }
  let csv11 = net11.to_csv()
  assert_true(csv11.contains("s1_11_re,s1_11_im"), msg=csv11)
  assert_true(csv11.contains("s11_1_re,s11_1_im"), msg=csv11)
  // 11-port v2 output must not emit [Number of Noise Frequencies].
  assert_true(
    !net11.to_touchstone_v2().contains("[Number of Noise Frequencies]"),
  )
  // to_json preserves per-port reference_impedances and noise parameters.
  let v2_text =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 1
    #|[Number of Noise Frequencies] 1
    #|[Reference] 50 75
    #|[Network Data]
    #|1.0  0.1 0  0.9 0  0.05 0  0.2 0
    #|[Noise Data]
    #|1.0  1.5  0.3 45  9.0
    #|[End]
  let net2 = unwrap_network(@moonbit-touchstone.parse_s2p(v2_text))
  let json = net2.to_json()
  assert_true(json.contains("\"reference_impedances\":[50,75]"), msg=json)
  assert_true(json.contains("\"noise\":[{"), msg=json)
  assert_true(json.contains("\"nf_min_db\":1.5"), msg=json)
}

///|
test "group_delay_at unwraps two-step interior differences over 180 degrees" {
  // Ideal 1 ns delay line with df = 1/3.6 GHz -> -100 degrees per adjacent step
  // (-200 degrees across lo..hi, which wraps to +160 degrees if unwrapped in one jump).
  let df = 1.0e9 / 3.6
  let freqs = [0.0, df, 2.0 * df]
  let s21s = [
    @moonbit-touchstone.Complex::from_polar_deg(1.0, 0.0),
    @moonbit-touchstone.Complex::from_polar_deg(1.0, -100.0),
    @moonbit-touchstone.Complex::from_polar_deg(1.0, -200.0),
  ]
  let line = make_s21_network(freqs, s21s)
  match line.group_delay_at(1) {
    Ok(tau) => assert_close(tau, 1.0e-9, 1.0e-15)
    Err(message) => fail(message)
  }
}

///|
test "stability mu preserves numerator sign when denominator is zero" {
  let z = c(0.0, 0.0)
  // Unstable unilateral device: |S11| = 2 > 1, S22 = S12 = S21 = 0 -> mu = -inf.
  match @moonbit-touchstone.stability([[c(2.0, 0.0), z], [z, z]]) {
    Ok(fig) => {
      assert_true(fig.mu.is_neg_inf())
      assert_true(!fig.unconditionally_stable)
    }
    Err(message) => fail(message)
  }
  // Borderline |S11| = 1, S22 = S12 = S21 = 0 -> 0/0 = NaN.
  match @moonbit-touchstone.stability([[c(1.0, 0.0), z], [z, z]]) {
    Ok(fig) => {
      assert_true(fig.mu.is_nan())
      assert_true(!fig.unconditionally_stable)
    }
    Err(message) => fail(message)
  }
  // Active device with |S22| = 2 > 1 (origin Gamma_S = 0 is unstable):
  // denom = |S11|^2 - |Delta|^2 = -0.0625 < 0 -> stable region is inside.
  let active_s = [[z, c(0.5, 0.0)], [c(0.5, 0.0), c(2.0, 0.0)]]
  match @moonbit-touchstone.input_stability_circle(active_s) {
    Ok(circle) => {
      assert_complex_close(circle.center, c(-8.0, 0.0), 1.0e-12)
      assert_close(circle.radius, 4.0, 1.0e-12)
      assert_true(circle.stable_inside)
    }
    Err(message) => fail(message)
  }
}

///|
test "parse_touchstone_auto infers standard multi-line .s3p and .s4p files" {
  // Standard Touchstone 1.0 3-port layout: 3 pairs on line 1 (7 tokens),
  // 3 pairs on line 2 (6 tokens), 3 pairs on line 3 (6 tokens).
  let std_s3p =
    #|# GHz S RI R 50
    #|1.0  0 0  0.5 0  0.5 0
    #|     0.5 0  0 0  0.5 0
    #|     0.5 0  0.5 0  0 0
  let s3 = unwrap_network(@moonbit-touchstone.parse_touchstone_auto(std_s3p))
  assert_eq(s3.ports, 3)
  assert_complex_close(s3.param_at(0, 0, 1).unwrap(), c(0.5, 0.0), 1.0e-12)
  // Repo's multi-line 3-port and 4-port fixtures (line 1 has 9 tokens!).
  let splitter = unwrap_network(
    @moonbit-touchstone.parse_touchstone_auto(three_port_splitter_text()),
  )
  assert_eq(splitter.ports, 3)
  let coupler = unwrap_network(
    @moonbit-touchstone.parse_touchstone_auto(four_port_coupler_text()),
  )
  assert_eq(coupler.ports, 4)
  assert_coupler_matrix(coupler, 1.0e-12)
}

///|
test "mixed-unit H<->G inversion and high-reactance ABCD de-embedding stay well-conditioned" {
  // Valid MOSFET-like H matrix with mixed units (H11 = 1 Mohm, H22 = 0.1 uS, det = 0.1):
  // global max_entry pivot threshold falsely rejected H22 = 1e-7 <= 1e6 * 1e-12.
  let h = [[c(1.0e6, 0.0), c(0.0, 0.0)], [c(100.0, 0.0), c(1.0e-7, 0.0)]]
  let g = match
    @moonbit-touchstone.convert_matrix(
      h,
      @moonbit-touchstone.ParamKind::H,
      @moonbit-touchstone.ParamKind::G,
      50.0,
    ) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_complex_close(g[0][0], c(1.0e-6, 0.0), 1.0e-15)
  assert_complex_close(g[0][1], c(0.0, 0.0), 1.0e-15)
  assert_complex_close(g[1][0], c(-1.0e3, 0.0), 1.0e-6)
  assert_complex_close(g[1][1], c(1.0e7, 0.0), 1.0e-3)
  // High-impedance series fixture (Z = 1e13 ohm -> ABCD = [[1, 1e13], [0, 1]], det = 1):
  // global max_entry pivot threshold falsely rejected pivot 1 <= 1e13 * 1e-12.
  let abcd_high = [[c(1.0, 0.0), c(1.0e13, 0.0)], [c(0.0, 0.0), c(1.0, 0.0)]]
  let fixture_s = match @moonbit-touchstone.abcd_to_s(abcd_high, 50.0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let fixture : @moonbit-touchstone.Network = {
    ports: 2,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs: [1.0e9],
    matrices: [fixture_s],
    noise: [],
    reference_impedances: [50.0, 50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V1_0,
    information: [],
    mixed_mode_order: [],
  }
  let through = unwrap_network(
    @moonbit-touchstone.parse_s2p(through_text(50.0)),
  )
  let total = unwrap_network(fixture.cascade(through))
  let recovered = unwrap_network(total.deembed_left(fixture))
  assert_complex_close(
    recovered.param_at(0, 1, 0).unwrap(),
    c(1.0, 0.0),
    1.0e-3,
  )
}

///|
test "gain circles reject S21 = 0 devices instead of returning phantom gain" {
  let z = c(0.0, 0.0)
  let isolated = [[c(0.5, 0.0), z], [z, c(0.5, 0.0)]]
  assert_true(
    @moonbit-touchstone.available_gain_circle(isolated, 20.0) is Err(_),
  )
  assert_true(@moonbit-touchstone.power_gain_circle(isolated, 20.0) is Err(_))
}

///|
test "convert_matrix, s_to_abcd and abcd_to_s reject non-positive z0" {
  let s = [[c(0.2, 0.0), c(0.4, 0.0)], [c(0.4, 0.0), c(-0.2, 0.0)]]
  let abcd = [[c(1.0, 0.0), c(50.0, 0.0)], [c(0.0, 0.0), c(1.0, 0.0)]]
  assert_true(@moonbit-touchstone.s_to_abcd(s, 0.0) is Err(_))
  assert_true(@moonbit-touchstone.s_to_abcd(s, -50.0) is Err(_))
  assert_true(@moonbit-touchstone.abcd_to_s(abcd, 0.0) is Err(_))
  assert_true(@moonbit-touchstone.abcd_to_s(abcd, -50.0) is Err(_))
  assert_true(
    @moonbit-touchstone.convert_matrix(
      s,
      @moonbit-touchstone.ParamKind::S,
      @moonbit-touchstone.ParamKind::Z,
      0.0,
    )
    is Err(_),
  )
  assert_true(
    @moonbit-touchstone.convert_matrix(
      s,
      @moonbit-touchstone.ParamKind::S,
      @moonbit-touchstone.ParamKind::Y,
      -50.0,
    )
    is Err(_),
  )
}

///|
test "Touchstone 2.1 parses and round-trips preserving version, per-port refs, and noise" {
  // Based on IBIS Touchstone 2.1 Specification Example 18.
  let v21_text =
    #|! 2-port network, S-parameter and noise data
    #|[Version] 2.1
    #|#
    #|[Number of Ports] 2
    #|[Two-Port Data Order] 21_12
    #|[Number of Frequencies] 2
    #|[Number of Noise Frequencies] 2
    #|[Reference] 50 25.0
    #|[Network Data]
    #|2  0.95  -26 3.57 157 0.04 76 0.66 -14
    #|22 0.60 -144 1.30  40 0.14 40 0.56 -85
    #|[Noise Data]
    #|4  0.7 0.64  69 19
    #|18 2.7 0.46 -33 20
    #|[End]
  let net = unwrap_network(@moonbit-touchstone.parse_touchstone_auto(v21_text))
  assert_eq(net.version, @moonbit-touchstone.TouchstoneVersion::V2_1)
  assert_eq(net.version.name(), "2.1")
  assert_eq(net.ports, 2)
  assert_eq(net.point_count(), 2)
  assert_close(net.freq_at(0).unwrap(), 2.0e9, 1.0e-3)
  assert_close(net.freq_at(1).unwrap(), 22.0e9, 1.0e-3)
  assert_eq(net.reference_impedances, [50.0, 25.0])
  assert_eq(net.noise.length(), 2)
  assert_close(net.noise[0].rn_normalized, 19.0 / 50.0, 1.0e-12)
  assert_close(net.noise[1].rn_normalized, 20.0 / 50.0, 1.0e-12)
  // Writing back preserves [Version] 2.1, per-port [Reference], data, and noise.
  let written = net.to_touchstone_v2(format=@moonbit-touchstone.DataFormat::MA)
  assert_true(written.has_prefix("[Version] 2.1\n"), msg=written)
  assert_true(written.contains("[Reference] 50 25\n"), msg=written)
  let back = unwrap_network(@moonbit-touchstone.parse_touchstone_auto(written))
  assert_eq(back.version, @moonbit-touchstone.TouchstoneVersion::V2_1)
  assert_eq(back.reference_impedances, [50.0, 25.0])
  assert_complex_close(
    back.param_at(0, 1, 0).unwrap(),
    net.param_at(0, 1, 0).unwrap(),
    1.0e-9,
  )
  assert_close(back.noise[0].rn_normalized, 19.0 / 50.0, 1.0e-9)
  assert_close(back.noise[1].rn_normalized, 20.0 / 50.0, 1.0e-9)
  // Existing 2.0 path stays unchanged and writes [Version] 2.0.
  let v20_text =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Number of Frequencies] 1
    #|[Network Data]
    #|1.0 0.25 0
    #|[End]
  let net20 = unwrap_network(@moonbit-touchstone.parse_s1p(v20_text))
  assert_eq(net20.version, @moonbit-touchstone.TouchstoneVersion::V2_0)
  assert_true(net20.to_touchstone_v2().has_prefix("[Version] 2.0\n"))
  // Checked writer can explicitly upgrade version to 2.1.
  let upgraded = match
    net20.to_touchstone_v2_checked(
      version=@moonbit-touchstone.TouchstoneVersion::V2_1,
    ) {
    Ok(s) => s
    Err(message) => fail(message)
  }
  assert_true(upgraded.has_prefix("[Version] 2.1\n"))
  assert_eq(
    unwrap_network(@moonbit-touchstone.parse_s1p(upgraded)).version,
    @moonbit-touchstone.TouchstoneVersion::V2_1,
  )
}

///|
test "Touchstone 1.1 per-port option-line reference resistances (TSIRD 5.1)" {
  let v11_two =
    #|! Per-port option-line references per Touchstone 2.1 spec TSIRD 5.1
    #|# S GHz RI R 50.0 75.0
    #|1.0  0.3333333333333333 0  0 0  0 0  0.3333333333333333 0
  let net = unwrap_network(@moonbit-touchstone.parse_touchstone_auto(v11_two))
  assert_eq(net.version, @moonbit-touchstone.TouchstoneVersion::V1_1)
  assert_eq(net.reference_impedances, [50.0, 75.0])
  match net.input_impedance_at(0, port=0) {
    Ok(z) => assert_complex_close(z, c(100.0, 0.0), 1.0e-9)
    Err(message) => fail(message)
  }
  match net.input_impedance_at(0, port=1) {
    Ok(z) => assert_complex_close(z, c(150.0, 0.0), 1.0e-9)
    Err(message) => fail(message)
  }
  // Round-trips into Touchstone 2.0/2.1 [Reference].
  let v2 = net.to_touchstone_v2()
  assert_true(v2.contains("[Reference] 50 75\n"), msg=v2)
  let back = unwrap_network(@moonbit-touchstone.parse_s2p(v2))
  assert_eq(back.reference_impedances, [50.0, 75.0])
  // Touchstone 1.1 requires R n1 ... np at the end of the option line.
  assert_true(
    @moonbit-touchstone.parse_s2p(
      "# S R 50 75 GHz RI\n1.0  0 0  0 0  0 0  0 0\n",
    )
    is Err(_),
  )
  // Wrong number of per-port R values is rejected with line number.
  match
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50 75 100\n1.0  0 0  0 0  0 0  0 0\n",
    ) {
    Ok(_) => fail("expected port-count mismatch error")
    Err(message) => assert_true(message.contains("line 1"), msg=message)
  }
  // Touchstone 2.0/2.1 forbids per-port option-line R (must use [Reference]).
  let v21_bad_opt =
    #|[Version] 2.1
    #|# GHz S RI R 50 75
    #|[Number of Ports] 2
    #|[Network Data]
    #|1.0  0 0  0 0  0 0  0 0
    #|[End]
  match @moonbit-touchstone.parse_s2p(v21_bad_opt) {
    Ok(_) => fail("expected error for per-port R on v2.1 option line")
    Err(message) =>
      assert_true(
        message.contains("line 2") && message.contains("[Reference]"),
        msg=message,
      )
  }
}

///|
test "Touchstone [Begin Information] metadata round-trips and unknown header keywords are skipped" {
  let text =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 1
    #|[Vendor Extension] custom_tag 42
    #|continued_vendor_payload
    #|[Begin Information]
    #|measured on VNA channel 1
    #|Author: Lab Team
    #|Calibration = SOLT
    #|[Date] 2026-12-30
    #|[Notes]
    #|Room temp 25 C
    #|Port power -10 dBm
    #|[End Information]
    #|[Network Data]
    #|1.0  0.1 0  0.9 0  0.8 0  0.2 0
    #|[End]
  let net = unwrap_network(@moonbit-touchstone.parse_touchstone_auto(text))
  assert_eq(net.version, @moonbit-touchstone.TouchstoneVersion::V2_1)
  assert_eq(net.information.length(), 5)
  assert_eq(net.information[0], ("", "measured on VNA channel 1"))
  assert_eq(net.information_get("author"), Some("Lab Team"))
  assert_eq(net.information_get("CALIBRATION"), Some("SOLT"))
  assert_eq(net.information_get("Date"), Some("2026-12-30"))
  assert_eq(
    net.information_get("Notes"),
    Some("Room temp 25 C\nPort power -10 dBm"),
  )
  assert_eq(net.information_get("missing"), None)
  // Round-trip via v2 writer preserves all information metadata verbatim.
  let written = match net.to_touchstone_v2_checked() {
    Ok(s) => s
    Err(message) => fail(message)
  }
  assert_true(written.contains("[Begin Information]\n"), msg=written)
  assert_true(written.contains("[Date] 2026-12-30\n"), msg=written)
  assert_true(written.contains("[End Information]\n"), msg=written)
  let back = unwrap_network(@moonbit-touchstone.parse_touchstone_auto(written))
  assert_eq(back.information, net.information)
  assert_complex_close(back.param_at(0, 1, 0).unwrap(), c(0.9, 0.0), 1.0e-12)
  // Unknown keyword in v2.0 header is also skipped cleanly.
  let v20_unknown =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Wavelength] 3
    #|[Network Data]
    #|1.0 0.25 0
    #|[End]
  let net20 = unwrap_network(@moonbit-touchstone.parse_s1p(v20_unknown))
  assert_complex_close(net20.param_at(0, 0, 0).unwrap(), c(0.25, 0.0), 1.0e-12)
  // Unknown keyword inside [Network Data] still fails with a line number.
  let unknown_in_data =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Network Data]
    #|[Unknown Section] foo
    #|1.0 0.25 0
    #|[End]
  match @moonbit-touchstone.parse_s1p(unknown_in_data) {
    Ok(_) => fail("expected error for unknown keyword inside [Network Data]")
    Err(message) => assert_true(message.contains("line 5"), msg=message)
  }
  // Unclosed [Begin Information] returns an error citing the opening line.
  let unclosed_info =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Begin Information]
    #|[Date] 2026-12-30
    #|[Network Data]
    #|1.0 0.25 0
    #|[End]
  match @moonbit-touchstone.parse_s1p(unclosed_info) {
    Ok(_) => fail("expected unclosed [Begin Information] error")
    Err(message) =>
      assert_true(
        message.contains("unclosed [Begin Information]") &&
        message.contains("line 4"),
        msg=message,
      )
  }
}

///|
test "Touchstone [Mixed-Mode Order] parses, converts with mixed_mode, and round-trips" {
  let d = fn(a, b) {
    @moonbit-touchstone.MixedModeDescriptor::Differential(a, b)
  }
  let cm = fn(a, b) { @moonbit-touchstone.MixedModeDescriptor::Common(a, b) }
  let se = fn(a) { @moonbit-touchstone.MixedModeDescriptor::SingleEnded(a) }
  // 4-port hybrid coupler converted to non-default pairing [D1,3, C1,3, D2,4, C2,4].
  let coupler = unwrap_network(
    @moonbit-touchstone.parse_s4p(four_port_coupler_text()),
  )
  let order4 = [d(1, 3), cm(1, 3), d(2, 4), cm(2, 4)]
  let mm4 = match coupler.to_mixed_mode(order4) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_true(mm4.is_mixed_mode())
  assert_eq(mm4.mixed_mode_order, order4)
  // Write v2.1 with [Mixed-Mode Order], parse back, and verify round-trip.
  let v21 = match
    mm4.to_touchstone_v2_checked(
      version=@moonbit-touchstone.TouchstoneVersion::V2_1,
    ) {
    Ok(s) => s
    Err(message) => fail(message)
  }
  assert_true(v21.contains("[Mixed-Mode Order] D1,3 C1,3 D2,4 C2,4\n"), msg=v21)
  let reparsed = unwrap_network(@moonbit-touchstone.parse_touchstone_auto(v21))
  assert_true(reparsed.is_mixed_mode())
  assert_eq(reparsed.mixed_mode_order, order4)
  // Recovering single-ended S matches the original coupler to < 1e-12.
  let back_se = match reparsed.to_single_ended() {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_true(!back_se.is_mixed_mode())
  assert_coupler_matrix(back_se, 1.0e-12)
  // mixed_mode_at on an already-mixed-mode network extracts blocks directly
  // without double-transforming: compare standard [D1,2, D3,4, C1,2, C3,4].
  let std_order = [d(1, 2), d(3, 4), cm(1, 2), cm(3, 4)]
  let mm_std = match coupler.to_mixed_mode(std_order) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let from_se = match coupler.mixed_mode_at(0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let from_mm = match mm_std.mixed_mode_at(0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_block_close(from_mm.sdd, from_se.sdd, 1.0e-12)
  assert_block_close(from_mm.sdc, from_se.sdc, 1.0e-12)
  assert_block_close(from_mm.scd, from_se.scd, 1.0e-12)
  assert_block_close(from_mm.scc, from_se.scc, 1.0e-12)
  // Permuted mixed-mode order [D1,2, C1,2, D3,4, C3,4] yields the same blocks.
  let perm_order = [d(1, 2), cm(1, 2), d(3, 4), cm(3, 4)]
  let mm_perm = match coupler.to_mixed_mode(perm_order) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let from_perm = match mm_perm.mixed_mode_at(0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_block_close(from_perm.sdd, from_se.sdd, 1.0e-12)
  assert_block_close(from_perm.sdc, from_se.sdc, 1.0e-12)
  assert_block_close(from_perm.scd, from_se.scd, 1.0e-12)
  assert_block_close(from_perm.scc, from_se.scc, 1.0e-12)
  // Generalized 3-port mixed-mode [D1,2, S3, C1,2] S/Y/Z consistency on a
  // non-singular complex 3-port network (also checks Y_mm * Z_mm = I).
  let lossy3_text =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 3
    #|[Number of Frequencies] 1
    #|[Reference] 50 50 50
    #|[Network Data]
    #|1.0  0.1 0.05  0.4 -0.1  0.3 0.02
    #|     0.4 -0.1  0.1 0.05  0.2 -0.05
    #|     0.3 0.02  0.2 -0.05 0.15 -0.08
    #|[End]
  let lossy3 = unwrap_network(@moonbit-touchstone.parse_s3p(lossy3_text))
  let order3 = [d(1, 2), se(3), cm(1, 2)]
  let s_mm3 = match lossy3.to_mixed_mode(order3) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let z_mm3_via_se = match unwrap_network(lossy3.to_z()).to_mixed_mode(order3) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let z_mm3_direct = unwrap_network(s_mm3.to_z())
  for r in 0..<3 {
    for col in 0..<3 {
      assert_complex_close(
        z_mm3_direct.param_at(0, r, col).unwrap(),
        z_mm3_via_se.param_at(0, r, col).unwrap(),
        1.0e-9,
      )
    }
  }
  let y_mm3 = unwrap_network(s_mm3.to_y())
  // Verify Touchstone 2.1 Appendix A identity: Y_mm * Z_mm = I.
  let ym = y_mm3.matrix_at(0).unwrap()
  let zm = z_mm3_direct.matrix_at(0).unwrap()
  for r in 0..<3 {
    for col in 0..<3 {
      let mut prod = c(0.0, 0.0)
      for k in 0..<3 {
        prod = prod + ym[r][k] * zm[k][col]
      }
      let expected = if r == col { c(1.0, 0.0) } else { c(0.0, 0.0) }
      assert_complex_close(prod, expected, 1.0e-9)
    }
  }
  let back_s3 = unwrap_network(y_mm3.to_s())
  for r in 0..<3 {
    for col in 0..<3 {
      assert_complex_close(
        back_s3.param_at(0, r, col).unwrap(),
        s_mm3.param_at(0, r, col).unwrap(),
        1.0e-9,
      )
    }
  }
  // Matrix-level generalized API round-trips cleanly.
  let s3_mat = lossy3.matrix_at(0).unwrap()
  let mm3_mat = match
    @moonbit-touchstone.s_to_mixed_mode_ordered(s3_mat, order3) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let se3_mat = match
    @moonbit-touchstone.mixed_mode_ordered_to_s(mm3_mat, order3) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  for r in 0..<3 {
    for col in 0..<3 {
      assert_complex_close(se3_mat[r][col], s3_mat[r][col], 1.0e-12)
    }
  }
  // Multi-line [Mixed-Mode Order] + 6-port Y-parameter file (Touchstone 2.1 Example 17).
  let ex17 =
    #|[Version] 2.1
    #|# MHz Y RI R 50
    #|[Number of Ports] 6
    #|[Number of Frequencies] 1
    #|[Reference] 50 75 75 50 0.01 0.01
    #|[Mixed-Mode Order]
    #|D2,3 D6,5
    #|C2,3 C6,5 S4 S1
    #|[Network Data]
    #|5.00 8.0  9.0  2.0  -1.0  3.0 -2.0  1.0  3.0  1.0  0.1  0.2 -0.2
    #|     2.0 -1.0  7.0   7.0  1.8 -2.0 -1.0 -1.0 -0.5  0.5  0.2 -0.1
    #|     3.0 -2.0  1.8  -2.0  5.8  6.0  1.2  0.8  0.9  0.7  0.3 -0.5
    #|     1.0  3.0 -1.0  -1.0  1.2  0.8  6.3  8.0  2.0 -0.5  1.5  0.6
    #|     1.0  0.1 -0.5   0.5  0.9  0.7  2.0 -0.5  4.7 -6.0 -1.0  2.0
    #|     0.2 -0.2  0.2  -0.1  0.3 -0.5  1.5  0.6 -1.0  2.0  5.5 -7.0
    #|[End]
  let net6 = unwrap_network(@moonbit-touchstone.parse_touchstone_auto(ex17))
  assert_eq(net6.ports, 6)
  assert_eq(net6.kind, @moonbit-touchstone.ParamKind::Y)
  assert_eq(net6.reference_impedances, [50.0, 75.0, 75.0, 50.0, 0.01, 0.01])
  assert_eq(net6.mixed_mode_order, [
    d(2, 3),
    d(6, 5),
    cm(2, 3),
    cm(6, 5),
    se(4),
    se(1),
  ])
  let se6 = unwrap_network(net6.to_single_ended())
  let mm6_again = unwrap_network(se6.to_mixed_mode(net6.mixed_mode_order))
  for r in 0..<6 {
    for col in 0..<6 {
      assert_complex_close(
        mm6_again.param_at(0, r, col).unwrap(),
        net6.param_at(0, r, col).unwrap(),
        1.0e-12,
      )
    }
  }
  // Single-ended-only operations reject mixed-mode networks clearly.
  assert_true(mm4.renormalize(75.0) is Err(_))
  assert_true(mm4.select_ports([0, 1]) is Err(_))
  // Invalid [Mixed-Mode Order] cases produce line-numbered errors.
  let bad_pair =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Mixed-Mode Order] D1,2 S2
    #|[Network Data]
    #|1.0 0 0 0 0 0 0 0 0
    #|[End]
  assert_true(@moonbit-touchstone.parse_s2p(bad_pair) is Err(_))
  let bad_ref_pair =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Reference] 50 75
    #|[Mixed-Mode Order] D1,2 C1,2
    #|[Network Data]
    #|1.0 0 0 0 0 0 0 0 0
    #|[End]
  match @moonbit-touchstone.parse_s2p(bad_ref_pair) {
    Ok(_) => fail("expected mismatched pair reference error")
    Err(message) =>
      assert_true(
        message.contains("line 5") && message.contains("equal reference"),
        msg=message,
      )
  }
  let bad_h_mm =
    #|[Version] 2.1
    #|# GHz H RI R 50
    #|[Number of Ports] 2
    #|[Mixed-Mode Order] D1,2 C1,2
    #|[Network Data]
    #|1.0 0 0 0 0 0 0 0 0
    #|[End]
  assert_true(@moonbit-touchstone.parse_s2p(bad_h_mm) is Err(_))
}

///|
test "Touchstone per-port [Reference] multi-line round-trip, complex rejection, and checked writer" {
  // Multi-line [Reference] (IBIS Touchstone 2.1 Examples 4 & 7).
  let multiline_ref =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 4
    #|[Reference]
    #|50 75
    #|0.01 100
    #|[Number of Frequencies] 1
    #|[Matrix Format] Lower
    #|[Network Data]
    #|1.0  0.1 0
    #|     0.2 0  0.3 0
    #|     0.0 0  0.0 0  0.4 0
    #|     0.0 0  0.0 0  0.0 0  0.5 0
    #|[End]
  let net = unwrap_network(
    @moonbit-touchstone.parse_touchstone_auto(multiline_ref),
  )
  assert_eq(net.reference_impedances, [50.0, 75.0, 0.01, 100.0])
  assert_true(!net.has_uniform_reference())
  let written = match
    net.to_touchstone_v2_checked(
      matrix_format=@moonbit-touchstone.MatrixFormat::Lower,
    ) {
    Ok(s) => s
    Err(message) => fail(message)
  }
  assert_true(written.contains("[Reference] 50 75 0.01 100\n"), msg=written)
  let back = unwrap_network(@moonbit-touchstone.parse_touchstone_auto(written))
  assert_eq(back.reference_impedances, [50.0, 75.0, 0.01, 100.0])
  // Complex [Reference] values are rejected per Touchstone 2.0/2.1 spec.
  let complex_pair =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Reference] 50 0 75 -10
    #|[Network Data]
    #|1.0 0 0 0 0 0 0 0 0
    #|[End]
  match @moonbit-touchstone.parse_s2p(complex_pair) {
    Ok(_) => fail("expected complex [Reference] error")
    Err(message) =>
      assert_true(
        message.contains("line 4") && message.contains("complex"),
        msg=message,
      )
  }
  let complex_literal =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Reference] 50+10j 75
    #|[Network Data]
    #|1.0 0 0 0 0 0 0 0 0
    #|[End]
  match @moonbit-touchstone.parse_s2p(complex_literal) {
    Ok(_) => fail("expected complex literal [Reference] error")
    Err(message) =>
      assert_true(
        message.contains("line 4") && message.contains("complex"),
        msg=message,
      )
  }
  // Checked v2 writer rejects disallowed reference and metadata states.
  let bad_neg_ref : @moonbit-touchstone.Network = {
    ..net,
    reference_impedances: [50.0, -75.0, 50.0, 50.0],
  }
  assert_true(bad_neg_ref.to_touchstone_v2_checked() is Err(_))
  let bad_len_ref : @moonbit-touchstone.Network = {
    ..net,
    reference_impedances: [50.0, 75.0],
  }
  assert_true(bad_len_ref.to_touchstone_v2_checked() is Err(_))
  let bad_ver = net.to_touchstone_v2_checked(
    version=@moonbit-touchstone.TouchstoneVersion::V1_0,
  )
  assert_true(bad_ver is Err(_))
  let bad_info : @moonbit-touchstone.Network = {
    ..net,
    information: [("Bad[Key]", "val")],
  }
  assert_true(bad_info.to_touchstone_v2_checked() is Err(_))
}

///|
test "Touchstone strict validation reports line numbers for order, duplicates, and port/data mismatches" {
  // 1. Keyword without [Version] (not allowed in 1.0/1.1).
  match
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n[Number of Ports] 1\n1.0 0 0\n",
    ) {
    Ok(_) => fail("expected error for keyword without [Version]")
    Err(message) => assert_true(message.contains("line 2"), msg=message)
  }
  // 2. [Version] after option line.
  match
    @moonbit-touchstone.parse_s1p(
      "# GHz S RI R 50\n[Version] 2.1\n[Number of Ports] 1\n[Network Data]\n1.0 0 0\n[End]\n",
    ) {
    Ok(_) => fail("expected error for [Version] not first")
    Err(message) => assert_true(message.contains("line 2"), msg=message)
  }
  // 3. Option line after [Number of Ports].
  let opt_after_ports =
    #|[Version] 2.1
    #|[Number of Ports] 1
    #|# GHz S RI R 50
    #|[Network Data]
    #|1.0 0 0
    #|[End]
  match @moonbit-touchstone.parse_s1p(opt_after_ports) {
    Ok(_) => fail("expected error for [Number of Ports] before option line")
    Err(message) => assert_true(message.contains("line 2"), msg=message)
  }
  // 4. Middle header keyword before [Number of Ports].
  let ref_before_ports =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Reference] 50
    #|[Number of Ports] 1
    #|[Network Data]
    #|1.0 0 0
    #|[End]
  match @moonbit-touchstone.parse_s1p(ref_before_ports) {
    Ok(_) => fail("expected error for [Reference] before [Number of Ports]")
    Err(message) =>
      assert_true(
        message.contains("line 3") && message.contains("[Number of Ports]"),
        msg=message,
      )
  }
  // 5. Header keyword after [Network Data].
  let ref_after_data =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Network Data]
    #|1.0 0 0
    #|[Reference] 75
    #|[End]
  match @moonbit-touchstone.parse_s1p(ref_after_data) {
    Ok(_) => fail("expected error for [Reference] after [Network Data]")
    Err(message) => assert_true(message.contains("line 6"), msg=message)
  }
  // 6. [Noise Data] before [Network Data].
  let noise_before_net =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Number of Noise Frequencies] 1
    #|[Noise Data]
    #|1.0 1.5 0.3 45 9.0
    #|[Network Data]
    #|1.0 0 0 1 0 1 0 0 0
    #|[End]
  match @moonbit-touchstone.parse_s2p(noise_before_net) {
    Ok(_) => fail("expected error for [Noise Data] before [Network Data]")
    Err(message) => assert_true(message.contains("line 5"), msg=message)
  }
  // 7. Non-comment content after [End] (TSIRD 4.1).
  let trailing_after_end =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Network Data]
    #|1.0 0 0
    #|[End]
    #|2.0 0 0
  match @moonbit-touchstone.parse_s1p(trailing_after_end) {
    Ok(_) => fail("expected error for content after [End]")
    Err(message) =>
      assert_true(
        message.contains("line 7") && message.contains("[End]"),
        msg=message,
      )
  }
  // 8. Duplicate keywords (Version, Ports, Reference, Matrix Format, Network Data).
  let dup_ref =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Reference] 50
    #|[Reference] 75
    #|[Network Data]
    #|1.0 0 0
    #|[End]
  match @moonbit-touchstone.parse_s1p(dup_ref) {
    Ok(_) => fail("expected duplicate [Reference] error")
    Err(message) =>
      assert_true(
        message.contains("line 5") && message.contains("duplicate"),
        msg=message,
      )
  }
  let dup_ports =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Number of Ports] 1
    #|[Network Data]
    #|1.0 0 0
    #|[End]
  match @moonbit-touchstone.parse_s1p(dup_ports) {
    Ok(_) => fail("expected duplicate [Number of Ports] error")
    Err(message) =>
      assert_true(
        message.contains("line 4") && message.contains("duplicate"),
        msg=message,
      )
  }
  let dup_version =
    #|[Version] 2.1
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Network Data]
    #|1.0 0 0
    #|[End]
  match @moonbit-touchstone.parse_s1p(dup_version) {
    Ok(_) => fail("expected duplicate [Version] error")
    Err(message) =>
      assert_true(
        message.contains("line 2") && message.contains("duplicate"),
        msg=message,
      )
  }
  // 9. [Number of Ports] inconsistent with actual data width (2-port row in 1-port file).
  let port_data_mismatch =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Network Data]
    #|1.0  0.1 0  0.9 0  0.8 0  0.2 0
    #|[End]
  match @moonbit-touchstone.parse_touchstone_auto(port_data_mismatch) {
    Ok(_) => fail("expected port/data width mismatch error")
    Err(message) =>
      assert_true(
        message.contains("line 5") && message.contains("[Number of Ports]"),
        msg=message,
      )
  }
  // 10. [Number of Ports] 2 with 1-port lines and [Number of Frequencies] 3.
  let freq_mismatch =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 3
    #|[Network Data]
    #|1.0 0.1 0
    #|2.0 0.2 0
    #|3.0 0.3 0
    #|[End]
  match @moonbit-touchstone.parse_touchstone_auto(freq_mismatch) {
    Ok(_) => fail("expected frequency count mismatch error")
    Err(message) =>
      assert_true(
        message.contains("line 4") &&
        message.contains("[Number of Frequencies]"),
        msg=message,
      )
  }
  // 11. Missing required [End] and [Number of Noise Frequencies] pairing.
  let missing_end =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Network Data]
    #|1.0 0 0
  assert_true(@moonbit-touchstone.parse_s1p(missing_end) is Err(_))
  let noise_without_count =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Network Data]
    #|1.0 0 0 1 0 1 0 0 0
    #|[Noise Data]
    #|1.0 1.5 0.3 45 9.0
    #|[End]
  match @moonbit-touchstone.parse_s2p(noise_without_count) {
    Ok(_) => fail("expected error for [Noise Data] without count header")
    Err(message) => assert_true(message.contains("line 6"), msg=message)
  }
  // 12. Noise keywords rejected on non-2-port files.
  let noise_on_1port =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Number of Noise Frequencies] 1
    #|[Network Data]
    #|1.0 0 0
    #|[Noise Data]
    #|1.0 1.5 0.3 45 9.0
    #|[End]
  match @moonbit-touchstone.parse_s1p(noise_on_1port) {
    Ok(_) => fail("expected 2-port only error for noise")
    Err(message) => assert_true(message.contains("line 4"), msg=message)
  }
  // 13. Additional duplicates, [End] before [Network Data], zero counts, complex R.
  let end_before_data =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[End]
    #|[Network Data]
    #|1.0 0 0
  match @moonbit-touchstone.parse_s1p(end_before_data) {
    Ok(_) => fail("expected error for [End] before [Network Data]")
    Err(message) => assert_true(message.contains("line 4"), msg=message)
  }
  let dup_matrix_fmt =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Matrix Format] Full
    #|[Matrix Format] Full
    #|[Network Data]
    #|1.0 0 0
    #|[End]
  match @moonbit-touchstone.parse_s1p(dup_matrix_fmt) {
    Ok(_) => fail("expected duplicate [Matrix Format] error")
    Err(message) =>
      assert_true(
        message.contains("line 5") && message.contains("duplicate"),
        msg=message,
      )
  }
  let zero_freq =
    #|[Version] 2.1
    #|# GHz S RI R 50
    #|[Number of Ports] 1
    #|[Number of Frequencies] 0
    #|[Network Data]
    #|1.0 0 0
    #|[End]
  match @moonbit-touchstone.parse_s1p(zero_freq) {
    Ok(_) => fail("expected invalid zero [Number of Frequencies]")
    Err(message) => assert_true(message.contains("line 4"), msg=message)
  }
  match @moonbit-touchstone.parse_s1p("# GHz S RI R 50+10j\n1.0 0 0\n") {
    Ok(_) => fail("expected complex option-line R error")
    Err(message) =>
      assert_true(
        message.contains("line 1") && message.contains("complex"),
        msg=message,
      )
  }
  match @moonbit-touchstone.parse_s1p("# GHz S RI R 50 R 75\n1.0 0 0\n") {
    Ok(_) => fail("expected duplicate R error")
    Err(message) =>
      assert_true(
        message.contains("line 1") && message.contains("duplicate"),
        msg=message,
      )
  }
}

///|
test "TDR impedance profile reproduces known impedance steps and distance axis" {
  // Analytic model 1: 50 ohm feed line of one-way length 0.2 m at
  // v = 2e8 m/s (round-trip delay t0 = 2.0 ns) terminated in a 100 ohm
  // semi-infinite line / load: S11(f) = (1/3) * exp(-j * 2*pi*f * t0).
  let pi = 3.141592653589793
  let df = 0.1e9 // T = 10 ns, N = 512, dt = 19.53125 ps
  let t0 = 2.0e-9
  let v = 2.0e8
  let freqs : Array[Double] = []
  let mats_step : Array[Array[Array[@moonbit-touchstone.Complex]]] = []
  for k in 0..<201 {
    let f = k.to_double() * df
    freqs.push(f)
    let s11 = @moonbit-touchstone.Complex::from_polar(
      1.0 / 3.0,
      -2.0 * pi * f * t0,
    )
    mats_step.push([[s11]])
  }
  let step_net : @moonbit-touchstone.Network = {
    ports: 1,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs,
    matrices: mats_step,
    noise: [],
    reference_impedances: [50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V1_0,
    information: [],
    mixed_mode_order: [],
  }
  let tdr = match step_net.tdr_profile(velocity_m_per_s=v) {
    Ok(p) => p
    Err(message) => fail(message)
  }
  assert_eq(tdr.z0, 50.0)
  assert_eq(tdr.velocity_m_per_s, Some(v))
  let dists = match tdr.distances {
    Some(d) => d
    None => fail("expected distance axis when velocity_m_per_s is given")
  }
  assert_eq(dists.length(), tdr.times.length())
  // Verify pre-step 50 ohm plateau (t in [0.5, 1.5] ns -> d in [0.05, 0.15] m)
  // and post-step 100 ohm plateau (t in [2.5, 4.5] ns -> d in [0.25, 0.45] m).
  // Tolerance accounts for unwindowed 20 GHz finite-bandwidth Gibbs ripple.
  let mut pre_checked = 0
  let mut post_checked = 0
  for i, t in tdr.times {
    assert_close(dists[i], 0.5 * v * t, 1.0e-12)
    if t >= 0.5e-9 && t <= 1.5e-9 {
      assert_close(tdr.impedance[i], 50.0, 1.0)
      pre_checked += 1
    } else if t >= 2.5e-9 && t <= 4.5e-9 {
      assert_close(tdr.impedance[i], 100.0, 2.0)
      post_checked += 1
    }
  }
  assert_true(pre_checked >= 40)
  assert_true(post_checked >= 80)
  // Midpoint impedance (~75 ohm) crossing lies within one sample of d0 = 0.20 m.
  let mut cross_dist = -1.0
  for i in 1..<(tdr.times.length() / 2) {
    if tdr.impedance[i - 1] < 75.0 && tdr.impedance[i] >= 75.0 {
      cross_dist = dists[i]
      break
    }
  }
  assert_close(cross_dist, 0.20, 0.5 * v * tdr.dt * 2.0)
  // Analytic model 2: 50 ohm feed (round-trip 1.5 ns) -> 75 ohm section
  // (round-trip width 2.0 ns) -> 50 ohm termination, exact multi-reflection
  // formula: S11(f) = exp(-j*2*pi*f*1.5ns) * (0.2 - 0.2*exp(-j*2*pi*f*2ns)) /
  //                   (1 - 0.04*exp(-j*2*pi*f*2ns)).
  let mats_bump : Array[Array[Array[@moonbit-touchstone.Complex]]] = []
  for f in freqs {
    let feed = @moonbit-touchstone.Complex::from_polar(
      1.0,
      -2.0 * pi * f * 1.5e-9,
    )
    let sect = @moonbit-touchstone.Complex::from_polar(
      1.0,
      -2.0 * pi * f * 2.0e-9,
    )
    let s11 = feed *
      (c(0.2, 0.0) - sect.scale(0.2)) /
      (c(1.0, 0.0) - sect.scale(0.04))
    mats_bump.push([[s11]])
  }
  let bump_net : @moonbit-touchstone.Network = {
    ..step_net,
    matrices: mats_bump,
  }
  let bump_tdr = match bump_net.tdr_profile() {
    Ok(p) => p
    Err(message) => fail(message)
  }
  assert_true(bump_tdr.distances is None)
  let mut bump_50_before = 0
  let mut bump_75_mid = 0
  let mut bump_50_after = 0
  for i, t in bump_tdr.times {
    if t >= 0.4e-9 && t <= 1.1e-9 {
      assert_close(bump_tdr.impedance[i], 50.0, 1.0)
      bump_50_before += 1
    } else if t >= 2.0e-9 && t <= 3.0e-9 {
      assert_close(bump_tdr.impedance[i], 75.0, 1.5)
      bump_75_mid += 1
    } else if t >= 4.0e-9 && t <= 4.7e-9 {
      assert_close(bump_tdr.impedance[i], 50.0, 1.5)
      bump_50_after += 1
    }
  }
  assert_true(bump_50_before >= 20)
  assert_true(bump_75_mid >= 40)
  assert_true(bump_50_after >= 20)
  // CSV export includes distance column iff velocity was provided.
  let csv_with_dist = tdr.to_csv()
  assert_true(
    csv_with_dist.has_prefix("time_s,distance_m,step,impedance_ohm\n"),
    msg=csv_with_dist,
  )
  let csv_no_dist = bump_tdr.to_csv()
  assert_true(
    csv_no_dist.has_prefix("time_s,step,impedance_ohm\n"),
    msg=csv_no_dist,
  )
  // Boundary/error checks: open-circuit singularity stays non-panicking,
  // invalid velocity / port / mixed-mode return explicit Err.
  let open_mats : Array[Array[Array[@moonbit-touchstone.Complex]]] = []
  for f in freqs {
    let s11 = @moonbit-touchstone.Complex::from_polar(1.0, -2.0 * pi * f * t0)
    open_mats.push([[s11]])
  }
  let open_net : @moonbit-touchstone.Network = {
    ..step_net,
    matrices: open_mats,
  }
  let open_tdr = match open_net.tdr_profile() {
    Ok(p) => p
    Err(message) => fail(message)
  }
  assert_true(open_tdr.to_csv().has_prefix("time_s,step,impedance_ohm\n"))
  assert_true(step_net.tdr_profile(velocity_m_per_s=0.0) is Err(_))
  assert_true(step_net.tdr_profile(velocity_m_per_s=-1.0e8) is Err(_))
  assert_true(step_net.tdr_profile(port=1) is Err(_))
}

///|
test "passivity and causality diagnostics match analytic singular values and energy ratios" {
  let z = c(0.0, 0.0)
  // 1. Exact singular values for 1x1, 2x2, 3x3 (degenerate), 4x4 (unitary),
  // and complex 3x3 constructed from known SVD U * diag(1.25, 0.6, 0.2) * V^H.
  match @moonbit-touchstone.max_singular_value([[c(0.3, -0.4)]]) {
    Ok(s) => assert_close(s, 0.5, 1.0e-12)
    Err(message) => fail(message)
  }
  match
    @moonbit-touchstone.max_singular_value([[z, c(0.0, 2.0)], [c(0.5, 0.0), z]]) {
    Ok(s) => assert_close(s, 2.0, 1.0e-12)
    Err(message) => fail(message)
  }
  let splitter = unwrap_network(
    @moonbit-touchstone.parse_s3p(three_port_splitter_text()),
  )
  match @moonbit-touchstone.max_singular_value(splitter.matrix_at(0).unwrap()) {
    Ok(s) => assert_close(s, 1.0, 1.0e-12)
    Err(message) => fail(message)
  }
  let coupler = unwrap_network(
    @moonbit-touchstone.parse_s4p(four_port_coupler_text()),
  )
  match @moonbit-touchstone.max_singular_value(coupler.matrix_at(0).unwrap()) {
    Ok(s) => assert_close(s, 1.0, 1.0e-12)
    Err(message) => fail(message)
  }
  // Complex unitary U (phase-rotated DFT-like) * diag(1.25, 0.6, 0.2) * V^H:
  // Use simple complex orthonormal U = [[1/sqrt(2), 1/sqrt(2), 0], [i/sqrt(2), -i/sqrt(2), 0], [0, 0, i]].
  let inv_s2 = 1.0 / @math.pow(2.0, 0.5)
  let u = [
    [c(inv_s2, 0.0), c(inv_s2, 0.0), z],
    [c(0.0, inv_s2), c(0.0, -inv_s2), z],
    [z, z, c(0.0, 1.0)],
  ]
  let sigmas = [1.25, 0.6, 0.2]
  // Build A = U * diag(sigmas) * U^H (Hermitian-phase-rotated, exact sigma_max = 1.25).
  let a3 : Array[Array[@moonbit-touchstone.Complex]] = Array::makei(3, fn(i) {
    Array::makei(3, fn(j) {
      let mut sum = z
      for k in 0..<3 {
        sum = sum + (u[i][k] * u[j][k].conj()).scale(sigmas[k])
      }
      sum
    })
  })
  match @moonbit-touchstone.max_singular_value(a3) {
    Ok(s) => assert_close(s, 1.25, 1.0e-12)
    Err(message) => fail(message)
  }
  // Scaling protects against overflow and underflow.
  let huge = [
    [c(1.0e200, 0.0), z, z],
    [z, c(0.5e200, 0.0), z],
    [z, z, c(0.2e200, 0.0)],
  ]
  match @moonbit-touchstone.max_singular_value(huge) {
    Ok(s) => assert_close(s / 1.0e200, 1.0, 1.0e-12)
    Err(message) => fail(message)
  }
  // 2. Structured passivity diagnostic report on passive & active sweeps.
  let inv_sqrt2 = 1.0 / @math.pow(2.0, 0.5)
  let passive_net : @moonbit-touchstone.Network = {
    ports: 2,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs: [1.0e9, 2.0e9],
    matrices: [
      [[z, c(0.5, 0.0)], [c(0.5, 0.0), z]], // 6 dB atten: sigma_max = 0.5
      [[z, c(inv_sqrt2, 0.0)], [c(inv_sqrt2, 0.0), z]], // 3 dB atten: sigma_max = 1/sqrt(2)
    ],
    noise: [],
    reference_impedances: [50.0, 50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V1_0,
    information: [],
    mixed_mode_order: [],
  }
  let p_rep = match passive_net.diagnose_passivity() {
    Ok(r) => r
    Err(message) => fail(message)
  }
  assert_true(p_rep.passed)
  assert_eq(p_rep.points_checked, 2)
  assert_eq(p_rep.violation_count, 0)
  assert_eq(p_rep.worst_freq_hz, 2.0e9)
  assert_close(p_rep.worst_max_singular_value, inv_sqrt2, 1.0e-12)
  assert_close(p_rep.min_margin, 1.0 - inv_sqrt2, 1.0e-12)
  // Violating sweep: sigma_max = [0.8, 1.35, 1.10].
  let active_net : @moonbit-touchstone.Network = {
    ..passive_net,
    freqs: [1.0e9, 2.0e9, 3.0e9],
    matrices: [
      [[z, c(0.8, 0.0)], [c(0.8, 0.0), z]],
      [[z, c(0.2, 0.0)], [c(1.35, 0.0), z]],
      [[z, c(0.1, 0.0)], [c(1.1, 0.0), z]],
    ],
  }
  let a_rep = match active_net.diagnose_passivity() {
    Ok(r) => r
    Err(message) => fail(message)
  }
  assert_true(!a_rep.passed)
  assert_eq(a_rep.violation_count, 2)
  assert_eq(a_rep.worst_freq_hz, 2.0e9)
  assert_close(a_rep.worst_max_singular_value, 1.35, 1.0e-12)
  assert_close(a_rep.min_margin, -0.35, 1.0e-12)
  assert_true(a_rep.points[0].passed)
  assert_true(!a_rep.points[1].passed)
  assert_true(!a_rep.points[2].passed)
  // 3. Causality diagnostic: causal delay vs causal RC filter vs non-causal
  // time advance vs zero isolation.
  let pi = 3.141592653589793
  let c_freqs : Array[Double] = []
  let causal_s21 : Array[@moonbit-touchstone.Complex] = []
  let rc_s21 : Array[@moonbit-touchstone.Complex] = []
  let noncausal_s21 : Array[@moonbit-touchstone.Complex] = []
  let zero_s21 : Array[@moonbit-touchstone.Complex] = []
  for k in 0..<101 {
    let f = k.to_double() * 0.1e9 // 0..10 GHz, T = 10 ns
    c_freqs.push(f)
    causal_s21.push(
      @moonbit-touchstone.Complex::from_polar(1.0, -2.0 * pi * f * 1.0e-9),
    )
    // First-order causal RC low-pass filter with fc = 1 GHz: H(f) = 1/(1 + j*f/fc).
    rc_s21.push(c(1.0, 0.0) / c(1.0, f / 1.0e9))
    noncausal_s21.push(
      @moonbit-touchstone.Complex::from_polar(1.0, 2.0 * pi * f * 1.0e-9),
    )
    zero_s21.push(z)
  }
  let causal_rep = match
    make_s21_network(c_freqs, causal_s21).diagnose_causality(row=1, col=0) {
    Ok(r) => r
    Err(message) => fail(message)
  }
  assert_true(causal_rep.passed)
  assert_true(causal_rep.negative_energy_ratio < 0.005)
  let rc_rep = match
    make_s21_network(c_freqs, rc_s21).diagnose_causality(row=1, col=0) {
    Ok(r) => r
    Err(message) => fail(message)
  }
  assert_true(rc_rep.passed)
  assert_true(rc_rep.negative_energy_ratio < 0.01)
  let noncausal_rep = match
    make_s21_network(c_freqs, noncausal_s21).diagnose_causality(row=1, col=0) {
    Ok(r) => r
    Err(message) => fail(message)
  }
  assert_true(!noncausal_rep.passed)
  assert_true(noncausal_rep.negative_energy_ratio > 0.99)
  let zero_rep = match
    make_s21_network(c_freqs, zero_s21).diagnose_causality(row=1, col=0) {
    Ok(r) => r
    Err(message) => fail(message)
  }
  assert_true(zero_rep.passed)
  assert_eq(zero_rep.total_energy, 0.0)
  assert_eq(zero_rep.negative_energy_ratio, 0.0)
  // Error boundaries.
  assert_true(@moonbit-touchstone.max_singular_value([]) is Err(_))
  assert_true(passive_net.diagnose_passivity(tolerance=-1.0) is Err(_))
  assert_true(
    make_s21_network(c_freqs, causal_s21).diagnose_causality(
      row=1,
      col=0,
      max_negative_energy_ratio=1.5,
    )
    is Err(_),
  )
}

///|
test "noise correlation matrices satisfy Bosma theorem and Friis cascade matches chain matrix" {
  let z = c(0.0, 0.0)
  // 1. Passive reciprocal matched 6 dB attenuator: S = [[0, 0.5], [0.5, 0]]
  // at z0 = 50 ohm has exact Fmin = 4, Gamma_opt = 0, Rn/z0 = 15/16.
  // Bosma's theorem: C_S = I - S * S^H = [[0.75, 0], [0, 0.75]].
  let atten_s = [[z, c(0.5, 0.0)], [c(0.5, 0.0), z]]
  let atten_noise : @moonbit-touchstone.NoiseParams = {
    freq: 1.0e9,
    nf_min_db: 10.0 * @math.log10(4.0),
    gamma_opt: z,
    rn_normalized: 15.0 / 16.0,
  }
  let atten_corr = match
    atten_noise.correlation_matrix(50.0, s_matrix=atten_s) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_true(atten_corr.physically_realizable)
  assert_complex_close(atten_corr.chain[0][0], c(46.875, 0.0), 1.0e-12)
  assert_complex_close(atten_corr.chain[0][1], c(0.5625, 0.0), 1.0e-12)
  assert_complex_close(atten_corr.chain[1][0], c(0.5625, 0.0), 1.0e-12)
  assert_complex_close(atten_corr.chain[1][1], c(0.01875, 0.0), 1.0e-12)
  let cs = match atten_corr.wave {
    Some(m) => m
    None => fail("expected wave correlation matrix")
  }
  assert_complex_close(cs[0][0], c(0.75, 0.0), 1.0e-12)
  assert_complex_close(cs[0][1], z, 1.0e-12)
  assert_complex_close(cs[1][0], z, 1.0e-12)
  assert_complex_close(cs[1][1], c(0.75, 0.0), 1.0e-12)
  // 2. Active LNA with complex Gamma_opt: verify Hermitian C_A recovers
  // F(Gamma_s) = 1 + [Ys, 1] * C_A * [Ys, 1]^H / Re(Ys) for arbitrary Gamma_s.
  let lna_noise : @moonbit-touchstone.NoiseParams = {
    freq: 1.0e9,
    nf_min_db: 1.5,
    gamma_opt: @moonbit-touchstone.Complex::from_polar_deg(0.4, 60.0),
    rn_normalized: 0.25,
  }
  let lna_corr = match lna_noise.correlation_matrix(50.0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_true(lna_corr.physically_realizable)
  assert_complex_close(
    lna_corr.chain[1][0],
    lna_corr.chain[0][1].conj(),
    1.0e-12,
  )
  let ca = lna_corr.chain
  for gs in [z, c(0.3, -0.4), c(-0.5, 0.2), lna_noise.gamma_opt] {
    let ys = ((c(1.0, 0.0) - gs) / (c(1.0, 0.0) + gs)).div_real(50.0)
    let quad = ys * ys.conj() * ca[0][0] +
      ys * ca[0][1] +
      ys.conj() * ca[1][0] +
      ca[1][1]
    let f_from_ca = 1.0 + quad.re / ys.re
    let f_direct = match lna_noise.noise_factor(gs) {
      Ok(v) => v
      Err(message) => fail(message)
    }
    assert_close(f_from_ca, f_direct, 1.0e-12)
  }
  // Unphysical noise parameters violating Haus-Adler (4*Rn*Gopt < Fmin - 1).
  let unphysical : @moonbit-touchstone.NoiseParams = {
    freq: 1.0e9,
    nf_min_db: 10.0,
    gamma_opt: z,
    rn_normalized: 0.01,
  }
  assert_true(
    !unphysical.correlation_matrix(50.0).unwrap().physically_realizable,
  )
  // 3. Pure multi-stage Friis formula (3 stages):
  // F = 2 + (4 - 1)/10 + (11 - 1)/(10 * 5) = 2.5 (3.979400086720376 dB).
  match
    @moonbit-touchstone.friis_noise_factor([
      (2.0, 10.0),
      (4.0, 5.0),
      (11.0, 2.0),
    ]) {
    Ok(f) => assert_close(f, 2.5, 1.0e-12)
    Err(message) => fail(message)
  }
  match
    @moonbit-touchstone.friis_noise_figure_db([
      (10.0 * @math.log10(2.0), 10.0),
      (10.0 * @math.log10(4.0), 10.0 * @math.log10(5.0)),
      (10.0 * @math.log10(11.0), 10.0 * @math.log10(2.0)),
    ]) {
    Ok(nf) => assert_close(nf, 10.0 * @math.log10(2.5), 1.0e-12)
    Err(message) => fail(message)
  }
  // 4. Full mismatched multi-stage cascade_noise_analysis cross-checked
  // against Hillbrand-Russer chain-matrix cascade C_A12 = C_A1 + A1*C_A2*A1^H.
  let s1 = [[c(0.2, 0.1), c(0.05, 0.0)], [c(2.5, -0.5), c(-0.15, 0.1)]]
  let stage1 : @moonbit-touchstone.Network = {
    ports: 2,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs: [1.0e9],
    matrices: [s1],
    noise: [lna_noise],
    reference_impedances: [50.0, 50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V2_0,
    information: [],
    mixed_mode_order: [],
  }
  let stage2 : @moonbit-touchstone.Network = {
    ports: 2,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs: [1.0e9],
    matrices: [atten_s],
    noise: [atten_noise],
    reference_impedances: [50.0, 50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V2_0,
    information: [],
    mixed_mode_order: [],
  }
  let s3 = [[c(0.1, 0.0), z], [c(3.0, 0.0), c(0.1, 0.0)]]
  let stage3_noise : @moonbit-touchstone.NoiseParams = {
    freq: 1.0e9,
    nf_min_db: 3.0,
    gamma_opt: c(0.2, -0.1),
    rn_normalized: 0.3,
  }
  let stage3 : @moonbit-touchstone.Network = {
    ports: 2,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs: [1.0e9],
    matrices: [s3],
    noise: [stage3_noise],
    reference_impedances: [50.0, 50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V2_0,
    information: [],
    mixed_mode_order: [],
  }
  // Network::noise_correlation_at populates both chain and wave matrices.
  let net2_corr = match stage2.noise_correlation_at(1.0e9) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_complex_close(net2_corr.wave.unwrap()[0][0], c(0.75, 0.0), 1.0e-12)
  // Cross-check 2-stage Friis vs Hillbrand-Russer C_A12 = C_A1 + A1*C_A2*A1^H
  // at mismatched complex source Gamma_s = 0.25 - 0.2i.
  let gamma_s = c(0.25, -0.2)
  let two_stage = match
    @moonbit-touchstone.cascade_noise_analysis([stage1, stage2], 1.0e9, gamma_s) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let a1 = match @moonbit-touchstone.s_to_abcd(s1, 50.0) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let ca1 = stage1.noise_correlation_at(1.0e9).unwrap().chain
  let ca2 = net2_corr.chain
  // Compute A1 * C_A2 * A1^H.
  let a1h = [
    [a1[0][0].conj(), a1[1][0].conj()],
    [a1[0][1].conj(), a1[1][1].conj()],
  ]
  let tmp = [
    [
      a1[0][0] * ca2[0][0] + a1[0][1] * ca2[1][0],
      a1[0][0] * ca2[0][1] + a1[0][1] * ca2[1][1],
    ],
    [
      a1[1][0] * ca2[0][0] + a1[1][1] * ca2[1][0],
      a1[1][0] * ca2[0][1] + a1[1][1] * ca2[1][1],
    ],
  ]
  let ca12 = [
    [
      ca1[0][0] + tmp[0][0] * a1h[0][0] + tmp[0][1] * a1h[1][0],
      ca1[0][1] + tmp[0][0] * a1h[0][1] + tmp[0][1] * a1h[1][1],
    ],
    [
      ca1[1][0] + tmp[1][0] * a1h[0][0] + tmp[1][1] * a1h[1][0],
      ca1[1][1] + tmp[1][0] * a1h[0][1] + tmp[1][1] * a1h[1][1],
    ],
  ]
  let ys = ((c(1.0, 0.0) - gamma_s) / (c(1.0, 0.0) + gamma_s)).div_real(50.0)
  let q12 = ys * ys.conj() * ca12[0][0] +
    ys * ca12[0][1] +
    ys.conj() * ca12[1][0] +
    ca12[1][1]
  let f12_hr = 1.0 + q12.re / ys.re
  assert_close(two_stage.total_noise_factor, f12_hr, 1.0e-12)
  // 3-stage cascade total available gain matches direct cascaded S matrix.
  let three_stage = match
    @moonbit-touchstone.cascade_noise_analysis(
      [stage1, stage2, stage3],
      1.0e9,
      gamma_s,
    ) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_eq(three_stage.stages.length(), 3)
  let s123 = unwrap_network(
    unwrap_network(stage1.cascade(stage2)).cascade(stage3),
  )
  let ga123 = match s123.available_gain_at(0, gamma_s) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_close(three_stage.total_available_gain, ga123, 1.0e-12)
  assert_close(
    three_stage.total_noise_figure_db,
    10.0 * @math.log10(three_stage.total_noise_factor),
    1.0e-12,
  )
  // Boundary/singularity error checks.
  assert_true(@moonbit-touchstone.friis_noise_factor([]) is Err(_))
  assert_true(@moonbit-touchstone.friis_noise_factor([(0.5, 10.0)]) is Err(_))
  assert_true(@moonbit-touchstone.friis_noise_factor([(2.0, 0.0)]) is Err(_))
  assert_true(atten_noise.correlation_matrix(0.0) is Err(_))
  let singular_np : @moonbit-touchstone.NoiseParams = {
    ..atten_noise,
    gamma_opt: c(-1.0, 0.0),
  }
  assert_true(singular_np.correlation_matrix(50.0) is Err(_))
  let isolated : @moonbit-touchstone.Network = {
    ..stage2,
    matrices: [[[c(0.1, 0.0), z], [z, c(0.1, 0.0)]]],
  }
  assert_true(
    @moonbit-touchstone.cascade_noise_analysis([isolated, stage3], 1.0e9, z)
    is Err(_),
  )
  let diff_z0 : @moonbit-touchstone.Network = {
    ..stage2,
    z0: 75.0,
    reference_impedances: [75.0, 75.0],
  }
  assert_true(
    @moonbit-touchstone.cascade_noise_analysis([stage1, diff_z0], 1.0e9, z)
    is Err(_),
  )
}

///|
test "differential impedance, common-mode impedance, and CMRR match ideal and skewed pairs" {
  let z = c(0.0, 0.0)
  let pi = 3.141592653589793
  // 1. Ideal symmetric coupled differential pair: Z_diff = 90 ohm (Sdd11 = -1/19),
  // Z_comm = 30 ohm (Scc11 = 1/11), lossless symmetric through, Sdc = Scd = 0 -> CMRR = +inf.
  let sdd11 = c(-1.0 / 19.0, 0.0)
  let scc11 = c(1.0 / 11.0, 0.0)
  let sdd21_mag = @math.pow(1.0 - 1.0 / (19.0 * 19.0), 0.5)
  let scc21_mag = @math.pow(1.0 - 1.0 / (11.0 * 11.0), 0.5)
  let sym_freqs = [1.0e9, 2.0e9]
  let sym_mats : Array[Array[Array[@moonbit-touchstone.Complex]]] = []
  for f in sym_freqs {
    let sdd21 = @moonbit-touchstone.Complex::from_polar(
      sdd21_mag,
      -2.0 * pi * f * 0.2e-9,
    )
    let scc21 = @moonbit-touchstone.Complex::from_polar(
      scc21_mag,
      -2.0 * pi * f * 0.25e-9,
    )
    let mm : @moonbit-touchstone.MixedModeS = {
      sdd: [[sdd11, sdd21], [sdd21, sdd11]],
      sdc: [[z, z], [z, z]],
      scd: [[z, z], [z, z]],
      scc: [[scc11, scc21], [scc21, scc11]],
    }
    sym_mats.push(@moonbit-touchstone.mixed_mode_to_s(mm).unwrap())
  }
  let sym_net : @moonbit-touchstone.Network = {
    ports: 4,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs: sym_freqs,
    matrices: sym_mats,
    noise: [],
    reference_impedances: [50.0, 50.0, 50.0, 50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V2_1,
    information: [],
    mixed_mode_order: [],
  }
  let sym_metrics = match sym_net.differential_metrics() {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_eq(sym_metrics.length(), 2)
  for i, m in sym_metrics {
    assert_eq(m.freq_hz, sym_freqs[i])
    assert_complex_close(m.z_diff, c(90.0, 0.0), 1.0e-12)
    assert_complex_close(m.z_comm, c(30.0, 0.0), 1.0e-12)
    assert_true(m.cmrr_db.is_pos_inf())
  }
  // Same network stored in Touchstone 2.1 [Mixed-Mode Order] gives identical metrics.
  let d = fn(a, b) {
    @moonbit-touchstone.MixedModeDescriptor::Differential(a, b)
  }
  let cm = fn(a, b) { @moonbit-touchstone.MixedModeDescriptor::Common(a, b) }
  let sym_mm = match
    sym_net.to_mixed_mode([d(1, 2), cm(1, 2), d(3, 4), cm(3, 4)]) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let mm_metrics = match sym_mm.differential_metrics_at(0, pair=1) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_complex_close(mm_metrics.z_diff, c(90.0, 0.0), 1.0e-12)
  assert_complex_close(mm_metrics.z_comm, c(30.0, 0.0), 1.0e-12)
  assert_true(mm_metrics.cmrr_db.is_pos_inf())
  // 2. Uncoupled differential pair with 60 ohm per-leg reflection (Gamma = 1/11 ->
  // Z_diff = 120 ohm, Z_comm = 30 ohm) and timing skew dt = 25 ps between legs:
  // exact CMRR_dB(f) = 20*log10(|cot(pi * f * dt)|).
  let skew_freqs = [1.0e9, 5.0e9, 10.0e9]
  let skew_dt = 25.0e-12
  let gamma = c(1.0 / 11.0, 0.0)
  let skew_mats : Array[Array[Array[@moonbit-touchstone.Complex]]] = []
  for f in skew_freqs {
    let t1 = c(0.9, 0.0)
    let t2 = @moonbit-touchstone.Complex::from_polar(
      0.9,
      -2.0 * pi * f * skew_dt,
    )
    skew_mats.push([
      [gamma, z, t1, z],
      [z, gamma, z, t2],
      [t1, z, gamma, z],
      [z, t2, z, gamma],
    ])
  }
  let skew_net : @moonbit-touchstone.Network = {
    ..sym_net,
    freqs: skew_freqs,
    matrices: skew_mats,
  }
  let skew_metrics = match skew_net.differential_metrics() {
    Ok(v) => v
    Err(message) => fail(message)
  }
  for i, m in skew_metrics {
    assert_complex_close(m.z_diff, c(120.0, 0.0), 1.0e-12)
    assert_complex_close(m.z_comm, c(30.0, 0.0), 1.0e-12)
    let half_phi = pi * skew_freqs[i] * skew_dt
    let expected_cmrr = 20.0 *
      @math.log10(@math.cos(half_phi).abs() / @math.sin(half_phi).abs())
    assert_close(m.cmrr_db, expected_cmrr, 1.0e-12)
  }
  // At 10 GHz, delta_phi = 90 deg -> CMRR = 0 dB exactly.
  assert_close(skew_metrics[2].cmrr_db, 0.0, 1.0e-12)
  // 3. Amplitude imbalance (S31 = 1.0, S42 = 0.8): Sdd21 = 0.9, Sdc21 = 0.1 ->
  // CMRR = 20*log10(9) = 19.084850188786497 dB.
  let amp_s = [
    [z, z, c(1.0, 0.0), z],
    [z, z, z, c(0.8, 0.0)],
    [c(1.0, 0.0), z, z, z],
    [z, c(0.8, 0.0), z, z],
  ]
  let amp_mm = @moonbit-touchstone.s_to_mixed_mode(amp_s).unwrap()
  match @moonbit-touchstone.cmrr_db(amp_mm) {
    Ok(v) => assert_close(v, 20.0 * @math.log10(9.0), 1.0e-12)
    Err(message) => fail(message)
  }
  // Boundary & singularity checks: open-circuit Sdd=1/Scc=1, 0/0 CMRR, -inf CMRR, bad pair/ports.
  assert_true(
    @moonbit-touchstone.differential_impedance(c(1.0, 0.0), 50.0) is Err(_),
  )
  assert_true(
    @moonbit-touchstone.common_mode_impedance(c(1.0, 0.0), 50.0) is Err(_),
  )
  assert_true(@moonbit-touchstone.differential_impedance(z, 0.0) is Err(_))
  let zero_mm : @moonbit-touchstone.MixedModeS = {
    sdd: [[z, z], [z, z]],
    sdc: [[z, z], [z, z]],
    scd: [[z, z], [z, z]],
    scc: [[z, z], [z, z]],
  }
  assert_true(@moonbit-touchstone.cmrr_db(zero_mm) is Err(_))
  let pure_conv_mm : @moonbit-touchstone.MixedModeS = {
    ..zero_mm,
    sdc: [[z, z], [c(0.5, 0.0), z]],
  }
  assert_true(@moonbit-touchstone.cmrr_db(pure_conv_mm).unwrap().is_neg_inf())
  assert_true(sym_net.differential_metrics_at(0, pair=2) is Err(_))
  let two_port = unwrap_network(@moonbit-touchstone.parse_s2p(l_network_text()))
  assert_true(two_port.differential_metrics() is Err(_))
}
