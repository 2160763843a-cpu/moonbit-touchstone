# API 参考

包名：`2160763843a-cpu/moonbit-touchstone`。所有可能失败的操作返回
`Result[T, String]`，错误信息说明原因（解析错误含行号，个别整体性错误如
端口数不支持/无数据记录除外），不 panic。公开矩阵函数要求传入形状正确的
方阵（1×1 或 2×2）。

## 数据类型

| 类型 | 说明 |
| --- | --- |
| `Complex { re, im }` | 复数，运算符 `+ - * /` 与一元 `-` 重载；`Complex::new/real/zero/one/from_polar/from_polar_deg`，方法 `abs/abs_sq/arg/arg_deg/conj/reciprocal/scale/div_real/is_close`；常量 `imag_unit`（虚数单位 i） |
| `ParamKind` | `S` / `Y` / `Z`，`name()` 返回 `"S"` 等 |
| `DataFormat` | Touchstone 数据格式 `RI` / `MA` / `DB` |
| `FreqUnit` | `Hz` / `KHz` / `MHz` / `GHz`，`name()` 与 `scale()`（每单位多少 Hz） |
| `Network { ports, z0, kind, freqs, matrices }` | 扫频数据集；`freqs` 单位 Hz，`matrices[i]` 为行主序参数矩阵（2 端口即 `[[S11, S12], [S21, S22]]`） |
| `Stability { k, delta_abs, mu, unconditionally_stable }` | 放大器稳定性指标，见下 |

## 解析（parse.mbt）

- `parse_s1p(text)` / `parse_s2p(text)`：按端口数解析 Touchstone 文本。
- `parse_touchstone(text, ports)`：通用入口，`ports` 为 1 或 2。
- `parse_touchstone_auto(text)`：优先按 Touchstone 2.0 的
  `[Number of Ports]` 推断端口数，否则按首行数据个数推断。

支持选项行 `# 单位 参数 格式 R 阻抗`（缺省 GHz/S/MA/50Ω，大小写不敏感）、
`!` 注释、跨行续行、Fortran `D` 指数；2 端口按规范 `11 21 12 22` 顺序读入。

Touchstone 2.0 关键字行（1/2 端口）：`[Version]`、`[Number of Ports]`、
`[Number of Frequencies]`、`[Number of Noise Frequencies]`、`[Reference]`
（每端口一个实数阻抗，或虚部为 0 的实部/虚部对，非零虚部报错；各端口须为同一正实数，覆盖选项行的
`R` 值）、`[Matrix Format] Full`、`[Two-Port Data Order]`（`21_12` / `12_21`）、
`[Network Data]`、`[Noise Data]`（解析为 `Network.noise`：频率、最小噪声系数 dB、最优源反射系数、归一化等效噪声电阻）、`[Begin Information]` /
`[End Information]`（跳过）、`[End]`。声明的端口数与频点数会与实际数据核对，
不一致返回带行号的错误；`[Matrix Format] Lower/Upper` 与各端口不同的参考
阻抗暂不支持，返回明确错误。

## 写出（write.mbt）

- `Network::to_touchstone(format~=RI, unit~=GHz)`：序列化回 Touchstone 1.0
  文本，可选 RI/MA/DB 格式与频率单位；与解析器往返一致。
  DB 格式下零模值写为 `-300` dB。

## 数据访问（network.mbt）

- `Network::point_count / freq_at / matrix_at / param_at / freq_min / freq_max`
- `Network::interpolate_at(freq_hz)`：复数域线性插值整矩阵；
  越界报错（不外推），频点须严格递增。
- `Network::param_interpolated_at(freq_hz, row, col)`：单个参数插值。
- `Network::resample(freqs_hz)`：重采样到新频点，用于对齐不同扫频数据；
  目标频点须严格递增，否则报错。

## 参数转换（convert.mbt）

- `Network::to_s / to_y / to_z / to_kind(kind)`：S/Y/Z 互转，
  矩阵奇异时返回错误（如理想直通的 Z 矩阵不存在）。
- `convert_matrix(matrix, from, to, z0)`：单矩阵转换。
- `s_to_abcd(s, z0)` / `abcd_to_s(abcd, z0)`：2 端口 S ↔ ABCD。
- `Network::cascade(other)`：两 2 端口级联（信号先过 `self`）；
  频点须一致，参考阻抗不同时自动重归一化。
- `Network::renormalize(new_z0)`：换参考阻抗，物理网络不变，结果为 S 参数。
  2 端口经 ABCD 实现，`S21 == 0` 的网络会报错；1 端口经 Z 实现，
  理想开路（Γ = 1）会因奇异报错。`cascade`/`deembed` 同样要求非零传输。

## 去嵌入（deembed.mbt）

- `Network::deembed_left(fixture)`：去除 DUT 之前的夹具
  （`self = fixture.cascade(dut)` 时恢复 `dut`）。
- `Network::deembed_right(fixture)`：去除 DUT 之后的夹具。
- 经 ABCD 逆矩阵实现；频点须一致（先用 `resample` 对齐），
  夹具阻抗不同时自动重归一化。

## 指标（metrics.mbt / stability.mbt / impedance.mbt）

- `return_loss_db(gamma)`、`insertion_loss_db(s21)`、`vswr(gamma)`；
  网络版：`Network::return_loss_at / insertion_loss_at / vswr_at(index)`。
- `Network::group_delay_at(index)` / `group_delays()`：
  由 S21 相位差分近似的群时延（秒）。
- `stability(s_matrix)` / `Network::stability_at(index)`：
  Rollett K 因子、`|Delta|`、Edwards-Sinsky mu 因子与无条件稳定判据
  （`K > 1` 且 `|Delta| < 1`）；`s_delta(s_matrix)` 单独取 Delta。
- `input_impedance(gamma, z0)` / `reflection_coefficient(zin, z0)` /
  `normalized_impedance(zin, z0)`：阻抗与反射系数互转，
  开路（`gamma = 1`）等奇异情形返回错误。
- `Network::input_impedance_at(index, port~=0)`：由对角 Sii 计算
  输入阻抗（另一端口接参考阻抗终端）。

## 导出（export.mbt / impedance.mbt）

- `Network::to_csv()`：`freq_hz` + 各参数实/虚部列。
- `Network::to_json()`：`{ports, z0, kind, points:[{freq_hz, matrix}]}`。
- `Network::summary()`：人类可读报告（频段、RL/IL/VSWR 表）。
- `Network::smith_chart_csv()`：Smith 圆图轨迹数据
  `freq_hz,gamma_re,gamma_im,zin_re,zin_im,znorm_re,znorm_im`。
- `format_freq(hz)`、`format_fixed(value, decimals)`：格式化辅助。

## 命令行（cmd/main）

```bash
moon run cmd/main                          # 内嵌 demo
moon run cmd/main -- path/to/file.s2p      # 读取真实文件并出报告
moon run cmd/main -- path/to/file.s1p
```

文件模式打印 summary、CSV 导出与 Smith 圆图 CSV；文件不可读或解析失败
时打印错误并以非零码退出。
