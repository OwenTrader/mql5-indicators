//+------------------------------------------------------------------+
//|                                            MySystemTrader.mq5    |
//|  独立交易 EA：快捷键挂单 / 撤单 / 平仓                            |
//|                                                                  |
//|  快捷键（需先点击图表使其获得焦点）                                 |
//|   · Ctrl+Alt+Q : 挂 BUY LIMIT  （Ask - 距离）                     |
//|   · Ctrl+Alt+W : 挂 SELL LIMIT （Bid + 距离）                     |
//|   · Ctrl+Alt+E : 撤销本图表品种的全部挂单                          |
//|   · Ctrl+Alt+R : 平掉本图表品种的全部持仓                          |
//|                                                                  |
//|  说明：                                                           |
//|   · 指标（MySystem）无交易权限，本 EA 独立负责下单，二者互不依赖     |
//|   · 距离/止损/止盈单位均为 point（最小报价单位），不是 pip           |
//|   · 止损/止盈从【挂单价】计算，成交后自动继承                        |
//|   · 手数非法（超上限/不符合步长）直接拒绝，不自动改单                |
//|   · 自动交易按钮必须开启；EA 属性需允许交易                         |
//+------------------------------------------------------------------+
#property copyright "MyTradingSystem"
#property version   "1.01"
#property description "快捷键交易：Ctrl+Alt+Q/W 挂多空, E 撤挂单, R 平持仓"

#include <Trade\Trade.mqh>

//=== 参数 ==========================================================
input group "══════ 下单参数 ══════"
input double InpLots           = 2.0;          // 手数(固定)
input int    InpPendingPoints  = 50;           // 挂单距现价(points)
input int    InpStopPoints     = 150;          // 止损(points，从挂单价算)
input int    InpTakePoints     = 300;          // 止盈(points，从挂单价算)
input int    InpMagic          = 20261128;     // 魔术号
input bool   InpSLTPAllSymbols = false;        // true=所有品种都设SL/TP(默认只 EURUSD/GBPUSD/AUDUSD)
input bool   InpDayExpiry      = true;         // 挂单当日有效(失败自动回退 GTC)

input group "══════ 图表说明 ══════"
input bool   InpShowHelp    = true;              // 在图表上显示快捷键说明
input int    InpHelpX       = 10;                // 距左边缘(像素)
input int    InpHelpY       = 10;                // 距底边(像素)
input int    InpHelpFont    = 9;                 // 字号
input color  InpHelpColor   = clrSilver;         // 文字颜色
input string InpHelpFontName= "Microsoft YaHei"; // 字体

input group "══════ 交互 ══════"
input int    InpDebounceMs     = 2000;         // 防抖(毫秒)：同键连按只触发一次
input bool   InpLogKeys        = true;         // 打印每次按键(排查键位被占用)
input string InpComment        = "MySys";      // 订单注释

//=== 全局 ==========================================================
CTrade  g_trade;
string  g_helpPrefix = "MSTH_";   // 快捷键说明对象前缀
ulong   g_lastQ = 0;   // 各动作的上次执行时刻
ulong   g_lastW = 0;
ulong   g_lastE = 0;
ulong   g_lastR = 0;

//+------------------------------------------------------------------+
//| 删除快捷键说明对象                                                |
//+------------------------------------------------------------------+
void DeleteHelp(void)
  {
   if(StringLen(g_helpPrefix) > 1)
      ObjectsDeleteAll(0, g_helpPrefix);
  }

//+------------------------------------------------------------------+
//| 在图表左下角绘制快捷键说明（多行 OBJ_LABEL）                       |
//| 左下角锚定：YDISTANCE 越大越靠上，故行号需倒序计算                  |
//+------------------------------------------------------------------+
void CreateHelp(void)
  {
   if(!InpShowHelp)
     {
      DeleteHelp();
      return;
     }

   g_helpPrefix = "MSTH_" + IntegerToString((int)ChartID()) + "_";
   DeleteHelp();

   //--- 清理其他图表/旧实例遗留的同族对象（模板带入）
   for(int i = ObjectsTotal(0, 0, -1) - 1; i >= 0; i--)
     {
      string nm = ObjectName(0, i, 0, -1);
      if(StringFind(nm, "MSTH_") != 0)
         continue;
      if(StringFind(nm, g_helpPrefix) == 0)
         continue;
      ObjectDelete(0, nm);
     }

   string lines[6];
   lines[0] = "快捷交易  (Ctrl+Alt)";
   lines[1] = "Q   挂多单  BUY LIMIT";
   lines[2] = "W   挂空单  SELL LIMIT";
   lines[3] = "E   撤销全部挂单";
   lines[4] = "R   平全部持仓";
   lines[5] = StringFormat("手数 %.2f   距离 %d   止损 %d   止盈 %d",
                           InpLots, InpPendingPoints, InpStopPoints, InpTakePoints);

   int n = ArraySize(lines);
   int h = InpHelpFont + 6;

   for(int i = 0; i < n; i++)
     {
      string nm = g_helpPrefix + "L" + IntegerToString(i);
      if(!ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0))
        {
         PrintFormat("[ERR] 创建说明文本失败 id=%d err=%d", i, GetLastError());
         continue;
        }
      ObjectSetInteger(0, nm, OBJPROP_CORNER,     CORNER_LEFT_LOWER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE,  InpHelpX);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE,  InpHelpY + (n - 1 - i) * h);
      ObjectSetString (0, nm, OBJPROP_TEXT,       lines[i]);
      ObjectSetString (0, nm, OBJPROP_FONT,       InpHelpFontName);
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE,   InpHelpFont);
      ObjectSetInteger(0, nm, OBJPROP_COLOR,      InpHelpColor);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN,     true);
      ObjectSetInteger(0, nm, OBJPROP_BACK,       false);
     }
  }

//+------------------------------------------------------------------+
//| 是否对当前品种设置 SL/TP（默认只有三个直盘）                        |
//+------------------------------------------------------------------+
bool IsSLTPSymbol(void)
  {
   if(InpSLTPAllSymbols)
      return(true);
   string s = _Symbol;
   StringToUpper(s);
   return(StringFind(s, "EURUSD") == 0 ||
          StringFind(s, "GBPUSD") == 0 ||
          StringFind(s, "AUDUSD") == 0);
  }

//+------------------------------------------------------------------+
//| 经纪商要求的最小止损距离（price 单位）                             |
//+------------------------------------------------------------------+
double MinStopDistance(void)
  {
   long lvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   if(lvl < 0)
      lvl = 0;
   return((double)lvl * _Point);
  }

//+------------------------------------------------------------------+
//| 防抖：同一动作在窗口内只执行一次                                   |
//+------------------------------------------------------------------+
bool Debounced(ulong &last,const string tag)
  {
   ulong now = GetTickCount();
   if(last != 0 && (now - last) < (ulong)InpDebounceMs)
     {
      PrintFormat("[SKIP] %s debounce %I64u ms < %d", tag, now - last, InpDebounceMs);
      return(true);
     }
   last = now;
   return(false);
  }

//+------------------------------------------------------------------+
//| 挂单：BUY LIMIT / SELL LIMIT                                      |
//+------------------------------------------------------------------+
void PlacePending(const bool is_buy)
  {
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
     {
      Print("[ERR] AutoTrading 被禁用（终端按钮或 EA 属性）");
      return;
     }

   long   dtrading = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(dtrading == SYMBOL_TRADE_MODE_DISABLED)
     {
      Print("[ERR] 该品种禁止交易: ", _Symbol);
      return;
     }

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0)
     {
      Print("[ERR] 报价无效 ask/bid = ", ask, "/", bid);
      return;
     }

   int    dg   = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double minD = MinStopDistance();

   //--- 距离不足时放大到经纪商允许的下限（否则 OrderSend 返回 130）
   double pendD = (double)InpPendingPoints * _Point;
   double stopD = (double)InpStopPoints    * _Point;
   double takeD = (double)InpTakePoints    * _Point;
   if(pendD < minD) { PrintFormat("[WARN] 挂单距离 %.1f 点 < 最小 %.1f，已放大", pendD/_Point, minD/_Point); pendD = minD; }
   if(stopD < minD) { PrintFormat("[WARN] 止损距离 %.1f 点 < 最小 %.1f，已放大", stopD/_Point, minD/_Point); stopD = minD; }
   if(takeD < minD) { PrintFormat("[WARN] 止盈距离 %.1f 点 < 最小 %.1f，已放大", takeD/_Point, minD/_Point); takeD = minD; }

   double price = is_buy ? NormalizeDouble(ask - pendD, dg)
                         : NormalizeDouble(bid + pendD, dg);

   //--- 必须严格低于 Ask（买）/ 高于 Bid（卖），否则是无效挂单
   double minGap = minD > 0.0 ? minD : _Point;
   if(is_buy && price > ask - minGap)
      price = NormalizeDouble(ask - minGap, dg);
   if(!is_buy && price < bid + minGap)
      price = NormalizeDouble(bid + minGap, dg);

   //--- SL/TP：从挂单价计算
   double sl = 0.0, tp = 0.0;
   if(IsSLTPSymbol())
     {
      sl = is_buy ? NormalizeDouble(price - stopD, dg) : NormalizeDouble(price + stopD, dg);
      tp = is_buy ? NormalizeDouble(price + takeD, dg) : NormalizeDouble(price - takeD, dg);
     }

   //--- 手数校验：非法直接拒绝，不擅自改小
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vstp = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(vstp <= 0.0)
      vstp = 0.01;
   if(InpLots < vmin || InpLots > vmax)
     {
      PrintFormat("[ERR] 手数 %.2f 超出范围 [%.2f, %.2f]", InpLots, vmin, vmax);
      return;
     }
   double steps = MathRound(InpLots / vstp);
   if(MathAbs(steps * vstp - InpLots) > 1e-8)
     {
      PrintFormat("[ERR] 手数 %.2f 不符合步长 %.2f", InpLots, vstp);
      return;
     }

   //--- 下单
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(20);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   ENUM_ORDER_TYPE_TIME ttype = InpDayExpiry ? ORDER_TIME_DAY : ORDER_TIME_GTC;

   bool ok = is_buy
             ? g_trade.BuyLimit (InpLots, price, _Symbol, sl, tp, ttype, 0, InpComment)
             : g_trade.SellLimit(InpLots, price, _Symbol, sl, tp, ttype, 0, InpComment);

   //--- 当日有效被拒时回退 GTC
   if(!ok && ttype == ORDER_TIME_DAY)
     {
      PrintFormat("[WARN] DAY 有效期失败 ret=%d (%s)，回退 GTC",
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      ttype = ORDER_TIME_GTC;
      ok = is_buy
           ? g_trade.BuyLimit (InpLots, price, _Symbol, sl, tp, ttype, 0, InpComment)
           : g_trade.SellLimit(InpLots, price, _Symbol, sl, tp, ttype, 0, InpComment);
     }

   if(ok)
      PrintFormat("[OK] %s %s lot=%.2f price=%.5f sl=%.5f tp=%.5f ticket=%I64u",
                  _Symbol, is_buy ? "BUY LIMIT" : "SELL LIMIT",
                  InpLots, price, sl, tp, g_trade.ResultOrder());
   else
      PrintFormat("[ERR] %s 下单失败 ret=%d (%s) price=%.5f sl=%.5f tp=%.5f",
                  is_buy ? "BUY LIMIT" : "SELL LIMIT",
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription(),
                  price, sl, tp);
  }

//+------------------------------------------------------------------+
//| 撤销本图表品种的全部挂单                                          |
//+------------------------------------------------------------------+
void DeleteAllPending(void)
  {
   int total = OrdersTotal();
   int done  = 0;
   int fail  = 0;

   for(int i = total - 1; i >= 0; i--)
     {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;

      ENUM_ORDER_TYPE ty = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(ty != ORDER_TYPE_BUY_LIMIT  && ty != ORDER_TYPE_SELL_LIMIT &&
         ty != ORDER_TYPE_BUY_STOP   && ty != ORDER_TYPE_SELL_STOP  &&
         ty != ORDER_TYPE_BUY_STOP_LIMIT && ty != ORDER_TYPE_SELL_STOP_LIMIT)
         continue;

      if(g_trade.OrderDelete(ticket))
         done++;
      else
        {
         fail++;
         PrintFormat("[ERR] 撤单失败 ticket=%I64u ret=%d (%s)",
                     ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
        }
     }

   PrintFormat("[OK] 撤单 %s: 成功 %d, 失败 %d", _Symbol, done, fail);
  }

//+------------------------------------------------------------------+
//| 平掉本图表品种的全部持仓                                          |
//+------------------------------------------------------------------+
void CloseAllPositions(void)
  {
   int total = PositionsTotal();
   int done  = 0;
   int fail  = 0;

   for(int i = total - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;

      if(g_trade.PositionClose(ticket))
         done++;
      else
        {
         fail++;
         PrintFormat("[ERR] 平仓失败 ticket=%I64u ret=%d (%s)",
                     ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
        }
     }

   PrintFormat("[OK] 平仓 %s: 成功 %d, 失败 %d", _Symbol, done, fail);
  }

//+------------------------------------------------------------------+
int OnInit(void)
  {
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(20);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   PrintFormat("MySystemTrader 启动: %s 手数=%.2f 距离=%d 止损=%d 止盈=%d 当日有效=%s",
               _Symbol, InpLots, InpPendingPoints, InpStopPoints, InpTakePoints,
               InpDayExpiry ? "Y" : "N");
   Print("快捷键: Ctrl+Alt+Q 挂多 / Ctrl+Alt+W 挂空 / Ctrl+Alt+E 撤单 / Ctrl+Alt+R 平仓");

   CreateHelp();

   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
      Print("[WARN] 当前不允许自动交易，快捷键下单会失败");

   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   DeleteHelp();
   PrintFormat("MySystemTrader 卸载, reason=%d", reason);
  }

//+------------------------------------------------------------------+
//| 空 tick：EA 需要它保持挂载；本 EA 全部由快捷键驱动                 |
//+------------------------------------------------------------------+
void OnTick(void)
  {
  }

//+------------------------------------------------------------------+
//| 快捷键                                                           |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
  {
   if(id != CHARTEVENT_KEYDOWN)
      return;

   long ctrl = TerminalInfoInteger(TERMINAL_KEYSTATE_CONTROL);
   long alt  = TerminalInfoInteger(TERMINAL_KEYSTATE_MENU);

   if(InpLogKeys)
      PrintFormat("KEY code=%d ctrl=%d alt=%d", (int)lparam, (int)ctrl, (int)alt);

   //--- 必须同时按住 Ctrl 与 Alt（负值 = 按下）
   if(ctrl >= 0 || alt >= 0)
      return;

   switch((int)lparam)
     {
      case 'Q':
         if(!Debounced(g_lastQ, "Q"))
            PlacePending(true);
         break;
      case 'W':
         if(!Debounced(g_lastW, "W"))
            PlacePending(false);
         break;
      case 'E':
         if(!Debounced(g_lastE, "E"))
            DeleteAllPending();
         break;
      case 'R':
         if(!Debounced(g_lastR, "R"))
            CloseAllPositions();
         break;
      default:
         break;
     }
  }
//+------------------------------------------------------------------+
