// Performance benchmarks for large-file parsing, cascading, and
// renormalization throughput. Run manually with:
//   moon bench --release
// Benchmarks are intentionally excluded from `moon test` and CI gating.

///|
/// Build a deterministic 4-port Touchstone 1.0 `.s4p` text with `n_points`
/// frequency rows (4 lines per frequency point in standard Touchstone 4-port
/// layout, 16 complex S-parameters = 33 numbers per point).
fn make_bench_s4p_text(n_points : Int32) -> String {
  let b = StringBuilder()
  b.write_string("! Benchmark synthetic 4-port Touchstone 1.0 dataset\n")
  b.write_string("# GHz S RI R 50\n")
  for i in 0..<n_points {
    let f = 0.01 + i.to_double() * 0.002
    let phase = (i % 360).to_double() * 0.01
    let diag_re = 0.05 + 0.02 * (i % 11).to_double() / 10.0
    let diag_im = -0.03 + 0.01 * (i % 7).to_double() / 10.0
    let thru_re = 0.82 - 0.00001 * i.to_double()
    let thru_im = -0.15 + 0.01 * phase
    let xtalk_re = 0.008
    let xtalk_im = -0.004
    b.write_string(
      "\{f} \{diag_re} \{diag_im} \{xtalk_re} \{xtalk_im} \{thru_re} \{thru_im} \{xtalk_re} \{xtalk_im}\n",
    )
    b.write_string(
      "  \{xtalk_re} \{xtalk_im} \{diag_re} \{diag_im} \{xtalk_re} \{xtalk_im} \{thru_re} \{thru_im}\n",
    )
    b.write_string(
      "  \{thru_re} \{thru_im} \{xtalk_re} \{xtalk_im} \{diag_re} \{diag_im} \{xtalk_re} \{xtalk_im}\n",
    )
    b.write_string(
      "  \{xtalk_re} \{xtalk_im} \{thru_re} \{thru_im} \{xtalk_re} \{xtalk_im} \{diag_re} \{diag_im}\n",
    )
  }
  b.to_string()
}

///|
fn make_bench_2port_network(
  n_points : Int32,
  s11 : @moonbit-touchstone.Complex,
  s21 : @moonbit-touchstone.Complex,
  s12 : @moonbit-touchstone.Complex,
  s22 : @moonbit-touchstone.Complex,
) -> @moonbit-touchstone.Network {
  let freqs : Array[Double] = Array::makei(n_points, i => {
    1.0e7 + i.to_double() * 2.0e6
  })
  let matrices : Array[Array[Array[@moonbit-touchstone.Complex]]] = Array::makei(
    n_points,
    _ => [[s11, s12], [s21, s22]],
  )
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
fn make_bench_4port_network(n_points : Int32) -> @moonbit-touchstone.Network {
  let c = @moonbit-touchstone.Complex::new
  let d = c(0.06, -0.03)
  let t = c(0.80, -0.15)
  let x = c(0.008, -0.004)
  let freqs : Array[Double] = Array::makei(n_points, i => {
    1.0e7 + i.to_double() * 2.0e6
  })
  let matrices : Array[Array[Array[@moonbit-touchstone.Complex]]] = Array::makei(
    n_points,
    _ => [[d, x, t, x], [x, d, x, t], [t, x, d, x], [x, t, x, d]],
  )
  {
    ports: 4,
    z0: 50.0,
    kind: @moonbit-touchstone.ParamKind::S,
    freqs,
    matrices,
    noise: [],
    reference_impedances: [50.0, 50.0, 50.0, 50.0],
    version: @moonbit-touchstone.TouchstoneVersion::V1_0,
    information: [],
    mixed_mode_order: [],
  }
}

///|
test "bench: parse_s4p 10001 pts 4-port RI" (b : @bench.T) {
  let text = make_bench_s4p_text(10001)
  b.bench(name="parse_s4p (10001 pts, 4-port RI)", count=5, fn() {
    match @moonbit-touchstone.parse_s4p(text) {
      Ok(net) => b.keep(net.point_count())
      Err(message) => abort(message)
    }
  })
}

///|
test "bench: cascade 2-port 10001 pts" (b : @bench.T) {
  let c = @moonbit-touchstone.Complex::new
  let a = make_bench_2port_network(
    10001,
    c(0.20, 0.10),
    c(0.75, 0.20),
    c(0.05, -0.03),
    c(-0.10, 0.08),
  )
  let net_b = make_bench_2port_network(
    10001,
    c(-0.15, 0.05),
    c(0.60, -0.15),
    c(0.10, 0.02),
    c(0.25, -0.10),
  )
  b.bench(name="cascade (10001 pts, 2-port)", count=10, fn() {
    match a.cascade(net_b) {
      Ok(res) => b.keep(res.point_count())
      Err(message) => abort(message)
    }
  })
}

///|
test "bench: renormalize 2-port 50->75 ohm 10001 pts" (b : @bench.T) {
  let c = @moonbit-touchstone.Complex::new
  let net = make_bench_2port_network(
    10001,
    c(0.20, 0.10),
    c(0.75, 0.20),
    c(0.05, -0.03),
    c(-0.10, 0.08),
  )
  b.bench(name="renormalize (10001 pts, 2-port 50->75 ohm)", count=10, fn() {
    match net.renormalize(75.0) {
      Ok(res) => b.keep(res.point_count())
      Err(message) => abort(message)
    }
  })
}

///|
test "bench: renormalize 4-port 50->75 ohm 10001 pts" (b : @bench.T) {
  let net = make_bench_4port_network(10001)
  b.bench(name="renormalize (10001 pts, 4-port 50->75 ohm)", count=10, fn() {
    match net.renormalize(75.0) {
      Ok(res) => b.keep(res.point_count())
      Err(message) => abort(message)
    }
  })
}
