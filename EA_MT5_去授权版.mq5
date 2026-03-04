#property strict
#property version   "1.00"
#property description "去授权版（MT5，交易辅助）"

#include <Trade/Trade.mqh>
CTrade trade;

//+------------------------------------------------------------------+
//| 输入参数（中文注释）                                               |
//+------------------------------------------------------------------+
input string Splitter_Base = "====== 基础参数 ======";   // 分组标题
input bool   是否开启时段限制 = true;                     // 是否启用交易时段限制
enum TimeType {电脑时间=0, 平台时间=1};
input TimeType 时间模式 = 电脑时间;                        // 时间来源：电脑/平台
input string 开始时间 = "00:00:00";                       // 允许开仓开始时间
input string 结束时间 = "23:59:00";                       // 允许开仓结束时间

input string Splitter_Trade = "====== 交易参数 ======";   // 分组标题
input int    止损点数 = 0;                                  // 新单补止损（点）
input double LotExponent = 1.4;                             // 加仓手数倍率
input int    slip = 3;                                       // 允许滑点（点）
input double Lots = 0.01;                                    // 首单手数
input int    lotdecimal = 2;                                 // 手数小数位
input double TakeProfit = 45;                                // 基础止盈（点）
input double TakeProfitExponent = 1.9;                       // 止盈递增倍率
input bool   ProfitQuantumStep = true;                       // 启用止盈递增
input int    MaxProfit = 90;                                 // 最大止盈（点）
input int    StartStepExpProfit = 3;                         // 止盈开始递增的单数
input double Pipstep = 100;                                  // 基础加仓间距（点）
input double PipStepExponent = 1.2;                          // 间距递增倍率
input bool   QuantumStep = false;                            // 启用间距递增
input int    StartStepExp = 3;                               // 间距开始递增的单数
input double RsiMinimum = 20;                                // 做空触发 RSI 下限参考
input double RsiMaximum = 80;                                // 做多触发 RSI 上限参考
input int    MagicNumber = 4444;                             // EA 魔术号
input int    MaxTrades = 44;                                 // 最大持仓数

bool     TimeOrder = false;
datetime lastBarTime = 0;
int      rsiHandle = INVALID_HANDLE;

int OnInit()
{
   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(slip);

   rsiHandle = iRSI(_Symbol, PERIOD_H1, 14, PRICE_CLOSE);
   if(rsiHandle == INVALID_HANDLE)
   {
      Print("RSI句柄创建失败");
      return(INIT_FAILED);
   }

   if(ObjectFind(0, "CloseAllButton") < 0)
   {
      ObjectCreate(0, "CloseAllButton", OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, "CloseAllButton", OBJPROP_CORNER, CORNER_RIGHT_LOWER);
      ObjectSetInteger(0, "CloseAllButton", OBJPROP_XDISTANCE, 130);
      ObjectSetInteger(0, "CloseAllButton", OBJPROP_YDISTANCE, 50);
      ObjectSetInteger(0, "CloseAllButton", OBJPROP_XSIZE, 120);
      ObjectSetInteger(0, "CloseAllButton", OBJPROP_YSIZE, 25);
      ObjectSetString(0, "CloseAllButton", OBJPROP_TEXT, "一键平仓");
      ObjectSetInteger(0, "CloseAllButton", OBJPROP_COLOR, clrWhite);
      ObjectSetInteger(0, "CloseAllButton", OBJPROP_BGCOLOR, clrRed);
   }

   Print("MT5 去授权版 EA 启动");
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   ObjectDelete(0, "CloseAllButton");
   if(rsiHandle != INVALID_HANDLE)
      IndicatorRelease(rsiHandle);
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_CLICK && sparam == "CloseAllButton")
   {
      CloseAllPositions();
      ObjectSetInteger(0, "CloseAllButton", OBJPROP_STATE, false);
   }
}

void OnTick()
{
   TimeOrder = IsTimeAllowed();
   修改止损();

   datetime bt = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(bt == lastBarTime)
      return;
   lastBarTime = bt;

   int total = CountMyPositions();
   double stepPoints = CalcStepPoints(total);
   double tpPoints   = CalcTpPoints(total);

   if(total == 0)
   {
      TryOpenFirstOrder();
      return;
   }

   if(total < MaxTrades)
      TryAddGridOrder(stepPoints);

   UpdateAveragePriceAndTP(tpPoints);
}

bool IsTimeAllowed()
{
   if(!是否开启时段限制) return true;
   datetime now = (时间模式 == 电脑时间) ? TimeLocal() : TimeCurrent();
   string d = TimeToString(now, TIME_DATE);
   datetime st = StringToTime(d + " " + 开始时间);
   datetime et = StringToTime(d + " " + 结束时间);
   if(st <= et) return (now >= st && now <= et);
   return (now >= st || now <= et);
}

int CountMyPositions()
{
   int c = 0;
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket==0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((int)PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      c++;
   }
   return c;
}

double CalcStepPoints(int total)
{
   int p = total;
   if(QuantumStep && total >= StartStepExp)
      p = total - StartStepExp + 1;
   double ratio = (QuantumStep && total >= StartStepExp) ? PipStepExponent : 1.0;
   return NormalizeDouble(Pipstep * MathPow(ratio, p), 0);
}

double CalcTpPoints(int total)
{
   int p = total;
   if(ProfitQuantumStep && total >= StartStepExpProfit)
      p = total - StartStepExpProfit + 1;
   double ratio = (ProfitQuantumStep && total >= StartStepExpProfit) ? TakeProfitExponent : 1.0;
   double v = NormalizeDouble(TakeProfit * MathPow(ratio, p), 0);
   if(v > MaxProfit) v = MaxProfit;
   return v;
}

double GetRsiValue()
{
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(rsiHandle, 0, 1, 1, buf) <= 0) return 50.0;
   return buf[0];
}

void TryOpenFirstOrder()
{
   if(!TimeOrder) return;

   double c2 = iClose(_Symbol, PERIOD_CURRENT, 2);
   double c1 = iClose(_Symbol, PERIOD_CURRENT, 1);
   double lot = NormalizeDouble(Lots, lotdecimal);
   double rsi = GetRsiValue();

   if(c2 > c1)
   {
      if(rsi > RsiMinimum)
         trade.Sell(lot, _Symbol, 0, 0, 0, "首单卖出");
   }
   else
   {
      if(rsi < RsiMaximum)
         trade.Buy(lot, _Symbol, 0, 0, 0, "首单买入");
   }
}

void TryAddGridOrder(double stepPoints)
{
   double latestBuy = 0.0, latestSell = 0.0;
   ulong buyTicket = 0, sellTicket = 0;

   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket==0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((int)PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      ENUM_POSITION_TYPE t = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if(t == POSITION_TYPE_BUY && ticket > buyTicket)
      {
         buyTicket = ticket;
         latestBuy = PositionGetDouble(POSITION_PRICE_OPEN);
      }
      if(t == POSITION_TYPE_SELL && ticket > sellTicket)
      {
         sellTicket = ticket;
         latestSell = PositionGetDouble(POSITION_PRICE_OPEN);
      }
   }

   int total = CountMyPositions();
   double lot = NormalizeDouble(Lots * MathPow(LotExponent, total), lotdecimal);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   if(TimeOrder && latestBuy > 0 && latestBuy - ask >= stepPoints * _Point)
      trade.Buy(lot, _Symbol, 0, 0, 0, "网格加仓买入");

   if(TimeOrder && latestSell > 0 && bid - latestSell >= stepPoints * _Point)
      trade.Sell(lot, _Symbol, 0, 0, 0, "网格加仓卖出");
}

void UpdateAveragePriceAndTP(double tpPoints)
{
   double sumPriceLot = 0.0, sumLot = 0.0;
   ENUM_POSITION_TYPE lastType = POSITION_TYPE_BUY;
   bool found = false;

   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket==0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((int)PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      double vol = PositionGetDouble(POSITION_VOLUME);
      double op  = PositionGetDouble(POSITION_PRICE_OPEN);
      sumPriceLot += op * vol;
      sumLot += vol;
      lastType = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      found = true;
   }

   if(!found || sumLot <= 0) return;

   double avg = NormalizeDouble(sumPriceLot / sumLot, _Digits);
   double tp = (lastType == POSITION_TYPE_BUY) ? (avg + tpPoints * _Point) : (avg - tpPoints * _Point);

   for(int j=PositionsTotal()-1; j>=0; j--)
   {
      ulong ticket = PositionGetTicket(j);
      if(ticket==0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((int)PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      double sl = PositionGetDouble(POSITION_SL);
      trade.PositionModify(_Symbol, sl, tp);
   }
}

void CloseAllPositions()
{
   int closed = 0;
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket==0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((int)PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      if(trade.PositionClose(ticket))
      {
         closed++;
         Print("持仓 #", ticket, " 已平仓");
      }
      else
      {
         Print("平仓失败 #", ticket, "，retcode=", trade.ResultRetcode());
      }
   }

   if(closed > 0)
      Alert("一键平仓完成，共平仓 ", closed, " 个持仓");
   else
      Alert("没有可平仓的持仓");
}

void 修改止损()
{
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket==0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((int)PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      double sl = PositionGetDouble(POSITION_SL);
      if(sl != 0.0) continue;

      ENUM_POSITION_TYPE t = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double tp   = PositionGetDouble(POSITION_TP);
      double newSL = 0.0;

      if(t == POSITION_TYPE_BUY)
         newSL = open - 止损点数 * _Point;
      else if(t == POSITION_TYPE_SELL)
         newSL = open + 止损点数 * _Point;

      if(!trade.PositionModify(_Symbol, newSL, tp))
         Print("修改止损失败，ticket=", ticket, "，retcode=", trade.ResultRetcode());
   }
}
