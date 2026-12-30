# API 参考

包名：`2160763843a-cpu/moonbit-touchstone`。所有可能失败的操作返回
`Result[T, String]`，错误信息说明原因（解析错误含行号，个别整体性错误如
端口数不支持/无数据记录除外），不 panic。公开矩阵函数要求传入形状正确的
方阵（1×1 / 2×2；混合模式转换要求 4×4）；ragged 或空矩阵返回明确错误。

## API 约定

- **错误类型**：所有可失败操作统一返回 `Result[T, String]`（无自定义错误枚举）；
  错误串包含原因，解析类错误尽可能包含行号，矩阵奇异/越界/畸形参数返回 `Err` 而非 panic。
- **命名**：`*_db` 表示 dB 量，无后缀的对应函数返回线性值；
  `*_at(index, ...)` 表示对指定频点的计算；`to_*` 为转换/序列化；
  `is_*` 为布尔性质检查；`select_ports` / `reduce_to_one_port` 为端口约简。
- **参数**：矩阵一律行主序 `matrix[row][col]`，行列与端口下标 0 基；
  频率单位 Hz、阻抗 Ω、导纳 S；默认参数用带标签 `name~=default`，
  真正可选的数值参数用 `name? : T`（未传为 `None`）；`tolerance~` 统一使用绝对容差。
- **共享结构**：公开 `Network` 字段可直接读取；改变参考阻抗/端口子集的操作
  返回新的 `Network`，不原地修改输入。

## 数据类型

| 类型 | 说明 |
| --- | --- |
| `Complex { re, im }` | 复数，运算符 `+ - * /` 与一元 `-` 重载；`Complex::new/real/zero/one/from_polar/from_polar_deg`，方法 `abs/abs_sq/arg/arg_deg/conj/reciprocal/scale/div_real/is_close`；常量 `imag_unit`（虚数单位 i） |
| `ParamKind` | `S` / `Y` / `Z` / `H` / `G`，`name()` 返回 `"S"` 等；H/G 为 2 端口混合参数 |
| `DataFormat` | Touchstone 数据格式 `RI` / `MA` / `DB` |
| `MatrixFormat` | Touchstone 2.0 矩阵存储格式 `Full` / `Lower` / `Upper`，`name()` 返回 `"Full"` 等 |
| `FreqUnit` | `Hz` / `KHz` / `MHz` / `GHz`，`name()` 与 `scale()`（每单位多少 Hz） |
| `TouchstoneVersion` | Touchstone 规范版本 `V1_0` / `V1_1` / `V2_0` / `V2_1`，`name()` 返回 `"1.0"` / `"1.1"` / `"2.0"` / `"2.1"` |
| `MixedModeDescriptor` | Touchstone 2.0/2.1 `[Mixed-Mode Order]` 端口描述符：`SingleEnded(p)`（`S<p>`）、`Differential(p1, p2)`（`D<p1>,<p2>`）、`Common(p1, p2)`（`C<p1>,<p2>`），1 基端口编号，`name()` 返回规范文本 |
| `Network { ports, z0, kind, freqs, matrices, noise, reference_impedances, version, information, mixed_mode_order }` | 扫频数据集；`freqs` 单位 Hz，`matrices[i]` 为行主序参数矩阵（2 端口即 `[[S11, S12], [S21, S22]]`）；`noise` 为噪声参数（无则为空）；`reference_impedances` 为每端口正实参考阻抗（无 `[Reference]` 时各端口等于 `z0`）；`version` 为解析得到的规范版本；`information` 为 `[Begin Information]`/`[End Information]` 键值对列表；`mixed_mode_order` 为 `[Mixed-Mode Order]` 描述符列表（单端网络为空） |
| `Network::has_uniform_reference()` | 所有端口参考阻抗是否相同；不同时依赖单一参考阻抗的转换/级联/重归一化/去嵌入/混合模式操作会返回错误 |
| `Network::is_mixed_mode()` | 网络是否保存混合模式矩阵（`mixed_mode_order` 非空） |
| `Network::information_get(key)` | 在 `information` 中按大小写不敏感查找首个匹配 `key` 的值，未找到返回 `None` |
| `NoiseParams { freq, nf_min_db, gamma_opt, rn_normalized }` | 2 端口噪声参数单行：噪声频率 Hz、最小噪声系数 dB、最优源反射系数、归一化等效噪声电阻 `Rn/z0`（v1.0 文件直接为归一化值，v2.0 `[Noise Data]` 按物理 Ω 读入并除以 `z0`） |
| `Stability { k, delta_abs, mu, unconditionally_stable }` | 放大器稳定性指标，见下 |
| `BandMetric { worst_value_db, worst_freq_hz, passed }` | 频带内单个指标的最差值（RL 为最小值、IL 为最大值）、最差点频率与是否达标 |
| `BandCheck { passed, points_checked, return_loss, insertion_loss }` | 频带内检查结果；`return_loss` / `insertion_loss` 为未提供阈值时的 `None` |
| `MixedModeS { sdd, sdc, scd, scc }` | 4 端口单端 S 矩阵的混合模式 2×2 块；端口对 (1,2)/(3,4)，块顺序 `[D1, D2, C1, C2]` |
| `StabilityCircle { center, radius, stable_inside }` | 稳定性圆 `|gamma - center| = radius`；`center` 为复数，`radius` 为非负实数，`stable_inside` 指示稳定区在圆内（`true`）或圆外（`false`） |
| `StabilityCircles { input, output }` | 输入（ΓS 平面）与输出（ΓL 平面）稳定性圆 |
| `GainCircle { center, radius }` | 增益圆 `|gamma - center| = radius`（可用增益圆在 ΓS 平面，功率增益圆在 ΓL 平面） |
| `TimeDomainResponse { dt, times, impulse, step }` | 时域响应；`dt` 秒，`times`/`impulse`/`step` 等长 |
| `TdrProfile { dt, z0, velocity_m_per_s, times, distances, step, impedance }` | TDR 沿线阻抗剖面；提供速度时 `distances` 为 `Some(d)`（`d = v*t/2`），开路奇点记为 `±inf` |
| `PassivityPoint { freq_hz, max_singular_value, margin, passed }` | 单频点无源性指标，`margin = 1 - max_singular_value` |
| `PassivityReport { passed, points_checked, violation_count, worst_freq_hz, worst_max_singular_value, min_margin, points }` | 全频段结构化无源性诊断报告 |
| `CausalityReport { row, col, total_energy, negative_time_energy, negative_energy_ratio, max_ratio_threshold, passed }` | 单参数时域负时间能量占比因果性诊断报告 |
| `NoiseCorrelationMatrix { chain, wave, physically_realizable }` | 2×2 Hermitian 链式噪声相关矩阵 `C_A`（归一化至 `4kT0Δf`）、可选噪声波相关矩阵 `C_S`（归一化至 `kT0Δf`）与 Haus-Adler 物理可实现标志 |
| `CascadeNoiseStage` / `CascadeNoiseResult` | 多级 Friis 级联噪声分析的逐级与总计结果（总噪声因子/系数、总可用增益及各级源/输出反射系数） |
| `DifferentialMetrics { freq_hz, z_diff, z_comm, cmrr_db }` | 4 端口差分对单频点差分阻抗、共模阻抗与 CMRR（dB） |

## 解析（parse.mbt）

- `parse_s1p(text)` / `parse_s2p(text)` / `parse_s3p(text)` / `parse_s4p(text)`：按端口数解析 Touchstone 文本。
- `parse_touchstone(text, ports)`：通用入口，支持任意 `ports >= 1`。
- `parse_touchstone_auto(text)`：优先按 Touchstone 2.0 的
  `[Number of Ports]` 推断端口数，否则按首条完整记录（奇数 token 的首行加
  后续偶数 token 续行，共 `1+2*N^2` 个数，涵盖 1/2 端口以及标准多行
  `.s3p` 7+6+6=19、`.s4p` 9+8+8+8=33 等布局）推断端口数。

支持选项行 `# 单位 参数 格式 R 阻抗`（缺省 GHz/S/MA/50Ω，大小写不敏感；参数支持 S/Y/Z/H/G，H/G 仅限 2 端口）、
`!` 注释、跨行续行、Fortran `D` 指数。数据排布：1 端口读 `S11`；
2 端口按规范特殊顺序 `11 21 12 22` 读入；3 端口及以上 Full 格式按 N×N 矩阵
行主序 `S11 S12 ... S1N S21 ... SNN` 跨行续写读入。
Touchstone 1.0/1.1 规范下 `Y`/`Z`/`H`/`G` 按 `R` 归一化存储（`Z_file = Z/R`、
`Y_file = Y*R`、`H11_file = H11/R`、`H22_file = H22*R`、`G11_file = G11*R`、
`G22_file = G22/R`），解析器自动还原为物理单位（Ω/S）；2 端口 v1.0/1.1 文件末尾
频率不再递增（`f <= prev_f`）时自动切入噪声段（5 数一行，归一化 `Rn/R`）。
支持 IBIS Touchstone 2.1 规范（TSIRD 5.1）定义的 **Touchstone 1.1** 选项行
每端口参考电阻 `# <unit> <param> <format> R <n1> ... <np>`（须位于选项行末尾、
个数等于端口数且均为正实数，标记为 `TouchstoneVersion::V1_1`；2.0/2.1 文件选项行
仅允许单值 `R`，每端口阻抗须改用 `[Reference]`）。

Touchstone 2.0 与 2.1 关键字行（支持 N 端口，含 `[Number of Ports] > 2` 的
`[Network Data]`；依 IBIS 2.1 规范，`[Version] 2.1` 与 `[Version] 2.0` 语法一致）：
- **必须顺序**：`[Version]`（`2.0` 或 `2.1`，须为首个非注释行）→ `#` 选项行 →
  `[Number of Ports]` → 其余头部关键字（顺序任意，须位于 `[Number of Ports]`
  之后、`[Network Data]` 之前）→ `[Network Data]` → 可选 `[Noise Data]` →
  `[End]`（TSIRD 4.1：`[End]` 之后禁止出现非注释内容）。
- **头部关键字**：`[Number of Frequencies]`、`[Number of Noise Frequencies]`
  （仅 2 端口，须与 `[Noise Data]` 成对出现）、`[Reference]`（支持单行与多行续行；
  每端口一个正实数阻抗，或兼容虚部为 0 的实部/虚部对；依 IBIS Touchstone 2.0/2.1
  规范不支持复数/虚部参考阻抗，非零虚部对或 `50+10j` 类复数字面量返回带行号错误；
  各端口可取不同正实数并保存到 `Network.reference_impedances`，`z0` 取端口 1 的值，
  覆盖选项行 `R`）、`[Matrix Format]`（`Full` / `Lower` / `Upper`）、
  `[Two-Port Data Order]`（`21_12` / `12_21`，仅 2 端口）、`[Mixed-Mode Order]`
  （支持单行与多行 `S<p>` / `D<p1>,<p2>` / `C<p1>,<p2>` 描述符，仅限 S/Y/Z 参数，
  要求全端口覆盖、D/C 成对且同对端口参考阻抗相等）、`[Begin Information]` /
  `[End Information]`（解析保留为 `Network.information` 键值对，支持规范
  `[Key] value` 单/多行、`Key: Value` / `Key = Value` 与自由文本行，未闭合报错）。
- **未知关键字策略**：位于 `[Version]` 与 `[Network Data]` 之间的未知头部关键字行
  （及其到下一关键字前的续行）按前向兼容策略**跳过**，不导致解析整体失败
  （标准化的可扩展元数据请放入 `[Begin Information]` 段，会被完整保留与往返）；
  `[Network Data]` 或 `[Noise Data]` 段内的未知关键字、缺少 `]` 的畸形关键字、
  重复标准关键字、关键字顺序错误、以及 `[Number of Ports]` / `[Number of Frequencies]`
  与实际数据行宽或点数不一致均返回带 1 基行号的 `Err`。
- **数据段**：`[Network Data]` 下 `Y`/`Z`/`H`/`G` 保持物理单位不缩放；`[Noise Data]`
  仅限 2 端口，第 5 列为物理 Ω 的 `Rn`，解析时除以 `z0` 归一化存入 `rn_normalized`。

矩阵格式：`Full` 为完整矩阵（2 端口保持 `11 21 12 22` 特殊顺序）；
`Lower` 仅存下三角（含对角线，按行 `S11; S21 S22; S31 S32 S33; ...`）；
`Upper` 仅存上三角（含对角线，按行 `S11 S12 ... S1N; S22 ... S2N; ...`）；
三角格式按对称矩阵重建被省略的另一半（N=2 时 Lower 为 3 对、Upper 为 3 对）。

### 输入限制

为避免异常输入导致无界内存/时间消耗，解析器设置明确上限，超限返回带行号或
说明的 `Err`（常量在 `parse.mbt` 公开）：

- `MAX_PORTS = 32`：端口数超过上限报错；
- `MAX_FREQUENCIES = 1000000`：`[Number of Frequencies]` 声明或实际频点数超限报错；
- `MAX_NOISE_FREQUENCIES = 1000000`：噪声频点数超限报错；
- `MAX_LINE_LENGTH = 65536`：任意输入行长度超限报错（含注释行与信息段）；
- `MAX_FFT_SIZE = 65536`（公开于 `time_domain.mbt`）：`inverse_fft` 与
  `time_domain_response` 的 FFT 长度上限，防止 `Int32` 溢出与无界内存分配。

## 写出（write.mbt / write_v2.mbt）

- `Network::to_touchstone(format~=RI, unit~=GHz)`：序列化回 Touchstone 1.0
  文本，可选 RI/MA/DB 格式与频率单位；非 S 参数按 Touchstone 1.0 规范用 `z0`
  归一化写出，2 端口网络含噪声数据时附加 v1.0 尾行噪声数据（归一化 `Rn/R`），
  与解析器往返一致。DB 格式下零模值写为 `-300` dB。
- `Network::to_touchstone_v2(format~=RI, unit~=GHz, matrix_format~=Full)`：
  写出 Touchstone 2.0/2.1 文本：当 `self.version == V2_1` 时写出 `[Version] 2.1`，
  其余默认写出 `[Version] 2.0`（保持 2.0/1.0 路径行为不变）。按规范顺序输出
  `[Version]`、选项行、`[Number of Ports]`、`[Number of Frequencies]`、
  仅单端 2 端口且有噪声时的 `[Number of Noise Frequencies]`、完整每端口 `[Reference]`
  （保留 `Network.reference_impedances` 中的各端口正实阻抗）、
  `[Matrix Format] {Full|Lower|Upper}`、2 端口 `Full` 格式的 `[Two-Port Data Order] 21_12`、
  可选 `[Mixed-Mode Order]`、可选 `[Begin Information]` / `[End Information]`、
  `[Network Data]`（`Y`/`Z`/`H`/`G` 保持物理单位；Full：2 端口 `11 21 12 22` 特殊顺序、
  3+ 端口行主序；Lower/Upper：按行三角包含对角线，适用于对称矩阵，省略另一半）、
  可选 `[Noise Data]`（物理 Ω 的 `Rn`）和 `[End]`；可被解析器无损往返读回。
- `Network::to_touchstone_v2_checked(format~=RI, unit~=GHz, matrix_format~=Full, version?)`：
  返回 `Result[String, String]` 的校验版 v2.0/2.1 写出函数。可显式指定 `version`
  （`V2_0` 或 `V2_1`，传 `V1_0`/`V1_1` 报错），写出前严格校验端口数、频点/矩阵维度、
  正有限 `z0` 与每端口 `reference_impedances` 长度和正值（不支持复数参考阻抗）、
  `[Mixed-Mode Order]` 配对与同对等参考阻抗、以及 `[Begin Information]` 键与结构合法性，
  不允许的情形返回明确错误。

## 数据访问（network.mbt）

- `Network::point_count / freq_at / matrix_at / param_at / freq_min / freq_max`
- `Network::interpolate_at(freq_hz)`：复数域线性插值整矩阵；
  越界报错（不外推），频点须严格递增。
- `Network::param_interpolated_at(freq_hz, row, col)`：单个参数插值。
- `Network::resample(freqs_hz)`：重采样到新频点，用于对齐不同扫频数据；
  目标频点须严格递增，否则报错。

## 参数转换（convert.mbt）

- `Network::to_s / to_y / to_z / to_h / to_g / to_kind(kind)`：S/Y/Z/H/G 互转，
  矩阵奇异时返回错误（如理想直通的 Z 矩阵不存在）。
- `convert_matrix(matrix, from, to, z0)`：单矩阵转换，支持 S/Y/Z/H/G 任意组合；
  `z0` 须为正有限值；H/G 仅支持 2 端口，H↔G 采用量纲无关的 2×2 精确求逆，
  H↔Z/Y 路径经 S 转换。
- `s_to_abcd(s, z0)` / `abcd_to_s(abcd, z0)`：2 端口 S ↔ ABCD（校验 `z0 > 0` 且有限）。
- `s_to_h(s, z0)` / `h_to_s(h, z0)`：2 端口 S ↔ H；`s_to_g(s, z0)` /
  `g_to_s(g, z0)`：2 端口 S ↔ G。H11 单位为 Ω、H22 为 S，G11 为 S、G22 为 Ω，
  H12/H21/G12/G21 无量纲；分母为零返回错误。
- `Network::cascade(other)`：两 2 端口级联（信号先过 `self`），采用 S 域
  Redheffer 星积实现，支持 `S21 = 0`（如开路开关、单向隔离器），仅在内部反射
  回路奇异（`1 - S22_self * S11_other = 0`）时报错；频点须一致，参考阻抗不同时
  自动重归一化。
- `Network::renormalize(new_z0)`：换参考阻抗，物理网络不变，结果为 S 参数。
  对所有端口数 `N >= 1` 统一使用通用矩阵公式
  `S' = (S - ΓI)(I - ΓS)^-1`，`Γ = (new_z0 - old_z0)/(new_z0 + old_z0)`
  （1 端口理想开路 `S11 = 1`、2 端口 `S21 = 0` 均可正常重归一化）。
  `deembed` 仍要求 2 端口且夹具可逆。

## N 端口操作（multiport.mbt）

- `Network::select_ports(ports)`：选任意 0 基端口子集（非空、无重复、在范围内），
  其余端口端接各自参考阻抗；约化后的 S 子网络是主顺序子矩阵
  `S[selected, selected]`（非 S 参数先转 S），保留所选端口的参考阻抗，
  丢弃 2 端口噪声参数。返回 `ports = ports.length()` 的 S 参数网络。
- `is_reciprocal(s_matrix, tolerance~=1e-9)`：任意 N 端口方阵互易性检查
  `S[i][j] == S[j][i]`（绝对容差）；`Network::is_reciprocal` 检查所有频点。
- `is_passive(s_matrix, tolerance~=1e-9)`：任意 N 端口无源性检查
  `I - SᴴS >= 0`（最大奇异值 ≤ 1，带容差的 Hermitian PSD 消元）；
  `Network::is_passive` 检查所有频点。
- 非方阵/ragged/空/非有限矩阵均返回明确错误而不是 panic。

## 无源性与因果性诊断（diagnostics.mbt）

- `max_singular_value(matrix)`：计算任意 N×N 复方阵的最大奇异值 `sigma_max(S)`；
  1×1 与 2×2 采用精确闭式，N≥3 按最大元素缩放后构造 Hermitian Gram 矩阵
  `H = SᴴS` 并嵌入 `2N×2N` 实对称矩阵以循环 Jacobi 求解（避免上下溢并精确处理
  简并奇异值）；空/ragged/非有限矩阵返回 `Err`。
- `Network::diagnose_passivity(tolerance~=1e-9)`：逐频点计算 `sigma_max(S)` 与
  无源裕量 `1 - sigma_max`，检查 `sigma_max <= 1 + tolerance`，返回结构化
  `PassivityReport`（总计是否通过、违约点数、最差频点、最大奇异值、最小裕量与
  逐频点明细）。非 S 参数先转 S；空数据集或非法容差返回 `Err`。
- `Network::diagnose_causality(row~=0, col~=0, freq_step_hz?, max_negative_energy_ratio~=0.01)`：
  基于 `time_domain_response` 得到的离散 IFFT 冲激响应 `impulse[0..N-1]`，计算
  负时间区（循环折叠下标 `N/2 + 1 ..< N`，对应 `t ∈ (-T/2, 0)`）的能量占比
  `negative_time_energy / total_energy`，并与 `max_negative_energy_ratio`（须在
  `[0, 1]` 内，默认 `0.01` 即 1%）比较返回 `CausalityReport`；全零响应安全返回
  `negative_energy_ratio = 0.0`、`passed = true`（不除零）。
  - **判据与局限**：严格因果系统的真实冲激响应满足 `h(t) = 0 (t < 0)`，负时间
    能量占比接近 0，而超前相位/严重非因果拟合会显著推高该占比。须注意离散 IFFT
    的三项固有局限：① 有限带宽未加窗截断会在 `t = 0` 附近产生对称 Gibbs sinc 旁瓣，
    能量集中在 `t = 0` 的因果直通/端口面反射会向 `t < 0` 泄漏旁瓣能量；② 超过
    `T/2 = 1/(2*freq_step_hz)` 的因果长时延会因周期混叠折叠进负时间区；③ `f_min > 0`
    的扫频在低频段补零，会引入额外振铃。

## 混合模式 S/Y/Z 参数（mixed_mode.mbt）

- `s_to_mixed_mode(s4)`：将 4 端口单端 S 矩阵（按端口对 1,2 和 3,4）
  归一化变换为 `MixedModeS`，返回 `sdd`（差模→差模）、`sdc`（共模→差模）、
  `scd`（差模→共模）、`scc`（共模→共模）四个 2×2 块；
  变换为 `S_mm = T S T^T`，`T` 为 `(a1-a2)/√2`、`(a1+a2)/√2` 正交矩阵；
  非 4×4 输入返回错误。
- `MixedModeS::to_matrix()`：按 `[D1, D2, C1, C2]` 顺序组装 4×4 混合模式矩阵；
  块形状错误返回错误。
- `mixed_mode_to_s(mixed)`：逆变换 `S = T^T S_mm T`，返回 4×4 单端 S 矩阵。
- `s_to_mixed_mode_ordered(s, order)` / `mixed_mode_ordered_to_s(mm, order)`：
  按任意合法 `[Mixed-Mode Order]`（`Array[MixedModeDescriptor]`，含单端端口与多差分对）
  对任意 N×N 单端/混合模式 S 矩阵执行正逆变换。
- `Network::to_mixed_mode(order)`：将单端（或已为混合模式的）S/Y/Z 网络按 Touchstone 2.1
  附录 A 变换至指定 `order`（保留 `mixed_mode_order`，S 参数校验同对端口参考阻抗相等；
  Y 使用电流矩阵 `T_I`、Z 使用电压矩阵 `T_V`；丢弃噪声数据，H/G 报错）。
- `Network::to_single_ended()`：将混合模式 S/Y/Z 网络按 Touchstone 2.1 附录 A 逆变换回
  标准单端端口序 `1..N`（清空 `mixed_mode_order`）；已是单端网络则原样返回。
- `Network::mixed_mode_at(index)`：4 端口网络单个频点取 `MixedModeS` 块：
  单端 4 端口按 (1,2)/(3,4) 转换；已含两对差/共模 `mixed_mode_order` 的混合模式 4 端口
  直接按描述符位置提取 `sdd`/`sdc`/`scd`/`scc` 块，避免重复变换。
- `Network::to_kind` 在混合模式网络上自动经单端转换 S/Y/Z 并回到原 `mixed_mode_order`
  （H/G 报错）；`cascade` / `renormalize` / `deembed_left` / `deembed_right` / `select_ports`
  要求单端网络，对混合模式网络返回提示先调用 `to_single_ended()` 的明确错误。
- `differential_impedance(sdd, z0)`：`Z_diff = 2*z0*(1 + sdd)/(1 - sdd)`（Ω）；
  `common_mode_impedance(scc, z0)`：`Z_comm = (z0/2)*(1 + scc)/(1 - scc)`（Ω）；
  `z0 <= 0` 或开路奇点 `sdd/scc = 1` 返回 `Err`。
- `cmrr_db(mixed)`：由混合模式 S 块计算共模抑制比 `20*log10(|Sdd21|/|Sdc21|)`（dB）；
  理想对称零模态转换（`Sdc21 = 0` 且 `Sdd21 != 0`）返回 `+inf`，仅模态转换
  （`Sdd21 = 0` 且 `Sdc21 != 0`）返回 `-inf`，`0/0` 返回明确错误。
- `Network::differential_metrics_at(index, pair~=0)` /
  `Network::differential_metrics(pair~=0)`：返回 4 端口网络单个频点或全扫频的
  `DifferentialMetrics { freq_hz, z_diff, z_comm, cmrr_db }`（`pair = 0` 为输入差分对、
  `pair = 1` 为输出差分对；单端 4 端口与含两对差/共模的 `[Mixed-Mode Order]` 网络均适用）。

## 去嵌入（deembed.mbt）

- `Network::deembed_left(fixture)`：去除 DUT 之前的夹具
  （`self = fixture.cascade(dut)` 时恢复 `dut`）。
- `Network::deembed_right(fixture)`：去除 DUT 之后的夹具。
- 经 ABCD 逆矩阵实现；频点须一致（先用 `resample` 对齐），
  夹具阻抗不同时自动重归一化。

## 端口约简（reduce.mbt）

- `Network::reduce_to_one_port(port~=0)`：将任意 `>= 2` 端口网络约简为 1 端口；
  `port` 为保留端口（0 基，默认保留端口 1），其余端口端接各自参考阻抗。
  等价于 `select_ports([port])`：返回保留端口的参考阻抗、同频率点的
  1 端口 S 参数（`S11 = 原 Sii`），支持任意输入参数类型（先转 S），并丢弃噪声参数。

## 指标（metrics.mbt / stability.mbt / impedance.mbt / band.mbt）

- `return_loss_db(gamma)`、`insertion_loss_db(s21)`、`vswr(gamma)`；
  网络版：`Network::return_loss_at / insertion_loss_at / vswr_at(index)`。
- `Network::group_delay_at(index)` / `group_delays()`：
  由 S21 相位差分近似的群时延（秒）；内点分两段相邻 `wrap_angle` 相加
  （支持每步高达 180° 的相移而不发生跨两步反号）；S21 为零的点相位未定义，
  返回明确错误。
- `stability(s_matrix)` / `Network::stability_at(index)`：
  Rollett K 因子、`|Delta|`、Edwards-Sinsky mu 因子（分母为零时按分子符号
  返回 `±inf`/`NaN`）与无条件稳定判据（`K > 1` 且 `|Delta| < 1`）；
  `s_delta(s_matrix)` 单独取 Delta。
- `input_impedance(gamma, z0)` / `reflection_coefficient(zin, z0)`：
  阻抗与反射系数互转，开路（`gamma = 1`）等奇异情形返回错误；
  `normalized_impedance(zin, z0)` 单独见下。
- `Network::input_impedance_at(index, port~=0)`：由对角 Sii 与该端口参考阻抗
  `reference_impedances[port]` 计算输入阻抗（其他端口接参考阻抗终端）。
- `normalized_impedance(zin, z0)`：返回 `zin / z0`（不返回 `Result`，
  不校验 `z0 > 0`，调用方需保证正有限参考阻抗）。
- `Network::check_band(start_hz, stop_hz, min_return_loss_db?, max_insertion_loss_db?)`：
  对闭区间频率内已有频点检查 RL ≥ 阈值、IL ≤ 阈值，至少给一个阈值；
  返回 `BandCheck`（总体是否通过、检查点数、各指标的最差点与是否通过）。
  无频点在区间内、区间非法或阈值非有限返回错误；IL 检查需要 2 端口；
  非 S 参数先转 S。

## 噪声与可用增益（noise.mbt）

- `NoiseParams::noise_factor(gamma_s)`：线性噪声系数（噪声因子）
  `F = Fmin + 4*(Rn/Z0)*|Γs-Γopt|^2 / ((1-|Γs|^2)*|1+Γopt|^2)`，
  其中 `Fmin = 10^(nf_min_db/10)`、`Rn/Z0 = rn_normalized`；
  `Γs = Γopt` 时为 `Fmin`；`|Γs| >= 1`、非有限输入或 `Γopt = -1` 返回错误。
- `NoiseParams::noise_figure_db(gamma_s)`：噪声系数 dB（`10*log10(F)`）。
- `Network::noise_params_at(freq_hz)`：按频率查找 `Network.noise` 中对应行
  （相对容差 `1e-9`），无噪声数据或无匹配返回错误。
- `Network::noise_factor(freq_hz, gamma_s)` / `Network::noise_figure_db(freq_hz, gamma_s)`：
  使用已解析的 `[Noise Data]` 计算任意源反射系数下的噪声系数。
- `available_gain(s_matrix, gamma_s)`：2 端口可用功率增益（线性）
  `G_A = (1-|Γs|^2)/|1-S11*Γs|^2 * |S21|^2/(1-|Γout|^2)`，
  `Γout = S22 + S12*S21*Γs/(1-S11*Γs)`；`|Γs| >= 1`、
  `1-S11*Γs = 0` 或 `|Γout| >= 1` 返回错误。
- `Network::available_gain_at(index, gamma_s)` / `Network::available_gain_db_at(index, gamma_s)`：
  网络版可用增益（线性 / dB），需 2 端口，非 S 参数先转 S。
- `NoiseParams::correlation_matrix(z0, s_matrix?)`：由 `Fmin`/`Gamma_opt`/`Rn`
  构造 2×2 Hermitian 链式噪声相关矩阵 `C_A`（归一化至 `4kT0Δf`，
  `[[Rn, (Fmin-1)/2 - Rn*Yopt*], [(Fmin-1)/2 - Rn*Yopt, Rn*|Yopt|^2]]`），
  提供 `s_matrix` 时同步计算归一化噪声波相关矩阵 `C_S = 4*T*C_A*Tᴴ`（无源网络
  在 `T0` 下满足 Bosma 定理 `C_S = I - S Sᴴ`），并依 Haus-Adler 不等式
  `4*Rn*Gopt >= Fmin - 1` 给出 `physically_realizable`；`z0 <= 0`、`rn < 0` 或
  `Gamma_opt = -1` 返回 `Err`。
- `Network::noise_correlation_at(freq_hz)`：2 端口单端网络在 `freq_hz` 处的
  `NoiseCorrelationMatrix`（含 `chain` 与 `wave`）。
- `friis_noise_factor(stages)` / `friis_noise_figure_db(stages_db)`：纯多级 Friis
  公式 `F_total = F_1 + (F_2 - 1)/G_1 + (F_3 - 1)/(G_1*G_2) + ...`（`stages` 为线性
  `(F, G)` 对，`stages_db` 为 `(NF_dB, G_dB)` 对）；空输入、`F < 1` 或 `G <= 0` 报错。
- `cascade_noise_analysis(networks, freq_hz, gamma_s)`：多级 2 端口网络 Friis
  级联噪声分析，逐级按 `Gamma_out = S22 + S12*S21*Gamma_s/(1 - S11*Gamma_s)`
  传播级间失配反射系数并返回 `CascadeNoiseResult`；各网络须共享一致 `z0` 且含该频点
  噪声参数，中间级可用增益为零或 `|Gamma_out| >= 1` 时返回明确错误。

## 稳定性圆（stability_circle.mbt）

- `input_stability_circle(s_matrix)`：输入稳定性圆（ΓS 平面）
  `C_S = (S11 - Δ*S22*)* / (|S11|^2 - |Δ|^2)`，
  `R_S = |S12*S21| / ||S11|^2 - |Δ|^2|`，`Δ = S11*S22 - S12*S21`，
  `stable_inside = (|S11|^2 - |Δ|^2) < 0`。
- `output_stability_circle(s_matrix)`：输出稳定性圆（ΓL 平面）
  `C_L = (S22 - Δ*S11*)* / (|S22|^2 - |Δ|^2)`，
  `R_L = |S12*S21| / ||S22|^2 - |Δ|^2|`，
  `stable_inside = (|S22|^2 - |Δ|^2) < 0`。
- `stability_circles(s_matrix)`：一次返回 `StabilityCircles { input, output }`。
- `Network::stability_circles_at(index)`：2 端口网络单个频点的稳定性圆；
  非 2 端口、非 2×2 或圆分母为零时返回错误。

## 增益圆（gain_circle.mbt）

- `available_gain_circle(s_matrix, target_gain_db)`：ΓS 平面可用增益圆；
  `power_gain_circle(s_matrix, target_gain_db)`：ΓL 平面功率增益圆。
- 目标线性增益 `G = 10^(target_gain_db/10)`；令可用增益取 `a=S11,b=S22`，
  功率增益取 `a=S22,b=S11`，`Δ = S11*S22 - S12*S21`，则
  `D = G*(|a|^2-|Δ|^2)+|S21|^2`，
  `center = G*(a - b*·Δ)*/D`（注意外层共轭），
  `radius = sqrt(G^2*|a - b*·Δ|^2 - D*(G*(1-|b|^2)-|S21|^2)) / |D|`。
  返回 `GainCircle { center, radius }`；非 2×2、`S21 = 0`、非有限目标或不存在实圆时返回错误。
- `Network::available_gain_circle_at(index, target_gain_db)` /
  `Network::power_gain_circle_at(index, target_gain_db)`：网络版，非 S 参数先转 S。

## 时域响应（time_domain.mbt）

- `inverse_fft(spectrum)`：复数谱的逆离散傅里叶变换（正指数，1/N 归一化），
  迭代基-2 实现，仅支持 2 的幂长度且不超过 `MAX_FFT_SIZE`（65536），返回 `Result[Array[Complex], String]`。
- `Network::time_domain_response(row~=0, col~=0, freq_step_hz?)`：对
  `matrix[row][col]` 做 IFFT 得到冲激/阶跃响应，返回 `TimeDomainResponse`。
  频点须严格递增且非负；`freq_step_hz` 省略时使用平均间隔
  `(f_max-f_min)/(count-1)`（均匀扫频即精确间隔），非均匀扫频会先在线性
  插值到均匀网格（网格上低于源起始频率的点置零）；正频点按
  `H[-f]=conj(H[f])` 共轭补全后做 radix-2 IFFT，因此冲激响应为实序列。
  `dt = 1/(N*freq_step_hz)`，`times[i] = i*dt`，`step` 为 `impulse` 的累积和。
  理想延迟线冲激峰出现在延迟时间附近，理想直通峰在 `t = 0`。
  频点少于 2 个、非递增、步长非法、所需 FFT 长度超过 `MAX_FFT_SIZE` 或下标越界返回错误。
- `TimeDomainResponse::to_csv()`：导出 `time_s,impulse,step` CSV，每个采样点一行。
- `Network::tdr_profile(port~=0, freq_step_hz?, velocity_m_per_s?)`：基于端口
  `port`（0 基，默认 0 即 S11）的反射阶跃响应 `rho(t)` 计算 TDR 沿线表观阻抗剖面
  `Z(t) = z0 * (1 + rho(t)) / (1 - rho(t))`（`z0` 取该端口参考阻抗），返回
  `TdrProfile`；提供正有限传播速度 `velocity_m_per_s`（m/s）时同步输出单程物理距离轴
  `d(t) = velocity_m_per_s * t / 2`。开路奇点 `|1 - rho| <= 1e-12` 记为 `±inf`
  而不中断导出；准确阻抗平台需包含低频/DC 数据。
- `TdrProfile::to_csv()`：无速度时导出 `time_s,step,impedance_ohm`，含速度时导出
  `time_s,distance_m,step,impedance_ohm`。

## 导出（export.mbt / impedance.mbt）

- `Network::to_csv()`：`freq_hz` + 各参数实/虚部列（<10 端口为 `s11_re,s11_im`，
  ≥10 端口自动采用下划线消歧 `s1_11_re,s1_11_im` / `s11_1_re,s11_1_im`）。
- `Network::to_json()`：`{ports, z0, reference_impedances, kind, points:[{freq_hz, matrix}], noise:[...]}`。
- `Network::summary()`：人类可读报告（频段、RL/IL/VSWR 表）。
- `Network::smith_chart_csv()`：Smith 圆图轨迹数据
  `freq_hz,gamma_re,gamma_im,zin_re,zin_im,znorm_re,znorm_im`。
- `format_freq(hz)`、`format_fixed(value, decimals)`：格式化辅助。

## 命令行（cmd/main）

```bash
moon run cmd/main                                             # 内嵌 demo
moon run cmd/main -- path/to/file.s2p                         # 读取 .s1p/.s2p/.s4p/.s5p/.s8p 等任意 .sNp
moon run cmd/main -- path/to/file.ts                          # 读取 Touchstone 2.0/2.1 .ts 文件
moon run cmd/main -- smith path/to/file.s1p                   # 将 S11 轨迹以 Smith 圆图 SVG 输出到 stdout
moon run cmd/main -- smith path/to/file.s1p -o smith.svg      # 将 Smith 圆图 SVG 写入文件
moon run cmd/main -- --help                                   # 查看用法
```

文件模式打印 summary、CSV 导出与 Smith 圆图 CSV；`smith` 子命令纯字符串生成包含
等电阻/等电抗圆网格、`S11` 轨迹 `<path>` 与频点标记的独立合法 XML/SVG（支持 `-o` /
`--output` 写文件，并对标题、文件名与标注做完整 XML 转义）；未知扩展名、非法选项、
文件不可读或解析失败时打印错误并以非零码退出（不静默回退到 demo）。

延伸文档：实用代码示例见 [COOKBOOK.md](COOKBOOK.md)，性能基准见 [BENCHMARKS.md](BENCHMARKS.md)，
独立数值验证见 [VALIDATION.md](VALIDATION.md)。
