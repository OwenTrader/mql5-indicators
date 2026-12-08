//+------------------------------------------------------------------+
//|                                                     Panel.mqh    |
//|  模块10：图表快捷面板（一键开关各模块）                            |
//|                                                                  |
//|  背景：MQL5 指标的 input 参数在运行时不可修改，改参数必须重新初始化。  |
//|  本面板不改 input，只维护「运行时覆盖」数组 g_runOn[]：              |
//|    · 打开/关闭立即生效（不清空 input、不重载指标）                   |
//|    · 重启终端 / 切换周期 / 改任一参数后，状态回到 input 的默认值      |
//|    · 面板状态不写入 .set 预设                                      |
//|                                                                  |
//|  UI：右上角一组 OBJ_BUTTON + 一块 OBJ_RECTANGLE_LABEL 背板          |
//|    · 深色：开=深绿底白字 / 关=深灰底浅灰字                          |
//|    · 浅色：开=浅绿底深字 / 关=浅灰底深字（由 PANEL_THEME_ID 切换）    |
//|    · 点击由主指标 OnChartEvent(CHARTEVENT_OBJECT_CLICK) 处理       |
//|                                                                  |
//|  对象名：MSPN_<ChartID>_BG / MSPN_<ChartID>_B_<模块ID>             |
//+------------------------------------------------------------------+
#ifndef __PANEL_MQH__
#define __PANEL_MQH__

//--- 特殊按钮 ID：配色切换（不占模块位）
#define PANEL_THEME_ID   200
#define PANEL_ALL_ID     201

//--- 面板配置体
struct PanelSettings
  {
   bool   Enabled;        // 面板总开关
   int    X;              // 距右上角距离（像素，越大越靠左）
   int    Y;              // 距顶部距离（像素）
   int    BtnW;           // 按钮宽
   int    BtnH;           // 按钮高
   int    Cols;           // 列数
   int    FontSize;       // 字号
   bool   DarkTheme;      // 当前配色：true=深色，false=浅色
  };

//+------------------------------------------------------------------+
//| 快捷面板模块                                                      |
//+------------------------------------------------------------------+
class CPanelModule
  {
private:
   PanelSettings  m_cfg;
   string         m_prefix;      // MSPN_<ChartID>_
   string         m_bg;          // 背板对象名
   int            m_ids[];       // 按钮 -> 模块ID
   string         m_labels[];    // 按钮文字
   bool           m_full[];      // true = 独占整行（竖向排列）
   bool           m_created;
   bool           m_shown;       // 是否已完成首次布局并显示
   bool           m_dark;        // 当前配色：true=深色，false=浅色
   int            m_rows;
   //--- 布局缓存（Layout 用）
   int            m_btnW, m_btnH, m_gap, m_pad, m_cols;
   int            m_panelW, m_panelH;
   int            m_lastW, m_lastH;      // 上次布局时的图表尺寸
   int            m_bx[], m_by[];        // 每个按钮的屏幕左上角（供坐标命中）
   int            m_bw[];                // 每个按钮的实际宽度（整行项更宽）

   //--- 按钮对象名
   string             BtnName(const int id) const
     {
      return(m_prefix + "B_" + IntegerToString(id));
     }

   void               StyleButton(const int id,const bool on)
     {
      string name = BtnName(id);
      if(ObjectFind(0, name) < 0)
         return;
      //--- 深色：深绿底白字 / 深灰底浅灰字；浅色：浅绿底深字 / 浅灰底深字
      if(m_dark)
        {
         ObjectSetInteger(0, name, OBJPROP_BGCOLOR,     on ? (color)C'0,90,40'    : (color)C'55,55,55');
         ObjectSetInteger(0, name, OBJPROP_COLOR,       on ? clrWhite            : (color)C'175,175,175');
         ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR,on ? (color)C'0,150,70'   : (color)C'85,85,85');
        }
      else
        {
         ObjectSetInteger(0, name, OBJPROP_BGCOLOR,     on ? (color)C'215,240,220' : (color)C'245,245,245');
         ObjectSetInteger(0, name, OBJPROP_COLOR,       on ? (color)C'0,70,30'    : (color)C'60,60,60');
         ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR,on ? (color)C'60,150,90'  : (color)C'170,170,170');
        }
      ObjectSetInteger(0, name, OBJPROP_STATE, false);   // 不用按下态，靠颜色表达
     }

public:
                     CPanelModule(void) : m_prefix("MSPN_"), m_bg(""), m_created(false), m_shown(false), m_dark(true), m_rows(0),
                                          m_btnW(78), m_btnH(22), m_gap(4), m_pad(6), m_cols(2),
                                          m_panelW(0), m_panelH(0),
                                          m_lastW(-1), m_lastH(-1) {}
                    ~CPanelModule(void) { Release(); }

   bool               Enabled(void) const { return(m_cfg.Enabled && m_created); }

   //--- 命中测试：返回按钮对应的模块ID，非本面板返回 -1
   int                HitTest(const string obj_name)
     {
      if(!m_created)
         return(-1);
      int n = ArraySize(m_ids);
      for(int i = 0; i < n; i++)
         if(obj_name == BtnName(m_ids[i]))
            return(m_ids[i]);
      return(-1);
     }

   //--- 坐标命中：处理 CHARTEVENT_CLICK（对象点击被交易线吞掉时的兜底）
   //    坐标与对象 XDISTANCE 同为「图表客户区左上角」原点
   int                HitTestXY(const int x,const int y)
     {
      if(!m_created)
         return(-1);
      int n = ArraySize(m_ids);
      for(int i = 0; i < n; i++)
        {
         if(i >= ArraySize(m_bx))
            continue;
         int bw = (i < ArraySize(m_bw)) ? m_bw[i] : m_btnW;
         if(x >= m_bx[i] && x < m_bx[i] + bw &&
            y >= m_by[i] && y < m_by[i] + m_btnH)
            return(m_ids[i]);
        }
      return(-1);
     }

   //--- 重建按钮颜色（调用方在状态变化后调用）
   void               Refresh(const bool &states[])
     {
      if(!m_created)
         return;
      int n = ArraySize(m_ids);
      for(int i = 0; i < n; i++)
        {
         int id = m_ids[i];
         if(id == PANEL_THEME_ID)
           {
            StyleButton(id, m_dark);   // 主题按钮用当前主题作为「按下/开」状态
            continue;
           }
         if(id >= 0 && id < ArraySize(states))
            StyleButton(id, states[id]);
        }
     }

   //--- 切换面板自身配色（背板 + 全部按钮）；主指标随后调用 Refresh 校正各模块按钮状态
   void               ApplyTheme(const bool dark)
     {
      m_dark = dark;
      if(!m_created)
         return;
      if(ObjectFind(0, m_bg) >= 0)
        {
         ObjectSetInteger(0, m_bg, OBJPROP_BGCOLOR,
                          m_dark ? (color)C'28,28,28' : (color)C'245,245,245');
         ObjectSetInteger(0, m_bg, OBJPROP_COLOR,
                          m_dark ? (color)C'70,70,70' : (color)C'190,190,190');
        }
      int n = ArraySize(m_ids);
      for(int i = 0; i < n; i++)
        {
         int id = m_ids[i];
         StyleButton(id, id == PANEL_THEME_ID ? m_dark : true);
        }
     }

   //--- 修改按钮文字（主题按钮显示当前模式）
   void               SetButtonText(const int id,const string text)
     {
      string name = BtnName(id);
      if(ObjectFind(0, name) >= 0)
         ObjectSetString(0, name, OBJPROP_TEXT, text);
      int n = ArraySize(m_ids);
      for(int i = 0; i < n; i++)
         if(m_ids[i] == id)
           {
            m_labels[i] = text;
            break;
           }
     }

   bool               Shown(void) const { return(m_shown); }

   //--- 首次显示：先按当前图表尺寸布局，再设为可见
   //    MT5 在 OnInit 期间 CHART_WIDTH_IN_PIXELS 可能还是切换前的旧值，
   //    直接显示会先出现在错误位置再跳一次；故等尺寸稳定后再显示。
   void               Show(void)
     {
      if(m_shown)
         return;
      if(!m_created)
        {
         m_shown = true;
         return;
        }

      Layout();

      if(ObjectFind(0, m_bg) >= 0)
         ObjectSetInteger(0, m_bg, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);

      int n = ArraySize(m_ids);
      for(int i = 0; i < n; i++)
        {
         string name = BtnName(m_ids[i]);
         if(ObjectFind(0, name) >= 0)
            ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
        }

      m_shown = true;
     }

   //--- 重新布局：按当前图表尺寸把面板贴到右上角
   //    图表尺寸变化（缩放/改窗口/切品种）时由主指标的 CHART_CHANGE 事件调用
   void               Layout(void)
     {
      if(!m_created)
         return;

      int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
      int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
      if(cw <= 0)
         cw = 800;
      if(ch <= 0)
         ch = 600;

      int x0 = cw - m_cfg.X - m_panelW;        // 右边缘留 m_cfg.X
      if(x0 < 0)
         x0 = 0;
      if(x0 + m_panelW > cw)                    // 面板比图表还宽：贴左
         x0 = 0;

      int y0 = m_cfg.Y;
      if(y0 + m_panelH > ch)                    // 高度不足：上移，保证全部可见
         y0 = ch - m_panelH;
      if(y0 < 0)
         y0 = 0;

      m_lastW = cw;
      m_lastH = ch;

      if(ObjectFind(0, m_bg) >= 0)
        {
         ObjectSetInteger(0, m_bg, OBJPROP_XDISTANCE, x0);
         ObjectSetInteger(0, m_bg, OBJPROP_YDISTANCE, y0);
        }

      int n   = ArraySize(m_ids);
      int row = 0;
      int col = 0;
      for(int i = 0; i < n; i++)
        {
         string name = BtnName(m_ids[i]);
         bool   full = (i < ArraySize(m_full)) ? m_full[i] : false;

         if(full && col > 0)          // 整行项：先把当前行收尾
           {
            row++;
            col = 0;
           }

         int bx = x0 + m_pad + col * (m_btnW + m_gap);
         int by = y0 + m_pad + row * (m_btnH + m_gap);

         if(ObjectFind(0, name) >= 0)
           {
            ObjectSetInteger(0, name, OBJPROP_XDISTANCE, bx);
            ObjectSetInteger(0, name, OBJPROP_YDISTANCE, by);
           }
         if(i < ArraySize(m_bx))
           {
            m_bx[i] = bx;
            m_by[i] = by;
            m_bw[i] = full ? (m_panelW - m_pad * 2) : m_btnW;
           }

         if(full)
           {
            row++;
            col = 0;
           }
         else
           {
            col++;
            if(col >= m_cols)
              {
               row++;
               col = 0;
              }
           }
        }
     }

   //--- 尺寸变化检测（CHART_CHANGE 事件未到达时的兜底，由 OnTimer 调用）
   void               CheckResize(void)
     {
      if(!m_created)
         return;
      int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
      int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
      if(cw == m_lastW && ch == m_lastH)
         return;
      Layout();
     }

   //--- 初始化：创建背板与按钮
   bool               Create(const PanelSettings &cfg,const int &ids[],const string &labels[],
                             const bool &full[])
     {
      m_cfg  = cfg;
      m_dark = cfg.DarkTheme;
      if(!m_cfg.Enabled)
         return(true);

      m_prefix = "MSPN_" + IntegerToString((int)ChartID()) + "_";
      m_bg     = m_prefix + "BG";

      //--- 清理同族但非本实例的遗留（模板套用到其他图表后 ChartID 不匹配）
      int stale = 0;
      for(int i = ObjectsTotal(0, 0, -1) - 1; i >= 0; i--)
        {
         string nm = ObjectName(0, i, 0, -1);
         if(StringFind(nm, "MSPN_") != 0)
            continue;
         if(StringFind(nm, m_prefix) == 0)
            continue;
         if(ObjectDelete(0, nm))
            stale++;
        }
      if(stale > 0)
         PrintFormat("Panel: cleaned %d stale object(s)", stale);

      int n = ArraySize(ids);
      if(n <= 0)
         return(true);

      int cols = (m_cfg.Cols > 0) ? m_cfg.Cols : 1;

      ArrayResize(m_ids, n);
      ArrayResize(m_labels, n);
      ArrayResize(m_full, n);
      ArrayResize(m_bx, n);
      ArrayResize(m_by, n);
      ArrayResize(m_bw, n);
      for(int i = 0; i < n; i++)
        {
         m_ids[i]    = ids[i];
         m_labels[i] = labels[i];
         m_full[i]   = full[i];
        }

      //--- 按「整行项」统计行数
      int rows = 0, c0 = 0;
      for(int i = 0; i < n; i++)
        {
         if(m_full[i])
           {
            if(c0 > 0)
              {
               rows++;
               c0 = 0;
              }
            rows++;
           }
         else
           {
            c0++;
            if(c0 >= cols)
              {
               rows++;
               c0 = 0;
              }
           }
        }
      if(c0 > 0)
         rows++;

      m_gap = 4;
      m_pad = 6;
      m_cols = cols;
      m_btnW = (m_cfg.BtnW > 20) ? m_cfg.BtnW : 78;
      m_btnH = (m_cfg.BtnH > 12) ? m_cfg.BtnH : 22;
      int fs = (m_cfg.FontSize > 5) ? m_cfg.FontSize : 9;

      m_panelW = cols * (m_btnW + m_gap) - m_gap + m_pad * 2;
      m_panelH = rows * (m_btnH + m_gap) - m_gap + m_pad * 2;
      int panelW = m_panelW;
      int panelH = m_panelH;

      //--- 背板（先建，保证在按钮下层）
      if(ObjectFind(0, m_bg) >= 0)
         ObjectDelete(0, m_bg);
      if(!ObjectCreate(0, m_bg, OBJ_RECTANGLE_LABEL, 0, 0, 0))
        {
         Print(__FUNCTION__, ": 创建面板背板失败, err=", GetLastError());
         return(false);
        }
      //--- 统一用左上角锚定 + 绝对像素坐标：
      //    MT5 的 CORNER_RIGHT_UPPER 对 OBJ_BUTTON/OBJ_RECTANGLE_LABEL 是把
      //    左边缘放在「距右边缘 XDISTANCE」处，对象会向右伸出视窗 -> 不可交互
      ObjectSetInteger(0, m_bg, OBJPROP_CORNER,     CORNER_LEFT_UPPER);
      ObjectSetInteger(0, m_bg, OBJPROP_XSIZE,      panelW);
      ObjectSetInteger(0, m_bg, OBJPROP_YSIZE,      panelH);
      ObjectSetInteger(0, m_bg, OBJPROP_BGCOLOR,    m_dark ? (color)C'28,28,28' : (color)C'245,245,245');
      ObjectSetInteger(0, m_bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, m_bg, OBJPROP_COLOR,      m_dark ? (color)C'70,70,70' : (color)C'190,190,190');
      ObjectSetInteger(0, m_bg, OBJPROP_BACK,       false);
      ObjectSetInteger(0, m_bg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, m_bg, OBJPROP_HIDDEN,     true);
      ObjectSetInteger(0, m_bg, OBJPROP_TIMEFRAMES, OBJ_NO_PERIODS);   // 首次布局前不显示

      //--- 按钮：右上角锚点 => 列索引越大越靠左
      for(int i = 0; i < n; i++)
        {
         int id = m_ids[i];
         string name = BtnName(id);
         if(ObjectFind(0, name) >= 0)
            ObjectDelete(0, name);
         if(!ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0))
           {
            Print(__FUNCTION__, ": 创建按钮失败 id=", id, " err=", GetLastError());
            continue;
           }
         ObjectSetInteger(0, name, OBJPROP_CORNER,      CORNER_LEFT_UPPER);
         ObjectSetInteger(0, name, OBJPROP_XSIZE,       m_full[i] ? (m_panelW - m_pad * 2) : m_btnW);
         ObjectSetInteger(0, name, OBJPROP_YSIZE,       m_btnH);
         ObjectSetInteger(0, name, OBJPROP_FONTSIZE,    fs);
         ObjectSetString (0, name, OBJPROP_FONT,        "Microsoft YaHei");
         ObjectSetString (0, name, OBJPROP_TEXT,        m_labels[i]);
         ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
         ObjectSetInteger(0, name, OBJPROP_BACK,        false);
         ObjectSetInteger(0, name, OBJPROP_SELECTABLE,  false);
         ObjectSetInteger(0, name, OBJPROP_HIDDEN,      false);   // hidden 会吞点击事件
         ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES,  OBJ_NO_PERIODS);
         StyleButton(id, true);                 // 初始一律按「开」上色，随后由 Refresh 校正
        }

      m_rows    = rows;
      m_created = true;
      Layout();
      return(true);
     }

   //--- 释放：删除背板与全部按钮
   void               Release(void)
     {
      if(StringLen(m_prefix) > 1)
        {
         ObjectsDeleteAll(0, m_prefix);
        }
      m_created = false;
      m_shown   = false;
      ArrayResize(m_ids, 0);
      ArrayResize(m_labels, 0);
      ArrayResize(m_full, 0);
      ArrayResize(m_bx, 0);
      ArrayResize(m_by, 0);
      ArrayResize(m_bw, 0);
     }
  };

#endif // __PANEL_MQH__
//+------------------------------------------------------------------+
