# moonbit-touchstone

> English version: [README.en.md](README.en.md)

纯 MoonBit 实现的 Touchstone S 参数库：解析 `.s1p` / `.s2p` / `.s3p` / `.s4p`（及任意 N 端口）网络参数文件，
做 S/Y/Z/ABCD 参数转换、网络级联、参考阻抗重归一化，并计算回波损耗、
插入损耗、VSWR、群时延等射频指标，导出 CSV / JSON / 文本报告。

Touchstone 是射频与微波领域交换网络参数的事实标准格式，矢量网络分析仪
（VNA）、电磁仿真软件和器件厂商的模型文件几乎都提供 `.s1p`/`.s2p`/`.s3p`/`.s4p` 等数据。
MoonBit 生态此前没有现成的 Touchstone 解析与分析库，本项目填补这一空白：
零第三方依赖，只用 MoonBit 标准库，可编译到 Wasm / JS / Native，
适合在浏览器端做 S 参数可视化、或在工具链中做自动化验收。

## 功能

- **解析** Touchstone 1.0、1.1、2.0 与 2.1（1 端口、2 端口及任意 N 端口）：选项行
  `# 单位 参数 格式 R 阻抗`（Hz/kHz/MHz/GHz，S/Y/Z/H/G，RI/MA/DB；支持 Touchstone 1.1
  TSIRD 5.1 的每端口 `R n1 ... np`），`!` 注释，跨行续行，频率统一换算为 Hz。
  1 端口读 `S11`；2 端口按规范的 `11 21 12 22` 顺序读入；3 端口及以上按 N×N 矩阵
  行主序跨行续写读入，提供 `parse_s3p` / `parse_s4p`、`parse_touchstone(text, ports)`
  与支持多行标准 `.s3p`/`.s4p` 的 `parse_touchstone_auto`。Touchstone 1.0/1.1 的
  `Y`/`Z`/`H`/`G` 按 `R` 自动去归一化还原物理单位，且支持 2 端口末尾噪声行；
  Touchstone 2.0/2.1 的 `Y`/`Z`/`H`/`G` 与 `[Noise Data]` 的 `Rn`（Ω）均按规范以物理单位处理。
  2.0/2.1 关键字行支持 `[Version]`（`2.0` / `2.1`）、`[Number of Ports]`、
  `[Number of Frequencies]`、`[Number of Noise Frequencies]`、单行/多行 `[Reference]`
  （正实每端口参考阻抗，保存到 `Network.reference_impedances`，规范不允许的复数参考阻抗报明确错误）、
  `[Matrix Format]`（`Full` / `Lower` / `Upper`）、`[Two-Port Data Order]`（`21_12` / `12_21`）、
  单行/多行 `[Mixed-Mode Order]`、`[Begin Information]` / `[End Information]`
  （保留为 `Network.information` 键值对并支持往返）、`[Network Data]`、`[Noise Data]` 与 `[End]`
  （TSIRD 4.1 禁止 `[End]` 后非注释文本）。未知头部关键字行按前向兼容策略跳过，
  关键字顺序错误、重复关键字、端口数与数据不一致等严格返回带行号的 `Err`，不 panic。
- **复数类型** `Complex`：四则运算运算符重载、模、相角、极坐标构造。
- **数据模型** `Network { ports, z0, kind, freqs, matrices, noise, reference_impedances, version, information, mixed_mode_order }`，
  按频点取矩阵/单个参数，支持 `information_get` / `is_mixed_mode`。
- **N 端口通用操作**：`select_ports` 选任意端口子集（其余端口接参考阻抗
  端接，返回主顺序子矩阵子网络）；N 端口 `renormalize` 采用矩阵公式
  `S'=(S-ΓI)(I-ΓS)^-1`；`is_reciprocal` / `is_passive` 对任意 N 端口做
  互易性与无源性检查（`I - SᴴS >= 0`）。
- **参数转换**：S↔Z、S↔Y（含矩阵求逆，奇异矩阵返回错误）、
  2 端口 S↔H/G（混合参数/逆混合参数）、2 端口 S↔ABCD、
  两个 2 端口网络级联、参考阻抗重归一化。
- **混合模式与差分指标**：4 端口单端 S 矩阵 ↔ 混合模式 S 块（`Sdd` / `Sdc` / `Scd` / `Scc`），
  依据 Touchstone 2.1 附录 A 的通用 N 端口 `[Mixed-Mode Order]` 变换
  （`s_to_mixed_mode_ordered` / `mixed_mode_ordered_to_s`、`Network::to_mixed_mode` /
  `to_single_ended`，`Network::mixed_mode_at` 自动识别已混合模式网络），以及随频率输出的
  差分阻抗、共模阻抗与 CMRR（`differential_impedance`、`common_mode_impedance`、
  `cmrr_db`、`Network::differential_metrics_at / differential_metrics`）。
- **写出**：`Network::to_touchstone` 序列化回 Touchstone 1.0 文本，
  可选 RI/MA/DB 格式与频率单位，与解析器往返一致；
  `Network::to_touchstone_v2` / `to_touchstone_v2_checked` 写出 Touchstone 2.0/2.1
  关键字头、完整每端口 `[Reference]`、`[Mixed-Mode Order]`、`[Begin Information]`、
  `[Network Data]`、`[Noise Data]` 与 `[End]`，支持 N 端口与元数据无损往返。
- **插值**：`interpolate_at` / `resample` 复数域线性插值，
  对齐不同扫频数据；越界报错不外推。
- **组合与去嵌入**：级联之外，`deembed_left` / `deembed_right`
  经 ABCD 逆矩阵去除 VNA 夹具（线缆、转接头、launch 结构）；
  `reduce_to_one_port(port~)` 将任意 ≥ 2 端口网络约简为 1 端口（保留指定端口，其余端口端接参考阻抗，等价于 `select_ports([port])`）。
- **指标**：回波损耗（dB）、插入损耗（dB）、VSWR、
  由 S21 相位差分近似的群时延；放大器稳定性 Rollett K 因子、
  `|Delta|` 与 mu 因子；输入阻抗 / 反射系数 / 归一化阻抗互转；
  `check_band` 按给定频段与 RL/IL 阈值给出是否通过与各自最差点；
  群时延在 S21 = 0 时返回明确的“未定义”错误。
- **噪声相关矩阵、级联噪声与可用增益**：基于 `[Noise Data]`（Fmin、Γopt、归一化 Rn）
  计算任意源反射系数下的噪声系数 `noise_factor` / `noise_figure_db`、
  2×2 Hermitian 链式/噪声波相关矩阵（`NoiseParams::correlation_matrix` /
  `Network::noise_correlation_at`）、多级 Friis 级联噪声分析
  （`friis_noise_factor` / `friis_noise_figure_db` / `cascade_noise_analysis`，
  自动传播级间失配反射系数），以及 `available_gain` / `Network::available_gain_at / available_gain_db_at`。
- **无源性与因果性结构化诊断**：`max_singular_value` 与 `Network::diagnose_passivity`
  逐频点计算 S 矩阵最大奇异值与无源裕量并给出最差频点；`Network::diagnose_causality`
  以时域负时间能量占比诊断因果性。
- **稳定性圆**：`input_stability_circle` / `output_stability_circle` /
  `stability_circles` 与 `Network::stability_circles_at(index)` 返回输入/输出
  稳定性圆的圆心、半径与 `stable_inside`（稳定区在圆内或圆外）。
- **增益圆**：`available_gain_circle` / `power_gain_circle` 及
  `Network::available_gain_circle_at / power_gain_circle_at(index, target_gain_db)`
  按目标增益（dB）返回圆心与半径，`GainCircle` 带 `center`/`radius`。
- **时域响应与 TDR 阻抗剖面**：`Network::time_domain_response(row~, col~, freq_step_hz?)`
  将 S 参数重采样到均匀频点、负频共轭补全后做迭代基-2 IFFT，返回
  `TimeDomainResponse { dt, times, impulse, step }` 与 `to_csv()`；
  `Network::tdr_profile(port~, freq_step_hz?, velocity_m_per_s?)` 由阶跃响应反推
  沿线阻抗剖面 `Z(t)`（给定传播速度时附带单程距离轴 `d = v*t/2`）并支持 CSV 导出。
- **健壮性**：公开矩阵函数对非方阵/ragged/空矩阵返回明确错误而不崩溃；
  `Complex::reciprocal` 与复数除法采用 Smith 缩放防上下溢，`matrix_inverse`
  采用相对奇异阈值；`group_delay` 分段解缠绕且在 S21 = 0 时返回明确错误；
  输入与计算均有明确上限：端口数 ≤ 32、频点数/噪声点数 ≤ 1,000,000、
  单行长度 ≤ 65,536 字符、FFT 长度 ≤ 65,536（`MAX_FFT_SIZE`），超限返回明确错误。
- **导出**：CSV 字符串（≥10 端口列名下划线消歧）、JSON 字符串（保留每端口
  `reference_impedances` 与 `noise`）、人类可读 summary 报告、
  Smith 圆图轨迹 CSV（gamma 轨迹 + 输入阻抗 + 归一化阻抗）、时域 CSV。

## 快速开始

运行自带 demo（解析一段内嵌的 `.s2p`，打印报告、CSV、级联与重归一化结果），
或直接读取真实 Touchstone 文件出报告：

```bash
moon run cmd/main
moon run cmd/main -- examples/series-resistor.s2p
moon run cmd/main -- examples/load-100ohm.s1p
moon run cmd/main -- examples/measured-amplifier.s2p
moon run cmd/main -- examples/measured-antenna.s1p
moon run cmd/main -- smith examples/skrf-ring-slot-measured.s1p -o smith.svg
```

在线演示（MoonBit 编译的 WebAssembly，浏览器内解析 .s1p/.s2p 并渲染 Smith 圆图）：https://2160763843a-cpu.github.io/moonbit-touchstone/

作为库引用（已发布到 [mooncakes](https://mooncakes.io/docs/2160763843a-cpu/moonbit-touchstone)）：

```bash
moon add 2160763843a-cpu/moonbit-touchstone
```

然后在 `moon.pkg` 里 import：

```text
import {
  "2160763843a-cpu/moonbit-touchstone",
}
```

解析并分析一段 50 Ω 串联电阻的 S 参数
（解析解：S11 = S22 = 1/3，S21 = S12 = 2/3，插入损耗约 3.52 dB）：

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
  // 级联自身等价于 100 Ω 串联电阻，S21 = 0.5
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

## 实测与公开数据集示例

`examples/` 除了解析解已知的 `series-resistor.s2p` / `load-100ohm.s1p` 与两份合成演示文件
（`measured-amplifier.s2p`、`measured-antenna.s1p`）外，还收录了两份来自
[scikit-rf](https://github.com/scikit-rf/scikit-rf) `v1.9.0`（BSD-3-Clause 许可，完整出处与许可声明见
[examples/README.md](examples/README.md)）的真实公开数据集：

- `examples/skrf-ring-slot-measured.s1p`：WR-10（75–110 GHz）波导环形缝隙天线真实 VNA 实测 1 端口数据（101 频点，含行间 `! Port Impedance` 注释，RL 约 0.75–23.12 dB）。
- `examples/skrf-ring-slot.s2p`：配套的 2 端口 WR-10 环形缝隙参考数据集（201 频点，75–110 GHz，无源互易，RL 约 1.35–20.83 dB、IL 约 0.20–5.85 dB）。
- `examples/measured-amplifier.s2p`：合成演示用 Touchstone 2.0 2 端口放大器（8 频点，含物理 Ω 单位 `[Noise Data]`）。
- `examples/measured-antenna.s1p`：合成演示用 1 端口天线扫频（11 频点）。

```bash
moon run cmd/main -- examples/skrf-ring-slot-measured.s1p
moon run cmd/main -- examples/skrf-ring-slot.s2p
moon run cmd/main -- examples/measured-amplifier.s2p
moon run cmd/main -- examples/measured-antenna.s1p
```

也可以直接用库 API 验证混合模式 S 与 Touchstone 2.0 写出往返：

```mbt check
///|
test "mixed-mode S and Touchstone 2.0 round trip" {
  let c = @moonbit-touchstone.Complex::new
  let z = c(0.0, 0.0)
  let o = c(1.0, 0.0)
  // 4 端口单端 S 矩阵仅 S31 = 1：四个混合模式块都在 [1][0] 得到 1/2。
  let s = [[z, z, z, z], [z, z, z, z], [o, z, z, z], [z, z, z, z]]
  let mixed = match @moonbit-touchstone.s_to_mixed_mode(s) {
    Ok(v) => v
    Err(message) => fail(message)
  }
  assert_true(mixed.sdd[1][0].is_close(c(0.5, 0.0)))
  assert_true(mixed.sdc[1][0].is_close(c(0.5, 0.0)))
  let text =
    #|[Version] 2.0
    #|# GHz S RI R 50
    #|[Number of Ports] 2
    #|[Number of Frequencies] 1
    #|[Number of Noise Frequencies] 1
    #|[Reference] 50 50
    #|[Network Data]
    #|1.0  0.1 0  0.8 0  0.8 0  0.1 0
    #|[Noise Data]
    #|1.0  1.5 0.3 45 10.0
    #|[End]
  let network = match @moonbit-touchstone.parse_s2p(text) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  let v2 = network.to_touchstone_v2()
  assert_true(v2.contains("[Noise Data]"))
  let back = match @moonbit-touchstone.parse_s2p(v2) {
    Ok(n) => n
    Err(message) => fail(message)
  }
  assert_eq(back.noise.length(), 1)
  assert_true((back.noise[0].rn_normalized - 0.2).abs() < 1.0e-12)
}
```

## API 概览

| 类别 | 接口 |
| --- | --- |
| 解析 | `parse_s1p(text)`、`parse_s2p(text)`、`parse_s3p(text)`、`parse_s4p(text)`、`parse_touchstone(text, ports)`（任意 N）、`parse_touchstone_auto(text)`，均返回 `Result[Network, String]` |
| 数据 | `Network::point_count / freq_at / matrix_at / param_at / freq_min / freq_max / is_mixed_mode / information_get`、`TouchstoneVersion` |
| 转换 | `Network::to_s / to_y / to_z / to_h / to_g / to_kind`、`convert_matrix`、`s_to_abcd`、`abcd_to_s`、`s_to_h / h_to_s / s_to_g / g_to_s` |
| 混合模式/差分 | `s_to_mixed_mode`、`mixed_mode_to_s`、`s_to_mixed_mode_ordered`、`mixed_mode_ordered_to_s`、`MixedModeS`、`MixedModeDescriptor`、`Network::to_mixed_mode / to_single_ended / mixed_mode_at`、`differential_impedance`、`common_mode_impedance`、`cmrr_db`、`DifferentialMetrics`、`Network::differential_metrics_at / differential_metrics` |
| 写出 | `Network::to_touchstone(format~, unit~)`、`Network::to_touchstone_v2(format~, unit~, matrix_format~)`、`Network::to_touchstone_v2_checked(...)`、`FreqUnit`、`MatrixFormat` |
| 插值 | `Network::interpolate_at / param_interpolated_at / resample` |
| 组合 | `Network::cascade(other)`、`Network::renormalize(new_z0)`、`Network::deembed_left / deembed_right(fixture)`、`Network::reduce_to_one_port(port~)`、`Network::select_ports(ports)` |
| N 端口/诊断 | `Network::select_ports(ports)`、N 端口 `renormalize`、`is_reciprocal`、`is_passive`、`max_singular_value`、`Network::is_reciprocal / is_passive / diagnose_passivity / diagnose_causality`、`PassivityReport`、`CausalityReport` |
| 指标 | `return_loss_db`、`insertion_loss_db`、`vswr`、`Network::return_loss_at / insertion_loss_at / vswr_at / group_delay_at / group_delays`、`stability`、`Network::stability_at`、`input_impedance`、`reflection_coefficient`、`Network::input_impedance_at`、`Network::check_band`、`BandCheck`、`BandMetric` |
| 噪声/增益 | `NoiseParams::noise_factor / noise_figure_db / correlation_matrix`、`Network::noise_params_at / noise_factor / noise_figure_db / noise_correlation_at`、`friis_noise_factor`、`friis_noise_figure_db`、`cascade_noise_analysis`、`NoiseCorrelationMatrix`、`CascadeNoiseResult`、`available_gain`、`Network::available_gain_at / available_gain_db_at` |
| 稳定性圆 | `input_stability_circle`、`output_stability_circle`、`stability_circles`、`StabilityCircle`、`StabilityCircles`、`Network::stability_circles_at` |
| 增益圆 | `available_gain_circle`、`power_gain_circle`、`GainCircle`、`Network::available_gain_circle_at / power_gain_circle_at` |
| 时域/TDR | `inverse_fft`、`Network::time_domain_response`、`TimeDomainResponse`、`Network::tdr_profile`、`TdrProfile`、`to_csv` |
| 导出 | `Network::to_csv / to_json / summary / smith_chart_csv`、`TimeDomainResponse::to_csv`、`format_freq`、`format_fixed` |
| 复数 | `Complex::new / from_polar / from_polar_deg / abs / arg / arg_deg / conj / reciprocal`，运算符 `+ - * /` 与一元 `-` |

示例数据文件在 `examples/` 目录：`series-resistor.s2p`（50 Ω 串联电阻）、
`load-100ohm.s1p`（100 Ω 负载），文件注释中写明了各自的解析解；
`measured-amplifier.s2p`（2 端口 Touchstone 2.0，含噪声数据）和
`measured-antenna.s1p`（1 端口扫频）是合成的实测风格演示数据。
完整接口说明见 [docs/API.md](docs/API.md)，6 个可运行任务示例见
[docs/COOKBOOK.md](docs/COOKBOOK.md)（同步由 `cookbook_test.mbt` 在 CI 中验证），
吞吐量基准见 [docs/BENCHMARKS.md](docs/BENCHMARKS.md)，版本历史见 [CHANGELOG.md](CHANGELOG.md)。

## 测试

```bash
moon check --deny-warn
moon test --deny-warn
moon bench --release   # 可选：手动运行性能基准（不作为 CI 门禁）
```

测试 fixture 全部采用解析解已知的网络（串联电阻、L 型网络、理想直通、
理想延迟线、纯电阻负载），覆盖三种数据格式、单位换算、续行、错误行号、
转换往返一致性（误差 < 1e-9）、级联、重归一化、写出往返、插值、
去嵌入、稳定性因子、阻抗已知值、Touchstone 2.0 关键字行与噪声参数、
H/G 混合参数、端口约简与频带内指标检查、混合模式 S（Sdd/Sdc/Scd/Scc）
与 Touchstone 2.0 写出往返、噪声系数与可用增益、稳定性圆、增益圆、每端口参考阻抗、
时域冲激/阶跃响应、N 端口（3/4/5 端口 .s3p/.s4p 解析、v2 往返、端口子网络约简、
N 端口重归一化、互易性与无源性），以及 ragged 矩阵与 S21=0 群时延的健壮性测试。
GitHub Actions 在 Ubuntu / macOS /
Windows 三平台跑 `moon check --deny-warn`、格式检查与全目标测试。

## 独立数值验证

`tools/reference_check.py` 使用真实安装的 **`scikit-rf 1.9.0`**（`skrf.Network`）
对同一组 1 GHz 复数 2 端口网络生成 S→Z、S→Y、级联和 50→75 Ω 重归一化参考值到
`evidence/reference.json`（`engine: "scikit-rf 1.9.0"`，`scikit_rf_used: true`；
未安装 `scikit-rf` 时自动回退到 NumPy 公式并如实标记）；MoonBit 测试在 **1e-9**
绝对容差内逐元素断言一致。方法与复现命令见
[docs/VALIDATION.md](docs/VALIDATION.md)。当前共 **119** 个测试通过（含确定性往返属性测试、Cookbook 示例验证与 CLI Smith SVG XML 测试）。

## 路线图

- 幅相曲线 SVG 绘图导出
- 幅相解缠绕插值与时域加窗/DC 外推选项

## 许可证

Apache-2.0，见 [LICENSE](LICENSE)。
