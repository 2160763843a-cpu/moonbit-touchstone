# 性能基准（Benchmarks）

`bench_test.mbt` 提供基于 MoonBit 标准库 `moonbitlang/core/bench`（`@bench.T`）的
吞吐量基准入口，用于评估大文件解析与批量矩阵运算的性能量级。

> **CI 策略**：基准测试使用 `test "..." (b : @bench.T)` 定义，仅在手动执行
> `moon bench` 时运行，不会被 `moon test` 执行，因此**不作为 GitHub Actions CI
> 的必过门禁**（CI 仅执行 `moon check --deny-warn`、格式检查与全目标单元测试，
> 避免云端共享 runner 抖动导致误报）。

## 基准项

1. **`parse_s4p (10001 pts, 4-port RI)`**：解析合成的 10,001 频点、标准 4 行/频点
   排布的 Touchstone 1.0 `.s4p` 文件（共 40,004 行数据、160,016 个复数 S 参数、
   330,033 个浮点 token）。
2. **`cascade (10001 pts, 2-port)`**：两个 10,001 频点复数 2 端口网络的 Redheffer
   星积级联。
3. **`renormalize (10001 pts, 2-port 50->75 ohm)`**：10,001 频点 2 端口网络由 50 Ω
   重归一化至 75 Ω（通用矩阵公式）。
4. **`renormalize (10001 pts, 4-port 50->75 ohm)`**：10,001 频点 4 端口网络由 50 Ω
   重归一化至 75 Ω（4×4 复矩阵求逆与乘法）。

## 本机参考量级

测试环境：
- **CPU**：13th Gen Intel Core i5-1340P（12C / 16T），15.7 GB RAM
- **OS**：Windows 11（10.0.26300）
- **工具链**：`moon 0.1.20261218 (6ec65ea 2026-12-18)`，Release 模式

| 基准项 | `wasm --release`（均值 ± σ） | `wasm` 吞吐量 | `js --release`（均值 ± σ） | `js` 吞吐量 |
| --- | --- | --- | --- | --- |
| `parse_s4p`（10,001 点 4 端口 RI） | `593.70 ms ± 6.73 ms` | ~16.8k 频点/s（~556k 数/s） | `483.21 ms ± 24.28 ms` | ~20.7k 频点/s（~683k 数/s） |
| `cascade`（10,001 点 2 端口） | `17.74 ms ± 1.16 ms` | ~564k 频点/s | `10.07 ms ± 2.63 ms` | ~993k 频点/s |
| `renormalize`（10,001 点 2 端口 50→75 Ω） | `77.66 ms ± 3.12 ms` | ~129k 频点/s | `36.51 ms ± 2.61 ms` | ~274k 频点/s |
| `renormalize`（10,001 点 4 端口 50→75 Ω） | `378.49 ms ± 18.22 ms` | ~26.4k 频点/s | `174.06 ms ± 20.18 ms` | ~57.5k 频点/s |

> 注：本机未安装 C 编译器，未测 `--target native --release`；在有本地 C 工具链的
> Linux/macOS/Windows 环境下执行 `moon bench --release --target native` 可获得更低
> 的原生耗时。

## 复现命令

```bash
moon bench --release                  # 默认目标（wasm）
moon bench --release --target js      # JS 目标
moon bench --release --target native  # Native 目标（需本机 C 编译器）
```
