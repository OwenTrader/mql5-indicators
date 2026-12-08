//+------------------------------------------------------------------+
//|                                                   Countdown.mqh  |
//|  模块3：K线倒计时模块（OBJ_LABEL 显示剩余时间 + 可选实时价格）       |
//|  由 timer.mq5 提炼而来，接入主指标 MySystem 统一管理                |
//|                                                                  |
//|  设计约定（同 TrendMA / OscSignal）：                              |
//|  · 模块内不定义 input，参数由主指标通过 struct 传入                |
//|  · 模块自管图形对象的创建与删除，主指标只管 Create/Update/Release   |
//|  · 定时器 EventSetTimer/OnTimer 归主指标管理，模块只提供 Update()  |
//+------------------------------------------------------------------+
#ifndef __COUNTDOWN_MQH__
#define __COUNTDOWN_MQH__

//--- 模块配置体
struct CountdownSettings
  {
   bool     Enabled;      // 是否启用倒计时显示
   int      FontSize;     // 字体大小
   color    FontColor;    // 字体颜色（保留参数兼容）
   color    TextColor;    // 实际文本颜色（由主题切换控制）
   string   FontName;     // 字体名称（建议等宽字体）
   int      XOffset;      // 距图表右边缘的像素距离
   int      YOffset;      // 距图表下边缘的像素距离
   bool     ShowPrice;    // 是否显示实时价格
   string   Separator;    // 倒计时与价格的分隔符（保留参数兼容，布局已分行）
   string   NoteText;     // 第五行自定义备注（空串则不显示文字，但保留行位）
  };

//+------------------------------------------------------------------+
//| 倒计时模块类                                                      |
//+------------------------------------------------------------------+
class CCountdownModule
  {
private:
   CountdownSettings  m_cfg;
   string             m_label;
   string             m_priceLabel;
   string             m_dayOpenLabel;
   string             m_dayVolCloseLabel;
   string             m_noteLabel;
   bool               m_created;
   string             m_lastText;        // 上一轮文本（变更检测，避免无谓重绘）
   string             m_lastPriceText;
   string             m_lastDayOpenText;
   string             m_lastDayVolCloseText;
   string             m_lastNoteText;
   int                m_lastX;
   int                m_lastY;
   int                m_lastPriceX;
   int                m_lastPriceY;
   int                m_lastDayOpenX;
   int                m_lastDayOpenY;
   int                m_lastDayVolCloseX;
   int                m_lastDayVolCloseY;
   int                m_lastNoteX;
   int                m_lastNoteY;
   int                m_scanLeft;        // 启动期遗留标签兜底扫描次数
   //--- 时间对齐：以「品种最后报价时间」为基准，TimeTradeServer 只用于补tick间隙
   datetime           m_prevEst;         // 上次 TimeTradeServer() 估值
   datetime           m_prevTick;        // 上次品种最后报价时间
   int                m_elapsed;         // 自最后报价后平滑流逝秒数
   bool               m_timeLogged;      // 首轮打印时间基准（排查用）

public:
                     CCountdownModule(void) : m_label(""), m_priceLabel(""),
                                              m_dayOpenLabel(""), m_dayVolCloseLabel(""),
                                              m_noteLabel(""), m_created(false),
                                              m_lastText(""), m_lastPriceText(""),
                                              m_lastDayOpenText(""), m_lastDayVolCloseText(""),
                                              m_lastNoteText(""),
                                              m_lastX(-1), m_lastY(-1),
                                              m_lastPriceX(-1), m_lastPriceY(-1),
                                              m_lastDayOpenX(-1), m_lastDayOpenY(-1),
                                              m_lastDayVolCloseX(-1), m_lastDayVolCloseY(-1),
                                              m_lastNoteX(-1), m_lastNoteY(-1),
                                              m_scanLeft(8), m_prevEst(0), m_prevTick(0),
                                              m_elapsed(0), m_timeLogged(false) {}
                    ~CCountdownModule(void) { Release(); }

   //--- 是否为模块自己的标签（启动期清理不能误删价格/日变动/日波动率三行）
   bool               IsOwnLabel(const string name) const
     {
      return(name == m_label || name == m_priceLabel ||
             name == m_dayOpenLabel || name == m_dayVolCloseLabel || name == m_noteLabel);
     }

   //--- 统一创建标签：本模块全部文本固定橘色，不跟随 InpCdColor
   bool               CreateLabel(const string name)
     {
      ObjectDelete(0, name);
      if(!ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0))
        {
         Print(__FUNCTION__, ": 创建倒计时标签失败, name=", name, ", err=", GetLastError());
         return(false);
        }
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_RIGHT_LOWER);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_RIGHT_LOWER);
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, m_cfg.FontSize);
      ObjectSetString(0, name, OBJPROP_FONT, m_cfg.FontName);
      ObjectSetInteger(0, name, OBJPROP_COLOR, m_cfg.TextColor);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      return(true);
     }

   //--- 初始化：创建标签对象（未启用则直接返回 true）
   bool               Create(const CountdownSettings &cfg)
     {
      m_cfg = cfg;
      m_scanLeft = 8;
      m_prevEst  = 0;
      m_prevTick = 0;
      m_elapsed  = 0;
      m_timeLogged = false;

      //--- 对象名带图表ID：同图表多实例互不干扰
      m_label = "MySystem_Countdown_" + IntegerToString((int)ChartID());
      m_priceLabel = m_label + "_Price";
      m_dayOpenLabel = m_label + "_DayOpen";
      m_dayVolCloseLabel = m_label + "_DayVolClose";
      m_noteLabel = m_label + "_Note";

      //--- 清理遗留标签：模板会把指标创建的对象一起保存，套用到其他图表后
      //    旧标签带源图表 ChartID，名字不同 -> 不会被本实例识别，永久残留
      int stale = 0;
      for(int i = ObjectsTotal(0, 0, -1) - 1; i >= 0; i--)
        {
         string name = ObjectName(0, i, 0, -1);
         if(IsOwnLabel(name))
            continue;
         if(StringFind(name, "MySystem_Countdown") == 0)
           {
            ObjectDelete(0, name);
            stale++;
           }
        }
      if(stale > 0)
         PrintFormat("Countdown: cleaned %d stale label(s)", stale);

      if(!m_cfg.Enabled)
        {
         //--- 关闭状态同样不留标签（模板/上一实例可能已存在）
         ObjectDelete(0, m_label);
         ObjectDelete(0, m_priceLabel);
         ObjectDelete(0, m_dayOpenLabel);
         ObjectDelete(0, m_dayVolCloseLabel);
         ObjectDelete(0, m_noteLabel);
         m_created = false;
         return(true);
        }

      //--- 同名对象可能来自模板/上一实例：先删再建，否则 ObjectCreate 直接失败
      if(!CreateLabel(m_label) || !CreateLabel(m_priceLabel) ||
         !CreateLabel(m_dayOpenLabel) || !CreateLabel(m_dayVolCloseLabel) ||
         !CreateLabel(m_noteLabel))
        {
         ObjectDelete(0, m_label);
         ObjectDelete(0, m_priceLabel);
         ObjectDelete(0, m_dayOpenLabel);
         ObjectDelete(0, m_dayVolCloseLabel);
         ObjectDelete(0, m_noteLabel);
         return(false);
        }

      m_lastText = "";
      m_lastPriceText = "";
      m_lastDayOpenText = "";
      m_lastDayVolCloseText = "";
      m_lastNoteText = "";
      m_lastX = -1; m_lastY = -1;
      m_lastPriceX = -1; m_lastPriceY = -1;
      m_lastDayOpenX = -1; m_lastDayOpenY = -1;
      m_lastDayVolCloseX = -1; m_lastDayVolCloseY = -1;
      m_lastNoteX = -1; m_lastNoteY = -1;
      m_created = true;
      return(true);
     }

   bool               Created(void) const { return(m_created); }

   //--- 释放：删除标签对象
   void               Release(void)
     {
      if(m_created)
        {
         ObjectDelete(0, m_label);
         ObjectDelete(0, m_priceLabel);
         ObjectDelete(0, m_dayOpenLabel);
         ObjectDelete(0, m_dayVolCloseLabel);
         ObjectDelete(0, m_noteLabel);
         m_created = false;
        }
     }

   //--- 日变动(今开)：当前价相对今日开盘的涨跌，只显示百分比数值
   string             FormatDayChangeOpen(const string symbol,const double price) const
     {
      double reference = iOpen(symbol, PERIOD_D1, 0);
      if(price <= 0.0 || reference <= 0.0)
         return("--");
      double pct = (price - reference) / reference * 100.0;
      string sign = (pct > 0.0 ? "+" : "");
      return(StringFormat("%s%.2f%%", sign, pct));
     }

   //--- 日波动率(昨收)：当日振幅(高-低)/前一日收盘，只显示百分比数值
   string             FormatDayVolatility(const string symbol) const
     {
      double reference = iClose(symbol, PERIOD_D1, 1);
      double dayHigh   = iHigh(symbol, PERIOD_D1, 0);
      double dayLow    = iLow(symbol, PERIOD_D1, 0);
      if(reference <= 0.0 || dayHigh <= 0.0 || dayLow <= 0.0 || dayHigh < dayLow)
         return("--");
      double pct = (dayHigh - dayLow) / reference * 100.0;
      return(StringFormat("%.2f%%", pct));
     }

   //--- 核心：刷新倒计时与价格文本（由主指标 OnCalculate/OnTimer 调用）
   //    返回 true = 文本或位置发生变化，调用方据此决定是否 ChartRedraw
   //    ★ 时间源：用 TimeTradeServer() 而非 TimeCurrent()——后者在无 tick 时
   //      冻结（夜间/周末倒计时定格不动），前者由本地时钟换算服务器时间。
   bool               Update(const string symbol,const ENUM_TIMEFRAMES tf)
     {
      if(!m_created)
         return(false);

      //--- 启动期兜底：模板对象可能在 OnInit 之后才被恢复，前几次刷新各扫一遍
      if(m_scanLeft > 0)
        {
         m_scanLeft--;
         for(int i = ObjectsTotal(0, 0, -1) - 1; i >= 0; i--)
           {
            string name = ObjectName(0, i, 0, -1);
            if(IsOwnLabel(name))
               continue;
            if(StringFind(name, "MySystem_Countdown") == 0)
               ObjectDelete(0, name);
           }
        }

      //--- 时间基准：以「品种最后报价时间」为准（服务器生成，不受本地时区/时钟偏移影响）。
      //    TimeTradeServer() 只是客户端估算值，仅用其增量补足两次报价之间的平滑流逝，
      //    避免整段使用估算值导致与经纪商服务器时间错位。
      datetime estNow = TimeTradeServer();
      int step = 0;
      if(m_prevEst != 0)
        {
         long d = (long)(estNow - m_prevEst);
         if(d > 0 && d <= 60)                 // 只接受合理的1秒级推进
            step = (int)d;
        }
      m_prevEst = estNow;

      datetime tick = (datetime)SymbolInfoInteger(symbol, SYMBOL_TIME);
      if(tick == 0)
         tick = TimeCurrent();                // 品种无报价时退回全局最后报价
      if(tick != m_prevTick)
        {
         m_prevTick = tick;
         m_elapsed  = 0;                      // 新报价：重新锚定
        }
      else
        {
         m_elapsed += step;
         if(m_elapsed > 3600)
            m_elapsed = 3600;                 // 长时间无报价时封顶，避免异常跳变
        }
      datetime currentTime = tick + m_elapsed;

      datetime lastBarTime = iTime(symbol, tf, 0);
      if(lastBarTime == 0)
         return(false);                                   // 数据未准备好

      int periodSecs = PeriodSeconds(tf);
      //--- 用实际相邻K线间隔推定本bar终点；遇到周末/休市大缺口才回退名义周期。
      //    这样可适配经纪商非标准交易日（如 D1 不是整 24h、H4 起点整体偏移）。
      long span = (long)(lastBarTime - iTime(symbol, tf, 1));
      if(span <= 0 || span > (long)periodSecs * 2)
         span = periodSecs;
      datetime barEnd = lastBarTime + (datetime)span;

      if(!m_timeLogged)
        {
         m_timeLogged = true;
         datetime h4t0 = iTime(symbol, PERIOD_H4, 0);
         datetime h4t1 = iTime(symbol, PERIOD_H4, 1);
         long h4span = (long)(h4t0 - h4t1);
         if(h4span <= 0 || h4span > 28800)
            h4span = 14400;
         PrintFormat("Countdown timebase: %s tick=%s est=%s now=%s bar=%s span=%d end=%s | H4: t0=%s t1=%s span=%d end=%s",
                     symbol, (string)tick, (string)estNow, (string)currentTime,
                     (string)lastBarTime, (int)span, (string)barEnd,
                     (string)h4t0, (string)h4t1, (int)h4span, (string)(h4t0 + (datetime)h4span));
        }

      int remainingSecs = (int)(barEnd - currentTime);
      if(remainingSecs < 0)
         remainingSecs = 0;

      //--- 按周期自动切换格式
      string timeStr;
      int hours = remainingSecs / 3600;
      int mins  = (remainingSecs % 3600) / 60;
      int secs  = remainingSecs % 60;

      if(periodSecs >= 3600)                       // 1小时及以上：时:分:秒
         timeStr = StringFormat("%02d:%02d:%02d", hours, mins, secs);
      else if(periodSecs >= 60)                    // 1~59分钟：分:秒
         timeStr = StringFormat("%02d:%02d", mins, secs);
      else                                         // 秒图等：秒
         timeStr = StringFormat("%02d", secs);

      double currentPrice = SymbolInfoDouble(symbol, SYMBOL_BID);
      int    digits       = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
      string priceText    = m_cfg.ShowPrice ? DoubleToString(currentPrice, digits) : "";
      string dayOpenText  = FormatDayChangeOpen(symbol, currentPrice);
      string dayVolCloseText = FormatDayVolatility(symbol);
      string noteText     = m_cfg.NoteText;

      bool changed = false;
      if(timeStr != m_lastText)
        {
         ObjectSetString(0, m_label, OBJPROP_TEXT, timeStr);
         m_lastText = timeStr;
         changed    = true;
        }
      if(priceText != m_lastPriceText)
        {
         ObjectSetString(0, m_priceLabel, OBJPROP_TEXT, priceText);
         m_lastPriceText = priceText;
         changed = true;
        }
      if(dayOpenText != m_lastDayOpenText)
        {
         ObjectSetString(0, m_dayOpenLabel, OBJPROP_TEXT, dayOpenText);
         m_lastDayOpenText = dayOpenText;
         changed = true;
        }
      if(dayVolCloseText != m_lastDayVolCloseText)
        {
         ObjectSetString(0, m_dayVolCloseLabel, OBJPROP_TEXT, dayVolCloseText);
         m_lastDayVolCloseText = dayVolCloseText;
         changed = true;
        }
      if(noteText != m_lastNoteText)
        {
         ObjectSetString(0, m_noteLabel, OBJPROP_TEXT, noteText);
         m_lastNoteText = noteText;
         changed = true;
        }

      //--- 右下角定位：XOffset/YOffset 为距右/下边缘的像素边距。
      //    YDISTANCE 越大越靠上，因此倒计时排名最高，价格/日变动/日波动率依次向下。
      int lineH = m_cfg.FontSize + 6;
      int baseX = m_cfg.XOffset;
      int baseY = m_cfg.YOffset;
      //--- 第五行备注固定在最下方；其余行整体上移一格。
      int yNote      = baseY;
      int yDayVol    = baseY + 1 * lineH;
      int yDayOpen   = baseY + 2 * lineH;
      int yPrice     = baseY + 3 * lineH;
      int yCountdown = baseY + (m_cfg.ShowPrice ? 4 : 3) * lineH;

      if(baseX != m_lastX || yCountdown != m_lastY)
        {
         ObjectSetInteger(0, m_label, OBJPROP_XDISTANCE, baseX);
         ObjectSetInteger(0, m_label, OBJPROP_YDISTANCE, yCountdown);
         m_lastX = baseX;
         m_lastY = yCountdown;
         changed = true;
        }
      if(baseX != m_lastPriceX || yPrice != m_lastPriceY)
        {
         ObjectSetInteger(0, m_priceLabel, OBJPROP_XDISTANCE, baseX);
         ObjectSetInteger(0, m_priceLabel, OBJPROP_YDISTANCE, yPrice);
         m_lastPriceX = baseX;
         m_lastPriceY = yPrice;
         changed = true;
        }
      if(baseX != m_lastDayOpenX || yDayOpen != m_lastDayOpenY)
        {
         ObjectSetInteger(0, m_dayOpenLabel, OBJPROP_XDISTANCE, baseX);
         ObjectSetInteger(0, m_dayOpenLabel, OBJPROP_YDISTANCE, yDayOpen);
         m_lastDayOpenX = baseX;
         m_lastDayOpenY = yDayOpen;
         changed = true;
        }
      if(baseX != m_lastDayVolCloseX || yDayVol != m_lastDayVolCloseY)
        {
         ObjectSetInteger(0, m_dayVolCloseLabel, OBJPROP_XDISTANCE, baseX);
         ObjectSetInteger(0, m_dayVolCloseLabel, OBJPROP_YDISTANCE, yDayVol);
         m_lastDayVolCloseX = baseX;
         m_lastDayVolCloseY = yDayVol;
         changed = true;
        }
      if(baseX != m_lastNoteX || yNote != m_lastNoteY)
        {
         ObjectSetInteger(0, m_noteLabel, OBJPROP_XDISTANCE, baseX);
         ObjectSetInteger(0, m_noteLabel, OBJPROP_YDISTANCE, yNote);
         m_lastNoteX = baseX;
         m_lastNoteY = yNote;
         changed = true;
        }

      return(changed);
     }
  };

#endif // __COUNTDOWN_MQH__
