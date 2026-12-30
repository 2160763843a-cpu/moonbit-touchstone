// Deterministic property-based round-trip tests for Touchstone 1.0 and 2.0
// serialization/parsing across 1..4 ports and RI/MA/DB formats.
// Fixed PRNG seeds guarantee full reproducibility across CI runs and targets.

///|
priv struct SplitMix64 {
  mut state : UInt64
}

///|
fn SplitMix64::new(seed : UInt64) -> SplitMix64 {
  { state: seed, }
}

///|
fn SplitMix64::next_u64(self : SplitMix64) -> UInt64 {
  self.state = self.state + 0x9E3779B97F4A7C15UL
  let mut z = self.state
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  z ^ (z >> 31)
}

///|
/// Uniform Double in `[0.0, 1.0)` with 53 bits of precision.
fn SplitMix64::next_unit(self : SplitMix64) -> Double {
  let bits = self.next_u64() >> 11
  bits.to_double() / 9007199254740992.0
}

///|
fn SplitMix64::next_range(
  self : SplitMix64,
  lo : Double,
  hi : Double,
) -> Double {
  lo + (hi - lo) * self.next_unit()
}

///|
fn SplitMix64::next_int(self : SplitMix64, bound : Int32) -> Int32 {
  (self.next_u64() % bound.to_uint64()).to_int()
}

///|
/// Generate a deterministic pseudo-random S-parameter entry that mixes
/// typical complex values with format edge cases (exact zero, branch-cut
/// negative real, pure imaginary, small magnitudes, and active >1 gain).
fn SplitMix64::next_s_entry(self : SplitMix64) -> @moonbit-touchstone.Complex {
  let bucket = self.next_int(22)
  if bucket == 0 {
    // Exact zero exercises DB -300 dB floor and MA zero-magnitude phase.
    @moonbit-touchstone.Complex::zero()
  } else if bucket == 1 {
    // Signed negative zero exercises sign-bit formatting and phase cut.
    @moonbit-touchstone.Complex::new(-0.0, -0.0)
  } else if bucket == 2 {
    // Negative real axis exercises +/-180 deg phase branch cut.
    @moonbit-touchstone.Complex::new(-self.next_range(0.05, 0.95), 0.0)
  } else if bucket == 3 {
    // Pure imaginary axis exercises +/-90 deg phase.
    let sign = if self.next_int(2) == 0 { 1.0 } else { -1.0 }
    @moonbit-touchstone.Complex::new(0.0, sign * self.next_range(0.05, 0.95))
  } else if bucket == 4 {
    // Small magnitude exercises scientific notation and deep negative dB.
    let mag = self.next_range(1.0e-7, 1.0e-4)
    let angle = self.next_range(-180.0, 180.0)
    @moonbit-touchstone.Complex::from_polar_deg(mag, angle)
  } else if bucket == 5 || bucket == 6 {
    // Active magnitude > 1 exercises positive dB values.
    let mag = self.next_range(1.05, 4.0)
    let angle = self.next_range(-180.0, 180.0)
    @moonbit-touchstone.Complex::from_polar_deg(mag, angle)
  } else {
    @moonbit-touchstone.Complex::new(
      self.next_range(-0.98, 0.98),
      self.next_range(-0.98, 0.98),
    )
  }
}

///|
fn random_s_network(
  rng : SplitMix64,
  ports : Int32,
  per_port_refs : Bool,
  include_noise : Bool,
  symmetric : Bool,
) -> @moonbit-touchstone.Network {
  let z0_choices : Array[Double] = [25.0, 49.9, 50.0, 75.0, 100.0]
  let z0 = z0_choices[rng.next_int(z0_choices.length())]
  let refs : Array[Double] = if per_port_refs {
    Array::makei(ports, i => {
      if i == 0 {
        z0
      } else {
        let raw = rng.next_range(20.0, 150.0)
        (raw * 100.0).round() / 100.0
      }
    })
  } else {
    Array::make(ports, z0)
  }
  let n_freqs = 1 + rng.next_int(8)
  // Include DC (0 Hz) on ~1/4 of generated networks.
  let base_freq = if rng.next_int(4) == 0 {
    0.0
  } else {
    rng.next_range(1.0e6, 5.0e9)
  }
  let mut cur_freq = base_freq
  let freqs : Array[Double] = []
  let matrices : Array[Array[Array[@moonbit-touchstone.Complex]]] = []
  for _ in 0..<n_freqs {
    freqs.push(cur_freq)
    let step = rng.next_range(1.0e6, 2.5e9)
    cur_freq = cur_freq + step
    let matrix : Array[Array[@moonbit-touchstone.Complex]] = Array::makei(
      ports,
      _ => Array::make(ports, @moonbit-touchstone.Complex::zero()),
    )
    for r in 0..<ports {
      for col in 0..<ports {
        if symmetric && col < r {
          matrix[r][col] = matrix[col][r]
        } else {
          matrix[r][col] = rng.next_s_entry()
        }
      }
    }
    matrices.push(matrix)
  }
  let noise : Array[@moonbit-touchstone.NoiseParams] = []
  if include_noise && ports == 2 {
    let n_noise = 1 + rng.next_int(4)
    let mut nf = freqs[0]
    let span = if n_freqs > 1 { freqs[n_freqs - 1] - freqs[0] } else { 1.0e8 }
    let nf_step = if n_noise > 1 { span / n_noise.to_double() } else { 1.0e7 }
    for _ in 0..<n_noise {
      let gamma_mag = rng.next_range(0.0, 0.85)
      let gamma_deg = rng.next_range(-180.0, 180.0)
      noise.push({
        freq: nf,
        nf_min_db: rng.next_range(0.3, 6.5),
        gamma_opt: @moonbit-touchstone.Complex::from_polar_deg(
          gamma_mag, gamma_deg,
        ),
        rn_normalized: rng.next_range(0.05, 1.5),
      })
      nf = nf + (if nf_step > 1.0 { nf_step } else { 1.0e6 })
    }
  }
  {
    ports,
    z0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs,
    matrices,
    noise,
    reference_impedances: refs,
    version: @moonbit-touchstone.TouchstoneVersion::V2_0,
    information: [],
    mixed_mode_order: [],
  }
}

///|
fn assert_network_matches(
  actual : @moonbit-touchstone.Network,
  expected : @moonbit-touchstone.Network,
  format : @moonbit-touchstone.DataFormat,
  check_refs : Bool,
  check_noise : Bool,
  context : String,
) -> Unit raise {
  assert_eq(actual.ports, expected.ports)
  assert_eq(actual.kind, expected.kind)
  assert_eq(actual.freqs.length(), expected.freqs.length())
  let z0_tol = 1.0e-12 * (if expected.z0 > 1.0 { expected.z0 } else { 1.0 })
  assert_true(
    (actual.z0 - expected.z0).abs() <= z0_tol,
    msg="\{context}: z0 mismatch expected \{expected.z0}, got \{actual.z0}",
  )
  if check_refs {
    assert_eq(
      actual.reference_impedances.length(),
      expected.reference_impedances.length(),
    )
    for p in 0..<expected.ports {
      let er = expected.reference_impedances[p]
      let ar = actual.reference_impedances[p]
      let tol = 1.0e-12 * (if er > 1.0 { er } else { 1.0 })
      assert_true(
        (ar - er).abs() <= tol,
        msg="\{context}: ref[\{p}] mismatch expected \{er}, got \{ar}",
      )
    }
  }
  let base_tol = match format {
    RI => 1.0e-12
    MA => 1.0e-11
    DB => 1.0e-11
  }
  for i in 0..<expected.freqs.length() {
    let ef = expected.freqs[i]
    let af = actual.freqs[i]
    let ftol = 1.0e-11 * (if ef.abs() > 1.0 { ef.abs() } else { 1.0 })
    assert_true(
      (af - ef).abs() <= ftol,
      msg="\{context}: freq[\{i}] mismatch expected \{ef}, got \{af}",
    )
    for r in 0..<expected.ports {
      for col in 0..<expected.ports {
        let ev = expected.matrices[i][r][col]
        let av = actual.matrices[i][r][col]
        let scale = if ev.abs() > 1.0 { ev.abs() } else { 1.0 }
        let tol = base_tol * scale
        assert_true(
          av.is_close(ev, tolerance=tol),
          msg="\{context}: S[\{i}][\{r}][\{col}] mismatch expected (\{ev.re}, \{ev.im}), got (\{av.re}, \{av.im}), tol=\{tol}",
        )
      }
    }
  }
  if check_noise {
    assert_eq(actual.noise.length(), expected.noise.length())
    for i in 0..<expected.noise.length() {
      let en = expected.noise[i]
      let an = actual.noise[i]
      let ftol = 1.0e-11 *
        (if en.freq.abs() > 1.0 { en.freq.abs() } else { 1.0 })
      assert_true(
        (an.freq - en.freq).abs() <= ftol,
        msg="\{context}: noise[\{i}].freq mismatch",
      )
      assert_true(
        (an.nf_min_db - en.nf_min_db).abs() <= 1.0e-11,
        msg="\{context}: noise[\{i}].nf_min_db mismatch",
      )
      assert_true(
        an.gamma_opt.is_close(en.gamma_opt, tolerance=1.0e-11),
        msg="\{context}: noise[\{i}].gamma_opt mismatch",
      )
      assert_true(
        (an.rn_normalized - en.rn_normalized).abs() <= 1.0e-11,
        msg="\{context}: noise[\{i}].rn_normalized mismatch",
      )
    }
  }
}

///|
fn format_label(format : @moonbit-touchstone.DataFormat) -> String {
  match format {
    RI => "RI"
    MA => "MA"
    DB => "DB"
  }
}

///|
test "property: deterministic Touchstone 1.0 round-trip across 1..4 ports and RI/MA/DB" {
  let rng = SplitMix64::new(0x2026_1231_0016_0001UL)
  let formats : Array[@moonbit-touchstone.DataFormat] = [RI, MA, DB]
  let units : Array[@moonbit-touchstone.FreqUnit] = [Hz, KHz, MHz, GHz]
  let mut checked = 0
  for ports in 1..<=4 {
    for format in formats {
      for trial in 0..<8 {
        let unit = units[(ports + trial) % units.length()]
        let include_noise = ports == 2 && trial % 2 == 1
        let network = random_s_network(rng, ports, false, include_noise, false)
        let text = network.to_touchstone(format~, unit~)
        let ctx = "v1 ports=\{ports} format=\{format_label(format)} unit=\{unit.name()} trial=\{trial}"
        let parsed = match @moonbit-touchstone.parse_touchstone(text, ports) {
          Ok(n) => n
          Err(message) => fail("\{ctx}: parse_touchstone failed: \{message}")
        }
        assert_network_matches(
          parsed, network, format, false, include_noise, ctx,
        )
        let parsed_auto = match
          @moonbit-touchstone.parse_touchstone_auto(text) {
          Ok(n) => n
          Err(message) =>
            fail("\{ctx}: parse_touchstone_auto failed: \{message}")
        }
        assert_network_matches(
          parsed_auto,
          network,
          format,
          false,
          include_noise,
          "\{ctx} (auto)",
        )
        checked += 1
      }
    }
  }
  assert_eq(checked, 96)
}

///|
test "property: deterministic Touchstone 2.0 round-trip across 1..4 ports and RI/MA/DB" {
  let rng = SplitMix64::new(0x2026_1231_0016_0002UL)
  let formats : Array[@moonbit-touchstone.DataFormat] = [RI, MA, DB]
  let units : Array[@moonbit-touchstone.FreqUnit] = [Hz, KHz, MHz, GHz]
  let mut checked = 0
  for ports in 1..<=4 {
    for format in formats {
      for trial in 0..<8 {
        let unit = units[(ports + trial) % units.length()]
        let per_port_refs = trial % 2 == 1
        let include_noise = ports == 2 &&
          (trial == 0 || trial == 1 || trial == 4 || trial == 5)
        let network = random_s_network(
          rng, ports, per_port_refs, include_noise, false,
        )
        let text = match
          network.to_touchstone_v2_checked(
            format~,
            unit~,
            matrix_format=Full,
            version=V2_0,
          ) {
          Ok(t) => t
          Err(message) =>
            fail(
              "v2 ports=\{ports} trial=\{trial}: to_touchstone_v2_checked failed: \{message}",
            )
        }
        let ctx = "v2 Full ports=\{ports} format=\{format_label(format)} unit=\{unit.name()} trial=\{trial}"
        let parsed = match @moonbit-touchstone.parse_touchstone(text, ports) {
          Ok(n) => n
          Err(message) => fail("\{ctx}: parse_touchstone failed: \{message}")
        }
        assert_network_matches(
          parsed, network, format, true, include_noise, ctx,
        )
        let parsed_auto = match
          @moonbit-touchstone.parse_touchstone_auto(text) {
          Ok(n) => n
          Err(message) =>
            fail("\{ctx}: parse_touchstone_auto failed: \{message}")
        }
        assert_network_matches(
          parsed_auto,
          network,
          format,
          true,
          include_noise,
          "\{ctx} (auto)",
        )
        checked += 1
      }
    }
  }
  assert_eq(checked, 96)
}

///|
test "property: deterministic Touchstone 2.0 Lower/Upper triangular round-trip across 1..4 ports" {
  let rng = SplitMix64::new(0x2026_1231_0016_0003UL)
  let formats : Array[@moonbit-touchstone.DataFormat] = [RI, MA, DB]
  let layouts : Array[@moonbit-touchstone.MatrixFormat] = [Lower, Upper]
  let units : Array[@moonbit-touchstone.FreqUnit] = [Hz, KHz, MHz, GHz]
  let mut checked = 0
  for ports in 1..<=4 {
    for format in formats {
      for layout in layouts {
        for trial in 0..<3 {
          let unit = units[(ports + trial) % units.length()]
          let network = random_s_network(rng, ports, true, false, true)
          let text = match
            network.to_touchstone_v2_checked(
              format~,
              unit~,
              matrix_format=layout,
              version=V2_0,
            ) {
            Ok(t) => t
            Err(message) =>
              fail(
                "v2 \{layout.name()} ports=\{ports} trial=\{trial}: write failed: \{message}",
              )
          }
          let ctx = "v2 \{layout.name()} ports=\{ports} format=\{format_label(format)} trial=\{trial}"
          let parsed = match @moonbit-touchstone.parse_touchstone_auto(text) {
            Ok(n) => n
            Err(message) => fail("\{ctx}: parse failed: \{message}")
          }
          assert_network_matches(parsed, network, format, true, false, ctx)
          checked += 1
        }
      }
    }
  }
  assert_eq(checked, 72)
}
