# Touchstone Example Files

## Analytic & Synthetic Demo Fixtures (Original, Apache-2.0)

- `load-100ohm.s1p`: Ideal 100 Ω resistive load in a 50 Ω system (`S11 = 1/3`).
- `series-resistor.s2p`: Ideal 50 Ω series resistor between 50 Ω ports (`S11 = S22 = 1/3`, `S21 = S12 = 2/3`).
- `measured-antenna.s1p`: Synthetic 1-port broadband antenna impedance sweep (11 points, 0.85–2.70 GHz).
- `measured-amplifier.s2p`: Synthetic Touchstone 2.0 2-port LNA sweep (8 points, 0.8–2.7 GHz) with `[Noise Data]` (`Rn` in physical ohms).

## External Open-Source Datasets (BSD-3-Clause, from scikit-rf v1.9.0)

The following two files are copied verbatim (with whitespace-free filenames) from [scikit-rf](https://github.com/scikit-rf/scikit-rf) `v1.9.0` (`skrf/data/`), distributed under the **3-Clause BSD License**:

1. **`skrf-ring-slot-measured.s1p`**
   - **Type**: Genuine VNA measurement of a 1-port WR-10 waveguide ring slot antenna (`skrf.data.ring_slot_meas`).
   - **Format**: Touchstone 1.0, `# GHz S RI R 50.0`, 101 frequency points (75.0–110.0 GHz), with interleaved `! Port Impedance` comments.
   - **Upstream source**: <https://github.com/scikit-rf/scikit-rf/blob/v1.9.0/skrf/data/ring%20slot%20measured.s1p>

2. **`skrf-ring-slot.s2p`**
   - **Type**: Companion 2-port WR-10 waveguide ring slot reference/EM dataset (`skrf.data.ring_slot`, passive & reciprocal; included alongside the 1-port VNA measurement above).
   - **Format**: Touchstone 1.0, `# GHz S RI R 50.0`, 201 frequency points (75.0–110.0 GHz).
   - **Upstream source**: <https://github.com/scikit-rf/scikit-rf/blob/v1.9.0/skrf/data/ring%20slot.s2p>

### Upstream License Notice (BSD-3-Clause)

```text
Copyright (c) 2010, Alexander Arsenovic
All rights reserved.

Copyright (c) 2020, scikit-rf Developers
All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

* Redistributions of source code must retain the above copyright notice, this
  list of conditions and the following disclaimer.

* Redistributions in binary form must reproduce the above copyright notice, this
  list of conditions and the following disclaimer in the documentation and/or
  other materials provided with the distribution.

* Neither the name of the scikit-rf nor the names of its
  contributors may be used to endorse or promote products derived from this
  software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
