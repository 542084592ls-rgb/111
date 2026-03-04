#property strict
#property version   "1.00"
#property description "去授权版（仅交易辅助，不承诺收益）"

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
input int    slip = 3;                                       // 允许滑点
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

// 全局变量
bool   TimeOrder = false;                                     // 当前是否允许下单
bool   hasPosition = false;                                   // 是否已有持仓
int    lastBarTime = 0;                                       // 防重复开仓
double avgPrice = 0.0;                                        // 持仓均价

//+------------------------------------------------------------------+
//| 初始化                                                             |
//+------------------------------------------------------------------+
int init()
{
   Print("EA（去授权版）启动，账户：", AccountNumber());

   string buttonName = "CloseAllButton";
   if(ObjectFind(buttonName) < 0)
   {
      ObjectCreate(buttonName, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, buttonName, OBJPROP_CORNER, CORNER_RIGHT_LOWER);
      ObjectSetInteger(0, buttonName, OBJPROP_XDISTANCE, 130);
      ObjectSetInteger(0, buttonName, OBJPROP_YDISTANCE, 50);
      ObjectSetInteger(0, buttonName, OBJPROP_XSIZE, 120);
      ObjectSetInteger(0, buttonName, OBJPROP_YSIZE, 25);
      ObjectSetString(0, buttonName, OBJPROP_TEXT, "一键平仓");
      ObjectSetInteger(0, buttonName, OBJPROP_COLOR, clrWhite);
      ObjectSetInteger(0, buttonName, OBJPROP_BGCOLOR, clrRed);
      ObjectSetInteger(0, buttonName, OBJPROP_BORDER_COLOR, clrDarkRed);
      ObjectSetInteger(0, buttonName, OBJPROP_FONTSIZE, 10);
      ObjectSetString(0, buttonName, OBJPROP_FONT, "Arial");
      ObjectSetInteger(0, buttonName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, buttonName, OBJPROP_BACK, false);
   }
   return(0);
}

//+------------------------------------------------------------------+
//| 反初始化                                                           |
//+------------------------------------------------------------------+
int deinit()
{
   ObjectDelete("CloseAllButton");
   return(0);
}

//+------------------------------------------------------------------+
//| 图表事件                                                           |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_CLICK && sparam == "CloseAllButton")
   {
      CloseAllOrders();
      ObjectSetInteger(0, "CloseAllButton", OBJPROP_STATE, false);
   }
}

//+------------------------------------------------------------------+
//| 主循环                                                             |
//+------------------------------------------------------------------+
int start()
{
   TimeOrder = IsTimeAllowed();
   修改止损();
   myCreateLabel("当前状态：去授权版运行中", "EAStatus", 0, 20, 20, 12, clrLime, CORNER_LEFT_LOWER);

   int total = CountMyOrders();
   hasPosition = (total > 0);

   double stepPoints = CalcStepPoints(total);
   double tpPoints   = CalcTpPoints(total);

   if(lastBarTime == Time[0])
      return(0);
   lastBarTime = Time[0];

   if(total == 0)
   {
      TryOpenFirstOrder();
      return(0);
   }

   if(total < MaxTrades)
      TryAddGridOrder(stepPoints);

   UpdateAveragePriceAndTP(tpPoints);
   return(0);
}

bool IsTimeAllowed()
{
   if(!是否开启时段限制)
      return true;

   datetime now = (时间模式 == 电脑时间) ? TimeLocal() : TimeCurrent();
   string d = TimeToStr(now, TIME_DATE);
   datetime st = StrToTime(d + " " + 开始时间);
   datetime et = StrToTime(d + " " + 结束时间);

   if(st <= et)
      return (now >= st && now <= et);
   return (now >= st || now <= et);
}

int CountMyOrders()
{
   int c = 0;
   for(int i=OrdersTotal()-1; i>=0; i--)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol()==Symbol() && OrderMagicNumber()==MagicNumber && (OrderType()==OP_BUY || OrderType()==OP_SELL))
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

void TryOpenFirstOrder()
{
   if(!TimeOrder) return;

   double c2 = iClose(Symbol(), 0, 2);
   double c1 = iClose(Symbol(), 0, 1);
   double lot = NormalizeDouble(Lots, lotdecimal);

   if(c2 > c1)
   {
      if(iRSI(NULL, PERIOD_H1, 14, PRICE_CLOSE, 1) > RsiMinimum)
         SendOrder(OP_SELL, lot, "首单卖出");
   }
   else
   {
      if(iRSI(NULL, PERIOD_H1, 14, PRICE_CLOSE, 1) < RsiMaximum)
         SendOrder(OP_BUY, lot, "首单买入");
   }
}

void TryAddGridOrder(double stepPoints)
{
   double latestBuy = 0.0;
   double latestSell = 0.0;
   int buyTicket = -1, sellTicket = -1;

   for(int i=OrdersTotal()-1; i>=0; i--)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol()!=Symbol() || OrderMagicNumber()!=MagicNumber) continue;

      if(OrderType()==OP_BUY && OrderTicket()>buyTicket)
      {
         buyTicket = OrderTicket();
         latestBuy = OrderOpenPrice();
      }
      if(OrderType()==OP_SELL && OrderTicket()>sellTicket)
      {
         sellTicket = OrderTicket();
         latestSell = OrderOpenPrice();
      }
   }

   int total = CountMyOrders();
   double lot = NormalizeDouble(Lots * MathPow(LotExponent, total), lotdecimal);

   if(latestBuy > 0 && latestBuy - Ask >= stepPoints * Point && TimeOrder)
      SendOrder(OP_BUY, lot, "网格加仓买入");

   if(latestSell > 0 && Bid - latestSell >= stepPoints * Point && TimeOrder)
      SendOrder(OP_SELL, lot, "网格加仓卖出");
}

void UpdateAveragePriceAndTP(double tpPoints)
{
   double sumPriceLot = 0.0;
   double sumLot = 0.0;
   int side = -1;

   for(int i=OrdersTotal()-1; i>=0; i--)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol()!=Symbol() || OrderMagicNumber()!=MagicNumber) continue;
      if(OrderType()!=OP_BUY && OrderType()!=OP_SELL) continue;

      sumPriceLot += OrderOpenPrice() * OrderLots();
      sumLot += OrderLots();
      side = OrderType();
   }

   if(sumLot <= 0.0) return;
   avgPrice = NormalizeDouble(sumPriceLot / sumLot, Digits);

   double tp = 0.0;
   if(side == OP_BUY)
      tp = avgPrice + tpPoints * Point;
   else if(side == OP_SELL)
      tp = avgPrice - tpPoints * Point;

   for(int j=OrdersTotal()-1; j>=0; j--)
   {
      if(!OrderSelect(j, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol()!=Symbol() || OrderMagicNumber()!=MagicNumber) continue;
      if(OrderType()!=OP_BUY && OrderType()!=OP_SELL) continue;

      OrderModify(OrderTicket(), OrderOpenPrice(), OrderStopLoss(), tp, 0, clrYellow);
   }
}

int SendOrder(int type, double lot, string comment)
{
   RefreshRates();
   double price = (type==OP_BUY) ? Ask : Bid;

   if(!TimeOrder) return -1;

   int ticket = OrderSend(Symbol(), type, lot, price, slip, 0, 0, comment, MagicNumber, 0, clrNONE);
   if(ticket < 0)
      Print("下单失败: ", GetLastError(), "，类型=", type, "，手数=", lot);
   else
      Print("下单成功，ticket=", ticket, "，", comment);
   return ticket;
}

void CloseAllOrders()
{
   int total = OrdersTotal();
   int closed = 0;

   for(int i = total - 1; i >= 0; i--)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol() || OrderMagicNumber() != MagicNumber) continue;

      bool result = false;
      if(OrderType() == OP_BUY)
         result = OrderClose(OrderTicket(), OrderLots(), Bid, slip, clrBlue);
      else if(OrderType() == OP_SELL)
         result = OrderClose(OrderTicket(), OrderLots(), Ask, slip, clrRed);

      if(result)
      {
         closed++;
         Print("订单 #", OrderTicket(), " 已平仓");
      }
      else
      {
         Print("平仓订单 #", OrderTicket(), " 失败，错误代码: ", GetLastError());
      }
      Sleep(100);
   }

   if(closed > 0)
      Alert("一键平仓完成，共平仓 ", closed, " 个订单");
   else
      Alert("没有可平仓的订单");
}

void myCreateLabel(string str="mylabel", string ID="def_la1", long chartid=0, int xdis=20, int ydis=20, int fontsize=12, color clr=clrRed, int corner=CORNER_LEFT_UPPER)
{
   if(ObjectFind(chartid, ID) < 0)
      ObjectCreate(chartid, ID, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(chartid, ID, OBJPROP_XDISTANCE, xdis);
   ObjectSetInteger(chartid, ID, OBJPROP_YDISTANCE, ydis);
   ObjectSetString(chartid, ID, OBJPROP_FONT, "Trebuchet MS");
   ObjectSetInteger(chartid, ID, OBJPROP_FONTSIZE, fontsize);
   ObjectSetInteger(chartid, ID, OBJPROP_CORNER, corner);
   ObjectSetString(chartid, ID, OBJPROP_TOOLTIP, "\n");
   ObjectSetString(chartid, ID, OBJPROP_TEXT, str);
   ObjectSetInteger(chartid, ID, OBJPROP_COLOR, clr);
}

void 修改止损()
{
   int total = OrdersTotal();
   for(int cnt = total - 1; cnt >= 0; cnt--)
   {
      if(!OrderSelect(cnt, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol()!=Symbol() || OrderMagicNumber()!=MagicNumber) continue;
      if(OrderStopLoss()!=0) continue;

      bool ok = false;
      if(OrderType()==OP_BUY)
      {
         double sl = OrderOpenPrice() - 止损点数 * MarketInfo(OrderSymbol(), MODE_POINT);
         ok = OrderModify(OrderTicket(), OrderOpenPrice(), sl, OrderTakeProfit(), 0, clrGreen);
      }
      else if(OrderType()==OP_SELL)
      {
         double sl2 = OrderOpenPrice() + 止损点数 * MarketInfo(OrderSymbol(), MODE_POINT);
         ok = OrderModify(OrderTicket(), OrderOpenPrice(), sl2, OrderTakeProfit(), 0, clrGreen);
      }

      if(ok)
         Print("单号：", OrderTicket(), " 修改止损成功");
      else
         Print("单号：", OrderTicket(), " 修改止损失败：", GetLastError());
   }
}
