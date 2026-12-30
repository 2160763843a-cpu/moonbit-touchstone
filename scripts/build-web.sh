#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

moon build --target wasm --release cmd/wasm
cp _build/wasm/release/build/cmd/wasm/wasm.wasm web/touchstone.wasm

mkdir -p web/data
cp examples/measured-amplifier.s2p examples/skrf-ring-slot-measured.s1p examples/series-resistor.s2p web/data/

ls -lh web/touchstone.wasm
