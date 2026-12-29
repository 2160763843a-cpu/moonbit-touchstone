# moonbit-touchstone

纯 MoonBit 实现的 Touchstone S 参数库：解析 `.s1p` / `.s2p` 网络参数文件，
做 S/Y/Z/ABCD 参数转换、网络级联、参考阻抗重归一化，并计算回波损耗、
插入损耗、VSWR、群时延等射频指标，导出 CSV / JSON / 文本报告。

Touchstone 是射频与微波领域交换网络参数的事实标准格式，矢量网络分析仪
（VNA）、电磁仿真软件和器件厂商的模型文件几乎都提供 `.s1p`/`.s2p` 数据。
MoonBit 生态此前没有现成的 Touchstone 解析与分析库，本项目填补这一空白：
零第三方依赖，只用 MoonBit 标准库，可编译到 Wasm / JS / Native，
适合在浏览器端做 S 参数可视化、或在工具链中做自动化验收。

## 功能

- **解析** Touchstone 1.0 与 2.0（1/2 端口）：选项行
  `# 单位 参数 格式 R 阻抗`（Hz/kHz/MHz/GHz，S/Y/Z/H/G，RI/MA/DB），
  `!` 注释，跨行续行，频率统一换算为 Hz；2 端口按规范的
  `11 21 12 22` 顺序读入。2.0 关键字行支持 `[Version]`、
  `[Number of Ports]`、`[Number of Frequencies]`、`[Reference]`
  （覆盖选项行 `R` 值）、`[Matrix Format] Full`、
  `[Two-Port Data Order]`（`21_12` / `12_21`）、`[Network Data]`、
  `[Noise Data]`（解析为噪声参数）、信息段跳过、`[End]`，声明的端口数与频点数
  会与数据核对。解析错误返回带行号的 `Err`，不 panic。
- **复数类型** `Complex`：四则运算运算符重载、模、相角、极坐标构造。
- **数据模型** `Network { ports, z0, kind, freqs, matrices, noise }`，
  按频点取矩阵/单个参数。
- **参数转换**：S↔Z、S↔Y（含矩阵求逆，奇异矩阵返回错误）、
  2 端口 S↔H/G（混合参数/逆混合参数）、2 端口 S↔ABCD、
  两个 2 端口网络级联、参考阻抗重归一化。
- **写出**：`Network::to_touchstone` 序列化回 `.s1p`/`.s2p` 文本，
  可选 RI/MA/DB 格式与频率单位，与解析器往返一致。
- **插值**：`interpolate_at` / `resample` 复数域线性插值，
  对齐不同扫频数据；越界报错不外推。
- **组合与去嵌入**：级联之外，`deembed_left` / `deembed_right`
  经 ABCD 逆矩阵去除 VNA 夹具（线缆、转接头、launch 结构）；
  `reduce_to_one_port(port~)` 将 2 端口约简为 1 端口（另一端口端接参考阻抗）。
- **指标**：回波损耗（dB）、插入损耗（dB）、VSWR、
  由 S21 相位差分近似的群时延；放大器稳定性 Rollett K 因子、
  `|Delta|` 与 mu 因子；输入阻抗 / 反射系数 / 归一化阻抗互转；
  `check_band` 按给定频段与 RL/IL 阈值给出是否通过与各自最差点。
- **导出**：CSV 字符串、JSON 字符串、人类可读 summary 报告、
  Smith 圆图轨迹 CSV（gamma 轨迹 + 输入阻抗 + 归一化阻抗）。

## 快速开始

运行自带 demo（解析一段内嵌的 `.s2p`，打印报告、CSV、级联与重归一化结果），
或直接读取真实 Touchstone 文件出报告：

```bash
moon run cmd/main
moon run cmd/main -- examples/series-resistor.s2p
moon run cmd/main -- examples/load-100ohm.s1p
```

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

## API 概览

| 类别 | 接口 |
| --- | --- |
| 解析 | `parse_s1p(text)`、`parse_s2p(text)`、`parse_touchstone(text, ports)`、`parse_touchstone_auto(text)`，均返回 `Result[Network, String]` |
| 数据 | `Network::point_count / freq_at / matrix_at / param_at / freq_min / freq_max` |
| 转换 | `Network::to_s / to_y / to_z / to_h / to_g / to_kind`、`convert_matrix`、`s_to_abcd`、`abcd_to_s`、`s_to_h / h_to_s / s_to_g / g_to_s` |
| 写出 | `Network::to_touchstone(format~, unit~)`、`FreqUnit` |
| 插值 | `Network::interpolate_at / param_interpolated_at / resample` |
| 组合 | `Network::cascade(other)`、`Network::renormalize(new_z0)`、`Network::deembed_left / deembed_right(fixture)`、`Network::reduce_to_one_port(port~)` |
| 指标 | `return_loss_db`、`insertion_loss_db`、`vswr`、`Network::return_loss_at / insertion_loss_at / vswr_at / group_delay_at / group_delays`、`stability`、`Network::stability_at`、`input_impedance`、`reflection_coefficient`、`Network::input_impedance_at`、`Network::check_band`、`BandCheck`、`BandMetric` |
| 导出 | `Network::to_csv / to_json / summary / smith_chart_csv`、`format_freq`、`format_fixed` |
| 复数 | `Complex::new / from_polar / from_polar_deg / abs / arg / arg_deg / conj / reciprocal`，运算符 `+ - * /` 与一元 `-` |

示例数据文件在 `examples/` 目录：`series-resistor.s2p`（50 Ω 串联电阻）、
`load-100ohm.s1p`（100 Ω 负载），文件注释中写明了各自的解析解。
完整接口说明见 [docs/API.md](docs/API.md)。

## 测试

```bash
moon check --deny-warn
moon test --deny-warn
```

测试 fixture 全部采用解析解已知的网络（串联电阻、L 型网络、理想直通、
理想延迟线、纯电阻负载），覆盖三种数据格式、单位换算、续行、错误行号、
转换往返一致性（误差 < 1e-9）、级联、重归一化、写出往返、插值、
去嵌入、稳定性因子、阻抗已知值、Touchstone 2.0 关键字行与噪声参数、
H/G 混合参数、端口约简与频带内指标检查。
GitHub Actions 在 Ubuntu / macOS /
Windows 三平台跑 `moon check --deny-warn`、格式检查与全目标测试。

## 路线图

- Touchstone 2.0 `[Matrix Format] Lower/Upper` 与各端口不同的
  参考阻抗
- N 端口（`.s3p` 及以上）解析与转换
- 幅相曲线 SVG 绘图导出
- 发布到 mooncakes.io

## 许可证

Apache-2.0，见 [LICENSE](LICENSE)。
