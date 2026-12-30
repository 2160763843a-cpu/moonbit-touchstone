// Runnable tests mirroring every example in `docs/COOKBOOK.md` 1-to-1.
// Executed automatically by `moon test --deny-warn` and GitHub Actions CI so
// all cookbook snippets remain verified against the current public API.

///|
test "cookbook 1: parse Touchstone and compute RF metrics" {
  // Ideal 50 ohm series resistor across 3 frequencies (S11=1/3, S21=2/3).
  let text =
    #|! Ideal 50 ohm series resistor
    #|# GHz S RI R 50
    #|0.5  0.333333333333 0  0.666666666667 0  0.666666666667 0  0.333333333333 0
    #|1.0  0.333333333333 0  0.666666666667 0  0.666666666667 0  0.333333333333 0
    #|2.0  0.333333333333 0  0.666666666667 0  0.666666666667 0  0.333333333333 0
  let net = match @moonbit-touchstone.parse_touchstone_auto(text) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  let rl = match net.return_loss_at(1) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let il = match net.insertion_loss_at(1) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let vswr = match net.vswr_at(1) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let band = match
    net.check_band(
      0.5e9,
      2.0e9,
      min_return_loss_db=9.0,
      max_insertion_loss_db=4.0,
    ) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let passivity = match net.diagnose_passivity() {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_true((rl - 9.542425094).abs() < 1.0e-5)
  assert_true((il - 3.521825181).abs() < 1.0e-5)
  assert_true((vswr - 2.0).abs() < 1.0e-6)
  assert_true(band.passed)
  assert_eq(band.points_checked, 3)
  assert_true(passivity.passed)
}

///|
test "cookbook 2: cascade two 2-port networks and renormalize" {
  let text =
    #|# GHz S RI R 50
    #|1.0  0.3333333333333333 0  0.6666666666666666 0  0.6666666666666666 0  0.3333333333333333 0
    #|2.0  0.3333333333333333 0  0.6666666666666666 0  0.6666666666666666 0  0.3333333333333333 0
  let r50 = match @moonbit-touchstone.parse_s2p(text) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  // Cascading two 50 ohm series resistors yields a 100 ohm series resistor:
  // S11 = 100 / (100 + 100) = 0.5, S21 = 100 / (100 + 100) = 0.5 (IL = 6.02 dB).
  let r100 = match r50.cascade(r50) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  match r100.param_at(0, 1, 0) {
    Some(s21) => assert_true((s21.re - 0.5).abs() < 1.0e-12)
    None => fail("missing S21")
  }
  // Renormalize the 50 ohm series resistor from 50 ohm to 75 ohm reference:
  // S11 = 50 / (50 + 150) = 0.25, S21 = 150 / (50 + 150) = 0.75.
  let r50_at_75 = match r50.renormalize(75.0) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  match (r50_at_75.param_at(0, 0, 0), r50_at_75.param_at(0, 1, 0)) {
    (Some(s11), Some(s21)) => {
      assert_true((s11.re - 0.25).abs() < 1.0e-12)
      assert_true((s21.re - 0.75).abs() < 1.0e-12)
    }
    _ => fail("missing renormalized parameters")
  }
}

///|
test "cookbook 3: resample and de-embed left/right test fixtures" {
  // Fixture is a 6 dB ideal matched attenuator (S21 = 0.5), DUT is a 50 ohm
  // series resistor (S11 = 1/3, S21 = 2/3).
  let fixture_raw = match
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n" +
      "1.0  0 0  0.5 0  0.5 0  0 0\n" +
      "3.0  0 0  0.5 0  0.5 0  0 0\n",
    ) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  let dut = match
    @moonbit-touchstone.parse_s2p(
      "# GHz S RI R 50\n" +
      "1.0  0.3333333333333333 0  0.6666666666666666 0  0.6666666666666666 0  0.3333333333333333 0\n" +
      "2.0  0.3333333333333333 0  0.6666666666666666 0  0.6666666666666666 0  0.3333333333333333 0\n",
    ) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  // Align fixture sweep to DUT frequencies before cascading/de-embedding.
  let fixture = match fixture_raw.resample([1.0e9, 2.0e9]) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  // Simulate measurement: fixture -> DUT -> fixture.
  let measured = match fixture.cascade(dut) {
    Ok(left_and_dut) =>
      match left_and_dut.cascade(fixture) {
        Ok(full) => full
        Err(message) => fail(message)
      }
    Err(message) => fail(message)
  }
  // Remove left and right fixtures to recover the DUT.
  let recovered = match measured.deembed_left(fixture) {
    Ok(no_left) =>
      match no_left.deembed_right(fixture) {
        Ok(v) => v
        Err(message) => fail(message)
      }
    Err(message) => fail(message)
  }
  match (recovered.param_at(1, 0, 0), recovered.param_at(1, 1, 0)) {
    (Some(s11), Some(s21)) => {
      assert_true(
        s11.is_close(
          @moonbit-touchstone.Complex::real(1.0 / 3.0),
          tolerance=1.0e-12,
        ),
      )
      assert_true(
        s21.is_close(
          @moonbit-touchstone.Complex::real(2.0 / 3.0),
          tolerance=1.0e-12,
        ),
      )
    }
    _ => fail("missing recovered DUT parameters")
  }
}

///|
test "cookbook 4: mixed-mode S-parameters and differential metrics" {
  // Ideal symmetric differential pair (Z_diff = 90 ohm, Z_comm = 30 ohm) built
  // directly in mixed-mode coordinates and converted back to single-ended 4-port.
  let z0 = 50.0
  let sdd11 = @moonbit-touchstone.Complex::real((90.0 - 100.0) / (90.0 + 100.0))
  let scc11 = @moonbit-touchstone.Complex::real((30.0 - 25.0) / (30.0 + 25.0))
  let thru = @moonbit-touchstone.Complex::real(0.9)
  let zero = @moonbit-touchstone.Complex::zero()
  let mixed_in : @moonbit-touchstone.MixedModeS = {
    sdd: [[sdd11, thru], [thru, sdd11]],
    sdc: [[zero, zero], [zero, zero]],
    scd: [[zero, zero], [zero, zero]],
    scc: [[scc11, thru], [thru, scc11]],
  }
  let s_se = match @moonbit-touchstone.mixed_mode_to_s(mixed_in) {
    Ok(m) => m
    Err(message) => fail(message)
  }
  let net : @moonbit-touchstone.Network = {
    ports: 4,
    z0,
    kind: S,
    freqs: [1.0e9, 2.0e9],
    matrices: [s_se, s_se],
    noise: [],
    reference_impedances: [z0, z0, z0, z0],
    version: V2_0,
    information: [],
    mixed_mode_order: [],
  }
  let metrics = match net.differential_metrics() {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_eq(metrics.length(), 2)
  assert_true((metrics[0].z_diff.re - 90.0).abs() < 1.0e-9)
  assert_true((metrics[0].z_comm.re - 30.0).abs() < 1.0e-9)
  assert_true(metrics[0].cmrr_db.is_pos_inf())
}

///|
test "cookbook 5: time-domain step, TDR impedance profile and causality" {
  // Uniform frequency grid with a lossless 50 -> 100 ohm resistive step
  // located at one-way delay tau = 0.5 ns (round-trip 1.0 ns, well within
  // the causal half-window T/2 = 2.0 ns for df = 250 MHz; Gamma = 1/3).
  let n_freqs = 65
  let df = 250.0e6
  let round_trip_s = 1.0e-9
  let two_pi = 6.283185307179586
  let freqs : Array[Double] = []
  let matrices : Array[Array[Array[@moonbit-touchstone.Complex]]] = []
  for k in 0..<n_freqs {
    let f = k.to_double() * df
    let gamma = @moonbit-touchstone.Complex::from_polar(
      1.0 / 3.0,
      -two_pi * f * round_trip_s,
    )
    freqs.push(f)
    matrices.push([[gamma]])
  }
  let net : @moonbit-touchstone.Network = {
    ports: 1,
    z0: 50.0,
    kind: S,
    freqs,
    matrices,
    noise: [],
    reference_impedances: [50.0],
    version: V1_0,
    information: [],
    mixed_mode_order: [],
  }
  let velocity = 2.0e8 // 2e8 m/s => 0.5 ns one-way delay = 0.10 m
  let tdr = match net.tdr_profile(velocity_m_per_s=velocity) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  let causality = match net.diagnose_causality() {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_true(causality.passed)
  assert_true(tdr.to_csv().has_prefix("time_s,distance_m,step,impedance_ohm\n"))
  // Before the discontinuity (~0.04 m) impedance is ~50 ohm; after (~0.16 m) ~100 ohm.
  let distances = match tdr.distances {
    Some(d) => d
    None => fail("expected distance axis")
  }
  let mut before_idx = 0
  let mut after_idx = 0
  for i, d in distances {
    if (d - 0.04).abs() < (distances[before_idx] - 0.04).abs() {
      before_idx = i
    }
    if (d - 0.16).abs() < (distances[after_idx] - 0.16).abs() {
      after_idx = i
    }
  }
  assert_true((tdr.impedance[before_idx] - 50.0).abs() < 2.0)
  assert_true((tdr.impedance[after_idx] - 100.0).abs() < 2.0)
}

///|
test "cookbook 6: noise figure, correlation matrix and multi-stage Friis cascade" {
  // Two matched 2-port amplifier stages in Touchstone 2.0 (Rn in physical ohms).
  // Stage 1: G = 10 (10 dB, S21 = sqrt(10)), NFmin = 3.0103 dB (F1 = 2.0).
  // Stage 2: G = 10 (10 dB), NFmin = 6.0206 dB (F2 = 4.0).
  // Friis: F_total = F1 + (F2 - 1) / G1 = 2.0 + 3.0 / 10.0 = 2.3.
  let stage1_text =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 1
    #|[Number of Noise Frequencies] 1
    #|[Reference] 50 50
    #|[Network Data]
    #|1.0  0 0  3.1622776601683795 0  0 0  0 0
    #|[Noise Data]
    #|1.0  3.010299956639812 0 0 12.5
    #|[End]
  let stage2_text =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 1
    #|[Number of Noise Frequencies] 1
    #|[Reference] 50 50
    #|[Network Data]
    #|1.0  0 0  3.1622776601683795 0  0 0  0 0
    #|[Noise Data]
    #|1.0  6.020599913279624 0 0 25.0
    #|[End]
  let stage1 = match @moonbit-touchstone.parse_s2p(stage1_text) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  let stage2 = match @moonbit-touchstone.parse_s2p(stage2_text) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  let corr = match stage1.noise_correlation_at(1.0e9) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_true(corr.physically_realizable)
  let cascade = match
    @moonbit-touchstone.cascade_noise_analysis(
      [stage1, stage2],
      1.0e9,
      @moonbit-touchstone.Complex::zero(),
    ) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_true((cascade.total_noise_factor - 2.3).abs() < 1.0e-9)
  assert_true((cascade.total_available_gain - 100.0).abs() < 1.0e-9)
  assert_eq(cascade.stages.length(), 2)
}
