///|
fn push_str(text : String, is_title : Bool) -> Unit {
  for ch in text {
    if is_title {
      ts_push_title_char(ch.to_int())
    } else {
      ts_push_input_char(ch.to_int())
    }
  }
}

///|
fn read_bytes(len : Int32, getter : (Int32) -> Int32) -> String {
  let buf = FixedArray::make(len, b'\x00')
  for i in 0..<len {
    buf[i] = getter(i).to_byte()
  }
  @utf8.decode(Bytes::from_array(buf)) catch {
    _ => ""
  }
}

///|
test "wasm export analyzes Touchstone 1.0 s2p and renders XML-escaped Smith SVG" {
  ts_reset_input()
  push_str(
    "# GHz S RI R 50\n1.0 0.333333333333 0 0.666666666667 0 0.666666666667 0 0.333333333333 0\n",
    false,
  )
  push_str("resistor<50>&\"ohm\".s2p", true)
  assert_eq(ts_analyze(0), 0)
  assert_eq(ts_get_error_len(), 0)
  let json = read_bytes(ts_get_json_len(), ts_get_json_byte)
  let svg = read_bytes(ts_get_svg_len(), ts_get_svg_byte)
  assert_true(json.contains("\"ports\":2"))
  assert_true(json.contains("\"point_count\":1"))
  assert_true(json.contains("\"passive\":true"))
  assert_true(svg.has_prefix("<?xml version=\"1.0\" encoding=\"UTF-8\"?>"))
  assert_true(svg.contains("resistor&lt;50&gt;&amp;&quot;ohm&quot;.s2p"))
  assert_true(svg.contains("<path class=\"smith-trace\" d=\"M "))
}

///|
test "wasm export returns non-zero status and message on invalid Touchstone input" {
  ts_reset_input()
  push_str("not valid touchstone data\n", false)
  assert_eq(ts_analyze(0), 1)
  assert_eq(ts_get_json_len(), 0)
  assert_eq(ts_get_svg_len(), 0)
  let err = read_bytes(ts_get_error_len(), ts_get_error_byte)
  assert_true(err.length() > 0)
}
