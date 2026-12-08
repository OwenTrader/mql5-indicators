# MySystem 交易系统骨架 · 使用说明

一套「主指标 + .mqh 模块库」的 MQL5 工程模板。
源码层面拆分，产品层面聚合：**编译后只有一个 .ex5，图上只挂一个指标。**

```
mql5_skeleton/
├── MySystem.mq5        ← 主指标：参数汇总、信号合成、绘图（编译这个文件）
├── Modules/            ← 顺序 = 设置页分组顺序（默认启用的三个在最前）
│   ├── GridLines.mqh   ← 模块1：网格线（整数位/四分位/中位/八分位+标签+预警）｜默认开
│   ├── PriceLines.mqh  ← 模块2：旧折线（最高/最低/开盘，可独立开关）｜默认关
│   ├── PriceLinesV2.mqh ← 模块2b：新折线（4分位触及有效K线，仅M30+，与旧折线互斥）｜默认开
│   ├── Countdown.mqh   ← 模块3：K线倒计时（右下角四行：倒计时/价格/日变动今开/日波动率昨收，仅百分比）｜默认开
│   ├── HourSeg.mqh     ← 模块9：H1收盘价水平线段（仅 <=H1 周期）｜默认关
│   ├── FourHourSeg.mqh ← 模块12：4H收盘价水平线段（仅 <=H1 周期）｜默认开
│   ├── MacdTrend.mqh   ← 模块4：MACD 二线交叉（iMACD 口径，同 2linemacd）｜默认关
│   ├── RsiFilter.mqh   ← 模块4b：RSI 方向过滤（可选，顺势确认）｜默认关
│   ├── OscSignal.mqh   ← 模块5：震荡触发（Stoch 超买超卖穿越）｜默认关
│   ├── BigCandles.mqh  ← 模块6：K线着色（大实体/大影线 6 色 + ATR 自适应）｜默认关
│   ├── TrendMA.mqh     ← 模块7：双均线（13/30 EMA，画线 + 方向过滤）｜默认关
│   ├── PatternSig.mqh  ← 模块8：形态识别（涨-回调-涨 / 跌-反弹-跌）｜默认关
│   ├── DailyLevels.mqh ← 模块11：前日/前周 OHLC 水平线（覆盖今天/本周）｜默认关
│   └── Panel.mqh       ← 模块10：图表快捷面板（一键开关各模块）｜默认开
└── README.md
```

---

## 一、安装（3步）

1. 把整个 `mql5_skeleton` 文件夹复制到 MT5 数据目录下：
   `文件 → 打开数据文件夹 → MQL5 → Indicators\`（可重命名为 MySystem）
2. MetaEditor 打开 `MySystem.mq5`，按 **F7** 编译（0 errors 即成功，.mqh 会被自动打进 .ex5）
3. 回到 MT5，导航器 → 技术指标 → 刷新，把 **MySystem** 拖到图表

> 注意：文件夹/文件名建议保持英文，避免个别版本 MetaEditor 中文路径编译异常。

---

## 二、参数说明

参数按 `input group` 分组收纳，主面板一目了然：

| 分组 | 参数 | 说明 |
|---|---|---|
| 系统设置 | InpMode | **MODE_MACD=MACD二线交叉（默认，主信号）**；MODE_FILTER=Stoch触发+MACD方向过滤；MODE_MOMENTUM=柱动量耗尽确认（加速→减速→反向穿越）；MODE_ANY=仅震荡触发（测试用） |
| 系统设置 | InpOnlyClosed | true=只在K线收盘后出信号（**防重绘**，回测/实盘建议保持true） |
| 模块1 网格线 | Enabled/AutoDetect/Interval/NumLines/各类型线型/预警 | 网格间隔自动检测、每类线颜色线型、触及预警（由 line.mq5 提炼，对象前缀 MSGL_）；**默认开启：整数位(实线) / 四分位(点线 dot) / 中位(实线)，八分位默认关闭**（v1.39 起，需要时勾选，线型默认 dash）。自动检测见下方说明 |
| 模块2 价格折线 | Enabled/ShowHigh/ShowLow/ShowOpen/各线颜色线型线宽 | **v1.52 起默认关闭**（`InpPLEnabled=false`）。用**最高价/最低价/开盘价**各画一条折线（随价格序列逐bar连线），**三条线可独立开关**（**High/Low 默认开，Open 默认关**）。实现：指标缓冲区 + `DRAW_LINE`（plot3=High / plot4=Low / plot5=Open）；关闭的线由 `Fill()` 写 `EMPTY_VALUE`，完全不绘制 |
| 模块2b 新版折线 | Enabled/TouchEps（与模块2**互斥**，只能开一个） | **默认开启**（`InpPL2Enabled=true`），**仅 M30 及以上周期绘制**（M1..M20 自动清空）。K线 `[low,high]` 触及任一**4分位线**（间距=网格间隔/4，含整数位/中位）即为有效K线；折线1连接所有有效K线 high，折线2连接所有有效K线 low。无效K线线性插值、不作为顶点；**最新未收盘bar永远排除**。复用 plot3/4（颜色沿用旧折线的 High/Low 配置）。面板按钮「新折线」与「旧折线」互斥 |
| 模块3 倒计时 | Enabled/FontSize/Color/X/Y/ShowPrice/Separator/**Note** | 是否启用、字体、右下角边距、实时价格开关；文本颜色随面板「配色」按钮切换（深色=橘色，浅色=棕色），右下角**五行**自上而下：倒计时、价格、日变动(今开)、日波动率(昨收 = 当日振幅(高-低)/前收)、自定义备注（`InpCdNote`，**第五行、右对齐**），中间三行仅显示百分比；Separator 保留兼容；由 timer.mq5 提炼 |
| 模块4 MACD二线 | **Enabled**/Fast/Slow/Signal/Price/HistMult | **独立开关（v1.38 起默认关闭）**；快线EMA、慢线EMA、信号线DEA(SMA平滑，同iMACD)、应用价格、柱放大倍数(默认1=与2linemacd柱值一致)。关闭时不创建句柄（零开销），依赖它的 MODE_MACD / MODE_MOMENTUM / MODE_FILTER 随之失效 |
| 模块4b MACD动量 | RunLen/DecelMin/Lookback | 加速段最少连续柱数(6)、减速段最少连续柱数(1)、结构最大回看柱数(50)；仅 MODE_MOMENTUM 生效 |
| 模块4b RSI过滤 | UseRSI/RSIPeriod/RSILevel | **独立开关**（UseRSI，默认**关**）；是否叠加 RSI 顺势过滤、周期(14)、多空分界(50)。依赖模块4，模块4关闭时本项不生效 |
| 模块5 震荡 | **Enabled**/K/D/Slowing/阈值 | **独立开关（v1.38 起默认关闭）**；Stochastic参数与超买超卖阈值。关闭时不创建句柄（零开销），依赖震荡触发的 MODE_FILTER / MODE_ANY 不再出信号 |
| 模块6 K线着色 | Enabled/**HideNormal**/**BodyMode(下拉三选一)**/八色/ATR倍数与周期/各周期点数表/十分线颜色/影线/预警 | **默认开启**（`InpCandleEnabled=true`）；8色K线分类，plot0=`DRAW_COLOR_CANDLES`。`InpCdlBodyMode` 下拉：**十分线间距(默认，红跌绿涨)** / ATR自适应 / 固定点数表，三选一互斥。`HideNormal 默认关闭`：未命中规则的K线**绘制为灰色**（`InpCdlNormalBull/Bear=clrGray`）；设为 true 则透出原生K线，仅高亮命中规则的K线 |
| 模块7 双均线 | Enabled/Fast/Slow/Method/Price/**颜色/线型/粗细** | **v1.52 起默认关闭**（`InpMaEnabled=false`）；启用后为 13 EMA / 30 EMA（`MODE_EMA`、`PRICE_CLOSE`）。两个作用：① **画线**——plot7/plot8 输出快线与慢线，颜色/线型/粗细（1-5）可分别调整，关闭时缓冲全写 `EMPTY_VALUE`，不绘制；② **方向过滤**——任何模式产出的信号必须与双均线方向一致，否则丢弃。数据经 `Prepare()` 批量增量预取，过滤只查表 |
| 模块8 形态识别 | Enabled/X/Y/Z/MinBody/AllowLonger/OnlyClosed/**MaxBars**/四色 | **独立开关（v1.38 起默认关闭）**；命中 `x根阳 + 1..y根阴 + z根阳`（或镜像）后对整段着色，plot6=`DRAW_COLOR_CANDLES`，涨形态绿 / 跌形态红 / 回调灰 / 重叠黄。**x/z 必须 >= 2，y 为上限**。小实体（实体 < `MinBody` 点）**不计数、不打断**。只处理最近 `MaxBars`(默认2000) 根。规则见下方说明 |
| 模块11 日周OHLC线 | Enabled/ShowDaily/ShowWeekly/日线(颜色·线型·线宽)/周线(颜色·线型·线宽) | **默认关闭**。取**上一根已收盘 D1** 的 O/H/L/C 画 4 条水平线段，覆盖**今天**（当前 D1 开盘→次日开盘）；取**上一根已收盘 W1** 的 O/H/L/C 画 4 条覆盖**本周**。日线默认**亮绿虚线**、周线默认**黄色实线**，颜色/线型/线宽可独立配置。对象前缀 `MSDL_<ChartID>_`，每个周期 4 个固定名对象，滚动时只改坐标 |
| 模块10 快捷面板 | Enabled/X/Y/按钮宽高/列数/字号/各模块是否上榜 | **默认开启**。右上角一组按钮，点击即切换对应模块的运行时开关（**不改 input、不重载指标**）。顶部「全开/全关」按钮一键切换所有模块（互斥的旧/新折线在全开时保留新折线）。新增「配色」按钮（`InpPanelTheme`，默认开）一键切深/浅主题，**至少同步网格线与倒计时**（浅色主题下网格改深色系、倒计时改棕色，深色主题恢复 input 原色）。按钮颜色：绿=开、灰=关，浅色主题下改为浅绿/浅灰底。「着色」按钮**始终显示**；其余按钮是否出现由 `InpPanelGrid/PL/PL2/CD/MA/PAT/HS/DL/4H/Signal/Theme` 决定，**与模块 input 开关无关**：input 关闭的模块也能从面板打开。状态**随图表保存**：面板状态写入不可见对象 `MSSTATE_PANEL`（`<20位状态>|<input指纹>`），
模板/图表保存时会一并带上；应用模板后自动还原。若 input 被手动改动（指纹不匹配）或状态串长度与当前版本不符，则以 input 为准 |
| 模块9 H1收盘价水平线 | Enabled/**SpanMinutes**/PerBar/**MaxLines**/颜色/线型/线宽 | **默认关闭**；只在周期 <= H1 时生效（M1..H1；H2 及以上自动清空）。每小时段画一条 `OBJ_TREND` 水平线段：起点 = 该小时首根低周期K线开盘时间，长度 = `SpanMinutes`(默认60) 分钟，价格 = **该小时之前那根已完成 H1 的收盘价**。`PerBar=true` 改为每根K线各画一条。对象前缀 `MSHS_<ChartID>_`，只保留最近 `MaxLines`(默认200) 条 |
| 模块12 4H收盘价水平线 | Enabled/**SpanMinutes**/PerBar/**MaxLines**/颜色/线型/线宽 | **默认开启**，只在周期 <= H1 时生效（M1..H1；H2 及以上自动清空）。逻辑同模块9，但取 `PERIOD_H4` 上一根已收盘收盘价，默认长度 240 分钟。对象前缀 `MS4H_<ChartID>_` |

> **倒计时时间基准**：以 `SYMBOL_TIME`（当前品种最后报价时间，服务器生成）为锚点，`TimeTradeServer()` 仅用于补足两次报价之间的平滑秒数——后者是客户端估算值，受本机时钟/时区影响，整段使用会与经纪商服务器错位。bar 终点取**图表当前周期**的相邻K线实际间隔（遇周末/休市大缺口才回退名义周期），因此在 H4 图表上与 4H K线同源；H4 图表倒计时即对齐图表上的 4H bar 收盘。首次刷新在「专家日志」打印 `Countdown timebase: ... | H4: t0/t1/span/end`，可用它直接核对 4H K线终点。
>
> **第五行备注**：`InpCdNote` 自定义文本，作为最下方第五行，**右对齐**（与其余四行同为 `CORNER_RIGHT_LOWER` + `ANCHOR_RIGHT_LOWER`，文字向左延展，不会被右边缘遮蔽）。空串时该行不显示文字，但保留行位。

调好一组参数后：图表右键 → 指标列表 → 保存为 **.set 预设文件**，之后一键切换。

> **模块6「不绘制普通K线」**（`InpCdlHideNormal`，**默认关闭**）：
> 默认关闭时，本指标绘制**全部K线**：命中所选规则的按规则着色，未命中的阳/阴线统一为灰色（`InpCdlNormalBull/Bear`，默认 `clrGray`）。
> 设为 true 时，未命中规则的 bar 的 O/H/L/C 缓冲写 `PLOT_EMPTY_VALUE`，图表原生K线透出，只高亮命中规则的K线。
> 两种模式都避免「指标K线与原生K线两层叠色」；默认灰底更利于一眼识别命中规则的K线。

> **模块6「大实体判定模式」**（`InpCdlBodyMode`，下拉三选一，**默认十分线间距**）：
> 三种模式互斥，只选其一：
> - **十分线间距（默认）**：实体点数 `|close-open|/POINT` **严格 >** 网格十分线间距点数（`IntervalPoints()/10`）时着色——阳线绿（`InpCdlGridBull`）、阴线红（`InpCdlGridBear`），即**红跌绿涨**。网格未就绪时该模式跳过。
> - **ATR 自适应**：阈值点数 = `ATR(周期) × 倍数 ÷ POINT`（默认 14 / 1.5），逐 bar 自适应；ATR 未就绪时回退到点数表。
> - **固定点数表**：按 `InpCdlM1Body`（36）/ `M5`（60）/ `M15`（80）/ `M30`（100）/ `H1`（200）/ `H4`（350）/ `D1`（800）判定。
> 影线判定（`InpCdlShowShadow` 及各周期影线点数）与上述模式独立，仍可叠加。

> **网格线样式生效时机**：线条的「颜色/线型/线宽」在对象创建时写入，并在**每次指标重新初始化**（改参数、重编译、重挂指标、重开终端）后的首轮同步中对已存在对象**重套一遍**。
> 之所以需要重套：网格对象会被 .chr 随图表持久化，重启后被 `SyncGrid` 判定为「已存在」而不再重建；
> 若此时只更新标签位置、不重写样式，旧样式会一直留在图上（表现为「改了四分位线设置没反应」）。
> 正常使用无需关心这条，改完参数即生效。

> **网格线分层与默认值（v1.39）**：一个容器 `grid_size` 内部按 1/8 步长排布，共四类线：
> | 类型 | 位置 | 默认开关 | 默认线型 |
> |---|---|---|---|
> | 整数位 INT | 0/8（容器边界） | 开 | 实线 solid，宽 2 |
> | 四分位 QTR | 2/8、6/8 | 开 | **点线 dot** |
> | 中位 MID | 4/8 | 开 | 实线 solid |
> | 八分位 EIG | 1/8、3/8、5/8、7/8 | **关** | **dash**（勾选后生效） |
>
> 每类的颜色/线型/线宽/标签字号都可独立调整。

> **网格线「自动检测品种」口径**（`InpGridAutoDetect`，默认开）：
> 自动检测的结果都是「**网格间隔点数** `m_intervalPts`」，整数位线间距 `grid_size = m_intervalPts × SYMBOL_POINT`，
> 八分位线再把 `grid_size` 等分成 8 块（每块 `grid_size / 8`）。
>
> **口径（v1.33：位数定档 + 黄金/股指宽 10 倍）**：
> 展示位数 = 整数部分位数 + 小数位位数（`1.12345` = 6 位，`53000.0` = 6 位，`4000.000` = 7 位）。
> 通用公式：`间隔点数 = 10^(展示位数 − 3)`；**黄金（名称含 `XAU`/`GOLD`）与常见股指**档位宽 10 倍：`10^(展示位数 − 2)`。
> 股指别名（名称包含即命中，不区分大小写）：`US30`/`DJ30`/`WS30`/`DOW`/`USA30`、`USTEC`/`USTECH`/`US100`/`NAS100`/`NASDAQ`、
> `US500`/`USA500`/`SP500`/`SPX`、`GER30`/`GER40`/`DE30`/`DE40`/`DAX`、`UK100`/`FTSE`、`JP225`/`JPN225`/`NIKKEI`。
>
> | 展示位数 | 通用间隔 | 黄金 / 股指 | 换算示例 |
> |---|---|---|---|
> | 5 位 | 100 点 | — | XAGUSD 30.123（point=0.001）→ 0.1 美元 |
> | **6 位** | **1000 点** | **10000 点** | EURUSD 1.12345 → 0.01000；US500 5700.25 → 100 指数点；**XAUUSD 4999.00 → 100.00 美元** |
> | **7 位** | **10000 点** | **100000 点** | XAUUSD 4000.000 → 100.00 美元；USTEC 30000.00 → 1000 指数点 |
> | 8 位 | 100000 点 | 1000000 点 | 长周期指数 / 加密报价 |
>
> 黄金的 6 位与 7 位报价都落在「**每 100 美元一档**」（10000×0.01 = 100000×0.001 = 100），
> 股指则回到「≈1% 价位」的容器（US30 6 位 point 0.1 → 1000 指数点；US500 6 位 point 0.01 → 100 指数点）。
>
> **注意「点（point）」的口径**：`点 = SYMBOL_POINT`（最小报价单位），**不等于指数点**。
> 需要更宽/更窄的网格时，关掉 `InpGridAutoDetect` 用 `InpGridIntervalPts` 手动指定。
> 报价未就绪（BID=0）时不定档，`SyncGrid` 下个周期自动重算；`OnInit` 只算一次，失败不阻塞加载。
>
> 未识别到品种族时回退到通用规则；`InpGridAutoDetect=false` 时完全按手动 `InpGridIntervalPts`。
> 注：只做「前缀」匹配（不做子串匹配），避免误判；若你的经纪商把前缀放在品种名**之前**（如 `mXAUUSD`），请改用手动模式。

> **模块2「价格折线」**（`InpPLEnabled`，**默认开启**）：
> 用 `high[]` / `low[]` / `open[]` 三条价格序列各连一条折线（plot3/4/5，缓冲区 7/8/9）。
> 三条线由 `InpPLShowHigh` / `InpPLShowLow` / `InpPLShowOpen` **独立开关**（**High/Low 默认开，Open 默认关**）：
> 关闭某条线时，模块 `Fill()` 对该缓冲区写 `EMPTY_VALUE`（`PLOT_EMPTY_VALUE = EMPTY_VALUE`，不绘制）。
> **不要用 `PlotIndexSetInteger(i, PLOT_DRAW_TYPE, DRAW_NONE)` 隐藏 plot** —— 见下方「绘图属性禁忌」。
> 该模块只依赖价格序列、不依赖任何指标就绪状态，故在 `OnCalculate` 中**无条件刷新**，与 K 线着色同层。
> 注：是否开启某一开关会触发指标重新初始化（改参数即重算），这是 MQL5 指标绘图属性的正常行为。

> **绘图属性禁忌（v1.44 实证）**：不要在 `OnInit` 里运行时改写 `PLOT_DRAW_TYPE`（例如把关闭的 plot 设为 `DRAW_NONE`）。
> MT5 会按新类型重算 plot → 缓冲区映射：把 `DRAW_COLOR_CANDLES`（占 5 个缓冲）改成 `DRAW_NONE` 后，
> **其后所有 plot 的缓冲区整体前移**，症状是后面的 plot「缓冲区有值、数据窗口空白、图上不画线」。
> 正确做法：`#property` 里定死类型，显隐只靠数据 —— 关闭时向缓冲区写 `EMPTY_VALUE`，并把 `PLOT_EMPTY_VALUE` 设为 `EMPTY_VALUE`。
> 颜色 / 线型 / 线宽 / `PLOT_COLOR_INDEXES` / `PLOT_EMPTY_VALUE` 可以安全地在运行时设置。

> **模块11「前日/前周 OHLC 水平线」**（`InpDLEnabled`，**默认关闭**）：
> - 日线组：`iOpen/iHigh/iLow/iClose(_Symbol, PERIOD_D1, 1)`，起点 = 当前 D1 开盘（今天），
>   终点 = 起点 + 86400 秒（次日开盘）。4 条线覆盖今天。
> - 周线组：同样取 `PERIOD_W1` 的上一根，覆盖本周（起点 + 604800 秒）。
> - 颜色/线型/线宽：日线与周线各一组参数，默认日线 `clrLime` 虚线、周线 `clrYellow` 实线。
> - 关闭 `InpDLShowDaily` / `InpDLShowWeekly` 可只保留其中一组。
> - 刷新按「当前 D1 bar 是否变化」节流（新交易日才重算），参数变更会触发 `OnInit` 重套样式。

> **模块10「图表快捷面板」**（`InpPanelEnabled`，**默认开启**）：
> 右上角一块背板 + 若干按钮，点击即开关对应模块，无需进「指标属性」逐项勾选。
>
> **MQL5 的硬限制（决定了面板的能力边界）**：指标的 `input` 参数在运行时不可修改，改参数必须重新初始化。
> 所以面板**不改 input**，只维护一份运行时开关数组 `g_runOn[]`：
> - 点击立即生效（`OnChartEvent` → `ApplyPanelChange()`），关闭时删除该模块的对象 / 清空其缓冲；
> - 重新打开时用 `OnInit` 保存的配置副本重建对象，并置 `g_needFull` 让缓冲类整段重画；
> - **状态随图表/模板保存**：写进一个不可见的 `MSSTATE_PANEL` 对象（文本 = `<20位状态>|<input指纹>`），
  模板与图表文件都会带上它；应用模板后 `OnInit` 读回并还原。若你手动改了任一 `input` 开关，
  指纹不匹配则以 `input` 为准（避免"改参数无效"）；
> - 切换周期不丢状态（同一图表对象还在）；重启终端后由图表保存在 `.chr` 里的对象恢复；
> - 面板状态**不写入 .set 预设**。
>
> 因此面板的定位是「**运行期快速开关**」。原本 `input` 关闭的模块也会显示按钮（灰色），
> 点击后由 `EnsureModule()` 按需创建句柄/配置，再按正常流程计算；默认不点则保持零开销。
> 若希望某模块长期启用/禁用，仍建议改 `input`（面板状态重启后不保留）。
>
> **配色按钮**（`InpPanelTheme`，默认开）：按钮文字显示当前主题（「深色」/「浅色」），点击即切换。
> - 深色：网格线恢复 `input` 原色，倒计时橘色，面板深灰底；
> - 浅色：网格线改用棕/深红/紫/青/黑（1/10 线），倒计时棕色，面板浅灰底；
> - 1/10 等分线默认：深色主题灰（`clrGray`），浅色主题黑（`clrBlack`）；
> - **不修改图表背景色**，只改面板/网格/倒计时等内部模块配色；
> - 主题位写入 `MSSTATE_PANEL` 状态串末位，随模板/图表保存。当前至少覆盖网格线与倒计时。
>
> `InpPanelX/Y` 为面板**右边缘/上边缘**距图表右边缘/顶部的像素；`InpPanelCols` 列数；`InpPanelGrid/PL/CD/MA/PAT/HS/Candle` 控制哪些模块上榜；
> `InpPanelSignal` 控制 MACD / 震荡是否上榜（默认关，避免误触改变信号行为）。
> 对象前缀 `MSPN_<ChartID>_`，套用模板时自动清理非本实例的遗留。
> 定位方式：全部对象用 `CORNER_LEFT_UPPER` + 绝对像素坐标（`x = 图表宽 − X − 面板宽`），
> 图表缩放/改窗口时由 `CHARTEVENT_CHART_CHANGE` 重排；高度不足自动上移、宽度不足贴左，
> 保证整块面板始终在视窗内可点击。
> 命中方式：优先 `CHARTEVENT_OBJECT_CLICK`（按对象名），并用 `CHARTEVENT_CLICK` 的鼠标坐标
> 做兜底（按钮压在交易水平线上时对象事件可能被图表吞掉），两类事件共享 250ms 去抖，避免同一次点击被 toggle 两次。**不要**用 `CORNER_RIGHT_UPPER` —— MT5 对
> `OBJ_BUTTON`/`OBJ_RECTANGLE_LABEL` 是把左边缘放在「距右边缘 XDISTANCE」处，对象会伸出视窗。

> **模块9「H1 收盘价水平线」**（`InpHSEnabled`，**默认关闭**，仅 `PeriodSeconds < 1800` 生效）：
> 每个小时段一条水平线段，起点 = 该小时首根低周期K线的开盘时间（等于对应 H1 的开盘时间），
> 长度 = `InpHSSpanMin` 分钟（默认 60 = 1 小时；M1 → 60 根、M5 → 12 根、M15 → 4 根），
> 价格 = **该小时之前**那根已完成 H1 的收盘价。逐小时拼接即形成阶梯状的「前1小时收盘价」参考线。
> - `InpHSPerBar`（默认 false）：false = 每小时一条（推荐）；true = 每根低周期K线各画一条（对象数 ×60，需配合 `MaxLines` 限制）。
> - `InpHSMaxLines`（默认 200，0 = 不限）：只保留最近 N 条，N≈200 约合 8 个交易日的每小时线。设为 0 会在 M1 上图对象过万，界面卡顿。
> - 用 `OBJ_TREND`（两端同价、`RAY_RIGHT=false`）而非指标缓冲区：缓冲区无法表达「只画 1 小时段」。
> - 对象前缀 `MSHS_<ChartID>_`，套用模板时自动清理非本实例的遗留对象（同模块1/3 的处理）。
> - 跨休市：线段按**时间坐标**延伸到 起点+SpanMinutes，周五末段会跨过周末空白区，这是时间轴的真实表现。

> **模块12「4H 收盘价水平线」**（`Inp4HEnabled`，**默认开启**，仅 `PeriodSeconds < 14400` 生效）：
> 逻辑与模块9 完全一致，仅把周期换成 `PERIOD_H4`：每段 4H 一条 `OBJ_TREND` 水平线，
> 起点 = 该 4H 段首根低周期K线开盘时间，长度 = `Inp4HSpanMin` 分钟（默认 240 = 4 小时），
> 价格 = **该 4H 之前**那根已完成 H4 的收盘价。`Inp4HPerBar=true` 改为每根K线各画一条；
> `Inp4HMaxLines` 默认 200；对象前缀 `MS4H_<ChartID>_`。H2 及以上周期自动清空。

> **模块8「形态识别」**（`InpPatEnabled`，**默认开启**）：
> 规则：`x 根连续阳线 + y 根连续阴线 + z 根连续阳线`（涨→回调→涨），或镜像 `x 根阴 + y 根阳 + z 根阴`（跌→反弹→跌）。命中后对**整段**（第一段起点到最后一根）着色，plot6 = `DRAW_COLOR_CANDLES`。
> - **根数口径**：`InpPatX` / `InpPatZ` **必须 >= 2**（首尾两段是形态主体）；`InpPatY` 是**上限**——`1..y` 根反向K线都算命中，默认 2 时 `阳阴阳` 与 `阳阴阴阳阳` 都触发。
> - **小实体忽略**：实体（|close−open|）小于 `InpPatMinBody` 点（默认 22）的K线不计数、也不打断连续性，可出现在段内任意位置（含十字星）。
> - **严格性（只作用于 x/z）**：`InpPatAllowLonger=false`（默认）时 x、z 必须**恰好**等于设定值，`阳阳阳阴阴阳阳` 不算 `阳阳阴阴阳阳`；设为 true 则 x/z 段「至少」设定值，多出的K线一起着色。
> - **防重绘**：`InpPatOnlyClosed=true`（默认）时只在K线收盘后确认，最右未收盘bar不参与判定。
> - **颜色（v1.36）**：按角色分色 —— 主体段按方向（阳=绿 `InpPatBullColor`、阴=红 `InpPatBearColor`），
>   **回调段与小实体/十字星统一灰色**（`InpPatMidColor`，默认 `clrGray`），
>   **重叠部分统一黄色**（`InpPatOverlapColor`，默认 `clrYellow`）。
>   于是「涨-回调-涨」= 绿绿**灰灰**绿绿，「跌-反弹-跌」= 红红**灰灰**红红，形态含义一眼可辨。
> - **重叠判定**：同一根K线被 **≥2 个形态**覆盖即为重叠（涨形态末端与跌形态开端交叠、或连续多个形态首尾相连时中间段会大面积为黄）。
>   实现为两阶段：先统计每根bar的覆盖次数 `PatHits` 与角色 `PatRole`，再统一着色；计数按「新bar收盘时一次」增量维护，不重复累计。
> - **处理窗口（v1.37）**：`InpPatMaxBars`（默认 **2000**）限制形态识别只处理/绘制最近 N 根K线；
>   计数数组按窗口大小分配并以**相对下标**访问，窗口平移时整体左移、滑出窗口的旧K线自动清空（0 = 不限制）。
>   注：MT5 会按 `indicator_buffers` 预分配全历史长度的绘图缓冲区，本项省的是识别侧的计数数组与逐bar判定开销。
> - **去重**：写缓冲区前比对「同色 + 同收盘价」，同一根bar不重复落笔。

> **模块独立性（每个模块都能独立关闭）**：
> **默认开启**：模块1 网格线、模块2b 新版折线（仅M30+，与模块2互斥）、模块3 倒计时、模块6 K线着色（十分线间距红跌绿涨）、模块12 4H收盘价水平线（仅 <=H1 周期）。
> **默认关闭**：模块2 价格折线、模块7 双均线（v1.52 起）、模块4 MACD、模块4b RSI、模块5 震荡、模块8 形态识别、模块9 H1收盘价水平线、模块11 前日/前周 OHLC 水平线。
> 开关变量：模块1 `InpGridEnabled`、模块2 `InpPLEnabled`、模块2b `InpPL2Enabled`、模块3 `InpCdEnabled`、模块4 `InpMacdEnabled`、
> 模块4b `InpMacdUseRSI`、模块5 `InpOscEnabled`、模块6 `InpCandleEnabled`、模块7 `InpMaEnabled`、模块8 `InpPatEnabled`、
> 模块9 `InpHSEnabled`、模块11 `InpDLEnabled`、模块12 `Inp4HEnabled`。
>
> 关闭后的开销（**这是"关掉还占不占内存"的准确答案**）：
> - **信号类（模块4 / 4b / 5 / 7）**：不创建指标句柄、不计算，内部数组不 `ArrayResize` → **真正零开销**；
>   信号合成中该模块输出恒为 0，只让依赖它的模式失效（关模块5 → MODE_FILTER/MODE_ANY 无信号；关模块4 → MODE_MACD/FILTER/MOMENTUM 无信号）。
> - **着色类（模块6 / 8）**：不判定、不写缓冲区；模块8 的计数数组 `PatHits/PatRole` 也不再分配。
> - **显示类（模块1 / 2 / 3 / 9）**：不创建图形对象、不刷新，`Release()` 会清掉已建对象。
> - **模块10 面板**：只创建按钮与背板对象（`MSPN_` 前缀），关闭时 `Release()` 一并删除。
> - **关不掉的部分**：MT5 按 `indicator_buffers`（本指标 17 个）为**全部历史**预分配 double 绘图缓冲，
>   约 **136 字节/bar**，与开关无关（100 万根 M1 ≈ 136MB）。想彻底省掉只能把对应 plot 拆成独立子指标。
> - 预热 bar 数 `minBars` 只按「已启用」的模块累加，禁用模块不占预热位。

---

## 三、如何接入你自己的逻辑（三个扩展点）

### 1) 替换模块内部逻辑（最常用）
打开对应 .mqh，找到标注 `扩展点` 的位置重写判断即可：
- 趋势类逻辑 → `Modules/MacdTrend.mqh`：`TrendState()` 返回 +1 多 / -1 空 / 0 未定（看柱的正负）；
  `CrossSignal()` 返回 +1 金叉 / -1 死叉 / 0 无（看 DIF 与 DEA 的穿越）；
  `HistColor()` 返回柱的 4 色状态；`MomentumCross()` 返回动量耗尽型交叉
- 过滤类逻辑 → `Modules/RsiFilter.mqh` 的 `State()`，返回 +1 放行做多 / -1 放行做空 / 0 未就绪
- 触发类逻辑 → `Modules/OscSignal.mqh` 的 `Signal()`，返回 +1 买 / -1 卖 / 0 无

### 2) 新增一个模块（三步）
1. 复制一份 .mqh 改名（如 `Modules/VolumeFilter.mqh`），照抄类结构
2. 主指标加：`#include "Modules\VolumeFilter.mqh"` + 参数组 + `OnInit` 里 `Create`
3. `OnCalculate` 的信号合成段调用它，参与 buy/sell 判断

### 3) 改信号合成规则
`MySystem.mq5` 的 `OnCalculate` 中标注 `信号合成` 的 switch 段——
你的交易规则（投票、串联过滤、仓位条件……）就写在这里。

---

## 四、需要独立画线的子指标？用 iCustom

如果某个逻辑既要独立显示、又想被主系统调用，把它写成独立指标后：

```mql5
// 主指标内部调用，子指标【不需要】手动挂到图表
int h = iCustom(_Symbol, _Period, "MyFolder\\MySubInd", 参数1, 参数2);
double v[];
CopyBuffer(h, 0, start, 2, v);   // v[0]=index-1, v[1]=index（旧→新）
```

要求：子指标在 `MQL5\Indicators\` 正确目录下且已编译；参数按声明顺序传。

---

## 五、以后升级成 EA

- **方案A（推荐）**：同一套 `.mqh` 模块直接被 EA `#include`，逻辑零改动，EA 自己管理下单
- **方案B**：EA 用 `iCustom` 读本指标的缓冲区：buffer 0 = Buy箭头价、buffer 1 = Sell箭头价，
  读「上一根已收盘bar」的值判断信号即可

---

## 六、模块4：MACD 二线交叉口径（重要）

本模块**直接引用 MT5 内置 `iMACD` 的两条缓冲**，不做任何自算，口径与
`2linemacd.mq5`（= MT5 自带 MACD 窗口）**逐点一致**：

| | 本模块（= `iMACD` = `2linemacd`） |
|---|---|
| DIF | `iMACD` buffer 0 = `EMA(fast) − EMA(slow)` |
| 信号线 DEA | `iMACD` buffer 1 = **`SMA(DIF, signal)`** |
| 柱 | `(DIF − DEA) × 倍数`，倍数默认 **1.0**（与 2linemacd 的柱值一致） |
| 金叉 | DIF 上穿 DEA（`DIF−DEA` 由 ≤0 变 >0） |
| 死叉 | DIF 下穿 DEA（`DIF−DEA` 由 ≥0 变 <0） |

> **与「标准三线 MACD」的区别**：标准三线的信号线是 `EMA(DIF,9)`，本模块（按使用者要求）用 `SMA(DIF,9)`。
> 因信号线平滑口径不同（**SMA vs EMA**），两者的金叉/死叉在**时点与价位上都不同**。
> 本工程信号一律以 iMACD 口径为准；若日后要切回标准三线，只需改 `MacdTrend.mqh` 里取 DEA 的那一步
> （对 DIF 做 EMA 而非取 `iMACD` buffer 1），DIF 不变。

### 6.1 柱状态（4色）与动量耗尽信号

模块把柱按「符号 + 相对前一根增/减」分为 4 态（`HistColor()`，参考 MACD_Color_EA 的彩色柱语义）：

| 柱值 | 相对前值 | 状态 | 含义 |
|---|---|---|---|
| 柱 > 0 | 放大 | 红 | 多头动能增强 |
| 柱 > 0 | 缩小 | 粉 | 多头动能衰减 |
| 柱 < 0 | 放大（更负） | 绿 | 空头动能增强 |
| 柱 < 0 | 缩小（趋零） | 浅绿 | 空头动能衰减 |

`MomentumCross(runLen, decelMin, lookback)` 在此基础上判定动量耗尽型反转：

```
加速段（连续 runLen 根 红/绿） → 减速段（连续 decelMin 根 粉/浅绿） → 反向穿越
```

即**只在柱的峰/谷处才认金叉/死叉**，过滤掉「柱刚出现一个小凹坑就反向穿越」的假信号。

> 修正说明：参考策略 `MACD_Color_EA` 的信号线句柄写作 `iMA(..., SignalEMA, MODE_EMA, PRICE_CLOSE)`，
> 是对**收盘价**做 EMA 而非对 DIF 做 EMA，得到的并不是 DEA，柱的口径随之失真（柱近似恒为负、随价格漂移）。
> 本模块的 DIF/DEA 按上表口径取自 `iMACD`，仅借鉴其「柱变色 + 动能耗尽」的思路。

---

## 七、信号逻辑速览

- **MODE_MACD**（**默认，主信号**）：MACD 二线交叉 —— DIF 上穿 DEA → 买；DIF 下穿 DEA → 卖。
  与 `2linemacd` 副图上的两条线交叉点**逐一重合**。
- **MODE_FILTER**：震荡触发 + MACD方向过滤 —— K线上穿超卖区且 DIF > DEA → 买；K线下穿超买区且 DIF < DEA → 卖
- **MODE_MOMENTUM**：`MomentumCross()` 成立 → 买/卖（默认 加速6根 / 减速1根 / 回看50根）；
  勾选 `InpMacdUseRSI` 时叠加顺势过滤：做多要求 RSI ≥ 50，做空要求 RSI < 50（默认关闭）
- **MODE_ANY**：仅看 Stoch 触发（测试用）
- **模块7 双均线**（默认开启 13/30 EMA）：图上绘制快/慢两条线（颜色、线型、粗细可调），同时作为方向过滤 —— 最终信号必须与双均线方向一致，否则丢弃
- 信号画在触发bar上：绿色↑ = Buy，红色↓ = Sell

> **箭头落在哪根 bar**：`InpOnlyClosed=true`（默认）时只在 K 线**收盘后**判定，
> 因此箭头画在「交叉确认的那根已收盘 bar」上，与副图的交叉点逐根对应，且不重绘。
> 设为 false 则盘中实时判定，信号会随未收盘 bar 跳动（重绘）。
>
> 示例规则仅演示架构，请替换成你自己的系统逻辑后再评估使用。
