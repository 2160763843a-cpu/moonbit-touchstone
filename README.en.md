# moonbit-touchstone

[中文版](README.mbt.md)

A pure MoonBit library for Touchstone S-parameters: parse `.s1p` / `.s2p` /
`.s3p` / `.s4p` (and arbitrary N-port) network parameter files, convert
S/Y/Z/H/G/ABCD parameters, cascade networks, renormalize reference
impedances, compute RF metrics, noise figures, stability/gain circles and
time-domain responses, and export CSV / JSON / text reports.

Touchstone is the de-facto standard format for exchanging network
parameters in RF and microwave engineering. VNAs, EM simulators and device
vendor models almost always ship `.s1p` / `.s2p` / `.s3p` / `.s4p` data.
Before this project the MoonBit ecosystem had no Touchstone parser and
analysis library; this project fills that gap with zero third-party
dependencies (only the MoonBit standard library) and compiles to
Wasm / JS / Native, suitable for browser-side S-parameter visualization
or automated acceptance checks in toolchains.

## Features

- **Parsing** Touchstone 1.0, 1.1, 2.0, and 2.1 (1-port, 2-port, and
  arbitrary N-port): option lines `# unit parameter format R impedance`
  (Hz/kHz/MHz/GHz, S/Y/Z/H/G, RI/MA/DB, including Touchstone 1.1 TSIRD 5.1
  per-port `R n1 ... np`), `!` comments, continuation across lines,
  frequencies normalized to Hz. 1-port files read `S11`; 2-port files
  preserve the standard `11 21 12 22` order; 3+ port files are read as an
  N×N matrix row-major across lines. Convenience entries `parse_s3p` /
  `parse_s4p`, arbitrary-N `parse_touchstone(text, ports)` and
  multi-line-aware `parse_touchstone_auto` are provided. Touchstone 1.0/1.1
  `Y`/`Z`/`H`/`G` parameters are automatically un-normalized by `R` into
  physical units and trailing 2-port noise blocks are supported; Touchstone
  2.0/2.1 keeps physical units for `Y`/`Z`/`H`/`G` and `[Noise Data]` `Rn`
  (ohms). Touchstone 2.0/2.1 keyword lines support `[Version]` (`2.0` /
  `2.1`), `[Number of Ports]`, `[Number of Frequencies]`,
  `[Number of Noise Frequencies]`, single/multi-line `[Reference]` (positive
  real per-port reference resistances stored in
  `Network.reference_impedances`; complex values rejected with line-numbered
  errors per spec), `[Matrix Format]` (`Full` / `Lower` / `Upper`),
  `[Two-Port Data Order]` (`21_12` / `12_21`), single/multi-line
  `[Mixed-Mode Order]`, `[Begin Information]` / `[End Information]`
  (preserved as key-value metadata in `Network.information` and
  round-tripped), `[Network Data]`, `[Noise Data]` and `[End]` (TSIRD 4.1
  forbids non-comment content after `[End]`). Unknown header keyword lines
  are skipped for forward compatibility; keyword ordering errors, duplicate
  keywords, and port/data mismatches return line-numbered `Err` values and
  never panic.
- **Complex numbers** `Complex`: overloaded `+ - * /` and unary `-`,
  magnitude, phase, polar constructors.
- **Data model** `Network { ports, z0, kind, freqs, matrices, noise,
  reference_impedances, version, information, mixed_mode_order }` with
  matrix/parameter access plus `information_get` and `is_mixed_mode`.
- **N-port operations**: `select_ports` picks an arbitrary port subset
  (remaining ports terminated in their reference impedances, returning the
  principal-submatrix subnetwork); N-port `renormalize` uses the matrix
  formula `S'=(S-ΓI)(I-ΓS)^-1`; `is_reciprocal` / `is_passive` check
  reciprocity and passivity (`I - SᴴS >= 0`) for any N.
- **Parameter conversions**: S↔Z, S↔Y (with matrix inversion; singular
  matrices return errors), 2-port S↔H/G (hybrid / inverse hybrid), 2-port
  S↔ABCD, two 2-port network cascade, reference impedance renormalization.
- **Mixed-mode & differential metrics**: 4-port single-ended S matrix ↔
  mixed-mode blocks (`Sdd` / `Sdc` / `Scd` / `Scc`), general N-port
  `[Mixed-Mode Order]` transforms per Touchstone 2.1 Appendix A
  (`s_to_mixed_mode_ordered`, `mixed_mode_ordered_to_s`,
  `Network::to_mixed_mode`, `to_single_ended`; `Network::mixed_mode_at`
  handles both single-ended and mixed-mode 4-port networks), and
  frequency-swept differential impedance, common-mode impedance, and CMRR
  (`differential_impedance`, `common_mode_impedance`, `cmrr_db`,
  `Network::differential_metrics_at / differential_metrics`).
- **Writing**: `Network::to_touchstone` serializes back to Touchstone 1.0
  text with optional RI/MA/DB format and frequency unit, matching the parser;
  `Network::to_touchstone_v2` / `to_touchstone_v2_checked` write Touchstone
  2.0/2.1 keyword headers, full per-port `[Reference]`, `[Mixed-Mode Order]`,
  `[Begin Information]`, `[Network Data]`, `[Noise Data]` and `[End]`, with
  N-port data and metadata round-tripping through the parser.
- **Interpolation**: `interpolate_at` / `resample` perform complex-domain
  linear interpolation to align different frequency sweeps; out-of-range
  requests return errors instead of extrapolating.
- **Combining and de-embedding**: besides cascade, `deembed_left` /
  `deembed_right` remove VNA fixtures (cables, adapters, launches) via ABCD
  inverse matrices; `select_ports` / `reduce_to_one_port(port~)` reduce
  multi-port networks.
- **Metrics**: return loss (dB), insertion loss (dB), VSWR, group delay
  approximated by S21 phase differences (returns an explicit undefined error
  when S21 = 0); Rollett K factor, `|Delta|` and mu stability factors; input
  impedance / reflection coefficient / normalized impedance; `check_band`
  checks RL/IL thresholds over a frequency band and reports pass/fail plus
  the worst point for each metric.
- **Noise correlation, cascaded Friis & available gain**: compute noise
  factor / noise figure at any source reflection from `[Noise Data]`,
  construct 2×2 Hermitian chain (`C_A`) and wave (`C_S`) noise correlation
  matrices (`NoiseParams::correlation_matrix` /
  `Network::noise_correlation_at`), run multi-stage Friis cascaded noise
  analysis (`friis_noise_factor`, `friis_noise_figure_db`,
  `cascade_noise_analysis` with inter-stage reflection propagation), plus
  `available_gain` / `Network::available_gain_at / available_gain_db_at`.
- **Passivity & causality diagnostics**: `max_singular_value` and
  `Network::diagnose_passivity` report per-frequency `sigma_max(S)`,
  passivity margins, violation count, and worst frequency;
  `Network::diagnose_causality` measures negative-time IFFT energy ratio.
- **Stability circles**: `input_stability_circle` /
  `output_stability_circle` / `stability_circles` and
  `Network::stability_circles_at(index)` return centers, radii and
  `stable_inside` (whether the stable region lies inside or outside the
  circle).
- **Gain circles**: `available_gain_circle` / `power_gain_circle` and
  `Network::available_gain_circle_at` / `power_gain_circle_at(index,
  target_gain_db)` return `GainCircle { center, radius }` for a target gain
  in dB.
- **Time-domain response & TDR impedance profile**:
  `Network::time_domain_response(row~, col~, freq_step_hz?)` resamples
  nonuniform sweeps onto a uniform grid, conjugate-completes negative
  frequencies, and runs an iterative radix-2 IFFT (`TimeDomainResponse` +
  `to_csv()`); `Network::tdr_profile(port~, freq_step_hz?, velocity_m_per_s?)`
  derives the impedance profile `Z(t)` along time (and one-way distance
  `d = v*t/2` when velocity is given) with CSV export.
- **Robustness**: public matrix functions return explicit errors for
  non-square, ragged or empty matrices instead of panicking; complex
  division/reciprocal use Smith's scaling formula to avoid overflow and
  underflow, and matrix inversion uses a relative singularity threshold;
  `group_delay` unwraps adjacent steps separately and returns a clear error
  when S21 = 0; hard input and compute limits are enforced: ports ≤ 32,
  frequencies/noise points ≤ 1,000,000, line length ≤ 65,536 characters,
  FFT size ≤ 65,536 (`MAX_FFT_SIZE`).
- **Export**: CSV strings (underscore-disambiguated column names for 10+
  ports), JSON strings (preserving per-port `reference_impedances` and
  `noise`), human-readable summary reports, Smith-chart trajectory CSV
  (gamma trace + input impedance + normalized impedance) and time-domain CSV.

## Quick start

Run the built-in demo (parses an embedded `.s2p`, prints the summary, CSV
export, cascade and renormalization results), or read a real Touchstone
file directly:

```bash
moon run cmd/main
moon run cmd/main -- examples/series-resistor.s2p
moon run cmd/main -- examples/load-100ohm.s1p
moon run cmd/main -- examples/measured-amplifier.s2p
moon run cmd/main -- examples/measured-antenna.s1p
moon run cmd/main -- smith examples/skrf-ring-slot-measured.s1p -o smith.svg
```

Live demo (MoonBit compiled to WebAssembly, parses .s1p/.s2p and renders a Smith chart in your browser): https://2160763843a-cpu.github.io/moonbit-touchstone/

Install the library from [mooncakes.io](https://mooncakes.io/docs/2160763843a-cpu/moonbit-touchstone):

```bash
moon add 2160763843a-cpu/moonbit-touchstone
```

Then import it in `moon.pkg`:

```text
import {
  "2160763843a-cpu/moonbit-touchstone",
}
```

Parse and analyze the S-parameters of a 50 Ω series resistor
(analytic values: S11 = S22 = 1/3, S21 = S12 = 2/3, insertion loss ≈ 3.52 dB):

```mbt check
///|
test "quick start: parse and measure insertion loss" {
  let text = "# GHz S RI R 50\n" +
    "1.0  0.3333333333333333 0  0.6666666666666666 0  " +
    "0.6666666666666666 0  0.3333333333333333 0\n"
  let network = match @moonbit-touchstone.parse_s2p(text) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  assert_eq(network.point_count(), 1)
  assert_eq(network.freq_at(0), Some(1.0e9))
  match network.insertion_loss_at(0) {
    Ok(il) => assert_true(il > 3.52 && il < 3.53)
    Err(message) => fail(message)
  }
  // Cascading it with itself equals a 100 Ω series resistor, S21 = 0.5
  let cascaded = match network.cascade(network) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  match cascaded.param_at(0, 1, 0) {
    Some(s21) => assert_true((s21.re - 0.5).abs() < 1.0e-12)
    None => fail("missing S21")
  }
}
```

## Examples

In addition to analytic fixtures (`series-resistor.s2p`, `load-100ohm.s1p`)
and synthetic demos (`measured-amplifier.s2p`, `measured-antenna.s1p`),
`examples/` includes two verbatim BSD-3-Clause datasets from
[scikit-rf](https://github.com/scikit-rf/scikit-rf) `v1.9.0` (full provenance
and license notice in [examples/README.md](examples/README.md)):

- `examples/skrf-ring-slot-measured.s1p`: Genuine 1-port VNA measurement of a
  WR-10 (75–110 GHz) waveguide ring slot antenna (101 frequency points,
  interleaved `! Port Impedance` comments, RL ≈ 0.75–23.12 dB).
- `examples/skrf-ring-slot.s2p`: Companion 2-port WR-10 waveguide ring slot
  reference dataset (201 frequency points, 75–110 GHz, passive & reciprocal,
  RL ≈ 1.35–20.83 dB, IL ≈ 0.20–5.85 dB).
- `examples/measured-amplifier.s2p`: Synthetic Touchstone 2.0 2-port amplifier
  demo (8 points with `[Noise Data]`, physical-ohm `Rn`).
- `examples/measured-antenna.s1p`: Synthetic 1-port antenna sweep (11 points).

```bash
moon run cmd/main -- examples/skrf-ring-slot-measured.s1p
moon run cmd/main -- examples/skrf-ring-slot.s2p
moon run cmd/main -- examples/measured-amplifier.s2p
moon run cmd/main -- examples/measured-antenna.s1p
```

## API overview

| Category | API |
| --- | --- |
| Parsing | `parse_s1p(text)`, `parse_s2p(text)`, `parse_s3p(text)`, `parse_s4p(text)`, `parse_touchstone(text, ports)` (any N), `parse_touchstone_auto(text)` — all return `Result[Network, String]` |
| Data | `Network::point_count / freq_at / matrix_at / param_at / freq_min / freq_max / is_mixed_mode / information_get`, `TouchstoneVersion` |
| N-port / diag | `Network::select_ports(ports)`, `Network::reduce_to_one_port(port~)`, N-port `renormalize`, `is_reciprocal`, `is_passive`, `max_singular_value`, `Network::is_reciprocal / is_passive / diagnose_passivity / diagnose_causality`, `PassivityReport`, `CausalityReport` |
| Conversions | `Network::to_s / to_y / to_z / to_h / to_g / to_kind`, `convert_matrix`, `s_to_abcd`, `abcd_to_s`, `s_to_h / h_to_s / s_to_g / g_to_s` |
| Mixed-mode / diff | `s_to_mixed_mode`, `mixed_mode_to_s`, `s_to_mixed_mode_ordered`, `mixed_mode_ordered_to_s`, `MixedModeS`, `MixedModeDescriptor`, `Network::to_mixed_mode / to_single_ended / mixed_mode_at`, `differential_impedance`, `common_mode_impedance`, `cmrr_db`, `DifferentialMetrics`, `Network::differential_metrics_at / differential_metrics` |
| Writing | `Network::to_touchstone(format~, unit~)`, `Network::to_touchstone_v2(format~, unit~, matrix_format~)`, `Network::to_touchstone_v2_checked(...)`, `FreqUnit`, `MatrixFormat` |
| Interpolation | `Network::interpolate_at / param_interpolated_at / resample` |
| Combining | `Network::cascade(other)`, `Network::renormalize(new_z0)`, `Network::deembed_left / deembed_right(fixture)` |
| Metrics | `return_loss_db`, `insertion_loss_db`, `vswr`, `Network::return_loss_at / insertion_loss_at / vswr_at / group_delay_at / group_delays`, `stability`, `Network::stability_at`, `input_impedance`, `reflection_coefficient`, `Network::input_impedance_at`, `Network::check_band`, `BandCheck`, `BandMetric` |
| Noise / gain | `NoiseParams::noise_factor / noise_figure_db / correlation_matrix`, `Network::noise_params_at / noise_factor / noise_figure_db / noise_correlation_at`, `friis_noise_factor`, `friis_noise_figure_db`, `cascade_noise_analysis`, `NoiseCorrelationMatrix`, `CascadeNoiseResult`, `available_gain`, `Network::available_gain_at / available_gain_db_at` |
| Stability circles | `input_stability_circle`, `output_stability_circle`, `stability_circles`, `StabilityCircle`, `StabilityCircles`, `Network::stability_circles_at` |
| Gain circles | `available_gain_circle`, `power_gain_circle`, `GainCircle`, `Network::available_gain_circle_at / power_gain_circle_at` |
| Time domain / TDR | `inverse_fft`, `Network::time_domain_response`, `TimeDomainResponse`, `Network::tdr_profile`, `TdrProfile`, `to_csv` |
| Export | `Network::to_csv / to_json / summary / smith_chart_csv`, `TimeDomainResponse::to_csv`, `format_freq`, `format_fixed` |
| Complex | `Complex::new / from_polar / from_polar_deg / abs / arg / arg_deg / conj / reciprocal`, operators `+ - * /` and unary `-` |

Full interface documentation is in [docs/API.md](docs/API.md), 6 runnable
task recipes in [docs/COOKBOOK.md](docs/COOKBOOK.md) (CI-verified via
`cookbook_test.mbt`), throughput benchmarks in
[docs/BENCHMARKS.md](docs/BENCHMARKS.md), and version history in
[CHANGELOG.md](CHANGELOG.md).

## Testing

```bash
moon check --deny-warn
moon test --deny-warn
moon bench --release   # optional: manual throughput benchmarks (not gated in CI)
```

All fixtures use networks with known analytic solutions (series resistor,
L network, ideal through, ideal delay line, pure resistive load), covering
the three data formats, unit conversions, continuations, error line numbers,
conversion round trips (error < 1e-9), cascade, renormalization, write round
trips, interpolation, de-embedding, stability factors, known impedance
values, Touchstone 2.0 keyword lines and noise parameters, H/G parameters,
port reduction and in-band metric checks, mixed-mode S (Sdd/Sdc/Scd/Scc)
and Touchstone 2.0 writing, noise figures and available gain, stability and
gain circles, per-port reference impedances, time-domain impulse/step
responses, N-port (3/4/5-port `.s3p`/`.s4p` parsing, v2 round trips,
port-subnetwork reduction, N-port renormalization, reciprocity/passivity),
and ragged-matrix / S21=0 group-delay robustness tests.

GitHub Actions runs `moon check --deny-warn`, formatting checks and
all-target tests on Ubuntu / macOS / Windows.

## Independent numerical validation

`tools/reference_check.py` computes reference values with **`scikit-rf 1.9.0`**
(`skrf.Network`) and records them honestly in `evidence/reference.json`
(`engine: "scikit-rf 1.9.0"`, `scikit_rf_used: true`; falls back to NumPy
analytic formulas with `scikit_rf_used: false` only when `scikit-rf` is not
installed). MoonBit tests assert element-wise equality within an absolute
tolerance of **1e-9**. See [docs/VALIDATION.md](docs/VALIDATION.md) for the
method and reproduction command. The suite currently has **119** passing tests
(including deterministic round-trip property tests, Cookbook verification, and
CLI Smith SVG XML tests).

## Roadmap

- Magnitude/phase SVG plot export
- Magnitude/unwrapped-phase interpolation and time-domain windowing / DC extrapolation options

## License

Apache-2.0, see [LICENSE](LICENSE).
