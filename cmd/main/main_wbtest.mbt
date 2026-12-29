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
