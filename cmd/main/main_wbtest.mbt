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
