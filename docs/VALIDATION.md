# 独立数值对照验证

本文件说明 `moonbit-touchstone` 的独立参考值生成方式、容差和结果。

## 方法

- 参考值生成脚本：`tools/reference_check.py`
- 生成结果：`evidence/reference.json`
- 参考实现：在独立 Python 虚拟环境中安装并真实调用 **`scikit-rf 1.9.0`**
  （`skrf.Network`：`net.z`、`net.y`、`net_a ** net_b`、`net.renormalize(75.0)`）
  生成 `evidence/reference.json`，记录 `engine: "scikit-rf 1.9.0"`、
  `scikit_rf_available: true`、`scikit_rf_used: true`（仅当环境未安装
  `scikit-rf` 时才回退到 NumPy 手算公式并如实标记 `scikit_rf_used: false`）。
  验证环境：Python 3.9.13，scikit-rf 1.9.0，NumPy 2.0.2，SciPy 1.13.1。
- 被测网络：同一组 1 GHz、参考阻抗 50 Ω 的复数 2 端口 S 参数矩阵 A、B：

  - A = `[[0.20+0.10j, 0.05-0.03j], [0.75+0.20j, -0.10+0.08j]]`
  - B = `[[-0.15+0.05j, 0.10+0.02j], [0.60-0.15j, 0.25-0.10j]]`

- 独立计算的参考量（共 7 个 2×2 复矩阵）：
  1. `a_to_z` / `a_to_y`：A 的 S→Z、S→Y 转换；
  2. `b_to_z` / `b_to_y`：B 的 S→Z、S→Y 转换；
  3. `a_cascade_b`：A 后接 B 的级联（经 ABCD 矩阵相乘）；
  4. `a_renormalize_75` / `b_renormalize_75`：参考阻抗 50 Ω → 75 Ω 的
     矩阵公式重归一化。

  scikit-rf 1.9.0 调用（与之前 NumPy 独立手算结果最大差值 `2.86e-14`）：
  - `net.z[0]` / `net.y[0]`（S→Z、S→Y）
  - `(net_a ** net_b).s[0]`（2 端口级联）
  - `net.renormalize(75.0)`（50 Ω → 75 Ω 参考阻抗重归一化）

## MoonBit 侧断言

测试 `independent scikit-rf reference values match MoonBit computations`（在
`moonbit-touchstone_test.mbt`）构造与脚本完全相同的 A、B `Network`，调用：

- `Network::to_z` / `Network::to_y`（S/Y/Z 矩阵转换）
- `Network::cascade`（2 端口 Redheffer 星积级联路径）
- `Network::renormalize`（通用 N 端口矩阵公式重归一化路径）

并将 7 个结果矩阵的每个复数元素与 `evidence/reference.json` 中的 `scikit-rf 1.9.0`
参考值逐项比较，绝对容差保持 **1e-9**（同时逐元素校验实部与虚部）。

## 结果

- 在虚拟环境中执行 `python tools/reference_check.py` 成功生成 `evidence/reference.json`
  （`engine: "scikit-rf 1.9.0"`，`scikit_rf_available: true`，`scikit_rf_used: true`）。
- 额外交叉核对了 Touchstone 1.0/2.0 噪声电阻 `Rn`（含 `examples/measured-amplifier.s2p`
  的 7.5–10.5 Ω）及 `scikit-rf` BSD 示例数据集解析结果，均与 `scikit-rf 1.9.0` 一致。
- `moon test --deny-warn`：v0.13.0 首次验证时 96 个测试全部通过，当前 v0.16.0 共 **117 个测试全部通过，failed: 0**；
  全部独立 `scikit-rf` 参考值断言均在 1e-9 容差内通过（实际误差 < 1e-13）。

## 复现

```bash
cd moonbit-touchstone
python -m venv .venv && .venv/Scripts/pip install scikit-rf
.venv/Scripts/python tools/reference_check.py   # 使用 scikit-rf 重新生成 evidence/reference.json
moon test --deny-warn
```
