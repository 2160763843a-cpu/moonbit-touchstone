///|
test "select_touchstone_path picks the Touchstone file argument" {
  assert_eq(select_touchstone_path(["main.wasm"]), None)
  assert_eq(
    select_touchstone_path(["main.wasm", "examples/series-resistor.s2p"]),
    Some("examples/series-resistor.s2p"),
  )
  assert_eq(
    select_touchstone_path(["node", "main.js", "LOAD.S1P"]),
    Some("LOAD.S1P"),
  )
  assert_eq(select_touchstone_path(["main.wasm", "--help"]), None)
  assert_eq(
    select_touchstone_path(["main.wasm", "COUPLER.S4P"]),
    Some("COUPLER.S4P"),
  )
}
