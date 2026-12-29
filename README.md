# FPGA IQ 调幅解调与三角波相位补偿

在野火征途 Pro（Cyclone IV E）上，从 **60 kHz 带载波 AM 信号**中恢复三角波。AD9280 采集输入，FPGA 完成 IQ 解调、包络提取和预测补偿，AD9708 输出模拟波形。480 × 272 触摸屏可同时观察已调波、参考波和解调结果。

**快速开始**　[下载完整工程 ZIP](https://github.com/FlyFPGALogic/fpga-iq-am-demodulator/archive/refs/heads/main.zip)，解压后用 Quartus 打开根目录唯一的工程 [`iq_am_track.qpf`](iq_am_track.qpf)，选择 **Processing → Start Compilation**。使用相同开发板时，也可以跳过编译，直接[加载预编译文件](#临时加载)。

上电默认接收外部信号并开启预测补偿。没有信号源时，按一次 **KEY4** 进入内部演示，再按 **KEY3** 比较补偿前后。

| 内部演示 · 100 Hz 叠加 | I/Q 基带 · 同步采集 |
|:---:|:---:|
| ![100 Hz 时调制参考和解调输出的叠加波形](docs/images/overlay100.png) | ![上方 I 路和下方 Q 路使用同一时基](docs/images/iq_pair.png) |

图像由 RTL 仿真输出的 RGB565 像素生成。白色表示两条曲线落在同一个像素上。屏幕读数的分辨率和外部模拟链路的实际精度有区别。

[编译与下载](#编译与下载) · [操作速查](#操作速查) · [外部信号测试](#外部信号测试) · [仿真与复现](#仿真与复现) · [算法和完整测试数据](docs/track.md)

## 硬件与工程

| 项目 | 本工程的配置 |
|---|---|
| FPGA | 野火征途 Pro，EP4CE10F17C8，板载时钟 50 MHz |
| 模数与数模转换 | J26 配套 AD9280 / AD9708 模块，8 位并行数据，2 MS/s |
| 显示与输入 | 480 × 272 RGB565 TFT，配套 I²C 电容触摸控制器，4 个低有效按键 |
| 开发工具 | 已验证 Quartus Prime Lite 25.1，安装时选中 Cyclone IV 器件支持。上板下载需 USB-Blaster 及驱动 |
| 编译入口 | [iq_am_track.qpf](iq_am_track.qpf)，顶层 [iq_am](rtl/iq_am.v)，`FILTER_MODE=4` |
| 工程配置 | [iq_am_track.qsf](iq_am_track.qsf) 包含器件、引脚、源文件清单和顶层参数，时序约束见 [iq_am_track.sdc](iq_am_track.sdc) |

移植到其他开发板前，核对芯片封装、时钟、接口电平、引脚和屏幕时序。触摸模块会检查控制器 ID 和分辨率，相关逻辑在 [touch_panel.v](rtl/touch_panel.v)。

## 编译与下载

### 从源码编译

1. 在 GitHub 选择 **Code → Download ZIP**，将整个压缩包解压到可写目录。保留根目录的 `.qpf`、`.qsf`、`.sdc` 和完整的 [rtl/](rtl/) 目录。工程通过相对路径读取 10 个 HDL 源文件和 4 个 ROM 文件，无需复制其他工程、手工分配引脚或运行 Python。
2. 在 Quartus 里选择 **File → Open Project**，打开 `iq_am_track.qpf`。确认目标器件为 `EP4CE10F17C8`，顶层为 `iq_am`。直接打开工程即可使用跟踪模式，单独导入顶层 Verilog 文件会丢失工程中的参数设置。
3. 选择 **Processing → Start Compilation**。成功后，在 `output_files/` 中找到新生成的 `iq_am_track.sof`。仿真脚本、说明文档和预编译文件均不参与综合。

也可以在 Quartus 命令行环境中执行以下命令。已经解压 ZIP 的用户在包含 `iq_am_track.qpf` 的目录执行最后一行即可。

```powershell
git clone https://github.com/FlyFPGALogic/fpga-iq-am-demodulator.git
cd fpga-iq-am-demodulator
quartus_sh --flow compile iq_am_track
```

### 选择下载文件

| 用途 | 仓库随附的预编译文件 | 修改源码后使用的文件 |
|---|---|---|
| JTAG 临时运行，断电失效 | [prebuilt/iq_am_track.sof](prebuilt/iq_am_track.sof) | `output_files/iq_am_track.sof` |
| 写入 EPCS16，重新上电自动加载 | [prebuilt/iq_am_track.jic](prebuilt/iq_am_track.jic) | 从新 SOF 转换的 `output_files/iq_am_track.jic` |

重新编译不会更新 `prebuilt/`。修改源码后，请使用右栏文件。首次上板建议先临时加载，确认屏幕、按键和信号通路正常后再写入 Flash。

### 临时加载

1. 连接 USB-Blaster，在 **Tools → Programmer** 中选择 JTAG，确认链上器件与板卡匹配。
2. 通过 **Add File** 添加上表中选定的 SOF，勾选 **Program/Configure**，点击 **Start**。
3. TFT 上应出现 `EXT ADC`、`OVERLAY`、`PRED ON`。未接外部信号时出现水平线、横线读数和 `FAST` 属于预期现象。

### 掉电保存

确认目标板使用 EP4CE10 和 EPCS16，且启动方式与本工程匹配。使用随附的 JIC 可以跳过转换。若已重新编译，在工程根目录执行以下命令生成新的 JIC。

```powershell
quartus_cpf -c -d EPCS16 -s EP4CE10 output_files/iq_am_track.sof output_files/iq_am_track.jic
```

**写入 JIC 会覆盖板上已有启动程序，请先备份。** 用 Programmer 打开选定的 JIC，确认目标 FPGA 和配置存储器，执行 **Program/Configure** 和 **Verify**。写入及校验期间保持供电。重新上电后，检查默认页面及按键功能。仓库中的 JIC 由 SOF 转换生成，未包含开发板的 Flash 读回文件。

## 操作速查

| 操作 | 功能 |
|---|---|
| KEY4 | 在外部 `EXT ADC` 和内部 `DEMO AM` 之间切换，保留当前页面 |
| KEY3 或顶部 PRED | 切换预测补偿。复位后默认开启，按键和触屏共用同一状态 |
| KEY1 / KEY2 | 打开 I/Q 同屏，分别选择 DAC 输出 I 或 Q。再按当前键返回 DEMOD |
| 点左上角 | 在 OVERLAY 和 TRIO 间切换。其他页面点顶部返回 TRIO |
| SOURCE | 依次选择 OVERLAY、DEMOD、I/Q、ENV、ADC、TRIO |
| TIME / GAIN / HOLD | 切换时基、显示倍率、冻结或恢复画面。冻结期间 DAC 继续工作 |
| 内部演示滑条 / − / + | 拖动每像素 2 Hz，点按微调 1 Hz。复位后的演示频率为 375 Hz |

**哪些页面输出解调波？** OVERLAY、TRIO 和 DEMOD 都把解调结果送至 DAC。切到 I/Q、ENV、ADC 时，DAC 同步切换到所选观察点。比较补偿效果时建议留在 OVERLAY。

### 用内置信号做一次对照

1. 按 KEY4 切到 DEMO AM，确认出现调频滑条。
2. 将滑块拖至 750 Hz，按 KEY3 切到 PRED OFF。对比黄线与青线随时间的偏移。
3. 再按 KEY3 打开补偿，等右下角出现 TRACK。比较 `PHASE DEG`、`DELAY US` 和 `MAX DIFF`，同时观察峰顶和斜边。
4. 将频率调低，时基会自动加长。1 Hz 下需要几秒才能得到稳定读数。0 Hz 为恒幅载波，解调输出回到中点，周期和相位差无定义。

| 750 Hz · 开启预测 | 750 Hz · 关闭预测 |
|:---:|:---:|
| ![TRIO 开启预测的三路波形](docs/images/trio750.png) | ![TRIO 关闭预测的三路波形](docs/images/trio_off.png) |

## 外部信号测试

将已调波接入配套模块的 ADC 模拟输入。用同一个三角波源同时驱动调制器和示波器 CH1，将 DAC 模拟输出接到 CH2。按模块的实际前端量程设置幅值和直流偏置。

```text
三角波源 ──┬──────────────────────────────────────► 示波器 CH1
          └──► AM 调制器 ──► AD9280 ──► FPGA ──► AD9708 ──► 示波器 CH2
                   ▲
              60 kHz 载波
```

在 EXT ADC 的 OVERLAY 页，`PRED ON` 表示允许补偿，`TRACK` 表示预测正在生效。信号条件不足时回退到 `FAST`，主动关闭预测时显示 `BYPASS`。

| 参考来源 | 黄色波形 | 青色波形 | 相位差的含义 |
|---|---|---|---|
| DEMO AM | MOD REF，内部原始调制波 | DEMOD | 数字解调输出相对调制波的偏移 |
| EXT ADC | PRE COMP，补偿前的基带 | DEMOD | 预测相对原基带产生的相位变化 |

**单路 ADC 无法直接测量外部原始调制波与模拟输出之间的总延迟。** 外部模式关闭补偿后，屏幕两路可能完全重合。若要评估端到端相差，用示波器测两路稳态上升沿各自经过中点的时间差，或比较基波相位。令 Δt 为 CH2 相对 CH1 的延迟，单位为秒，则

$$\Delta\varphi = 360^\circ f_{\mathrm{mod}}\,\Delta t$$

这里使用三角波频率。举例来说，375 Hz 时滞后 84 µs 对应约 11.34°。若波形发生失真，过中点法和基波相位法的结果可能不同。

## 信号处理原理

1. **正交混频**　[IQ 核](rtl/iq_core.v) 把 8 位偏移二进制样本移到零中心，再乘以 60 kHz 余弦和负正弦。本振每 100 点走 3 个周期。
2. **抽取与包络**　两路三级 CIC 各抽取 40 倍，输出 50 kS/s。跟踪版使用五点均值滤波，再用整数平方根计算 $\sqrt{I^2+Q^2}$。载波初相会改变 I、Q 各自的幅度，其中一路可以很小。
3. **三角波预测**　[跟踪器](rtl/tri_tracker.v) 估计交替峰谷和局部斜率，用峰谷中点去直流，并按 DAC 输出时刻向前预测约 74～93.5 µs。预测跨越峰谷时按已测极值折返。算法针对 **1～750 Hz、上下斜率近似对称的三角波**，要求带载波、无包络反相且幅度足够。削顶、突变和失锁都会影响效果。
4. **测量与显示**　[相位计](rtl/lag_meter.v) 在显示压缩前对两路取相同的两个周期，计算基波复数投影，用 CORDIC 求相角差。正值表示 DEMOD 滞后，读数折算到最接近的周期。[采集模块](rtl/scope.sv) 对每列保留极值，[显示模块](rtl/display.sv) 生成 RGB565 像素。

## 仿真与复现

在 Windows PowerShell 环境中确认 `vlib`、`vlog` 和 `vsim` 可用，并已配置 Questa 许可。从仓库根目录任选一条命令。

```powershell
# 完整回归，含外部输入跟踪、时基和触发测试
./sim/run_track.ps1

# 显示相关测试，含按键、调频、测量和 TFT 图像导出
./sim/run_track.ps1 -DisplayOnly
```

各测试串行运行。日志写到 `sim/*.log`，成功标志为 `PASS:`。原始像素在 `sim/*.hex`，渲染后的 PNG 写入 [docs/images](docs/images)。触控测试注入坐标事件，模拟前端误差和触摸屏实物需上板验证。

| 测试入口 | 检查内容 |
|---|---|
| [keys_tb](sim/keys_tb.sv) | 默认外部启动、按键抖动、长按、切源后重新锁定、转换器时钟连续性 |
| [slider_tb](sim/slider_tb.sv) / [low_tb](sim/low_tb.sv) | 751 个频率设定值、相位连续性、低频量化台阶 |
| [lag_tb](sim/lag_tb.sv) | 已知正负延迟、相位折返、1 Hz 长周期、丢失信号 |
| [iq_pair_tb](sim/iq_pair_tb.sv) / [trio_tb](sim/trio_tb.sv) | I/Q 同屏、双缓冲冻结、TFT 像素、叠加与三路模式 |
| [track_tb](sim/track_tb.sv) | 外部 AM 输入模型、分段频率、连续扫频、噪声、载波相位突变 |

### 如何看测试结果

外部输入模型采用 2 MS/s、三拍 ADC 流水线和 25 ns 数据输出延迟。下表是稳态数字仿真结果，误差以 DAC 码为单位。可查看[完整数据、条件与限制](docs/track.md#数字验证)。

| 调制频率 | 基波滞后 | RMS 误差 | 最大绝对误差 |
|---:|---:|---:|---:|
| 100 Hz | +0.0254° | 0.4635 | 4.520 |
| 375 Hz | +0.0234° | 0.3111 | 1.230 |
| 750 Hz | −0.0369° | 0.3618 | 1.920 |

从 375 Hz 突跳到 750 Hz 时，前 4 ms 内的最大误差达到 15.2 码。稳态结果不能用于承诺全频段、任意波形或真实硬件下的零相差。

## 常见问题

- **上电只有水平线**　确认左上角输入来源。未接信号时按 KEY4 进入内部演示，先验证显示和数字链路。
- **Q 路近似直线**　看 I 路和包络是否正常。正交描述的是两路本振，载波相位对齐时 Q 分量可接近零。
- **载波看起来像实心包络**　500 µs/格下每个像素合并多个采样点。点 TIME 切到 20 µs/格可观察载波细节。
- **低频读数一直是横线**　确认频率高于 0 Hz、无削顶且调制幅度足够。外部输入可手动选 10～100 ms/格，等待数个周期。
- **切换页面后示波器输出变了**　检查页面的 DAC 标签。回到 OVERLAY、TRIO 或 DEMOD 可恢复解调输出。

更多细节见[跟踪版使用与验证记录](docs/track.md)。[gen_tables.py](gen_tables.py) 可重新生成正交本振和长 FIR 系数表，运行时会覆盖对应的 `rtl/*.hex` 文件。字体 ROM 由仓库直接提供。
