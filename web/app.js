const PRESETS = {
  amplifier: {
    filename: "measured-amplifier.s2p",
    url: "./data/measured-amplifier.s2p",
    portsHint: 2,
  },
  ring_slot: {
    filename: "skrf-ring-slot-measured.s1p",
    url: "./data/skrf-ring-slot-measured.s1p",
    portsHint: 1,
  },
  resistor: {
    filename: "series-resistor.s2p",
    url: "./data/series-resistor.s2p",
    portsHint: 2,
  },
};

const utf8Decoder = new TextDecoder("utf-8");

const wasmBadge = document.getElementById("wasm-badge");
const fileInput = document.getElementById("file-input");
const presetButtons = Array.from(document.querySelectorAll(".preset-btn"));
const datasetNameEl = document.getElementById("dataset-name");
const textInput = document.getElementById("touchstone-input");
const analyzeBtn = document.getElementById("analyze-btn");
const downloadSvgBtn = document.getElementById("download-svg-btn");
const timingText = document.getElementById("timing-text");
const errorBanner = document.getElementById("error-banner");

const kpiNetwork = document.getElementById("kpi-network");
const kpiPoints = document.getElementById("kpi-points");
const kpiRange = document.getElementById("kpi-range");
const kpiZ0 = document.getElementById("kpi-z0");
const kpiPassivity = document.getElementById("kpi-passivity");
const smithContainer = document.getElementById("smith-container");
const metricsHeadRow = document.getElementById("metrics-head-row");
const metricsBody = document.getElementById("metrics-body");
const tableNote = document.getElementById("table-note");

let wasm = null;
let currentFilename = "measured-amplifier.s2p";
let currentPortsHint = 0;
let lastSvgText = "";
let debounceTimer = null;

function inferPortsFromFilename(name) {
  const m = /\.s(\d+)p$/i.exec(name.trim());
  if (!m) return 0;
  const n = parseInt(m[1], 10);
  return Number.isFinite(n) && n >= 1 ? n : 0;
}

function readWasmUtf8(lenFn, byteFn) {
  const n = lenFn();
  const buf = new Uint8Array(n);
  for (let i = 0; i < n; i++) {
    buf[i] = byteFn(i);
  }
  return utf8Decoder.decode(buf);
}

function showError(message) {
  errorBanner.textContent = message;
  errorBanner.classList.remove("hidden");
  downloadSvgBtn.disabled = true;
}

function clearError() {
  errorBanner.textContent = "";
  errorBanner.classList.add("hidden");
}

function fmtNum(v, decimals) {
  if (v === null || v === undefined || !Number.isFinite(v)) {
    return "∞";
  }
  return v.toFixed(decimals);
}

function renderSmithSvg(svgText) {
  const doc = new DOMParser().parseFromString(svgText, "image/svg+xml");
  const parserErr = doc.querySelector("parsererror");
  if (parserErr) {
    throw new Error("Generated SVG failed XML validation");
  }
  const svgEl = document.importNode(doc.documentElement, true);
  smithContainer.replaceChildren(svgEl);
}

function renderTable(report) {
  const isTwoPort = report.ports === 2;
  const cols = isTwoPort
    ? ["Freq", "|S11|", "RL (dB)", "|S21|", "IL (dB)", "VSWR"]
    : ["Freq", "|S11|", "RL (dB)", "VSWR"];

  metricsHeadRow.replaceChildren(
    ...cols.map((label) => {
      const th = document.createElement("th");
      th.textContent = label;
      return th;
    }),
  );

  const frag = document.createDocumentFragment();
  for (const pt of report.points) {
    const tr = document.createElement("tr");
    const cells = isTwoPort
      ? [
          pt.freq_str,
          fmtNum(pt.s11_abs, 4),
          fmtNum(pt.rl_db, 2),
          fmtNum(pt.s21_abs, 4),
          fmtNum(pt.il_db, 2),
          fmtNum(pt.vswr, 3),
        ]
      : [
          pt.freq_str,
          fmtNum(pt.s11_abs, 4),
          fmtNum(pt.rl_db, 2),
          fmtNum(pt.vswr, 3),
        ];
    for (const val of cells) {
      const td = document.createElement("td");
      td.textContent = val;
      tr.appendChild(td);
    }
    frag.appendChild(tr);
  }
  metricsBody.replaceChildren(frag);
  tableNote.textContent = `${report.points.length} rows`;
}

function renderSummary(report) {
  kpiNetwork.textContent = `${report.ports}-port ${report.kind} (v${report.version})`;
  kpiPoints.textContent =
    report.noise_count > 0
      ? `${report.point_count} (+${report.noise_count} noise)`
      : `${report.point_count}`;
  kpiRange.textContent = `${report.freq_min_str} – ${report.freq_max_str}`;
  kpiZ0.textContent = `${fmtNum(report.z0, 1)} Ω`;

  kpiPassivity.classList.remove("ok", "warn");
  if (report.passive === true) {
    kpiPassivity.textContent = `Passive (σmax ${fmtNum(report.worst_sigma_max, 4)})`;
    kpiPassivity.classList.add("ok");
  } else if (report.passive === false) {
    kpiPassivity.textContent = `Active (σmax ${fmtNum(report.worst_sigma_max, 3)})`;
    kpiPassivity.classList.add("warn");
  } else {
    kpiPassivity.textContent = "—";
  }
}

function runAnalysis() {
  if (!wasm) return;
  const source = textInput.value;
  if (!source.trim()) {
    showError("Please paste Touchstone text or select a preset dataset.");
    return;
  }

  const t0 = performance.now();
  wasm.ts_reset_input();
  for (const ch of source) {
    wasm.ts_push_input_char(ch.codePointAt(0));
  }
  for (const ch of currentFilename) {
    wasm.ts_push_title_char(ch.codePointAt(0));
  }
  const rc = wasm.ts_analyze(currentPortsHint);
  const elapsedMs = performance.now() - t0;

  if (rc !== 0) {
    const errMsg = readWasmUtf8(wasm.ts_get_error_len, wasm.ts_get_error_byte);
    showError(errMsg || "Touchstone parse/analysis failed.");
    timingText.textContent = `${elapsedMs.toFixed(1)} ms`;
    return;
  }

  const jsonText = readWasmUtf8(wasm.ts_get_json_len, wasm.ts_get_json_byte);
  const svgText = readWasmUtf8(wasm.ts_get_svg_len, wasm.ts_get_svg_byte);
  const report = JSON.parse(jsonText);

  clearError();
  lastSvgText = svgText;
  downloadSvgBtn.disabled = false;
  renderSummary(report);
  renderSmithSvg(svgText);
  renderTable(report);
  timingText.textContent = `Wasm: ${elapsedMs.toFixed(1)} ms`;
}

async function loadPreset(key) {
  const preset = PRESETS[key];
  if (!preset) return;
  for (const btn of presetButtons) {
    btn.classList.toggle("active", btn.dataset.preset === key);
  }
  currentFilename = preset.filename;
  currentPortsHint = preset.portsHint;
  datasetNameEl.textContent = preset.filename;

  try {
    const resp = await fetch(preset.url);
    if (!resp.ok) {
      throw new Error(`HTTP ${resp.status} fetching ${preset.url}`);
    }
    textInput.value = await resp.text();
    runAnalysis();
  } catch (err) {
    showError(`Failed to load preset ${preset.filename}: ${err.message}`);
  }
}

for (const btn of presetButtons) {
  btn.addEventListener("click", () => loadPreset(btn.dataset.preset));
}

fileInput.addEventListener("change", async (e) => {
  const file = e.target.files?.[0];
  if (!file) return;
  for (const btn of presetButtons) btn.classList.remove("active");
  currentFilename = file.name;
  currentPortsHint = inferPortsFromFilename(file.name);
  datasetNameEl.textContent = file.name;
  textInput.value = await file.text();
  runAnalysis();
  fileInput.value = "";
});

textInput.addEventListener("input", () => {
  for (const btn of presetButtons) btn.classList.remove("active");
  // Auto-detect port count when user edits/pastes custom text.
  currentPortsHint = 0;
  currentFilename = "custom-input";
  datasetNameEl.textContent = "custom-input (auto-detect)";
  clearTimeout(debounceTimer);
  debounceTimer = setTimeout(() => runAnalysis(), 180);
});

analyzeBtn.addEventListener("click", () => runAnalysis());

downloadSvgBtn.addEventListener("click", () => {
  if (!lastSvgText) return;
  const blob = new Blob([lastSvgText], { type: "image/svg+xml;charset=utf-8" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  const base = currentFilename.replace(/\.[^.]+$/, "") || "smith-chart";
  a.href = url;
  a.download = `${base}-smith.svg`;
  document.body.appendChild(a);
  a.click();
  a.remove();
  URL.revokeObjectURL(url);
});

async function boot() {
  try {
    const resp = await fetch("./touchstone.wasm");
    if (!resp.ok) {
      throw new Error(`HTTP ${resp.status} loading touchstone.wasm`);
    }
    const bytes = await resp.arrayBuffer();
    const { instance } = await WebAssembly.instantiate(bytes, {});
    wasm = instance.exports;

    const kb = (bytes.byteLength / 1024).toFixed(1);
    wasmBadge.classList.remove("loading");
    wasmBadge.classList.add("ready");
    wasmBadge.textContent = `MoonBit Wasm · ${kb} KB`;

    await loadPreset("amplifier");
  } catch (err) {
    wasmBadge.classList.remove("loading");
    wasmBadge.classList.add("error");
    wasmBadge.textContent = "Wasm Load Error";
    showError(`Failed to load MoonBit WebAssembly module: ${err.message}`);
  }
}

boot();
