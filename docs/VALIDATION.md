# 独立数值对照验证

本文件说明 `moonbit-touchstone` 的独立参考值生成方式、容差和结果。

## 方法

- 参考值生成脚本：`tools/reference_check.py`
- 生成结果：`evidence/reference.json`
- 参考实现：若环境已安装 `scikit-rf`，脚本会真正调用 `skrf.Network` 计算并
  标记 `scikit_rf_used: true`；本环境未安装 `scikit-rf`，脚本回退到 **NumPy
  手算标准公式**并如实记录 `engine: "numpy 2.0.2 (analytic formulas;
  scikit-rf not installed)"` 与 `scikit_rf_used: false`。环境：Python 3.9.13，
  NumPy 2.0.2。
- 被测网络：同一组 1 GHz、参考阻抗 50 Ω 的复数 2 端口 S 参数矩阵 A、B：

  - A = `[[0.20+0.10j, 0.05-0.03j], [0.75+0.20j, -0.10+0.08j]]`
  - B = `[[-0.15+0.05j, 0.10+0.02j], [0.60-0.15j, 0.25-0.10j]]`

- 独立计算的参考量（共 7 个 2×2 复矩阵）：
  1. `a_to_z` / `a_to_y`：A 的 S→Z、S→Y 转换；
  2. `b_to_z` / `b_to_y`：B 的 S→Z、S→Y 转换；
  3. `a_cascade_b`：A 后接 B 的级联（经 ABCD 矩阵相乘）；
  4. `a_renormalize_75` / `b_renormalize_75`：参考阻抗 50 Ω → 75 Ω 的
     矩阵公式重归一化。

  NumPy 参考公式：
  - `Z = z0 * (I + S) @ inv(I - S)`
  - `Y = (1/z0) * (I - S) @ inv(I + S)`
  - S→ABCD / ABCD→S 标准 2 端口公式，级联为 `ABCD_A @ ABCD_B`
  - 重归一化：`r = (z_new - z_old)/(z_new + z_old)`，
    `S' = (S - r I) @ inv(I - r S)`

## MoonBit 侧断言

测试 `independent NumPy reference values match MoonBit computations`（在
`moonbit-touchstone_test.mbt`）构造与脚本完全相同的 A、B `Network`，调用：

- `Network::to_z` / `Network::to_y`（S/Y/Z 矩阵转换）
- `Network::cascade`（2 端口 Redheffer 星积级联路径）
- `Network::renormalize`（通用 N 端口矩阵公式重归一化路径）

并将 7 个结果矩阵的每个复数元素与 `evidence/reference.json` 中的参考值逐项
比较，绝对容差为 **1e-9**（同时逐元素校验实部与虚部）。该测试也验证了
MoonBit 实现与 NumPy 独立公式在 S↔Z/Y、级联、重归一化路径上的一致性。

## 结果

- `python tools/reference_check.py` 成功生成 `evidence/reference.json`
  （engine: `numpy 2.0.2 (analytic formulas; scikit-rf not installed)`，
  `scikit_rf_used: false`）。
- `moon test --deny-warn`：**91 个测试全部通过，failed: 0**；
  独立参考值断言全部在 1e-9 容差内通过。
- 新增复数增益圆共轭、Touchstone 1.0/2.0 归一化与噪声语义、FFT 上限、
  Smith 复数除法、Redheffer 级联、通用重归一化、多行自动端口推断与 CLI 校验等
  全部测试通过，原有行为无回归。

## 复现

```bash
cd moonbit-touchstone
python tools/reference_check.py   # 重新生成 evidence/reference.json
moon test --deny-warn
```
