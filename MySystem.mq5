//+------------------------------------------------------------------+
//|                                                   MySystem.mq5   |
//|  交易系统主指标（骨架）：聚合各逻辑模块，输出综合信号               |
//|                                                                  |
//|  架构：源码拆分(.mqh) / 产品聚合(单个.ex5)                         |
//|   · 各逻辑模块放在 Modules\ 下的 .mqh 文件，独立维护              |
//|   · 本文件编译后是一个完整指标，图上只需挂这一个                   |
//|   · 新增模块三步：写 .mqh -> include -> OnCalculate 里调用        |
//|                                                                  |
//|  扩展方式B：调用独立子指标（无需手动挂到图表）                     |
//|   int h = iCustom(_Symbol, _Period, "MyFolder\\MySubInd",         |
//|                   参数1, 参数2, ...);                             |
//|   double v[];                                                     |
//|   CopyBuffer(h, 0, start, 2, v);  // v[0]=index-1, v[1]=index     |
//|   注意：子指标须位于 MQL5\Indicators\ 下且已编译                   |
//+------------------------------------------------------------------+
#property copyright   "MyTradingSystem"
#property version     "1.65"
#property description "模块化交易系统骨架：主指标聚合器"
#property description "默认开启：网格线 + 新版折线(仅M30+) + K线倒计时 + K线着色 + 4H收盘价水平线(仅<=1H周期)"
#property description "默认关闭：旧版折线 / 双均线 / MACD二线交叉 / 震荡触发 / MACD动量 / 形态识别 / H1收盘价水平线"
#property indicator_chart_window
#property indicator_buffers 17
#property indicator_plots   9

#property indicator_label1  "Candles"
#property indicator_type1   DRAW_COLOR_CANDLES
#property indicator_color1  clrLime,clrRed,clrDeepSkyBlue,clrMagenta,clrDarkGreen,clrMaroon

#property indicator_label2  "Buy"
#property indicator_type2   DRAW_ARROW
#property indicator_color2  clrLime
#property indicator_width2  2

#property indicator_label3  "Sell"
#property indicator_type3   DRAW_ARROW
#property indicator_color3  clrOrangeRed
#property indicator_width3  2

//--- 模块2：价格折线（默认类型；OnInit 里会按开关改写为 DRAW_NONE）
#property indicator_label4  "High Line"
#property indicator_type4   DRAW_LINE
#property indicator_color4  clrDodgerBlue
#property indicator_width4  1

#property indicator_label5  "Low Line"
#property indicator_type5   DRAW_LINE
#property indicator_color5  clrOrangeRed
#property indicator_width5  1

#property indicator_label6  "Open Line"
#property indicator_type6   DRAW_LINE
#property indicator_color6  clrGold
#property indicator_width6  1

//--- 模块8：形态识别（默认类型；关闭时 OnInit 里会改写为 DRAW_NONE）
#property indicator_label7  "Pattern"
#property indicator_type7   DRAW_COLOR_CANDLES
#property indicator_color7  clrLime,clrRed,clrGray,clrYellow

//--- 模块7：双均线（关闭时 OnInit 里改写为 DRAW_NONE）
#property indicator_label8  "MA Fast"
#property indicator_type8   DRAW_LINE
#property indicator_color8  clrDodgerBlue
#property indicator_width8  2

#property indicator_label9  "MA Slow"
#property indicator_type9   DRAW_LINE
#property indicator_color9  clrOrangeRed
#property indicator_width9  2

#include "Modules\MacdTrend.mqh"
#include "Modules\OscSignal.mqh"
#include "Modules\RsiFilter.mqh"
#include "Modules\Countdown.mqh"
#include "Modules\GridLines.mqh"
#include "Modules\BigCandles.mqh"
#include "Modules\TrendMA.mqh"    // 模块7：双均线趋势（默认关闭，13/30 EMA 画线 + 方向过滤）
#include "Modules\PriceLines.mqh"    // 模块2：旧版价格折线（高/低/开，三条折线可独立开关）
#include "Modules\PriceLinesV2.mqh"  // 模块2b：新版折线（4分位触及有效K线，仅M30+，互斥旧折线）
#include "Modules\PatternSig.mqh" // 模块8：形态识别（涨-回调-涨 / 跌-反弹-跌）
#include "Modules\HourSeg.mqh"    // 模块9：H1 收盘价水平线段（仅周期 <= H1 生效，默认关）
#include "Modules\FourHourSeg.mqh" // 模块12：4H 收盘价水平线段（仅周期 <= H1 生效，默认开）
#include "Modules\DailyLevels.mqh" // 模块11：前日/前周 OHLC 水平线段（默认关）
#include "Modules\Panel.mqh"      // 模块10：图表快捷面板（一键开关各模块）

//--- 信号组合模式
enum ENUM_SIGNAL_MODE
  {
   MODE_FILTER   = 0,   // 震荡触发 + MACD方向过滤
   MODE_ANY      = 1,   // 仅震荡触发(测试用)
   MODE_MACD     = 2,   // ★MACD二线交叉(DIF上穿/下穿DEA) —— 默认
   MODE_MOMENTUM = 3    // MACD柱动量耗尽确认(加速→减速→反向穿越)
  };

//--- 模块运行时开关（面板可切换；不改 input，指标不重载）
enum ENUM_MOD_ID
  {
   MID_GRID = 0,     // 模块1 网格线
   MID_PL,           // 模块2 价格折线
   MID_CD,           // 模块3 倒计时
   MID_MA,           // 模块7 双均线
   MID_PAT,          // 模块8 形态识别
   MID_HS,           // 模块9 H1 收盘价水平线（默认关）
   MID_CANDLE,       // 模块6 K线着色
   MID_MACD,         // 模块4 MACD
   MID_OSC,          // 模块5 震荡
   MID_DL,           // 模块11 前日/前周 OHLC 水平线（默认关）
   MID_4H,           // 模块12 4H 收盘价水平线（默认开，追加在末尾以免旧面板状态位错位）
   MID_PL2,          // 模块2b 新版折线（与 MID_PL 互斥，追加在末尾）
   MID_TOTAL
  };

#define GRID_ITEM_BASE   100          // 面板按钮 ID：网格子项起始
#define GRID_ITEM_COUNT  6            // 整数/4分位/中位/8分位/标签/10分位
bool g_gridOn[GRID_ITEM_COUNT];     // 网格各组件运行时开关

bool g_runOn[MID_TOTAL];      // 运行时开关（OnInit 置 true，面板点击切换）
bool g_darkTheme   = true;    // 配色主题：true=深色，false=浅色（面板按钮切换，随状态保存）
bool g_panelDirty  = false;   // 本轮需要按新状态清理/重建对象
bool g_repaintAll  = false;   // 只需要绘图缓冲从 0 重画（不重算指标数据）
bool g_stateLoaded = false;   // 面板状态是否已处理完（含「确认无状态对象」）
int  g_stateTries  = 0;       // 延迟恢复重试次数

//--- 模块是否实际启用：只看运行时开关
//    初始值 = 对应 input（OnInit 时拷贝），面板点击后只改 g_runOn
//    这样 input 关闭的模块也能被面板临时打开，input 改回后 OnInit 重新取初值
bool ModOn(const ENUM_MOD_ID id)
  {
   return(g_runOn[id]);
  }

//--- 面板状态的持久化载体
//    模板只保存「指标 input + 图表对象」，运行期变量不保存。
//    因此把面板状态写进一个不可见的 OBJ_LABEL（固定名，不带 ChartID，
//    这样模板复制到任何图表都能读到），模板/图表保存时会一并带上。
//    文本格式：<模块位+网格位>|<input指纹>
//    · input 指纹与当前 input 不一致 => 用户改过参数，以 input 为准
//    · 一致 => 说明是模板还原 / 重启，沿用保存的状态
#define PANEL_STATE_OBJ  "MSSTATE_PANEL"

string PanelInputKey(void)
  {
   return(StringFormat("%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d",
                       InpGridEnabled, InpPLEnabled, InpCdEnabled,
                       InpMaEnabled, InpPatEnabled, InpHSEnabled,
                       InpCandleEnabled, InpMacdEnabled, InpOscEnabled,
                       InpDLEnabled, Inp4HEnabled, InpPL2Enabled,
                       InpGridShowInt, InpGridShowQtr, InpGridShowMid,
                       InpGridShowEig, InpGridShowLabels, InpGridShowTenth));
  }

string PanelStateString(void)
  {
   string st = "";
   for(int i = 0; i < MID_TOTAL; i++)
      st += (g_runOn[i] ? "1" : "0");
   for(int i = 0; i < GRID_ITEM_COUNT; i++)
      st += (g_gridOn[i] ? "1" : "0");
   st += (g_darkTheme ? "1" : "0");     // 末位：配色主题
   return(st);
  }

void SavePanelState(void)
  {
   if(ObjectFind(0, PANEL_STATE_OBJ) < 0)
     {
      ObjectCreate(0, PANEL_STATE_OBJ, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, PANEL_STATE_OBJ, OBJPROP_CORNER,     CORNER_LEFT_UPPER);
      ObjectSetInteger(0, PANEL_STATE_OBJ, OBJPROP_XDISTANCE,  -1000);  // 移出可视区
      ObjectSetInteger(0, PANEL_STATE_OBJ, OBJPROP_YDISTANCE,  -1000);
      ObjectSetInteger(0, PANEL_STATE_OBJ, OBJPROP_FONTSIZE,   1);
      ObjectSetInteger(0, PANEL_STATE_OBJ, OBJPROP_COLOR,      clrNONE);  // 不可见
      ObjectSetInteger(0, PANEL_STATE_OBJ, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, PANEL_STATE_OBJ, OBJPROP_HIDDEN,     true);
     }
   ObjectSetString(0, PANEL_STATE_OBJ, OBJPROP_TEXT,
                   PanelStateString() + "|" + PanelInputKey());
  }

//--- 返回 true = 成功从对象恢复（g_runOn 已被覆盖）
bool LoadPanelState(void)
  {
   if(ObjectFind(0, PANEL_STATE_OBJ) < 0)
      return(false);

   string txt = ObjectGetString(0, PANEL_STATE_OBJ, OBJPROP_TEXT);
   int    bar = StringFind(txt, "|");
   if(bar <= 0)
      return(false);

   string st  = StringSubstr(txt, 0, bar);
   string key = StringSubstr(txt, bar + 1);
   string cur = PanelInputKey();

   //--- 指纹只在长度一致时才有可比性：版本升级后模块数变化，旧模板跳过指纹校验
   if(StringLen(key) == StringLen(cur) && key != cur)
      return(false);                   // input 被手动改过：以 input 为准

   int total = MID_TOTAL + GRID_ITEM_COUNT + 1;   // +1 = 配色主题位
   int n = StringLen(st);
   //--- 模块数/状态位变化后旧状态串的位含义不同：整体弃用，改由 input 初值重建
   if(n != total)
      return(false);

   //--- 逐位恢复（长度已校验）
   for(int i = 0; i < n; i++)
     {
      bool on = (StringSubstr(st, i, 1) == "1");
      if(i < MID_TOTAL)
         g_runOn[i] = on;
      else if(i < MID_TOTAL + GRID_ITEM_COUNT)
         g_gridOn[i - MID_TOTAL] = on;
      else
         g_darkTheme = on;
     }
   return(true);
  }

//--- 把网格各开关写入配置副本（面板重新打开网格 / 延迟恢复后用）
void SyncGridCfgFromPanel(void)
  {
   g_gcCfg.ShowInteger = g_gridOn[0];
   g_gcCfg.ShowQuarter = g_gridOn[1];
   g_gcCfg.ShowMid     = g_gridOn[2];
   g_gcCfg.ShowEighth  = g_gridOn[3];
   g_gcCfg.ShowLabels  = g_gridOn[4];
   g_gcCfg.ShowTenth   = g_gridOn[5];
  }

//--- 刷新面板按钮颜色（模块位 + 网格子项位）
//--- 「全部模块」是否已开：PL/PL2 互斥，只要新折线开着就视为该槽位已开
bool AllModulesOn(void)
  {
   for(int i = 0; i < MID_TOTAL; i++)
     {
      if(i == MID_PL && g_runOn[MID_PL2])
         continue;                 // 旧折线被互斥关闭不算缺失
      if(!g_runOn[i])
         return(false);
     }
   return(true);
  }

void RefreshPanelButtons(void)
  {
   static bool st[];
   int total = PANEL_ALL_ID + 1;
   if(ArraySize(st) != total)
      ArrayResize(st, total);
   ArrayInitialize(st, false);
   for(int i = 0; i < MID_TOTAL; i++)
      st[i] = g_runOn[i];
   for(int i = 0; i < GRID_ITEM_COUNT; i++)
      st[GRID_ITEM_BASE + i] = g_gridOn[i];
   st[PANEL_ALL_ID] = AllModulesOn();
   g_panel.SetButtonText(PANEL_ALL_ID, AllModulesOn() ? "全关" : "全开");
   g_panel.Refresh(st);
  }

//--- 面板按钮注册（主指标 OnInit 内使用）
void PanelAdd(int &ids[],string &names[],bool &fulls[],
              const int id,const string label,const bool full_row=false)
  {
   int n = ArraySize(ids);
   ArrayResize(ids, n + 1);
   ArrayResize(names, n + 1);
   ArrayResize(fulls, n + 1);
   ids[n]   = id;
   names[n] = label;
   fulls[n] = full_row;
  }

//=== 参数：分组收纳，只在这里暴露可调项 ==============================
//    顺序 = 使用频率：默认开启的三个显示模块（网格线/价格折线/倒计时）排最前，
//    其后系统设置，最后是默认关闭的信号与着色模块
input group "══════ 模块1：网格线 ══════"
input bool            InpGridEnabled     = true;              // 启用网格线
input bool            InpGridAutoDetect  = true;              // 自动检测品种网格间隔
input int             InpGridIntervalPts = 1000;              // 网格间隔点数(手动模式)
input int             InpGridNumLines    = 5;                 // 每侧线条数量
input int             InpGridUpdateSecs  = 5;                 // 更新间隔秒数
input bool            InpGridShowInt     = true;              // 显示整数位线条
input color           InpGridIntColor    = clrDarkOrange;     // 整数位颜色
input ENUM_LINE_STYLE InpGridIntStyle    = STYLE_SOLID;       // 整数位线型
input int             InpGridIntWidth    = 2;                 // 整数位线宽
input int             InpGridIntFontSize = 18;                // 整数位标签字号
input bool            InpGridAlertInt    = false;             // 整数位预警
input bool            InpGridShowQtr     = true;              // 显示四分之一位线条
input color           InpGridQtrColor    = clrFireBrick;      // 四分之一位颜色
input ENUM_LINE_STYLE InpGridQtrStyle    = STYLE_DOT;         // 四分之一位线型
input int             InpGridQtrWidth    = 1;                 // 四分之一位线宽
input int             InpGridQtrFontSize = 12;                // 四分之一位标签字号
input bool            InpGridShowMid     = true;              // 显示中位线条
input color           InpGridMidColor    = clrViolet;         // 中位线颜色
input ENUM_LINE_STYLE InpGridMidStyle    = STYLE_SOLID;       // 中位线线型
input int             InpGridMidWidth    = 1;                 // 中位线线宽
input int             InpGridMidFontSize = 16;                // 中位线标签字号
input bool            InpGridAlertMid    = false;             // 中位线预警
input bool            InpGridShowEig     = false;             // 显示八分位线条(默认关)
input color           InpGridEigColor    = clrTeal;           // 八分位颜色
input ENUM_LINE_STYLE InpGridEigStyle    = STYLE_DASH;        // 八分位线型
input int             InpGridEigWidth    = 1;                 // 八分位线宽
input int             InpGridEigFontSize = 10;                // 八分位标签字号
input bool            InpGridShowTenth   = false;             // 显示1/10等分线(与4/8分位互斥)
input color           InpGridTenthColor  = clrGray;           // 1/10等分线颜色(暗色默认灰)
input ENUM_LINE_STYLE InpGridTenthStyle  = STYLE_DOT;         // 1/10等分线型
input int             InpGridTenthWidth  = 1;                 // 1/10等分线宽
input int             InpGridTenthFontSize = 8;               // 1/10等分标签字号
input bool            InpGridTenthLabels   = false;           // 显示1/10等分的价格数字(默认关)
input bool            InpGridShowLabels  = true;              // 显示价格标签
input color           InpGridLabelColor  = clrWhite;          // 标签颜色
input string          InpGridLabelFont   = "Consolas";        // 标签字体

input group "══════ 模块2：价格折线(最高/最低/开盘，可独立开关) ══════"
input bool            InpPLEnabled   = false;        // 启用价格折线模块(默认关闭)
input bool            InpPLShowHigh  = true;         // 绘制最高价折线
input color           InpPLHighColor = clrDodgerBlue; // 最高价线颜色
input ENUM_LINE_STYLE InpPLHighStyle = STYLE_SOLID;  // 最高价线型
input int             InpPLHighWidth = 1;            // 最高价线宽
input bool            InpPLShowLow   = true;         // 绘制最低价折线
input color           InpPLLowColor  = clrOrangeRed; // 最低价线颜色
input ENUM_LINE_STYLE InpPLLowStyle  = STYLE_SOLID;  // 最低价线型
input int             InpPLLowWidth  = 1;            // 最低价线宽
input bool            InpPLShowOpen  = false;        // 绘制开盘价折线
input color           InpPLOpenColor = clrGold;      // 开盘价线颜色
input ENUM_LINE_STYLE InpPLOpenStyle = STYLE_DOT;    // 开盘价线型
input int             InpPLOpenWidth = 1;            // 开盘价线宽

input group "══════ 模块2b：新版折线(4分位触及，仅M30+，与旧折线互斥) ══════"
input bool   InpPL2Enabled = true;        // 启用新版折线(仅M30+，与旧折线只能开一个)
input double InpPL2TouchEps = 0.1;        // 触及容差(点)

input group "══════ 模块3：倒计时 ══════"
input bool   InpCdEnabled   = true;        // 启用倒计时显示
input int    InpCdFontSize  = 24;          // 字体大小(默认24px)
input color  InpCdColor     = clrOrange;   // 字体颜色(模块内固定橘色, 仅保留参数兼容)
input string InpCdFontName  = "Consolas";  // 字体名称(建议等宽)
input int    InpCdXOffset   = 10;          // 距图表右边缘像素
input int    InpCdYOffset   = 15;          // 距图表下边缘像素(越大越靠上)
input bool   InpCdShowPrice = true;        // 显示实时价格
input string InpCdSeparator = "  |  ";     // 倒计时与价格的分隔符
input string InpCdNote      = "";          // 第五行自定义备注(右对齐，空串不显示文字)

input group "══════ 模块9：H1收盘价水平线(仅周期<=1H，默认关闭) ══════"
input bool            InpHSEnabled  = false;       // 启用H1收盘价水平线
input int             InpHSSpanMin  = 60;          // 线段长度(分钟，60=1小时)
input bool            InpHSPerBar   = false;       // 每根K线各画一条(false=每小时一条)
input int             InpHSMaxLines = 200;         // 最多保留条数(0=不限，慎用)
input color           InpHSColor    = clrSilver;   // 线段颜色
input ENUM_LINE_STYLE InpHSStyle    = STYLE_SOLID; // 线型
input int             InpHSWidth    = 1;           // 线宽(1-5)

input group "══════ 模块12：4H收盘价水平线(仅周期<=1H，默认开启) ══════"
input bool            Inp4HEnabled  = true;        // 启用4H收盘价水平线
input int             Inp4HSpanMin  = 240;         // 线段长度(分钟，240=4小时)
input bool            Inp4HPerBar   = false;       // 每根K线各画一条(false=每4H一条)
input int             Inp4HMaxLines = 200;         // 最多保留条数(0=不限，慎用)
input color           Inp4HColor    = clrSilver;   // 线段颜色
input ENUM_LINE_STYLE Inp4HStyle    = STYLE_SOLID; // 线型
input int             Inp4HWidth    = 1;           // 线宽(1-5)

input group "══════ 系统设置 ══════"
input ENUM_SIGNAL_MODE InpMode       = MODE_MACD;   // 信号组合模式(需先启用对应模块；默认MACD)
input bool             InpOnlyClosed = true;        // 仅收盘bar出信号(防重绘)

input group "══════ 模块4：MACD 二线交叉(默认关闭，同 iMACD 口径) ══════"
input bool               InpMacdEnabled  = false;        // 启用 MACD 模块
input int                InpMacdFast     = 12;          // 快线EMA周期
input int                InpMacdSlow     = 26;          // 慢线EMA周期
input int                InpMacdSignal   = 9;           // 信号线DEA周期(SMA平滑，同iMACD)
input ENUM_APPLIED_PRICE InpMacdPrice    = PRICE_CLOSE; // 应用价格
input double             InpMacdHistMult = 1.0;         // 柱放大倍数(1.0=与2linemacd柱值一致)

input group "══════ 模块4b：MACD动量确认(仅 MODE_MOMENTUM 生效) ══════"
input int    InpMacdRunLen    = 6;     // 加速段最少连续柱数
input int    InpMacdDecelMin  = 1;     // 减速段最少连续柱数
input int    InpMacdLookback  = 50;    // 结构最大回看柱数
input bool   InpMacdUseRSI    = false; // 叠加RSI方向过滤(顺势确认，会明显减少信号)
input int    InpMacdRSIPeriod = 14;    // RSI周期(仅上面开关开启时生效)
input double InpMacdRSILevel  = 50.0;  // RSI多空分界

input group "══════ 模块5：震荡(Stoch)(默认关闭) ══════"
input bool   InpOscEnabled   = false;  // 启用震荡模块
input int    InpOscK         = 14;    // %K 周期
input int    InpOscD         = 3;     // %D 周期
input int    InpOscSlowing   = 3;     // 平滑
input double InpOscBuyLevel  = 25.0;  // 超卖阈值
input double InpOscSellLevel = 75.0;  // 超买阈值

input group "══════ 模块6：K线着色(十分线间距规则默认开) ══════"
input bool   InpCandleEnabled  = true;               // 启用K线着色
input bool   InpCdlHideNormal  = false;              // 不绘制普通K线(默认关：未命中规则的K线也绘制为灰色)
input color  InpCdlBullBody    = clrLime;            // 大实体阳线颜色
input color  InpCdlBearBody    = clrRed;             // 大实体阴线颜色
input color  InpCdlShadowBull  = clrDeepSkyBlue;     // 大下影线K线颜色(偏多)
input color  InpCdlShadowBear  = clrMagenta;         // 大上影线K线颜色(偏空)
input color  InpCdlNormalBull  = clrGray;            // 未命中规则阳线颜色(默认灰)
input color  InpCdlNormalBear  = clrGray;            // 未命中规则阴线颜色(默认灰)
input ENUM_CDL_BODY_MODE InpCdlBodyMode = CDL_BODY_GRID_TENTH; // 大实体判定模式(默认十分线间隔)
input double InpCdlATRMult     = 1.5;                // ATR倍数(仅ATR模式)
input int    InpCdlATRPeriod   = 14;                 // ATR周期(仅ATR模式)
input color  InpCdlGridBull    = clrLime;            // 十分线规则阳线颜色(绿涨)
input color  InpCdlGridBear    = clrRed;             // 十分线规则阴线颜色(红跌)
input int    InpCdlM1Body      = 36;                 // M1最小实体点数
input int    InpCdlM5Body      = 60;                 // M5最小实体点数
input int    InpCdlM15Body     = 80;                 // M15最小实体点数
input int    InpCdlM30Body     = 100;                // M30最小实体点数
input int    InpCdlH1Body      = 200;                // H1最小实体点数
input int    InpCdlH4Body      = 350;                // H4最小实体点数
input int    InpCdlD1Body      = 800;                // D1最小实体点数
input bool   InpCdlShowShadow  = false;              // 显示大影线K线
input int    InpCdlM30Shadow   = 200;                // M30最小单边影线点数
input int    InpCdlH1Shadow    = 300;                // H1最小单边影线点数
input int    InpCdlH4Shadow    = 400;                // H4最小单边影线点数
input int    InpCdlD1Shadow    = 600;                // D1最小单边影线点数
input bool   InpCdlFilterRatio = true;               // 过滤实体过大的影线K线
input double InpCdlMaxRatio    = 62.0;               // 最大实体/影线比例(%)
input bool   InpCdlAlerts      = false;              // 开启预警
input bool   InpCdlAlertBody   = true;               // 大实体K线预警
input bool   InpCdlAlertShadow = true;               // 大影线K线预警
input bool   InpCdlDebug       = false;              // 显示调试信息

//=== 可选模块：参数组按约定统一排在设置页最底部，默认关闭、不参与信号 ===
input group "══════ 模块7：双均线趋势(默认关闭) ══════"
input bool               InpMaEnabled = false;          // 启用双均线模块(默认关闭)
input int                InpMaFast    = 13;             // 快线周期(默认13 EMA)
input int                InpMaSlow    = 30;             // 慢线周期(默认30 EMA)
input ENUM_MA_METHOD     InpMaMethod  = MODE_EMA;       // 均线算法
input ENUM_APPLIED_PRICE InpMaPrice   = PRICE_CLOSE;    // 应用价格
input color              InpMaFastColor = clrDodgerBlue;// 快线颜色
input ENUM_LINE_STYLE    InpMaFastStyle = STYLE_SOLID;  // 快线线型
input int                InpMaFastWidth = 2;            // 快线粗细(1-5)
input color              InpMaSlowColor = clrOrangeRed; // 慢线颜色
input ENUM_LINE_STYLE    InpMaSlowStyle = STYLE_SOLID;  // 慢线线型
input int                InpMaSlowWidth = 2;            // 慢线粗细(1-5)

input group "══════ 模块8：形态识别(默认关闭) ══════"
input bool   InpPatEnabled   = false;            // 启用形态识别
input int    InpPatX         = 2;               // 第一段连续根数 x (>=2)
input int    InpPatY         = 2;               // 第二段反向根数 y (上限，1..y 均命中)
input int    InpPatZ         = 2;               // 第三段连续根数 z (>=2)
input int    InpPatMinBody   = 22;              // 小实体忽略阈值(点，小于此值不计数)
input bool   InpPatAllowLonger = false;         // 允许 x/z 段长于设定根数(整段着色)
input bool   InpPatOnlyClosed  = true;          // 仅收盘bar确认(防重绘)
input int    InpPatMaxBars   = 2000;            // 只处理最近N根(0=全部，省内存)
input color  InpPatBullColor = clrLime;         // 主体段阳线颜色(默认绿)
input color  InpPatBearColor = clrRed;          // 主体段阴线颜色(默认红)
input color  InpPatMidColor  = clrGray;         // 回调段/小实体颜色(默认灰)
input color  InpPatOverlapColor = clrYellow;    // 形态重叠部分颜色(默认黄)

input group "══════ 模块11：前日/前周 OHLC 水平线(默认关闭) ══════"
input bool            InpDLEnabled     = false;            // 启用前日/前周OHLC水平线
input bool            InpDLShowDaily   = true;             // 日线：画前一日OHLC(覆盖今天)
input bool            InpDLShowWeekly  = true;             // 周线：画前一周OHLC(覆盖本周)
input color           InpDLDailyColor  = clrLime;          // 日线颜色(亮绿)
input ENUM_LINE_STYLE InpDLDailyStyle  = STYLE_DASH;       // 日线线型(虚线)
input int             InpDLDailyWidth  = 1;                // 日线线宽(1-5)
input color           InpDLWeeklyColor = clrYellow;        // 周线颜色(黄)
input ENUM_LINE_STYLE InpDLWeeklyStyle = STYLE_SOLID;      // 周线线型(实线)
input int             InpDLWeeklyWidth = 1;                // 周线线宽(1-5)

input group "══════ 模块10：图表快捷面板 ══════"
input bool InpPanelEnabled  = true;   // 启用图表快捷面板
input int  InpPanelX        = 8;      // 距右边缘(像素)
input int  InpPanelY        = 20;     // 距顶部(像素)
input int  InpPanelBtnW     = 78;     // 按钮宽(像素)
input int  InpPanelBtnH     = 22;     // 按钮高(像素)
input int  InpPanelCols     = 2;      // 列数
input int  InpPanelFontSize = 9;      // 按钮字号
input bool InpPanelGrid     = true;   // 面板显示：网格线
input bool InpPanelPL       = true;   // 面板显示：旧版价格折线
input bool InpPanelPL2      = true;   // 面板显示：新版折线
input bool InpPanelCD       = true;   // 面板显示：倒计时
input bool InpPanelMA       = true;   // 面板显示：双均线
input bool InpPanelPAT      = true;   // 面板显示：形态识别
input bool InpPanelHS       = true;   // 面板显示：H1水平线
input bool InpPanelDL       = true;   // 面板显示：日周OHLC线
input bool InpPanel4H       = true;   // 面板显示：4H水平线
input bool InpPanelTheme    = true;   // 面板显示：配色切换(深/浅)
input bool InpPanelGridItems = true;  // 面板显示：网格各组件的开关按钮
input bool InpPanelSignal   = false;  // 面板显示：MACD / 震荡

//--- 模块实例（全局单例）
CMacdModule      g_macd;
COscModule       g_osc;
CRsiFilter       g_rsi;
CCountdownModule g_cd;
CGridModule      g_grid;
CBigCandleModule g_candle;
CTrendModule     g_ma;      // 模块7：双均线（默认启用 13/30 EMA）
CPriceLineModule g_pl;      // 模块2：旧版价格折线（高/低/开）
CPriceLineV2Module g_pl2;   // 模块2b：新版折线（4分位触及，互斥旧折线）
CPatternModule   g_pat;     // 模块8：形态识别（涨-回调-涨 / 跌-反弹-跌）
CHourSegModule   g_hs;      // 模块9：H1 收盘价水平线段（仅 <=H1 周期，默认关）
CFourHourSegModule g_4h;    // 模块12：4H 收盘价水平线段（仅 <=H1 周期，默认开）
CDailyLevelsModule g_dl;    // 模块11：前日/前周 OHLC 水平线段（默认关）
CPanelModule     g_panel;   // 模块10：图表快捷面板

//--- 模块配置副本：面板「运行时打开」原本 input 关闭的模块时按需创建
//    注：副本里的 Enabled 一律为 true（模块一旦创建即视为启用），
//    实际开关由 g_runOn[] 决定，故面板可以打开 input 关闭的模块
CountdownSettings g_ccCfg;
GridSettings      g_gcCfg;
GridSettings      g_gridBaseCfg;   // 网格原始 input 配色（深色主题恢复用）
HourSegSettings   g_hsCfg;
FourHourSegSettings g_4hCfg;
DailyLevelsSettings g_dlCfg;
MacdSettings      g_macdCfg;
RsiSettings       g_rsiCfg;
OscSettings       g_oscCfg;
CandleSettings    g_candleCfg;
TrendSettings     g_maCfg;
PatternSettings   g_patCfg;
PriceLineSettings g_plCfg;
PriceLineV2Settings g_pl2Cfg;

bool g_modReady[MID_TOTAL];   // 各模块句柄/配置是否已创建
bool g_rsiReady = false;      // RSI 句柄是否已创建（MACD 的子依赖）

//--- 主题配色：深色恢复 input 原色；浅色改用深色系，保证白底可读
color ThemeCountdownColor(const bool dark)
  {
   return(dark ? clrOrange : (color)C'139,69,19');   // 深橘 / 棕
  }

void ApplyThemeToGridCfg(const bool dark)
  {
   if(dark)
     {
      //--- 恢复用户 input 配色（保留面板当前各线Show开关）
      g_gcCfg.IntegerColor = g_gridBaseCfg.IntegerColor;
      g_gcCfg.QuarterColor = g_gridBaseCfg.QuarterColor;
      g_gcCfg.MidColor     = g_gridBaseCfg.MidColor;
      g_gcCfg.EighthColor  = g_gridBaseCfg.EighthColor;
      g_gcCfg.TenthColor   = g_gridBaseCfg.TenthColor;
      g_gcCfg.LabelColor   = g_gridBaseCfg.LabelColor;
      return;
     }
   //--- 浅色主题：白底下改用深色系
   g_gcCfg.IntegerColor = (color)C'139,69,19';    // 棕
   g_gcCfg.QuarterColor = (color)C'178,34,34';    // 深红
   g_gcCfg.MidColor     = (color)C'128,0,128';    // 紫
   g_gcCfg.EighthColor  = (color)C'0,128,128';    // 青
   g_gcCfg.TenthColor   = clrBlack;               // 浅色主题下 1/10 线为黑色
   g_gcCfg.LabelColor   = (color)C'40,40,40';     // 深灰
  }

//--- 指标缓冲区
double CandleOpen[];      // 模块6：K线着色 O/H/L/C
double CandleHigh[];
double CandleLow[];
double CandleClose[];
double CandleColor[];     // 模块6：颜色索引(0-7，6/7=十分线间距绿涨红跌)
double BufBuy[];          // 信号箭头
double BufSell[];

//--- 模块2：价格折线缓冲区（plot 3/4/5）
double PLHigh[];          // 最高价折线
double PLLow[];           // 最低价折线
double PLOpen[];          // 开盘价折线

//--- 模块8：形态识别缓冲区（plot 6）
double PatOpen[];
double PatHigh[];
double PatLow[];
double PatClose[];
double PatColor[];        // 0=主体阳线 / 1=主体阴线 / 2=回调与小实体 / 3=形态重叠

//--- 模块7：双均线绘图缓冲区（plot 7/8）
double MaFastBuf[];
double MaSlowBuf[];

//--- 模块8：重叠统计（非缓冲区，仅覆盖最近 InpPatMaxBars 根窗口）
//    PatHits = 该bar被多少个形态覆盖（>=2 即重叠，画黄色）
//    PatRole = 唯一覆盖时的角色（1=主体段 / 2=回调段或被忽略的小实体）
//    下标为【窗口相对下标】：k - g_patWinStart
int PatHits[];
int PatRole[];
int g_patWinStart = -1;   // 上一轮的窗口首根（-1 = 尚未初始化）

//--- 数据完整性状态位
//    true = 上一次计算时任一数据依赖（MACD/Stoch/RSI/ATR）未就绪，历史区被跳过；
//    下一轮必须从 0 开始全量重算，否则「未就绪期间跳过的历史」会被永久漏算
//    （旧实现只依赖 prev_calculated，正是历史信号/着色丢失的根因）
bool g_needFull = true;

//+------------------------------------------------------------------+
//| 预热bar数：只计入「已启用」的模块所需的最长预热区                   |
//| 单一口径，OnInit 与 OnCalculate 共用（避免两处参数漂移）            |
//+------------------------------------------------------------------+
int WarmupBars(void)
  {
   int bars = 5;
   if(ModOn(MID_MACD))
      bars = MathMax(bars, InpMacdSlow + InpMacdSignal + 5);
   if(ModOn(MID_MACD) && InpMacdUseRSI)
      bars = MathMax(bars, InpMacdRSIPeriod + 5);
   if(ModOn(MID_MACD) && InpMode == MODE_MOMENTUM)
      bars = MathMax(bars, InpMacdLookback + InpMacdRunLen + InpMacdDecelMin + 5);
   if(ModOn(MID_OSC))
      bars = MathMax(bars, InpOscK + InpOscD + InpOscSlowing + 5);
   if(ModOn(MID_MA))
      bars = MathMax(bars, InpMaSlow + 5);
   if(ModOn(MID_CANDLE) && InpCdlBodyMode == CDL_BODY_ATR)
      bars = MathMax(bars, InpCdlATRPeriod + 2);
   return(bars);
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   //--- 重初始化（切周期/改参数）后必须从 0 全量重算
   g_needFull = true;

   //--- 运行时开关取 input 作初值（面板状态不持久化，见 Panel.mqh 头部说明）
   g_runOn[MID_GRID]   = InpGridEnabled;
   g_runOn[MID_PL]     = InpPLEnabled;
   g_runOn[MID_CD]     = InpCdEnabled;
   g_runOn[MID_MA]     = InpMaEnabled;
   g_runOn[MID_PAT]    = InpPatEnabled;
   g_runOn[MID_HS]     = InpHSEnabled;
   g_runOn[MID_CANDLE] = InpCandleEnabled;
   g_runOn[MID_MACD]   = InpMacdEnabled;
   g_runOn[MID_OSC]    = InpOscEnabled;
   g_runOn[MID_DL]     = InpDLEnabled;
   g_runOn[MID_4H]     = Inp4HEnabled;
   g_runOn[MID_PL2]    = InpPL2Enabled;
   //--- 两个折线模块互斥：同时开启时新版胜出
   if(g_runOn[MID_PL] && g_runOn[MID_PL2])
     {
      g_runOn[MID_PL] = false;
      Print("Panel: PL and PL2 are mutually exclusive -> PL2 kept, PL disabled");
     }
   g_gridOn[0] = InpGridShowInt;
   g_gridOn[1] = InpGridShowQtr;
   g_gridOn[2] = InpGridShowMid;
   g_gridOn[3] = InpGridShowEig;
   g_gridOn[4] = InpGridShowLabels;
   g_gridOn[5] = InpGridShowTenth;
   g_panelDirty  = false;
   g_stateLoaded = false;              // 每次初始化都重新判定
   g_stateTries  = 0;
   for(int i = 0; i < MID_TOTAL; i++)
      g_modReady[i] = false;

   //--- 面板状态：优先用模板/图表里保存的对象（input 未被改动时）
   //    注：模板加载时对象可能在 OnInit 之后才恢复，故这里读不到不算结论，
   //    由 TryLoadPanelStateLate() 在前几轮 OnTimer/OnCalculate 继续尝试
   if(LoadPanelState())
     {
      g_stateLoaded = true;
      PrintFormat("Panel: state restored -> %s", PanelStateString());
     }
   else if(ObjectFind(0, PANEL_STATE_OBJ) >= 0)
     {
      //--- 对象在但格式/指纹不适用：用当前 input 覆盖
      g_stateLoaded = true;
      SavePanelState();
      PrintFormat("Panel: state object rejected, rewritten from inputs");
     }

   //--- 模块6：K线着色缓冲区（plot 0 = DRAW_COLOR_CANDLES）
   SetIndexBuffer(0, CandleOpen,  INDICATOR_DATA);
   SetIndexBuffer(1, CandleHigh,  INDICATOR_DATA);
   SetIndexBuffer(2, CandleLow,   INDICATOR_DATA);
   SetIndexBuffer(3, CandleClose, INDICATOR_DATA);
   SetIndexBuffer(4, CandleColor, INDICATOR_COLOR_INDEX);

   //--- 信号箭头缓冲区（plot 1/2）
   SetIndexBuffer(5, BufBuy,  INDICATOR_DATA);
   SetIndexBuffer(6, BufSell, INDICATOR_DATA);

   //--- 模块2：价格折线缓冲区（plot 3/4/5）
   SetIndexBuffer(7, PLHigh, INDICATOR_DATA);
   SetIndexBuffer(8, PLLow,  INDICATOR_DATA);
   SetIndexBuffer(9, PLOpen, INDICATOR_DATA);

   //--- 模块8：形态识别缓冲区（plot 6 = DRAW_COLOR_CANDLES）
   SetIndexBuffer(10, PatOpen,  INDICATOR_DATA);
   SetIndexBuffer(11, PatHigh,  INDICATOR_DATA);
   SetIndexBuffer(12, PatLow,   INDICATOR_DATA);
   SetIndexBuffer(13, PatClose, INDICATOR_DATA);
   SetIndexBuffer(14, PatColor, INDICATOR_COLOR_INDEX);

   //--- 模块7：双均线缓冲区（plot 7/8）
   SetIndexBuffer(15, MaFastBuf, INDICATOR_DATA);
   SetIndexBuffer(16, MaSlowBuf, INDICATOR_DATA);

   //--- K线着色 plot 属性：8 个颜色槽（6/7 = 十分线间距规则：绿涨/红跌）
   PlotIndexSetInteger(0, PLOT_COLOR_INDEXES, 8);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 0, InpCdlBullBody);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 1, InpCdlBearBody);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 2, InpCdlShadowBull);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 3, InpCdlShadowBear);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 4, InpCdlNormalBull);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 5, InpCdlNormalBear);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 6, InpCdlGridBull);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 7, InpCdlGridBear);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(1, PLOT_ARROW, 233);              // 上箭头
   PlotIndexSetInteger(2, PLOT_ARROW, 234);              // 下箭头
   PlotIndexSetInteger(1, PLOT_ARROW_SHIFT,  12);        // 箭头离K线下方
   PlotIndexSetInteger(2, PLOT_ARROW_SHIFT, -12);        // 箭头离K线上方
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetDouble(2, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   //--- 模块2：价格折线 plot 属性（颜色/线宽/线型）；关闭的线由 Fill() 写 EMPTY_VALUE 隐藏
   //--- 注意：运行时【不要】改写 PLOT_DRAW_TYPE。MT5 会据此重算 plot->buffer 映射，
   //    多缓冲 plot（DRAW_COLOR_CANDLES）改成 DRAW_NONE 时会把后续 plot 的缓冲整体挪位，
   //    表现为「后面的 plot 有值却画不出来、数据窗口空白」。显隐一律由数据（EMPTY）控制。
   PlotIndexSetInteger(3, PLOT_LINE_COLOR, InpPLHighColor);
   PlotIndexSetInteger(3, PLOT_LINE_WIDTH, InpPLHighWidth);
   PlotIndexSetInteger(3, PLOT_LINE_STYLE, InpPLHighStyle);
   PlotIndexSetDouble (3, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(4, PLOT_LINE_COLOR, InpPLLowColor);
   PlotIndexSetInteger(4, PLOT_LINE_WIDTH, InpPLLowWidth);
   PlotIndexSetInteger(4, PLOT_LINE_STYLE, InpPLLowStyle);
   PlotIndexSetDouble (4, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(5, PLOT_LINE_COLOR, InpPLOpenColor);
   PlotIndexSetInteger(5, PLOT_LINE_WIDTH, InpPLOpenWidth);
   PlotIndexSetInteger(5, PLOT_LINE_STYLE, InpPLOpenStyle);
   PlotIndexSetDouble (5, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   //--- 模块8：形态识别 plot 属性（4 个颜色槽：0=主体阳线 / 1=主体阴线 /
   //    2=回调与小实体 / 3=形态重叠）
   PlotIndexSetInteger(6, PLOT_COLOR_INDEXES, 4);
   PlotIndexSetInteger(6, PLOT_LINE_COLOR, 0, InpPatBullColor);
   PlotIndexSetInteger(6, PLOT_LINE_COLOR, 1, InpPatBearColor);
   PlotIndexSetInteger(6, PLOT_LINE_COLOR, 2, InpPatMidColor);
   PlotIndexSetInteger(6, PLOT_LINE_COLOR, 3, InpPatOverlapColor);
   PlotIndexSetDouble (6, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   //--- 模块7：双均线 plot 属性（颜色/线型/粗细）；关闭时缓冲全 EMPTY，不绘制
   PlotIndexSetDouble (7, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   //--- 颜色/线宽兜底：旧图表实例可能把新加的 input 存成 0（黑色 / 宽度 0），
   //    在黑色背景上等于完全隐形。0 视为「未设置」，回落到默认值。
   color cFast = (InpMaFastColor == clrBlack) ? clrDodgerBlue : InpMaFastColor;
   color cSlow = (InpMaSlowColor == clrBlack) ? clrOrangeRed  : InpMaSlowColor;
   int   wFast = InpMaFastWidth; if(wFast < 1) wFast = 1; if(wFast > 5) wFast = 5;
   int   wSlow = InpMaSlowWidth; if(wSlow < 1) wSlow = 1; if(wSlow > 5) wSlow = 5;

   PlotIndexSetInteger(7, PLOT_LINE_COLOR, cFast);
   PlotIndexSetInteger(7, PLOT_LINE_STYLE, InpMaFastStyle);
   PlotIndexSetInteger(7, PLOT_LINE_WIDTH, wFast);

   PlotIndexSetInteger(8, PLOT_LINE_COLOR, cSlow);
   PlotIndexSetInteger(8, PLOT_LINE_STYLE, InpMaSlowStyle);
   PlotIndexSetInteger(8, PLOT_LINE_WIDTH, wSlow);
   PlotIndexSetDouble (8, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   //--- 预热bar数：只计入「已启用」的模块所需的最长预热区（与 OnCalculate 同一函数）
   int minBars = WarmupBars();
   PlotIndexSetInteger(1, PLOT_DRAW_BEGIN, minBars);
   PlotIndexSetInteger(2, PLOT_DRAW_BEGIN, minBars);

   IndicatorSetString(INDICATOR_SHORTNAME, "MySystem v1.65");
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);

   //--- 装配模块：新增模块时在此加一段配置
   //--- 模块4：MACD（input 关闭时不创建句柄；面板可运行时按需创建）
   MacdSettings mc;
   mc.FastPeriod     = InpMacdFast;
   mc.SlowPeriod     = InpMacdSlow;
   mc.SignalPeriod   = InpMacdSignal;
   mc.Price          = InpMacdPrice;
   mc.HistMultiplier = InpMacdHistMult;
   g_macdCfg = mc;

   RsiSettings rc;
   rc.Period = InpMacdRSIPeriod;
   rc.Level  = InpMacdRSILevel;
   g_rsiCfg  = rc;

   if(InpMacdEnabled)
     {
      if(!g_macd.Create(_Symbol, _Period, mc))
         return(INIT_FAILED);
      g_modReady[MID_MACD] = true;
      if(InpMacdUseRSI)
        {
         if(!g_rsi.Create(_Symbol, _Period, rc))
            return(INIT_FAILED);
         g_rsiReady = true;
        }
     }

   //--- 模块5：震荡 Stoch（input 关闭时不创建句柄；面板可按需创建）
   OscSettings oc;
   oc.KPeriod   = InpOscK;
   oc.DPeriod   = InpOscD;
   oc.Slowing   = InpOscSlowing;
   oc.BuyLevel  = InpOscBuyLevel;
   oc.SellLevel = InpOscSellLevel;
   g_oscCfg = oc;
   if(InpOscEnabled)
     {
      if(!g_osc.Create(_Symbol, _Period, oc))
         return(INIT_FAILED);
      g_modReady[MID_OSC] = true;
     }

   CountdownSettings cc;
   cc.Enabled   = true;                // 副本恒为启用：实际开关由 g_runOn 控制
   cc.FontSize  = InpCdFontSize;
   cc.FontColor = InpCdColor;
   cc.FontName  = InpCdFontName;
   cc.XOffset   = InpCdXOffset;
   cc.YOffset   = InpCdYOffset;
   cc.ShowPrice = InpCdShowPrice;
   cc.Separator = InpCdSeparator;
   cc.NoteText  = InpCdNote;
   cc.TextColor = ThemeCountdownColor(g_darkTheme);
   g_ccCfg = cc;                       // 面板重新开启时重建标签
   if(InpCdEnabled && !g_cd.Create(cc))
      return(INIT_FAILED);

   GridSettings gc;
   gc.Enabled         = true;          // 副本恒为启用：实际开关由 g_runOn 控制
   gc.AutoDetect      = InpGridAutoDetect;
   gc.IntervalPoints  = InpGridIntervalPts;
   gc.NumLines        = InpGridNumLines;
   gc.UpdateSeconds   = InpGridUpdateSecs;
   gc.ShowInteger     = g_gridOn[0];
   gc.IntegerColor    = InpGridIntColor;
   gc.IntegerStyle    = InpGridIntStyle;
   gc.IntegerWidth    = InpGridIntWidth;
   gc.IntegerFontSize = InpGridIntFontSize;
   gc.AlertInteger    = InpGridAlertInt;
   gc.ShowQuarter     = g_gridOn[1];
   gc.QuarterColor    = InpGridQtrColor;
   gc.QuarterStyle    = InpGridQtrStyle;
   gc.QuarterWidth    = InpGridQtrWidth;
   gc.QuarterFontSize = InpGridQtrFontSize;
   gc.ShowMid         = g_gridOn[2];
   gc.MidColor        = InpGridMidColor;
   gc.MidStyle        = InpGridMidStyle;
   gc.MidWidth        = InpGridMidWidth;
   gc.MidFontSize     = InpGridMidFontSize;
   gc.AlertMid        = InpGridAlertMid;
   gc.ShowEighth      = g_gridOn[3];
   gc.EighthColor     = InpGridEigColor;
   gc.EighthStyle     = InpGridEigStyle;
   gc.EighthWidth     = InpGridEigWidth;
   gc.EighthFontSize  = InpGridEigFontSize;
   gc.ShowTenth       = g_gridOn[5];
   gc.TenthColor      = InpGridTenthColor;
   gc.TenthStyle      = InpGridTenthStyle;
   gc.TenthWidth      = InpGridTenthWidth;
   gc.TenthFontSize   = InpGridTenthFontSize;
   gc.ShowTenthLabels = InpGridTenthLabels;
   gc.ShowLabels      = g_gridOn[4];
   gc.LabelColor      = InpGridLabelColor;
   gc.LabelFont       = InpGridLabelFont;
   g_gridBaseCfg = gc;                 // 保存 input 原色，深色主题恢复用
   g_gcCfg = gc;                       // 面板重新开启时重建网格
   ApplyThemeToGridCfg(g_darkTheme);   // 浅色主题改为深色系配色
   if(InpGridEnabled && !g_grid.Create(_Symbol, _Period, g_gcCfg))
      return(INIT_FAILED);

   CandleSettings bc;
   bc.Enabled              = true;     // 副本恒为启用：实际开关由 g_runOn 控制
   bc.HideNormalCandles    = InpCdlHideNormal;
   bc.BullBodyColor        = InpCdlBullBody;
   bc.BearBodyColor        = InpCdlBearBody;
   bc.ShadowBullColor      = InpCdlShadowBull;
   bc.ShadowBearColor      = InpCdlShadowBear;
   bc.NormalBullColor      = InpCdlNormalBull;
   bc.NormalBearColor      = InpCdlNormalBear;
   bc.BodyMode             = InpCdlBodyMode;
   bc.BodyATRMultiplier    = InpCdlATRMult;
   bc.ATRPeriod            = InpCdlATRPeriod;
   bc.GridTenthIntervalPts = (g_grid.IntervalPoints() > 0)
                             ? (int)MathFloor(g_grid.IntervalPoints() / 10.0) : 0;
   bc.M1MinBody            = InpCdlM1Body;
   bc.M5MinBody            = InpCdlM5Body;
   bc.M15MinBody           = InpCdlM15Body;
   bc.M30MinBody           = InpCdlM30Body;
   bc.H1MinBody            = InpCdlH1Body;
   bc.H4MinBody            = InpCdlH4Body;
   bc.D1MinBody            = InpCdlD1Body;
   bc.ShowShadowCandles    = InpCdlShowShadow;
   bc.M30MinShadow         = InpCdlM30Shadow;
   bc.H1MinShadow          = InpCdlH1Shadow;
   bc.H4MinShadow          = InpCdlH4Shadow;
   bc.D1MinShadow          = InpCdlD1Shadow;
   bc.FilterShadowByBodyRatio = InpCdlFilterRatio;
   bc.MaxBodyShadowRatio   = InpCdlMaxRatio;
   bc.EnableAlerts         = InpCdlAlerts;
   bc.AlertOnBigBody       = InpCdlAlertBody;
   bc.AlertOnBigShadow     = InpCdlAlertShadow;
   bc.ShowDebugInfo        = InpCdlDebug;
   g_candleCfg = bc;
   if(InpCandleEnabled)
     {
      if(!g_candle.Create(_Symbol, _Period, bc))
         return(INIT_FAILED);
      g_modReady[MID_CANDLE] = true;
     }

   //--- 模块7：双均线趋势（input 关闭时不创建句柄；面板可按需创建）
   TrendSettings tc;
   tc.FastPeriod = InpMaFast;
   tc.SlowPeriod = InpMaSlow;
   tc.Method     = InpMaMethod;
   tc.Price      = InpMaPrice;
   g_maCfg = tc;
   if(InpMaEnabled)
     {
      if(!g_ma.Create(_Symbol, _Period, tc))
         return(INIT_FAILED);
      g_modReady[MID_MA] = true;
     }

   //--- 模块2：价格折线（高/低/开；三条线可独立开关）
   PriceLineSettings pls;
   pls.Enabled  = true;                // 副本恒为启用：实际开关由 g_runOn 控制
   pls.ShowHigh = InpPLShowHigh;
   pls.ShowLow  = InpPLShowLow;
   pls.ShowOpen = InpPLShowOpen;
   g_plCfg = pls;
   if(InpPLEnabled)
     {
      if(!g_pl.Create(pls))
         return(INIT_FAILED);
      g_modReady[MID_PL] = true;
     }

   //--- 模块2b：新版折线（4分位触及有效K线；与旧折线互斥）
   PriceLineV2Settings pl2;
   pl2.Enabled        = true;            // 副本恒为启用：实际开关由 g_runOn 控制
   pl2.TouchEpsPoints = InpPL2TouchEps;
   g_pl2Cfg = pl2;
   if(!g_pl2.Create(pl2))
      return(INIT_FAILED);

   //--- 模块8：形态识别（涨-回调-涨 / 跌-反弹-跌）
   PatternSettings ptc;
   ptc.Enabled       = true;           // 副本恒为启用：实际开关由 g_runOn 控制
   ptc.X             = InpPatX;
   ptc.Y             = InpPatY;
   ptc.Z             = InpPatZ;
   ptc.MinBodyPoints = (double)InpPatMinBody;
   ptc.AllowLonger   = InpPatAllowLonger;
   g_patCfg = ptc;
   if(InpPatEnabled)
     {
      if(!g_pat.Create(_Symbol, _Period, ptc))
         return(INIT_FAILED);
      g_modReady[MID_PAT] = true;
     }

   //--- 模块9：H1 收盘价水平线段（仅 <=H1 周期生效；周期不符时内部自动清空）
   HourSegSettings hsc;
   hsc.Enabled     = true;             // 副本恒为启用：实际开关由 g_runOn 控制
   hsc.SpanMinutes = InpHSSpanMin;
   hsc.MaxLines    = InpHSMaxLines;
   hsc.PerBar      = InpHSPerBar;
   hsc.LineColor   = InpHSColor;
   hsc.LineStyle   = InpHSStyle;
   hsc.LineWidth   = InpHSWidth;
   g_hsCfg = hsc;                      // 面板重新开启时重建线段
   if(InpHSEnabled && !g_hs.Create(_Symbol, _Period, hsc))
      return(INIT_FAILED);

   //--- 模块12：4H 收盘价水平线段（仅 <=H1 周期生效；周期不符时内部自动清空）
   FourHourSegSettings f4c;
   f4c.Enabled     = true;             // 副本恒为启用：实际开关由 g_runOn 控制
   f4c.SpanMinutes = Inp4HSpanMin;
   f4c.MaxLines    = Inp4HMaxLines;
   f4c.PerBar      = Inp4HPerBar;
   f4c.LineColor   = Inp4HColor;
   f4c.LineStyle   = Inp4HStyle;
   f4c.LineWidth   = Inp4HWidth;
   g_4hCfg = f4c;                      // 面板重新开启时重建线段
   if(Inp4HEnabled && !g_4h.Create(_Symbol, _Period, f4c))
      return(INIT_FAILED);

   //--- 秒级定时器：为倒计时提供稳定的秒级刷新（网格模块内部自行节流）
   //    注：即使定时器在个别环境下不回调，OnCalculate 每 tick 也会刷新外观层，
   //        只是刷新频率取决于行情节奏（活跃品种通常每秒多次）。
   if(!EventSetTimer(1))
      Print("OnInit: EventSetTimer 失败, err=", GetLastError(),
            " —— 倒计时将退化为仅随 tick 刷新");

   //--- 初始化自检（排查显示问题时先看这行）
   PrintFormat("MySystem v%s init: symbol=%s tf=%s MA=%s(%d/%d %s)",
               "1.65", _Symbol, EnumToString(_Period),
               InpMaEnabled ? "ON" : "OFF", InpMaFast, InpMaSlow,
               EnumToString(InpMaMethod));

   //--- 模块11：前日/前周 OHLC 水平线段
   DailyLevelsSettings dls;
   dls.Enabled     = true;              // 副本恒为启用：实际开关由 g_runOn 控制
   dls.ShowDaily   = InpDLShowDaily;
   dls.ShowWeekly  = InpDLShowWeekly;
   dls.DailyColor  = InpDLDailyColor;
   dls.DailyStyle  = InpDLDailyStyle;
   dls.DailyWidth  = InpDLDailyWidth;
   dls.WeeklyColor = InpDLWeeklyColor;
   dls.WeeklyStyle = InpDLWeeklyStyle;
   dls.WeeklyWidth = InpDLWeeklyWidth;
   g_dlCfg = dls;
   if(InpDLEnabled && !g_dl.Create(_Symbol, _Period, dls))
      return(INIT_FAILED);

   //--- 模块10：图表快捷面板
   PanelSettings pn;
   pn.Enabled  = InpPanelEnabled;
   pn.X        = InpPanelX;
   pn.Y        = InpPanelY;
   pn.BtnW     = InpPanelBtnW;
   pn.BtnH     = InpPanelBtnH;
   pn.Cols     = InpPanelCols;
   pn.FontSize = InpPanelFontSize;
   pn.DarkTheme = g_darkTheme;

   int    pIds[];
   string pNames[];
   bool   pFull[];
   //--- 按钮只看「是否上榜」参数，与模块 input 开关无关：
   //    input 关闭的模块也能从面板打开（点击时按需创建句柄）
   PanelAdd(pIds, pNames, pFull, PANEL_ALL_ID, AllModulesOn() ? "全关" : "全开", true);
   if(InpPanelGrid)   PanelAdd(pIds, pNames, pFull, MID_GRID,   "网格");
   if(InpPanelPL)     PanelAdd(pIds, pNames, pFull, MID_PL,     "旧折线");
   if(InpPanelPL2)    PanelAdd(pIds, pNames, pFull, MID_PL2,    "新折线");
   if(InpPanelCD)     PanelAdd(pIds, pNames, pFull, MID_CD,     "倒计时");
   if(InpPanelMA)     PanelAdd(pIds, pNames, pFull, MID_MA,     "均线");
   if(InpPanelPAT)    PanelAdd(pIds, pNames, pFull, MID_PAT,    "形态");
   if(InpPanelHS)     PanelAdd(pIds, pNames, pFull, MID_HS,     "H1线");
   if(InpPanelDL)     PanelAdd(pIds, pNames, pFull, MID_DL,     "日周");
   if(InpPanel4H)     PanelAdd(pIds, pNames, pFull, MID_4H,     "4H线");
   PanelAdd(pIds, pNames, pFull, MID_CANDLE, "着色");   // 始终显示，避免旧模板/参数导致按钮缺失
   if(InpPanelTheme)  PanelAdd(pIds, pNames, pFull, PANEL_THEME_ID,
                               g_darkTheme ? "深色" : "浅色");
   if(InpPanelSignal)
     {
      PanelAdd(pIds, pNames, pFull, MID_MACD, "MACD");
      PanelAdd(pIds, pNames, pFull, MID_OSC,  "震荡");
     }

   //--- 网格各组件：竖向排列（独占整行）
   if(InpPanelGridItems)
     {
      PanelAdd(pIds, pNames, pFull, GRID_ITEM_BASE + 0, "网格·整数线",  true);
      PanelAdd(pIds, pNames, pFull, GRID_ITEM_BASE + 1, "网格·4分位",   true);
      PanelAdd(pIds, pNames, pFull, GRID_ITEM_BASE + 2, "网格·中位",    true);
      PanelAdd(pIds, pNames, pFull, GRID_ITEM_BASE + 3, "网格·8分位",   true);
      PanelAdd(pIds, pNames, pFull, GRID_ITEM_BASE + 5, "网格·10分位",  true);
      PanelAdd(pIds, pNames, pFull, GRID_ITEM_BASE + 4, "网格·标签",    true);
     }
   if(!g_panel.Create(pn, pIds, pNames, pFull))
      return(INIT_FAILED);
   RefreshPanelButtons();

   //--- 面板状态：已确定（恢复成功或已覆盖）才写回；
   //    若对象尚未出现，留给 TryLoadPanelStateLate() 处理，避免把模板状态冲掉
   if(g_stateLoaded)
      SavePanelState();
   g_panelDirty = true;

   //--- 首次绘制网格线
   g_grid.Update(_Symbol, _Period);

   return(INIT_SUCCEEDED);
  }
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   g_macd.Release();
   g_osc.Release();
   g_rsi.Release();
   g_cd.Release();
   g_grid.Release();
   g_candle.Release();
   g_ma.Release();          // 模块7：未启用时句柄为 INVALID_HANDLE，释放无害
   g_pl.Release();          // 模块2：无内部资源，占位调用
   g_pl2.Release();         // 模块2b：清空折线缓存
   g_pat.Release();         // 模块8：无内部资源，占位调用
   g_hs.Release();          // 模块9：删除 H1 收盘价水平线对象
   g_4h.Release();          // 模块12：删除 4H 收盘价水平线对象
   g_dl.Release();          // 模块11：删除前日/前周 OHLC 线段
   g_panel.Release();       // 模块10：删除快捷面板对象

   EventKillTimer();
  }
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| 按需创建模块（面板打开 input 关闭的模块时用）                      |
//| 句柄类模块在 OnInit 未创建，这里补建；已创建的直接返回              |
//+------------------------------------------------------------------+
bool EnsureModule(const int id)
  {
   if(id < 0 || id >= MID_TOTAL)
      return(false);
   if(g_modReady[id])
      return(true);

   bool ok = true;
   switch(id)
     {
      case MID_MACD:
         ok = g_macd.Create(_Symbol, _Period, g_macdCfg);
         if(ok && InpMacdUseRSI && !g_rsiReady)
            g_rsiReady = g_rsi.Create(_Symbol, _Period, g_rsiCfg);
         break;
      case MID_OSC:    ok = g_osc.Create(_Symbol, _Period, g_oscCfg);       break;
      case MID_MA:     ok = g_ma.Create(_Symbol, _Period, g_maCfg);         break;
      case MID_CANDLE: ok = g_candle.Create(_Symbol, _Period, g_candleCfg); break;
      case MID_PAT:    ok = g_pat.Create(_Symbol, _Period, g_patCfg);       break;
      case MID_PL:     ok = g_pl.Create(g_plCfg);                           break;
      default:         ok = true; break;                 // 对象类由各自 Create 处理
     }

   g_modReady[id] = ok;
   if(!ok)
      PrintFormat("Panel: create module %d failed, err=%d", id, GetLastError());
   return(ok);
  }
//+------------------------------------------------------------------+
//| 延迟恢复面板状态                                                  |
//| 模板加载时，图表对象可能晚于 OnInit 才恢复；前几轮循环里继续尝试。    |
//| 只在前 3 秒内重试，避免长时间覆盖用户的实时操作。                    |
//+------------------------------------------------------------------+
void TryLoadPanelStateLate(void)
  {
   if(g_stateLoaded)
      return;

   if(ObjectFind(0, PANEL_STATE_OBJ) < 0)
     {
      if(++g_stateTries <= 3)
         return;                       // 再等下一轮
      //--- 一直没等到状态对象：新图表/首次挂载，按 input 建立
      g_stateLoaded = true;
      SavePanelState();
      return;
     }

   g_stateLoaded = true;
   if(!LoadPanelState())
     {
      SavePanelState();                // 旧格式/参数已变：用 input 覆盖
      return;
     }

   PrintFormat("Panel: state restored (late) -> %s", PanelStateString());
   ApplyTheme();                        // 恢复的配色位即时生效
   for(int i = 0; i < GRID_ITEM_COUNT; i++)
      g_grid.SetShow(i, g_gridOn[i]);
   SyncGridCfgFromPanel();
   g_panelDirty = true;
   ApplyPanelChange();
   RefreshPanelButtons();
   ChartRedraw(0);
  }
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| 切换某个网格组件（面板按钮 / 快捷键共用）                          |
//| 含 1/10 等分线与 4/8 分位的双向互斥                                |
//+------------------------------------------------------------------+
void ToggleGridItem(const int it)
  {
   if(it < 0 || it >= GRID_ITEM_COUNT)
      return;

   g_gridOn[it] = !g_gridOn[it];
   g_grid.SetShow(it, g_gridOn[it]);

   if(g_gridOn[it])
     {
      if(it == 5)                          // 开启十分位 -> 关闭 4/8 分位
        {
         if(g_gridOn[1])
           {
            g_gridOn[1] = false;
            g_grid.SetShow(1, false);
           }
         if(g_gridOn[3])
           {
            g_gridOn[3] = false;
            g_grid.SetShow(3, false);
           }
        }
      else if(it == 1 || it == 3)          // 开启 4/8 分位 -> 关闭十分位
        {
         if(g_gridOn[5])
           {
            g_gridOn[5] = false;
            g_grid.SetShow(5, false);
           }
        }
     }

   SyncGridCfgFromPanel();
   if(ModOn(MID_GRID))
      g_grid.Update(_Symbol, _Period);     // 绕过节流，立即 diff sync

   RefreshPanelButtons();
   SavePanelState();
   ChartRedraw(0);
   PrintFormat("Panel: grid item %d -> %s", it, g_gridOn[it] ? "ON" : "OFF");
  }
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| 应用面板切换：删/建对象 + 让缓冲类整段重画                          |
//| 由 OnChartEvent 直接调用（点击即生效，不必等 tick），                |
//| OnCalculate / OnTimer 调用作为兜底。                              |
//+------------------------------------------------------------------+
void ApplyPanelChange(void)
  {
   if(!g_panelDirty)
      return;

   //--- 句柄类模块：面板打开时按需补建（支持打开 input 关闭的模块）
   for(int m = 0; m < MID_TOTAL; m++)
     {
      if(!ModOn((ENUM_MOD_ID)m))
         continue;
      if(m == MID_GRID || m == MID_CD || m == MID_HS || m == MID_DL || m == MID_4H)
         continue;                                       // 对象类单独处理
      EnsureModule(m);
     }

   //--- 对象类：关闭 -> 删对象；打开 -> 重建（不清 input、不重载指标）
   if(!ModOn(MID_GRID))
      g_grid.Release();
   else
     {
      SyncGridCfgFromPanel();           // 把面板上的网格子项状态写进配置副本
      g_grid.Create(_Symbol, _Period, g_gcCfg);
     }

   if(!ModOn(MID_CD))
      g_cd.Release();
   else if(!g_cd.Created())
      g_cd.Create(g_ccCfg);

   if(!ModOn(MID_HS))
      g_hs.Release();
   else
      g_hs.Create(_Symbol, _Period, g_hsCfg);

   if(!ModOn(MID_4H))
      g_4h.Release();
   else
      g_4h.Create(_Symbol, _Period, g_4hCfg);

   if(!ModOn(MID_DL))
      g_dl.Release();
   else
      g_dl.Create(_Symbol, _Period, g_dlCfg);

   //--- 缓冲类：形态关掉后必须立刻抹掉已画颜色，否则会停在图表上
   if(!ModOn(MID_PAT))
     {
      int n = ArraySize(PatOpen);
      for(int i = 0; i < n; i++)
        {
         PatOpen[i]  = EMPTY_VALUE;
         PatHigh[i]  = EMPTY_VALUE;
         PatLow[i]   = EMPTY_VALUE;
         PatClose[i] = EMPTY_VALUE;
         PatColor[i] = 0;
        }
      ArrayInitialize(PatHits, 0);
      ArrayInitialize(PatRole, 0);
      g_patWinStart = -1;
     }

   //--- 均线/折线/着色：只置「重绘」标志，下一轮 OnCalculate 从 0 重画；
   //    不置 g_needFull（那会让 MACD/ATR/形态等全部重算，慢在数据层而不是绘图）
   g_repaintAll = true;
   g_panelDirty = false;
   ChartRedraw(0);
  }
//+------------------------------------------------------------------+
//| 应用配色主题：网格线 + 倒计时 + 面板自身                           |
//+------------------------------------------------------------------+
void ApplyTheme(void)
  {
   //--- 倒计时：重建标签即可换色（Create 内部会按新 TextColor 重套）
   g_ccCfg.TextColor = ThemeCountdownColor(g_darkTheme);
   if(ModOn(MID_CD))
      g_cd.Create(g_ccCfg);

   //--- 网格线：只改配色，保留面板当前的各线 Show 开关；重建后立刻重套样式
   ApplyThemeToGridCfg(g_darkTheme);
   if(ModOn(MID_GRID))
     {
      g_grid.Create(_Symbol, _Period, g_gcCfg);
      g_grid.Update(_Symbol, _Period);
     }

   //--- 面板自身 + 按钮文字（不改图表背景，只改面板/网格/倒计时等内部模块配色）
   g_panel.ApplyTheme(g_darkTheme);
   g_panel.SetButtonText(PANEL_THEME_ID, g_darkTheme ? "深色" : "浅色");
   RefreshPanelButtons();
   SavePanelState();
   ChartRedraw(0);
  }
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
  {
   //--- 预热bar数（与 OnInit 共用同一口径）
   int minBars = WarmupBars();

   //--- ★ 外观层：倒计时 / 网格线，必须在最前面无条件执行
   //    历史故障复盘：这两个 Update 原先排在函数末尾，而函数上半部分散布着
   //    "数据未就绪就 return(0)" 的守卫；只要守卫被触发，本 tick 的倒计时与
   //    网格线就整轮不刷新，表现为"倒计时定格不动 / 只画了一次"。
   //    外观层不依赖任何指标数据，因此提到最前，且永不被后续逻辑短路。
   //    返回值 = 对象是否真的发生变化，只有变化时才重绘（省掉每 tick 的 ChartRedraw）
   bool uiChanged = false;

   //--- 面板状态延迟恢复 + 切换应用（点击时已应用，这里兜底）
   TryLoadPanelStateLate();
   ApplyPanelChange();

   //--- 面板首帧：定时器未回调时也要显示
   if(!g_panel.Shown())
      g_panel.Show();

   //--- 外观层按运行时开关调用；关闭时不再刷新（对象已在上面的 dirty 分支删除）
   if(ModOn(MID_CD))
      uiChanged = g_cd.Update(_Symbol, _Period) || uiChanged;      // 模块3：倒计时 + 实时价格
   if(ModOn(MID_GRID))
      uiChanged = g_grid.Update(_Symbol, _Period) || uiChanged;    // 模块1：网格线（内部节流）
   if(ModOn(MID_HS))
      uiChanged = g_hs.Update(_Symbol, _Period) || uiChanged;      // 模块9：H1 水平线（按新bar节流）
   if(ModOn(MID_4H))
      uiChanged = g_4h.Update(_Symbol, _Period) || uiChanged;      // 模块12：4H 水平线（按新bar节流）
   if(ModOn(MID_DL))
      uiChanged = g_dl.Update(_Symbol, _Period) || uiChanged;      // 模块11：日/周 OHLC 线

   //--- ★ 数据层：各模块「启用 + 就绪」互相独立，任一缺席只影响依赖它的信号模式
   bool enough = (rates_total >= minBars);

   //--- 数据完整性：上一轮若未就绪，本轮传 0 让各模块整体重取（历史不得被永久跳过）
   int prevForModules = g_needFull ? 0 : prev_calculated;

   bool cdlOk  = g_candle.Prepare(rates_total, prevForModules);              // 模块6：ATR（可选）
   bool macdOk = ModOn(MID_MACD) && enough && g_macd.Calculate(rates_total, prevForModules); // 模块4
   bool oscOk  = ModOn(MID_OSC)  && enough && g_osc.Prepare(rates_total, prevForModules);    // 模块5
   bool rsiOk  = true;
   if(ModOn(MID_MACD) && InpMacdUseRSI)                      // 模块4b：RSI
      rsiOk = g_rsi.Prepare(rates_total, prevForModules);

   bool maOk = true;
   if(ModOn(MID_MA))                                           // 模块7：双均线
      maOk = g_ma.Prepare(rates_total, prevForModules);

   //--- 当前信号模式真正依赖哪些模块（依赖项未就绪 => 本轮不出信号，等下一轮补算）
   bool macdReq = ModOn(MID_MACD) && (InpMode == MODE_MACD || InpMode == MODE_FILTER || InpMode == MODE_MOMENTUM);
   bool oscReq  = ModOn(MID_OSC)  && (InpMode == MODE_FILTER || InpMode == MODE_ANY);
   bool rsiReq  = ModOn(MID_MACD) && InpMacdUseRSI && InpMode == MODE_MOMENTUM;

   bool depsOk = (!macdReq || macdOk) && (!oscReq || oscOk) && (!rsiReq || rsiOk);
   bool dataOk = depsOk && cdlOk && maOk;

   //--- 计算起点：需要全量重算时从 0 开始（g_needFull 保证历史不被漏算）
   //    g_repaintAll 只让「绘图层」从 0 重画，不让各模块重新 Calculate/Prepare
   //    （面板开关若走 g_needFull，一次点击要重算全历史，表现为好几秒才生效）
   bool full  = (g_needFull || g_repaintAll || prev_calculated <= 0 || prev_calculated > rates_total);
   int  start = full ? 0 : prev_calculated - 1;

   //--- 缓冲区清空：纯数组写入，代价极低，必须先于任何分类逻辑
   for(int i = start; i < rates_total; i++)
     {
      CandleOpen[i]  = EMPTY_VALUE;
      CandleHigh[i]  = EMPTY_VALUE;
      CandleLow[i]   = EMPTY_VALUE;
      CandleClose[i] = EMPTY_VALUE;
      CandleColor[i] = 0;
      PatOpen[i]  = EMPTY_VALUE;
      PatHigh[i]  = EMPTY_VALUE;
      PatLow[i]   = EMPTY_VALUE;
      PatClose[i] = EMPTY_VALUE;
      PatColor[i] = 0;
      BufBuy[i]   = EMPTY_VALUE;
      BufSell[i]  = EMPTY_VALUE;
      MaFastBuf[i] = EMPTY_VALUE;   // 均线：每根bar重写，未就绪保持空
      MaSlowBuf[i] = EMPTY_VALUE;
     }

   //--- 模块2 / 2b：两个折线模块互斥；新折线仅 M30 及以上周期绘制
   if(ModOn(MID_PL))
      g_pl.Fill(start, rates_total, open, high, low, PLHigh, PLLow, PLOpen);
   else
     {
      bool pl2Draw = ModOn(MID_PL2) && g_pl2.Eligible(_Period);
      if(pl2Draw)
        {
         double point    = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
         double gridSize = g_grid.IntervalPoints() * point;   // 网格间隔（价格单位）
         g_pl2.Fill(start, rates_total, high, low, PLHigh, PLLow, PLOpen, gridSize, point);
        }
      else
         for(int i = start; i < rates_total; i++)   // 关闭或周期不符：清增量区
           {
            PLHigh[i] = EMPTY_VALUE;
            PLLow[i]  = EMPTY_VALUE;
            PLOpen[i] = EMPTY_VALUE;
           }
     }

   //--- 5-1 K线着色（模块6）：必须在 dataOk 守卫之前完成。
   //    它只依赖价格序列 + 网格阈值；若排在守卫之后，只要 MACD/MA/Stoch 任一
   //    数据未就绪就整轮跳过，已清空的增量区会留下缺口 -> 灰色K线"有概率"消失。
   if(ModOn(MID_CANDLE) && g_candle.Enabled() && cdlOk)
      for(int i = start; i < rates_total; i++)
        {
         //--- 分类（内部顺带处理预警，故须在「是否绘制」判定之前调用）
         int cidx = g_candle.ColorIndex(_Symbol, _Period, i, rates_total, prev_calculated,
                                        open, high, low, close);

         //--- HideNormal=false 时所有K线都写（未命中规则为灰）；true 时普通线透出
         if(g_candle.ShouldDraw(cidx))
           {
            CandleOpen[i]  = open[i];
            CandleHigh[i]  = high[i];
            CandleLow[i]   = low[i];
            CandleClose[i] = close[i];
            CandleColor[i] = cidx;
           }
        }

   //--- 数据不全：保留 g_needFull，本轮不写分类/信号，下轮从 0 全量补算
   if(!dataOk)
     {
      g_needFull = true;
      if(uiChanged)
         ChartRedraw(0);
      return(rates_total);
     }

   //--- 模块7：双均线绘制（plot 7/8；关闭时 plot 已为 DRAW_NONE）
   //    数据由 Prepare() 批量预取，这里只做查表搬运，无 API 调用
   if(ModOn(MID_MA))
     {
      //--- 首次 / 数组重建 / 历史被补齐时，从最早有效bar整段补画；
      //    否则只补增量区间（避免每tick重写全历史）
      int from = start;
      if(g_ma.TakeFullFill())
        {
         int vf = g_ma.ValidFrom();
         from = (vf > 0) ? vf : 0;
        }
      for(int i = from; i < rates_total; i++)
        {
         double vFast = g_ma.FastAt(i);
         double vSlow = g_ma.SlowAt(i);
         if(vFast > 0.0)
            MaFastBuf[i] = vFast;
         if(vSlow > 0.0)
            MaSlowBuf[i] = vSlow;
        }
     }

   //--- 5-2 形态识别（模块8）：两阶段，仅处理最近 InpPatMaxBars 根窗口
   //    ① 统计「每根bar被多少个形态覆盖」——重叠部分（涨的末端同时是跌的开端等）
   //    ② 统一着色：覆盖1次 -> 主体段按方向(阳绿/阴红) / 回调与小实体灰色
   //                  覆盖>=2   -> 黄色（重叠，含义不确定）
   if(!ModOn(MID_PAT) || !g_pat.Enabled())
     {
      //--- 关闭：清掉本轮增量区的颜色（全量由 ApplyPanelChange / 开头的全量轮负责）
      for(int i = start; i < rates_total; i++)
        {
         PatOpen[i]  = EMPTY_VALUE;
         PatHigh[i]  = EMPTY_VALUE;
         PatLow[i]   = EMPTY_VALUE;
         PatClose[i] = EMPTY_VALUE;
         PatColor[i] = 0;
        }
     }
   else
     {
      //--- 形态层窗口：只处理最近 InpPatMaxBars 根（内存与绘制量受控）
      //    winStart = 窗口首根；计数数组按【窗口大小】分配，用相对下标 k-winStart 访问
      int patWindow = (InpPatMaxBars > 0) ? InpPatMaxBars : rates_total;
      if(patWindow > rates_total)
         patWindow = rates_total;
      if(patWindow < 1)
         patWindow = 1;
      int winStart = rates_total - patWindow;

      //--- 窗口前移：把滑出窗口的旧bar涂回空，否则会残留历史颜色
      if(g_patWinStart >= 0 && winStart > g_patWinStart)
        {
         int to = (winStart < rates_total) ? winStart : rates_total;
         for(int i = g_patWinStart; i < to; i++)
           {
            PatOpen[i]  = EMPTY_VALUE;
            PatHigh[i]  = EMPTY_VALUE;
            PatLow[i]   = EMPTY_VALUE;
            PatClose[i] = EMPTY_VALUE;
            PatColor[i] = 0;
           }
        }

      //--- 计数数组尺寸：窗口扩张保留旧计数（只清尾部），收缩则整体重建
      if(ArraySize(PatHits) < patWindow)
        {
         int oldN = ArraySize(PatHits);
         ArrayResize(PatHits, patWindow);
         ArrayResize(PatRole, patWindow);
         for(int i = oldN; i < patWindow; i++)
           {
            PatHits[i] = 0;
            PatRole[i] = 0;
           }
        }
      else if(ArraySize(PatHits) != patWindow)
        {
         ArrayResize(PatHits, patWindow);
         ArrayResize(PatRole, patWindow);
         ArrayInitialize(PatHits, 0);
         ArrayInitialize(PatRole, 0);
        }
      else if(g_patWinStart >= 0 && winStart != g_patWinStart)
        {
         //--- 窗口平移：整体左移 d 格，尾部补零（d 通常为 1）
         int d = winStart - g_patWinStart;
         if(d > 0 && d < patWindow)
           {
            for(int i = 0; i < patWindow - d; i++)
              {
               PatHits[i] = PatHits[i + d];
               PatRole[i] = PatRole[i + d];
              }
            for(int i = patWindow - d; i < patWindow; i++)
              {
               PatHits[i] = 0;
               PatRole[i] = 0;
              }
           }
         else
           {
            ArrayInitialize(PatHits, 0);
            ArrayInitialize(PatRole, 0);
           }
        }
      g_patWinStart = winStart;

      //--- 计数复位：全量重算则整表清零；否则只清本轮会重新判定的 [start, end)
      if(full || start <= winStart)
         {
         ArrayInitialize(PatHits, 0);
         ArrayInitialize(PatRole, 0);
         }
      else
         {
         for(int i = start; i < rates_total; i++)
           {
            PatHits[i - winStart] = 0;
            PatRole[i - winStart] = 0;
           }
         }

      int paintFrom = rates_total;         // 本轮需要重画的最小下标

      for(int i = MathMax(start, winStart); i < rates_total; i++)
        {
         if(InpPatOnlyClosed && i == rates_total - 1)   // 未收盘bar不确认，防重绘
            continue;

         int segStart = i, midFrom = i, midTo = i - 1;
         if(g_pat.MatchEndingAt(i, open, close, segStart, midFrom, midTo) == 0)
            continue;

         //--- 段可能跨出窗口（历史部分），裁剪到窗口内
         int kFrom = (segStart > winStart) ? segStart : winStart;
         if(kFrom < paintFrom)
            paintFrom = kFrom;

         //--- 计数：每根bar被几个形态覆盖；首次覆盖时记录其在形态中的角色
         for(int k = kFrom; k <= i; k++)
           {
            int idx = k - winStart;
            PatHits[idx]++;
            if(PatHits[idx] == 1)
               PatRole[idx] = (g_pat.IsIgnoredBar(k, open, close) || (k >= midFrom && k <= midTo)) ? 2 : 1;
           }
        }

      //--- 着色（paintFrom 可能早于增量起点，用于把旧颜色升级成黄色重叠）
      if(paintFrom < winStart)
         paintFrom = winStart;
      for(int k = paintFrom; k < rates_total; k++)
        {
         int idx  = k - winStart;
         int hits = PatHits[idx];
         if(hits <= 0)
            continue;

         int cidx;
         if(hits >= 2)
            cidx = 3;                                   // 重叠 -> 黄
         else if(PatRole[idx] == 2)
            cidx = 2;                                   // 回调段 / 小实体 -> 灰
         else
            cidx = g_pat.ColorIndexOf(k, open, close);  // 主体段 -> 阳绿 / 阴红

         if(PatClose[k] == close[k] && PatColor[k] == cidx)
            continue;                                   // 已是该色，不重复落笔

         PatOpen[k]  = open[k];
         PatHigh[k]  = high[k];
         PatLow[k]   = low[k];
         PatClose[k] = close[k];
         PatColor[k] = cidx;
        }
     }

   //--- 5-3 信号层：依赖模块已由 dataOk 保证就绪，循环内按「当前模式」取数
   //--- 历史不足的bar不出信号（K线着色/形态不受此限制）
   for(int i = MathMax(start, minBars); i < rates_total; i++)
     {
      //--- 防重绘：最右一根未收盘bar不出信号
      if(InpOnlyClosed && i == rates_total - 1)
         continue;

      //--- 取数前先判各模块可用性：关闭/未就绪的模块取 0，绝不去读空的内部数组
      int trend = 0, cross = 0, trig = 0;
      if(macdOk)   // 模块4：MACD方向(柱>0 / <0) + 金叉(+1)/死叉(-1)
        {
         trend = g_macd.TrendState(i);
         cross = g_macd.CrossSignal(i);
        }
      if(oscOk)    // 模块5：震荡触发（内部查已预取的K线表，不再逐bar CopyBuffer）
         trig = g_osc.Signal(i);

      //--- 信号合成：改你的交易规则 = 改这里
      bool buy = false, sell = false;
      switch(InpMode)
        {
         case MODE_FILTER:
            // 依赖 模块5(触发) + 模块4(方向)：任一关闭则 trig/trend 恒为0，自然无信号
            buy  = (trig > 0 && trend > 0);   // 多头趋势中超卖触发 -> 买
            sell = (trig < 0 && trend < 0);   // 空头趋势中超买触发 -> 卖
            break;
         case MODE_ANY:
            // 仅依赖 模块5(触发)：模块5关闭则无信号
            buy  = (trig > 0);
            sell = (trig < 0);
            break;
         case MODE_MACD:
            // 仅依赖 模块4：模块4关闭则 cross 恒为0，无信号
            //--- 主信号：2linemacd 两条线的交叉点（DIF 上穿 DEA 买 / 下穿 DEA 卖）
            buy  = (cross > 0);
            sell = (cross < 0);
            break;
         case MODE_MOMENTUM:
           {
            if(!macdOk)   // 依赖 模块4(柱动量)：关闭或未就绪则不出信号
               break;
            // 动量耗尽：加速段 -> 减速段 -> 反向穿越，只在柱的峰/谷处认信号
            int mom = g_macd.MomentumCross(i, InpMacdRunLen, InpMacdDecelMin, InpMacdLookback);
            if(mom > 0)
               buy  = (!InpMacdUseRSI || (rsiOk && g_rsi.State(i) > 0));   // RSI站队多头才买
            else if(mom < 0)
               sell = (!InpMacdUseRSI || (rsiOk && g_rsi.State(i) < 0));   // RSI站队空头才卖
           }
           break;
        }

      //--- 模块7：双均线方向过滤（默认开启）
      //    只有已出现候选信号时才去取均线值，避免全历史逐bar取数（性能）
      if(ModOn(MID_MA) && (buy || sell))
        {
         int maState = g_ma.TrendState(i);
         if(buy  && maState < 0)   // 双均线空头：丢弃做多候选
            buy = false;
         if(sell && maState > 0)   // 双均线多头：丢弃做空候选
            sell = false;
        }

      if(buy)  BufBuy[i]  = low[i];
      if(sell) BufSell[i] = high[i];
     }

   //--- 全量+所有依赖均就绪：清除「需要全量重算 / 重绘」标记
   g_needFull   = false;
   g_repaintAll = false;

   //--- 外观对象（倒计时文本/位置、网格线样式）改动后需一次重绘才会立即显现
   //    注：外观层已在函数开头刷新过，这里只负责"把结果画出来"
   if(uiChanged)
      ChartRedraw(0);

   return(rates_total);
  }
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| 图表事件：处理面板按钮点击                                        |
//| 注：MQL5 指标的 input 不可运行时修改，这里只翻转 g_runOn[]，       |
//|     不改参数、不重载指标；重启/切周期后回到 input 的默认值。        |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
  {
   //--- 快捷键：Ctrl+1 切换 1/10 等分线，Ctrl+2 切换 4 分位
   //    注：仅当图表窗口有焦点时有效；终端占用的组合键收不到
   if(id == CHARTEVENT_KEYDOWN)
     {
      if(TerminalInfoInteger(TERMINAL_KEYSTATE_CONTROL) < 0)
        {
         if(lparam == '1')
           {
            ToggleGridItem(5);
            return;
           }
         if(lparam == '2')
           {
            ToggleGridItem(1);
            return;
           }
        }
      return;
     }

   if(id == CHARTEVENT_CHART_CHANGE)
     {
      //--- 缩放/改窗口/切品种：先按新尺寸布局；若还没显示过，直接显示
      if(!g_panel.Shown())
         g_panel.Show();
      else
         g_panel.Layout();
      return;
     }

   //--- 按钮点击：对象事件 + 坐标兜底（按钮压在订单线上时对象事件会被吞）
   if(id != CHARTEVENT_OBJECT_CLICK && id != CHARTEVENT_CLICK)
      return;

   //--- 两类事件可能同时到达（对象点击也会发 CHARTEVENT_CLICK）：共享 250ms 去抖，
   //    否则同一次点击会 toggle 两次、看起来「没反应」
   static uint s_last = 0;
   uint now = GetTickCount();
   if(now - s_last < 250)
      return;

   int mid = (id == CHARTEVENT_OBJECT_CLICK)
             ? g_panel.HitTest(sparam)
             : g_panel.HitTestXY((int)lparam, (int)dparam);
   if(mid < 0)
      return;                       // 点在图表空白处：不计时，下次点击照常响应

   s_last = now;

   //--- 配色按钮：与模块/网格子项无关，直接切主题并即时重涂
   if(mid == PANEL_THEME_ID)
     {
      g_darkTheme = !g_darkTheme;
      g_stateLoaded = true;
      ApplyTheme();
      PrintFormat("Panel: theme -> %s", g_darkTheme ? "DARK" : "LIGHT");
      return;
     }

   //--- 一键全开/全关：当前全开则全关，否则全开
   if(mid == PANEL_ALL_ID)
     {
      bool target = !AllModulesOn();
      for(int i = 0; i < MID_TOTAL; i++)
         g_runOn[i] = target;
      if(target && g_runOn[MID_PL] && g_runOn[MID_PL2])
         g_runOn[MID_PL] = false;     // 两个折线互斥：全开时保留新折线

      g_panelDirty  = true;
      g_stateLoaded = true;
      RefreshPanelButtons();
      SavePanelState();
      ChartRedraw(0);
      PrintFormat("Panel: ALL -> %s", target ? "ON" : "OFF");
      ApplyPanelChange();
      return;
     }

   //--- 网格子项按钮：只切换该组件，不动模块总开关
   if(mid >= GRID_ITEM_BASE)
     {
      ToggleGridItem(mid - GRID_ITEM_BASE);
      return;
     }

   if(mid >= MID_TOTAL)
      return;

   //--- 两个折线模块互斥：打开一个时自动关闭另一个
   if(mid == MID_PL || mid == MID_PL2)
     {
      bool turnOn = !g_runOn[mid];
      g_runOn[mid] = turnOn;
      if(turnOn)
         g_runOn[(mid == MID_PL) ? MID_PL2 : MID_PL] = false;
      g_panelDirty  = true;
      g_stateLoaded = true;
      RefreshPanelButtons();
      SavePanelState();
      ChartRedraw(0);
      PrintFormat("Panel: %s -> %s (PL/PL2 exclusive)",
                  (mid == MID_PL) ? "PL" : "PL2", turnOn ? "ON" : "OFF");
      ApplyPanelChange();
      return;
     }

   g_runOn[mid]  = !g_runOn[mid];
   g_panelDirty  = true;
   g_stateLoaded = true;               // 用户已手动操作，停止延迟恢复

   //--- 先更新按钮外观并重绘（用户立刻看到反馈），再执行对象重建/整体重画
   RefreshPanelButtons();
   SavePanelState();                 // 立即写回对象：模板/图表保存时带上新状态
   ChartRedraw(0);
   PrintFormat("Panel: module=%d -> %s", mid, g_runOn[mid] ? "ON" : "OFF");

   ApplyPanelChange();               // 对象类即时生效（周末无 tick 也不等）
  }
//+------------------------------------------------------------------+
//| Timer 事件：每秒刷新外观层（倒计时/网格线）                         |
//| 注：这是"兜底加速器"而非唯一刷新路径——OnCalculate 每 tick 同样会刷新。 |
//|     两者都保留，任何一条通路失效时外观仍能跟上行情。                 |
//+------------------------------------------------------------------+
void OnTimer()
  {
   TryLoadPanelStateLate();            // 模板对象晚于 OnInit 恢复时的兜底
   ApplyPanelChange();                 // 兜底：事件未到达时也能补齐
   if(!g_panel.Shown())
      g_panel.Show();                  // 首帧：等图表尺寸稳定再显示，避免位置跳动
   else
      g_panel.CheckResize();           // 图表尺寸变化后重排

   bool changed = false;
   if(ModOn(MID_CD))
      changed = g_cd.Update(_Symbol, _Period) || changed;     // 模块3：每秒刷新
   if(ModOn(MID_GRID))
      changed = g_grid.Update(_Symbol, _Period) || changed;   // 模块1：内部节流到更新间隔
   if(ModOn(MID_HS))
      changed = g_hs.Update(_Symbol, _Period) || changed;     // 模块9：内部按新bar节流
   if(ModOn(MID_4H))
      changed = g_4h.Update(_Symbol, _Period) || changed;     // 模块12：4H 内部按新bar节流
   if(ModOn(MID_DL))
      changed = g_dl.Update(_Symbol, _Period) || changed;     // 模块11：日/周 OHLC 线
   if(changed)
      ChartRedraw(0);
  }
//+------------------------------------------------------------------+
