# Changelog

本项目遵循语义化版本号；以下按版本记录主要变更。

## v0.16.0

工程化与完成度打磨：确定性往返属性测试、性能基准、CLI Smith 圆图 SVG 导出与 CI 验证的 Cookbook 文档。

- **往返一致性属性测试**（`property_test.mbt`）：
  - 基于固定种子的 SplitMix64 伪随机数生成器，覆盖 1/2/3/4 端口、RI/MA/DB 三种数据格式、四种频率单位、Touchstone 1.0 与 2.0（含 Full / Lower / Upper 三角布局、每端口 `[Reference]`、2 端口噪声数据以及零值/负零/DC/±180° 分支切割/小幅值/有源增益边界），共验证 264 组随机 S 参数网络的 `parse(write(x)) == x`（含 `parse_touchstone` 与 `parse_touchstone_auto`），在 `wasm` / `wasm-gc` / `js` 全目标均无不一致发现。
- **性能基准与文档**（`bench_test.mbt`、`docs/BENCHMARKS.md`）：
  - 新增 `@bench.T` 基准入口（`moon bench --release`），测试 10,001 频点 4 端口 `.s4p` 解析、10,001 频点 2 端口级联与 2/4 端口 50→75 Ω 重归一化吞吐量；基准仅手动执行，不作为 CI 门禁。
  - 在 `docs/BENCHMARKS.md` 记录本机 `wasm --release` 与 `js --release` 实测均值、标准差与估算吞吐量及复现命令。
- **CLI Smith 圆图 SVG 导出**（`cmd/main/smith_svg.mbt`、`cmd/main/main.mbt`）：
  - 新增子命令 `moon run cmd/main -- smith <file.sNp|file.ts> [-o <out.svg>]`，纯字符串零依赖生成独立 Smith 圆图 SVG（单位圆与裁剪等电阻圆/等电抗弧网格、`S11` 轨迹 `<path>`、起止/中间频点标记与 tooltip、图例页脚）；全部动态文本执行 XML 特殊字符转义（`& < > " '` 与非法控制字符处理）。
  - 在 `cmd/main/main_wbtest.mbt` 增加严格 XML 良构校验、特殊字符转义测试与真实示例文件（`skrf-ring-slot-measured.s1p`、`series-resistor.s2p`）端到端测试。
- **Cookbook 文档与 CI 验证**（`docs/COOKBOOK.md`、`cookbook_test.mbt`）：
  - 新增 `docs/COOKBOOK.md`，收录 6 个实用射频示例（解析与指标、级联与重归一化、重采样与夹具去嵌入、混合模式与差分指标、时域/TDR 与因果性诊断、噪声相关矩阵与多级 Friis 级联），所有示例同步镜像到 `cookbook_test.mbt`，随 `moon test --deny-warn` 与 CI 自动校验。
  - 版本号 `0.16.0`（共 117 个测试全部通过）。

## v0.15.0

RF 分析深化：TDR 阻抗剖面、无源性/因果性结构化诊断、噪声相关矩阵与多级 Friis 级联分析、差分指标。

- **TDR 阻抗剖面**（`time_domain.mbt`）：
  - 新增 `TdrProfile`、`Network::tdr_profile(port~, freq_step_hz?, velocity_m_per_s?)` 与 `TdrProfile::to_csv()`：基于端口反射阶跃响应 `rho(t)` 反推沿线表观阻抗 `Z(t) = z0 * (1 + rho(t)) / (1 - rho(t))`，提供传播速度 `velocity_m_per_s` 时按往返时间输出单程距离轴 `d(t) = v * t / 2`（CSV 自动切换 3/4 列）；开路奇点 `|1 - rho| <= 1e-12` 记为 `±inf` 不崩溃。
  - 新增 50 Ω → 100 Ω 已知阻抗阶跃与 50 Ω → 75 Ω → 50 Ω 多重反射传输线解析验证测试。
- **无源性与因果性结构化诊断**（`diagnostics.mbt`）：
  - 新增 `max_singular_value(matrix)`（1×1/2×2 精确闭式 + N≥3 按尺度缩放的 Hermitian `SᴴS` 转 `2N×2N` 实对称循环 Jacobi 求解，防上下溢且支持简并奇异值）、`PassivityPoint`、`PassivityReport` 与 `Network::diagnose_passivity(tolerance~)`：逐频点输出 `sigma_max(S)` 与无源裕量 `1 - sigma_max`，汇总违约点数与最差频点。
  - 新增 `CausalityReport` 与 `Network::diagnose_causality(row~, col~, freq_step_hz?, max_negative_energy_ratio~)`：以离散 IFFT 负时间区间（`N/2+1 ..< N`）能量占比评估因果性，并在文档中明确判据及带宽截断/周期混叠/缺失 DC 局限；全零响应安全返回 `0.0`。
- **噪声相关矩阵与多级 Friis 级联噪声分析**（`noise.mbt`）：
  - 新增 `NoiseCorrelationMatrix`、`NoiseParams::correlation_matrix(z0, s_matrix?)` 与 `Network::noise_correlation_at(freq_hz)`：由 `Fmin`/`Gamma_opt`/`Rn` 构造归一化链式噪声相关矩阵 `C_A`（验证精确复原任意源反射下的 `F(Ys)` 与 Haus-Adler 物理可实现判据 `4*Rn*Gopt >= Fmin - 1`）以及噪声波相关矩阵 `C_S`（在无源 6 dB 衰减器上验证 Bosma 定理 `C_S = I - S Sᴴ`）。
  - 新增 `friis_noise_factor`、`friis_noise_figure_db`、`CascadeNoiseStage`、`CascadeNoiseResult` 与 `cascade_noise_analysis(networks, freq_hz, gamma_s)`：支持任意级数 Friis 噪声级联与级间失配反射系数递推，并在 2 级失配网络上与 Hillbrand-Russer 链矩阵级联 `C_A1 + A1*C_A2*A1ᴴ` 交叉验证一致（误差 `< 1e-12`）。
- **差分指标**（`mixed_mode.mbt`）：
  - 新增 `DifferentialMetrics`、`differential_impedance`、`common_mode_impedance`、`cmrr_db`、`Network::differential_metrics_at(index, pair~)` 与 `Network::differential_metrics(pair~)`：随频率输出差分阻抗（参考 `2*z0`）、共模阻抗（参考 `z0/2`）与 CMRR（`20*log10(|Sdd21|/|Sdc21|)`，理想对称返回 `+inf`，`0/0` 返回明确错误），同时支持单端 4 端口与 `[Mixed-Mode Order]` 网络，并以理想耦合差分对、时延偏斜 `20*log10(|cot(pi*f*dt)|)` 与幅度不平衡解析模型验证。
  - 版本号 `0.15.0`（共 106 个测试全部通过）。

## v0.14.0

Touchstone 2.1 规范覆盖补全、元数据往返、混合模式衔接与严格校验补强。

- **Touchstone 2.1 与 1.1（TSIRD 4.1 / 5.1）支持**：
  - 新增 `TouchstoneVersion`（`V1_0` / `V1_1` / `V2_0` / `V2_1`）与 `Network.version` 字段：识别 `[Version] 2.1` 并与 `[Version] 2.0` 共存（2.0 文件默认行为不变，仍写出 `[Version] 2.0`；2.1 文件写出时保留 `[Version] 2.1`）。
  - 支持 IBIS Touchstone 2.1 规范（TSIRD 5.1）定义的 Touchstone 1.1 选项行每端口参考电阻 `# ... R n1 ... np`（仅限 1.x 选项行末尾；2.0/2.1 选项行多值 `R` 按规范报错并提示改用 `[Reference]`），可经 `to_touchstone_v2` 往返。
  - 按 TSIRD 4.1 禁止 `[End]` 后出现非注释文本（返回带行号错误）。
- **`[Begin Information]` / `[End Information]` 元数据与未知关键字策略**：
  - 新增 `Network.information : Array[(String, String)]` 与 `Network::information_get(key)`（大小写不敏感查找），保留 `[Key] value`（含多行值）、`Key: Value` / `Key = Value` 与自由文本行，`to_touchstone_v2` 完整往返。
  - 未知头部关键字行（位于 `[Version]` 与 `[Network Data]` 之间，含续行）按前向兼容策略跳过，不导致整体解析失败；数据段（`[Network Data]` / `[Noise Data]`）内的未知关键字仍报带行号错误。
- **`[Mixed-Mode Order]` 元数据与混合模式转换衔接**：
  - 新增 `MixedModeDescriptor`（`SingleEnded` / `Differential` / `Common`）与 `Network.mixed_mode_order`、`Network::is_mixed_mode()`，支持单行/多行 `[Mixed-Mode Order]` 解析、完整配对/端口覆盖/参数类型（仅 S/Y/Z）/同对等参考阻抗校验与 v2 写出往返。
  - 依据 IBIS Touchstone 2.1 附录 A 新增通用 N 端口混合模式变换 `s_to_mixed_mode_ordered` / `mixed_mode_ordered_to_s`、`Network::to_mixed_mode(order)` 与 `Network::to_single_ended()`（覆盖 S/Y/Z 与含单端端口的广义混合模式）；`Network::mixed_mode_at` 自动识别已是混合模式的 4 端口网络并按 `mixed_mode_order` 直接提取 `sdd`/`sdc`/`scd`/`scc` 块，避免重复变换；`to_kind` 自动经单端转换。
- **每端口 `[Reference]` 写出补全与复数拒绝**：
  - 支持单行与多行 `[Reference]`（IBIS 2.1 示例 4/7），v2 writer 完整写出每端口正实参考阻抗并往返一致；依 IBIS Touchstone 2.0/2.1 规范（第 11 页）不支持复数/虚部参考阻抗，对非零虚部对（如 `50 10`）或复数字面量（如 `50+10j`）返回带行号明确错误。
  - 新增 `Network::to_touchstone_v2_checked(format~, unit~, matrix_format~, version?) -> Result[String, String]`，在写出前校验每端口 `[Reference]`、混合模式配对阻抗、版本与信息段键合法性，不允许的情形返回明确错误。
- **严格校验补强**：
  - 补强关键字顺序校验（`[Version]` 须在首行、`#` 在 `[Number of Ports]` 前、中间头部关键字须在 `[Number of Ports]` 之后与 `[Network Data]` 之前、`[Noise Data]` 与 `[End]` 须在 `[Network Data]` 之后、1.x 文件禁用关键字行）、重复关键字与重复 `R` 校验、未闭合 `[Begin Information]`、`[Number of Noise Frequencies]` 与 `[Noise Data]` 配对及 2 端口限制、`[Number of Ports]` 与实际数据行宽/频点数不一致检测（所有新校验均附带 1 基行号）。
  - 版本号 `0.14.0`（共 102 个测试全部通过）。

## v0.13.0

验收加固：v0.12.0 复查修复、`scikit-rf 1.9.0` 真实对照验证与 BSD 许可实测数据集示例。

- **v0.12.0 复查与边界加固**：
  - `convert.mbt` / `deembed.mbt`：修复全局 `max_entry` 主元阈值在混合量纲矩阵（如 MOSFET `H = [[1e6 Ω, 0], [100, 1e-7 S]]`）与高电抗夹具（`ABCD = [[1, 1e13 Ω], [0, 1]]`）上误报奇异的问题——`H ↔ G` 与夹具 `ABCD` 求逆改用量纲无关的 2×2 精确逆，`matrix_inverse` 改为按行缩放部分主元消元。
  - `gain_circle.mbt`：当 `S21 = 0`（无前向传输）时直接返回明确错误，避免对隔离器件返回虚幻正增益圆。
  - `convert.mbt`：`convert_matrix` / `s_to_abcd` / `abcd_to_s` 补齐正有限参考阻抗 `z0 > 0` 校验（与 `s_to_h` / `renormalize` / `input_impedance` 一致）。
- **`scikit-rf 1.9.0` 真实独立对照验证**：
  - 在独立 venv 中安装并运行 `scikit-rf 1.9.0` 重算 `evidence/reference.json`（`engine: "scikit-rf 1.9.0"`，`scikit_rf_available: true`，`scikit_rf_used: true`），同步更新 `docs/VALIDATION.md` 与 `moonbit-touchstone_test.mbt` 断言（容差保持 `1e-9`，实测最大偏差 `< 1e-13`）。
- **开源合规真实 VNA 数据集与测试**：
  - 从 `scikit-rf v1.9.0`（BSD-3-Clause）原样引入 `examples/skrf-ring-slot-measured.s1p`（75–110 GHz WR-10 波导环形缝隙天线真实 VNA 实测 1 端口，101 频点）与配套 `examples/skrf-ring-slot.s2p`（2 端口 WR-10 环形缝隙参考数据，201 频点），并在 `examples/README.md` 附完整 BSD-3-Clause 许可与上游链接。
  - 在 `cmd/main/main_wbtest.mbt` 新增两份真实文件的端到端读取、解析、无源/互易性与 RL/IL 范围断言测试；同步更新中英文 README。
  - 版本号 `0.13.0`（共 96 个测试全部通过）。

## v0.12.0

射频公式、Touchstone 1.0/2.0 规范一致性、数值健壮性与 CLI/文档修复。

- **增益圆圆心复共轭修复**：修正 `gain_circle.mbt` 中 `available_gain_circle` /
  `power_gain_circle` 圆心漏 `.conj()` 的错误，同步更正 `docs/API.md` 公式，
  新增复数 S 参数共轭匹配与圆上采样点 `available_gain` / 功率增益一致的验证测试。
- **Touchstone 1.0 vs 2.0 归一化规范对齐**：
  - Touchstone 1.0 的 `Y`/`Z`/`H`/`G` 按规范用参考阻抗 `R` 归一化存储，解析时自动还原物理单位、
    `to_touchstone` 写出时自动逆换算归一化；Touchstone 2.0 保持物理单位（Ω/S）。
  - Touchstone 2.0 `[Noise Data]` 第 5 列 `Rn` 按规范以物理欧姆（不归一化）解析与写出
    （解析时除以 `z0` 归一化存入 `rn_normalized`，`to_touchstone_v2` 乘回 `z0` 写出）；
    同步修正 `examples/measured-amplifier.s2p` 噪声电阻为合理物理欧姆值（7.5–10.5 Ω）。
  - 新增 Touchstone 1.0 2 端口 `.s2p` 末尾噪声数据块支持（频率 `<=` 前一网络频点时自动切入，
    保留归一化 `Rn/R`，`to_touchstone` 支持往返写出）。
- **时域 FFT 上限与迭代实现**：新增 `MAX_FFT_SIZE = 65536`，`inverse_fft` 改为迭代基-2 实现，
  `time_domain_response` 在整数转换与翻倍前校验上限，彻底避免窄带扫频下的 `Int32` 溢出死循环与 OOM。
- **数值稳定性与通用矩阵路径**：
  - `is_two_by_two` 补齐 `matrix.length() == 2` 校验，拒绝 3×2 等非方阵。
  - `Network::renormalize` 对所有端口数 `N >= 1` 统一采用通用矩阵公式
    `S'=(S-ΓI)(I-ΓS)^-1`（1 端口开路 `S11=1`、2 端口 `S21=0` 不再假失败）。
  - `Network::cascade` 改为 S 域 Redheffer 星积，支持 `S21 = 0`（开路开关、单向隔离器）级联。
  - `Complex::reciprocal` 与复数除法改用 Smith 缩放算法避免上下溢；`matrix_inverse` 奇异判据改为相对主元阈值 `1e-12 * max_entry`。
- **指标、多端口与导出修复**：
  - `Network::input_impedance_at` 使用端口各自的 `reference_impedances[port]`（修复非均匀 `[Reference]` 下非端口 1 算错）。
  - `Network::group_delay_at` 改为两段相邻 `wrap_angle` 相加（避免单步 90°–180° 相移跨两步反号），`group_delays` 仅转 S 一次。
  - `stability` 在 `mu` 分母为零时按 `1 - |S11|^2` 符号返回 `±inf`/`NaN`；`StabilityCircle` 新增 `stable_inside : Bool`。
  - `Network::to_csv` 在端口数 ≥ 10 时采用 `s{row}_{col}_re/im` 消除列名冲突；`to_json` 保留 `reference_impedances` 与 `noise`；
    `to_touchstone_v2` 仅在 2 端口且有噪声数据时输出 `[Number of Noise Frequencies]`，仅 2 端口 `Full` 输出 `[Two-Port Data Order]`。
- **自动端口推断与 CLI**：`parse_touchstone_auto` 按奇/偶行续行规则正确识别标准多行 `.s3p`/`.s4p`/`.sNp`；
  CLI 支持任意 `.sNp`（`.s5p`/`.s8p` 等）与 `.ts` 以及 `--help`，未知扩展名直接报错退出而非静默跑 demo。
- **验证脚本、CI 与文档同步**：`tools/reference_check.py` 仅在真正调用 `skrf.Network` 时标记 `scikit-rf`（否则诚实标记 NumPy 公式与 `scikit_rf_used: false`）；
  `docs/VALIDATION.md` 修正 `cd moonbit-touchstone`；CI 升级 `actions/checkout@v6`；清理 `parse.mbt` / `README.mbt.md` / `README.en.md` / `docs/API.md` 全部滞后描述。
  版本号 `0.12.0`（共 91 个测试全部通过）。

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
