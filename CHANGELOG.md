# Changelog

本项目遵循语义化版本号；以下按版本记录主要变更。

## v0.11.0

规范边角与独立验证证据。

- Touchstone 2.0 `[Matrix Format]` 完整支持 `Full` / `Lower` / `Upper`：
  三角格式按行含对角线读入并对称重建完整 N×N 矩阵；`to_touchstone_v2`
  增加 `matrix_format~` 参数，支持 Full/Lower/Upper 写出往返
  （三角写出假设矩阵对称；2 端口 Full 仍保持 `11 21 12 22` 特殊顺序）。
- 输入严格校验与明确上限：新增公开常量 `MAX_PORTS = 32`、
  `MAX_FREQUENCIES = 1000000`、`MAX_NOISE_FREQUENCIES = 1000000`、
  `MAX_LINE_LENGTH = 65536`；端口数、声明/实际频点数、噪声点数、单行长度
  超限均返回明确错误，并配测试覆盖。
- 独立数值对照验证：新增 `tools/reference_check.py`（NumPy 手算标准公式；
  环境未安装 scikit-rf 时自动回退并在 JSON 中记录引擎），生成
  `evidence/reference.json`（同一组 1 GHz 复数 2 端口网络的 S→Z、S→Y、
  级联、50→75 Ω 重归一化参考值）；新增 `docs/VALIDATION.md` 说明方法、容差
  与结果；MoonBit 测试在 1e-9 绝对容差内逐元素断言一致。
- 更新 README / README.en.md / docs/API.md，版本号 `0.11.0`
  （共 78 个测试通过，原有 75 个无回归）。

## v0.10.0

正式版打磨，不新增功能。

- 新增本 `CHANGELOG.md`（v0.1.0 至 v0.10.0）。
- 新增英文文档 `README.en.md`，中文 `README.mbt.md` 顶部增加英文版链接。
- 公开 API 一致性审查：统一 `Result[T, String]` 错误约定、命名/参数/容差说明，
  补齐 `docs/API.md` 对全部公开函数与类型的覆盖。
- `reduce_to_one_port` 与 N 端口 `select_ports([port])` 统一为同一语义
  （支持任意 ≥ 2 端口网络，结果保留所选端口参考阻抗并丢弃噪声参数）。
- 澄清 `normalized_impedance` 的非 `Result` 行为；补充 API 约定章节。
- 实际运行验证 README 中的示例代码；版本号更新为 `0.10.0`（mooncakes 暂不允许主版本号大于 0）（75 个测试通过）。

## v0.9.0

- 新增 N 端口支持：`parse_s3p` / `parse_s4p`，通用 `parse_touchstone(text, ports)`
  支持任意 N ≥ 1；3 端口及以上按 N×N 矩阵行主序跨行续写解析，2 端口保持
  `11 21 12 22` 特殊顺序，1 端口保持 `S11`。
- `parse_touchstone_auto` 支持按首行完整记录的 `1+2*N^2` token 数推断端口数。
- Touchstone 2.0 支持 `[Number of Ports] > 2` 的 `[Network Data]` 解析，
  `to_touchstone` / `to_touchstone_v2` 支持 N 端口写出与往返。
- 新增 `multiport.mbt`：`Network::select_ports(ports)` 端口子集选取与参考阻抗端接
  约化（主顺序子矩阵）、N 端口矩阵公式重归一化
  `S'=(S-ΓI)(I-ΓS)^-1`、任意 N 端口 `is_reciprocal` / `is_passive`
  检查（`I - SᴴS >= 0` 的带容差 Hermitian PSD 判据）。
- 新增理想 3 端口功分器、4 端口耦合器、5 端口通用 N 解析与子网络约化测试
  （共 75 个测试）。

## v0.8.0

- 新增时域响应：`inverse_fft` 与
  `Network::time_domain_response(row~, col~, freq_step_hz?)`，支持非均匀扫频
  线性插值重采样到均匀网格、负频共轭补全、冲激/阶跃响应及 CSV 导出。
- 新增增益圆：`available_gain_circle` / `power_gain_circle` 及
  `Network::available_gain_circle_at` / `power_gain_circle_at`。
- 健壮性：公开矩阵函数对 ragged/空矩阵返回明确错误而非崩溃；
  `group_delay_at` / `group_delays` 在 S21 = 0 时返回明确的未定义错误。
- 新增解析解测试：理想延迟线/直通时域峰值、单向器件增益圆、ragged 矩阵与
  S21=0 群时延（共 71 个测试）。

## v0.7.0

- 新增噪声系数与可用增益：`NoiseParams::noise_factor` / `noise_figure_db`、
  `Network::noise_params_at` / `noise_factor` / `noise_figure_db`、
  `available_gain` 与 `Network::available_gain_at` / `available_gain_db_at`。
- 新增稳定性圆：`input_stability_circle` / `output_stability_circle` /
  `stability_circles` / `Network::stability_circles_at`。
- Touchstone 2.0 `[Reference]` 支持每端口不同实参考阻抗，存入
  `Network.reference_impedances` 并由 `to_touchstone_v2` 保留；
  新增 `Network::has_uniform_reference`。
- 更新 README / docs/API.md，版本号 `0.7.0`（共 66 个测试）。

## v0.6.0

- 新增混合模式 S 参数：`s_to_mixed_mode` / `mixed_mode_to_s`、
  `MixedModeS { sdd, sdc, scd, scc }`、`MixedModeS::to_matrix`、
  `Network::mixed_mode_at`，4 端口单端 ↔ 差分/共模块转换。
- 新增 Touchstone 2.0 写出 `Network::to_touchstone_v2(format~, unit~)`，
  输出 `[Version] 2.0`、关键字头、`[Network Data]`、`[Noise Data]` 与 `[End]`，
  数据与噪声参数可往返。
- 新增 `examples/measured-amplifier.s2p`（2 端口 Touchstone 2.0 + 噪声数据）、
  `examples/measured-antenna.s1p`（1 端口扫频）与 README 实测风格示例段落。
- 版本号 `0.6.0`（共 61 个测试）。

## v0.5.0

- 扩展 `ParamKind` 支持 H（混合）/ G（逆混合）参数；新增
  `s_to_h` / `h_to_s` / `s_to_g` / `g_to_s`、`Network::to_h` / `to_g`，
  `convert_matrix` 支持 S/Y/Z/H/G 任意组合；Touchstone 选项行支持 H/G（仅 2 端口）。
- 新增端口约简 `Network::reduce_to_one_port(port~)`：2 端口约简为 1 端口，
  另一端口端接参考阻抗。
- 新增频带内指标检查 `Network::check_band` 及 `BandCheck` / `BandMetric`
  （给定频带与 RL/IL 阈值，返回是否通过与最差点）。
- 更新 README / docs/API.md，版本号 `0.5.0`。

## v0.4.0

- 解析 Touchstone 2.0 `[Noise Data]` 为 `Network.noise`（`NoiseParams`：
  频率、NFmin dB、最优源反射系数、归一化等效噪声电阻），校验
  `[Number of Noise Frequencies]`。
- 修复 README 导入别名和过期的 `v0.1.0` 错误文案；校验 `resample` 目标频点
  严格递增；更新文档中的引用/阻抗限制说明。
- 版本号 `0.4.0`（噪声参数与回归测试）。

## v0.3.0

- 新增 Touchstone 2.0 关键字行支持（1/2 端口）：`[Version]`、
  `[Number of Ports]`、`[Number of Frequencies]`、`[Reference]`、
  `[Matrix Format] Full`、`[Two-Port Data Order]`（`21_12` / `12_21`）、
  `[Network Data]`、`[Noise Data]` 跳过、信息段跳过与 `[End]`；
  声明的端口数/频点数与数据核对，`Lower/Upper` 与非支持项返回明确错误。
- 版本号 `0.3.0`。

## v0.2.0

- 新增频率插值与重采样（`interpolate_at` / `param_interpolated_at` / `resample`）。
- 新增输入阻抗、反射系数与 Smith 圆图 CSV 导出。
- 新增夹具去嵌入：`deembed_left` / `deembed_right`。
- 新增放大器稳定性指标：Rollett K 因子、`|Delta|` 与 mu 因子。
- CLI 支持从命令行参数读取真实 Touchstone 文件；补充 `docs/API.md` 与 README，
  版本号 `0.2.0`。

## v0.1.0

- 项目初始版本：复数类型 `Complex`、`Network` 数据模型与 Touchstone 1.0
  `.s1p` / `.s2p` 解析（选项行、注释、续行、RI/MA/DB、频率单位换算、
  2 端口 `11 21 12 22` 顺序、带行号错误）。
- S/Y/Z/ABCD 参数转换、2 端口级联与参考阻抗重归一化；回波损耗、插入损耗、
  VSWR、群时延等射频指标。
- CSV / JSON / summary 导出、内嵌 demo 与 `examples/` 示例文件、
  `moon test` 测试基础。
