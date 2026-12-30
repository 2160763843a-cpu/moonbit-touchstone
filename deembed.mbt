///|
/// Remove a fixture network that sits **before** the device under test:
/// if `self` was measured as `fixture.cascade(dut)`, then
/// `self.deembed_left(fixture)` recovers `dut`.
///
/// Implemented in the ABCD domain, where cascading is matrix
/// multiplication, so de-embedding is multiplication by the inverse
/// fixture matrix: `ABCD_dut = ABCD_fixture^-1 * ABCD_total`.
/// This is the standard VNA fixture-removal operation (cables,
/// adapters, launch structures). Frequencies must match point for
/// point; a fixture referenced to a different impedance is
/// renormalized to `self.z0` first. The result is S parameters at
/// `self.z0`.
pub fn Network::deembed_left(
  self : Network,
  fixture : Network,
) -> Result[Network, String] {
  self.deembed(fixture, true)
}

///|
/// Remove a fixture network that sits **after** the device under test:
/// if `self` was measured as `dut.cascade(fixture)`, then
/// `self.deembed_right(fixture)` recovers `dut`.
/// See `deembed_left` for the method and requirements.
pub fn Network::deembed_right(
  self : Network,
  fixture : Network,
) -> Result[Network, String] {
  self.deembed(fixture, false)
}

///|
fn Network::deembed(
  self : Network,
  fixture : Network,
  fixture_first : Bool,
) -> Result[Network, String] {
  if self.ports != 2 || fixture.ports != 2 {
    return Err("de-embedding is only defined for 2-port networks")
  }
  if self.is_mixed_mode() || fixture.is_mixed_mode() {
    return Err(
      "de-embedding requires single-ended networks; call to_single_ended() first",
    )
  }
  if !self.has_uniform_reference() || !fixture.has_uniform_reference() {
    return Err("de-embedding requires uniform reference impedances")
  }
  if self.point_count() != fixture.point_count() {
    return Err(
      "cannot de-embed: frequency point counts differ (\{self.point_count()} vs \{fixture.point_count()}); resample one dataset first",
    )
  }
  for i in 0..<self.point_count() {
    let f1 = self.freqs[i]
    let f2 = fixture.freqs[i]
    let tolerance = if f1 > 1.0 { f1 * 1.0e-9 } else { 1.0e-9 }
    if (f1 - f2).abs() > tolerance {
      return Err(
        "cannot de-embed: frequency mismatch at point \{i} (\{f1} Hz vs \{f2} Hz); resample one dataset first",
      )
    }
  }
  let total = match self.to_s() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let fixture_result = if fixture.z0 == self.z0 {
    fixture.to_s()
  } else {
    fixture.renormalize(self.z0)
  }
  let fixture_s = match fixture_result {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let matrices : Array[Array[Array[Complex]]] = []
  for i in 0..<total.point_count() {
    let abcd_total = match s_to_abcd(total.matrices[i], total.z0) {
      Ok(v) => v
      Err(m) => return Err("de-embed failed at point \{i}: \{m}")
    }
    let abcd_fixture = match s_to_abcd(fixture_s.matrices[i], fixture_s.z0) {
      Ok(v) => v
      Err(m) => return Err("de-embed failed at point \{i}: \{m}")
    }
    let abcd_fixture_inv = match invert_two_by_two(abcd_fixture) {
      Ok(v) => v
      Err(m) =>
        return Err(
          "de-embed failed at point \{i}: fixture is not invertible (\{m})",
        )
    }
    let abcd_dut = if fixture_first {
      matrix_mul(abcd_fixture_inv, abcd_total)
    } else {
      matrix_mul(abcd_total, abcd_fixture_inv)
    }
    match abcd_to_s(abcd_dut, total.z0) {
      Ok(v) => matrices.push(v)
      Err(m) => return Err("de-embed failed at point \{i}: \{m}")
    }
  }
  Ok({
    ports: 2,
    z0: total.z0,
    kind: S,
    freqs: total.freqs,
    matrices,
    noise: [],
    reference_impedances: [total.z0, total.z0],
    version: total.version,
    information: [],
    mixed_mode_order: [],
  })
}
