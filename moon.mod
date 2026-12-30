// Learn more about moon.mod configuration:
// https://docs.moonbitlang.com/en/latest/toolchain/moon/module.html

name = "2160763843a-cpu/moonbit-touchstone"

version = "0.15.0"

readme = "README.mbt.md"

repository = "https://github.com/2160763843a-cpu/moonbit-touchstone"

license = "Apache-2.0"

keywords = [ "touchstone", "s-parameters", "rf", "eda", "network-analysis" ]

preferred_target = "wasm"

description = "Touchstone (.s1p/.s2p/.s3p/.s4p and N-port) S-parameter parser and analysis library in pure MoonBit: parse RI/MA/DB, convert S/Y/Z/ABCD/H/G, mixed-mode, N-port select/renormalize, metrics, noise, stability/gain circles, time-domain, CSV/JSON export."
