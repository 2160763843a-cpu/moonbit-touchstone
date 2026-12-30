# Cookbook — 实用示例集

本手册收录 6 个可直接运行的 `moonbit-touchstone` 常见射频工程任务示例：
读文件算指标、级联与重归一化、夹具去嵌入、混合模式与差分指标、时域/TDR 与因果性诊断、噪声相关矩阵与多级 Friis 级联。

> **CI 自动验证**：以下 6 个示例的完整代码均同步收录在仓库根目录的
> [`cookbook_test.mbt`](../cookbook_test.mbt) 中，由 `moon test --deny-warn` 与
> GitHub Actions 在全平台/全目标上自动编译并断言结果，确保代码始终与当前公开 API 一致。

## 1. 解析 Touchstone 文件并计算射频指标

在 CLI / 异步可执行包中可用 `@fs.read_text("examples/skrf-ring-slot.s2p")` 读入磁盘文本，
再交给 `parse_touchstone_auto`（或 `parse_s1p` / `parse_s2p` / `parse_s3p` / `parse_s4p`）。
下面演示解析 2 端口网络并计算回波损耗（RL）、插入损耗（IL）、VSWR、频带达标检查与无源性诊断：

```moonbit
let text =
  #|! Ideal 50 ohm series resistor
  #|# GHz S RI R 50
  #|0.5  0.333333333333 0  0.666666666667 0  0.666666666667 0  0.333333333333 0
  #|1.0  0.333333333333 0  0.666666666667 0  0.666666666667 0  0.333333333333 0
  #|2.0  0.333333333333 0  0.666666666667 0  0.666666666667 0  0.333333333333 0
let net = match @moonbit-touchstone.parse_touchstone_auto(text) {
  Ok(n) => n
  Err(message) => fail(message)
}
let rl = match net.return_loss_at(1) {
  Ok(v) => v // ~9.54 dB
  Err(message) => fail(message)
}
let il = match net.insertion_loss_at(1) {
  Ok(v) => v // ~3.52 dB
  Err(message) => fail(message)
}
let vswr = match net.vswr_at(1) {
  Ok(v) => v // 2.0
  Err(message) => fail(message)
}
let band = match
  net.check_band(
    0.5e9,
    2.0e9,
    min_return_loss_db=9.0,
    max_insertion_loss_db=4.0,
  ) {
  Ok(v) => v
  Err(message) => fail(message)
}
let passivity = match net.diagnose_passivity() {
  Ok(v) => v
  Err(message) => fail(message)
}
```

## 2. 网络级联与参考阻抗重归一化

两个 50 Ω 串联电阻级联等价于 100 Ω 串联电阻（`S21 = 0.5`，插入损耗 6.02 dB）；
将 50 Ω 串联电阻重归一化至 75 Ω 参考阻抗后，`S11 = 0.25`、`S21 = 0.75`：

```moonbit
let text =
  #|# GHz S RI R 50
  #|1.0  0.3333333333333333 0  0.6666666666666666 0  0.6666666666666666 0  0.3333333333333333 0
  #|2.0  0.3333333333333333 0  0.6666666666666666 0  0.6666666666666666 0  0.3333333333333333 0
let r50 = match @moonbit-touchstone.parse_s2p(text) {
  Ok(n) => n
  Err(message) => fail(message)
}
// 级联：S21 = 0.5
let r100 = match r50.cascade(r50) {
  Ok(n) => n
  Err(message) => fail(message)
}
// 50 Ω -> 75 Ω 重归一化：S11 = 0.25, S21 = 0.75
let r50_at_75 = match r50.renormalize(75.0) {
  Ok(n) => n
  Err(message) => fail(message)
}
```

## 3. 扫频重采样与夹具去嵌入

实际 VNA 测试中夹具和被测件（DUT）的扫频网格常不一致：先用 `resample` 将夹具对齐到
DUT 频点，再用 `deembed_left` / `deembed_right` 依次去除左右夹具以恢复纯 DUT 参数：

```moonbit
let fixture_raw = match
  @moonbit-touchstone.parse_s2p(
    "# GHz S RI R 50\n" +
    "1.0  0 0  0.5 0  0.5 0  0 0\n" +
    "3.0  0 0  0.5 0  0.5 0  0 0\n",
  ) {
  Ok(n) => n
  Err(message) => fail(message)
}
let dut = match
  @moonbit-touchstone.parse_s2p(
    "# GHz S RI R 50\n" +
    "1.0  0.3333333333333333 0  0.6666666666666666 0  0.6666666666666666 0  0.3333333333333333 0\n" +
    "2.0  0.3333333333333333 0  0.6666666666666666 0  0.6666666666666666 0  0.3333333333333333 0\n",
  ) {
  Ok(n) => n
  Err(message) => fail(message)
}
let fixture = match fixture_raw.resample([1.0e9, 2.0e9]) {
  Ok(n) => n
  Err(message) => fail(message)
}
let measured = match fixture.cascade(dut) {
  Ok(left_and_dut) =>
    match left_and_dut.cascade(fixture) {
      Ok(full) => full
      Err(message) => fail(message)
    }
  Err(message) => fail(message)
}
let recovered = match measured.deembed_left(fixture) {
  Ok(no_left) =>
    match no_left.deembed_right(fixture) {
      Ok(v) => v
      Err(message) => fail(message)
    }
  Err(message) => fail(message)
}
```

## 4. 混合模式 S 参数与差分指标

对 4 端口差分通道（端口对 `(1, 2)` 与 `(3, 4)`）计算混合模式矩阵与差分阻抗
（`Z_diff`）、共模阻抗（`Z_comm`）和共模抑制比（`CMRR`）：

```moonbit
let z0 = 50.0
let sdd11 = @moonbit-touchstone.Complex::real((90.0 - 100.0) / (90.0 + 100.0))
let scc11 = @moonbit-touchstone.Complex::real((30.0 - 25.0) / (30.0 + 25.0))
let thru = @moonbit-touchstone.Complex::real(0.9)
let zero = @moonbit-touchstone.Complex::zero()
let mixed_in : @moonbit-touchstone.MixedModeS = {
  sdd: [[sdd11, thru], [thru, sdd11]],
  sdc: [[zero, zero], [zero, zero]],
  scd: [[zero, zero], [zero, zero]],
  scc: [[scc11, thru], [thru, scc11]],
}
let s_se = match @moonbit-touchstone.mixed_mode_to_s(mixed_in) {
  Ok(m) => m
  Err(message) => fail(message)
}
let net : @moonbit-touchstone.Network = {
  ports: 4,
  z0,
  kind: S,
  freqs: [1.0e9, 2.0e9],
  matrices: [s_se, s_se],
  noise: [],
  reference_impedances: [z0, z0, z0, z0],
  version: V2_0,
  information: [],
  mixed_mode_order: [],
}
let metrics = match net.differential_metrics() {
  Ok(v) => v // z_diff = 90 ohm, z_comm = 30 ohm, cmrr_db = +inf
  Err(message) => fail(message)
}
```

## 5. 时域响应、TDR 阻抗剖面与因果性诊断

由含 DC 的单端口反射扫频计算 TDR 沿线阻抗剖面 `Z(t)`（传入传播速度后同步生成单程距离轴
`d = v*t/2`）、导出 CSV，并用负时间能量占比诊断因果性：

```moonbit
let n_freqs = 65
let df = 250.0e6
let round_trip_s = 1.0e-9
let two_pi = 6.283185307179586
let freqs : Array[Double] = []
let matrices : Array[Array[Array[@moonbit-touchstone.Complex]]] = []
for k in 0..<n_freqs {
  let f = k.to_double() * df
  let gamma = @moonbit-touchstone.Complex::from_polar(
    1.0 / 3.0,
    -two_pi * f * round_trip_s,
  )
  freqs.push(f)
  matrices.push([[gamma]])
}
let net : @moonbit-touchstone.Network = {
  ports: 1,
  z0: 50.0,
  kind: S,
  freqs,
  matrices,
  noise: [],
  reference_impedances: [50.0],
  version: V1_0,
  information: [],
  mixed_mode_order: [],
}
let tdr = match net.tdr_profile(velocity_m_per_s=2.0e8) {
  Ok(v) => v // d < 0.10 m 约 50 ohm，d > 0.10 m 约 100 ohm
  Err(message) => fail(message)
}
let csv = tdr.to_csv()
let causality = match net.diagnose_causality() {
  Ok(v) => v // passed = true
  Err(message) => fail(message)
}
```

## 6. 噪声相关矩阵与多级 Friis 级联分析

解析带 `[Noise Data]`（Touchstone 2.0 中 `Rn` 为物理 Ω）的两级放大器，提取单级
2×2 Hermitian 噪声相关矩阵，并用 `cascade_noise_analysis` 计算总噪声系数与总可用增益：

```moonbit
let stage1_text =
  #|[Version] 2.0
  #|# GHz S RI R 50
  #|[Number of Ports] 2
  #|[Number of Frequencies] 1
  #|[Number of Noise Frequencies] 1
  #|[Reference] 50 50
  #|[Network Data]
  #|1.0  0 0  3.1622776601683795 0  0 0  0 0
  #|[Noise Data]
  #|1.0  3.010299956639812 0 0 12.5
  #|[End]
let stage2_text =
  #|[Version] 2.0
  #|# GHz S RI R 50
  #|[Number of Ports] 2
  #|[Number of Frequencies] 1
  #|[Number of Noise Frequencies] 1
  #|[Reference] 50 50
  #|[Network Data]
  #|1.0  0 0  3.1622776601683795 0  0 0  0 0
  #|[Noise Data]
  #|1.0  6.020599913279624 0 0 25.0
  #|[End]
let stage1 = match @moonbit-touchstone.parse_s2p(stage1_text) {
  Ok(n) => n
  Err(message) => fail(message)
}
let stage2 = match @moonbit-touchstone.parse_s2p(stage2_text) {
  Ok(n) => n
  Err(message) => fail(message)
}
let corr = match stage1.noise_correlation_at(1.0e9) {
  Ok(v) => v // physically_realizable = true
  Err(message) => fail(message)
}
let cascade = match
  @moonbit-touchstone.cascade_noise_analysis(
    [stage1, stage2],
    1.0e9,
    @moonbit-touchstone.Complex::zero(),
  ) {
  Ok(v) => v // total_noise_factor = 2.3, total_available_gain = 100.0
  Err(message) => fail(message)
}
```

## 验证命令

```bash
moon test --deny-warn -f "*cookbook*"
```
