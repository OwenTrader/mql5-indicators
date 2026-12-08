//+------------------------------------------------------------------+
//|                                                PriceLinesV2.mqh  |
//|  模块2b：新版价格折线（4分位触及有效K线）                          |
//|                                                                  |
//|  规则：                                                           |
//|   · 有效K线：本根 [low, high] 区间触及任一「4分位」价格线           |
//|     （间距 = 网格间隔/4，天然包含整数位与中位）                    |
//|   · 折线1 = 所有有效K线 high 依次相连；折线2 = 所有有效K线 low 相连 |
//|   · 无效K线不参与计算：其位置由相邻有效点线性插值，保证折线连续      |
//|   · 最新未收盘K线（bar 0）永远不参与，且始终写 EMPTY_VALUE          |
//|   · 仅图表周期 M30 及以上绘制；M1..M20 自动清空                     |
//|                                                                  |
//|  实现：指标缓冲区 + DRAW_LINE（plot3/4）；无图形对象、无句柄。      |
//+------------------------------------------------------------------+
#ifndef __PRICE_LINES_V2_MQH__
#define __PRICE_LINES_V2_MQH__

struct PriceLineV2Settings
  {
   bool             Enabled;      // 模块总开关
   double           TouchEpsPoints; // 触及容差（点，默认 0.1）
  };

class CPriceLineV2Module
  {
private:
   PriceLineV2Settings m_cfg;
   double             m_outHigh[];   // 缓存：最终折线1值（含插值）
   double             m_outLow[];    // 缓存：最终折线2值（含插值）
   int                m_lastRates;   // 上次重建时的 bars 数
   double             m_lastGrid;    // 上次重建时的网格价格间隔
   bool               m_built;
   bool               m_logged;      // 首次重建打印诊断

   //--- [low, high] 是否触及 k*quarter 任一档位
   bool               Touches(const double low,const double high,
                              const double quarter,const double eps) const
     {
      if(quarter <= 0.0)
         return(false);
      int k1 = (int)MathCeil((low  - eps) / quarter);
      int k2 = (int)MathFloor((high + eps) / quarter);
      return(k1 <= k2);
     }

   //--- 全量重建输出缓存（只在 bars 数或网格间隔变化时调用）
   void               Rebuild(const int rates_total,const double &high[],const double &low[],
                              const double gridSize,const double point)
     {
      ArrayResize(m_outHigh, rates_total);
      ArrayResize(m_outLow,  rates_total);
      ArrayInitialize(m_outHigh, EMPTY_VALUE);
      ArrayInitialize(m_outLow,  EMPTY_VALUE);

      if(gridSize <= 0.0 || rates_total <= 1)
        {
         m_lastRates = rates_total;
         m_lastGrid  = gridSize;
         m_built     = true;
         return;
        }

      double quarter = gridSize / 4.0;
      //--- TouchEpsPoints 单位是「点」，必须乘 POINT 转成价格；直接当价格用会
      //    在 EURUSD 等小点值品种上变成巨大容差，导致几乎所有K线都被判有效。
      double eps     = (m_cfg.TouchEpsPoints > 0 ? m_cfg.TouchEpsPoints : 0.1) * point;

      bool valid[];
      int  nextValid[];
      ArrayResize(valid, rates_total);
      ArrayResize(nextValid, rates_total);
      ArrayInitialize(valid, false);
      ArrayInitialize(nextValid, -1);

      //--- bar 0 是未收盘bar，永不参与
      int validCount = 0;
      for(int i = 1; i < rates_total; i++)
        {
         valid[i] = Touches(low[i], high[i], quarter, eps);
         if(valid[i])
            validCount++;
        }

      int next = -1;
      for(int i = rates_total - 1; i >= 1; i--)
        {
         nextValid[i] = next;
         if(valid[i])
            next = i;
        }

      int last = -1;
      for(int i = 1; i < rates_total; i++)
        {
         if(valid[i])
           {
            m_outHigh[i] = high[i];
            m_outLow[i]  = low[i];
            last = i;
            continue;
           }
         //--- 第一个有效点之前的bar不画；最后一个有效点之后也不画
         if(last < 0 || nextValid[i] < 0)
            continue;
         double t = (double)(i - last) / (double)(nextValid[i] - last);
         m_outHigh[i] = high[last] + (high[nextValid[i]] - high[last]) * t;
         m_outLow[i]  = low[last]  + (low[nextValid[i]]  - low[last])  * t;
        }

      m_lastRates = rates_total;
      m_lastGrid  = gridSize;
      m_built     = true;
      if(!m_logged)
        {
         m_logged = true;
         PrintFormat("PL2: bars=%d valid=%d (%.1f%%) grid=%.5f quarter=%.5f eps=%.8f",
                     rates_total, validCount, 100.0 * validCount / MathMax(1, rates_total - 1),
                     gridSize, quarter, eps);
        }
     }

public:
                     CPriceLineV2Module(void) : m_lastRates(0), m_lastGrid(0.0), m_built(false), m_logged(false)
     {
      m_cfg.Enabled        = false;
      m_cfg.TouchEpsPoints = 0.1;
     }
                    ~CPriceLineV2Module(void) {}

   bool               Create(const PriceLineV2Settings &cfg)
     {
      m_cfg    = cfg;
      m_built  = false;
      m_logged = false;
      return(true);
     }

   void               Release(void) { m_built = false; }

   bool               Enabled(void) const { return(m_cfg.Enabled); }

   //--- 周期门槛：仅 M30 及以上（M30/H1/H2/H4/D1...）；M1..M20 不画
   bool               Eligible(const ENUM_TIMEFRAMES tf) const
     {
      return(PeriodSeconds(tf) >= 1800);
     }

   //--- 把折线值写入目标缓冲区。gridSize = 网格实际间隔（价格单位）
   void               Fill(const int start,const int rates_total,
                           const double &high[],const double &low[],
                           double &bufHigh[],double &bufLow[],double &bufOpen[],
                           const double gridSize,const double point)
     {
      int from = (start > 0) ? start : 0;
      for(int i = from; i < rates_total; i++)
        {
         bufHigh[i] = EMPTY_VALUE;
         bufLow[i]  = EMPTY_VALUE;
         bufOpen[i] = EMPTY_VALUE;      // 新版折线不画开盘价
        }
      if(!m_cfg.Enabled || rates_total <= 0)
         return;

      if(!m_built || rates_total != m_lastRates || MathAbs(gridSize - m_lastGrid) > 1e-12)
         Rebuild(rates_total, high, low, gridSize, point);

      for(int i = from; i < rates_total; i++)
        {
         bufHigh[i] = m_outHigh[i];
         bufLow[i]  = m_outLow[i];
        }
     }
  };

#endif // __PRICE_LINES_V2_MQH__
