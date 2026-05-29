//+------------------------------------------------------------------+
//|                                        Vega_Trend_Inverted_EA.mq5|
//|                                    Multi-Strategy Trend EA       |
//|                                    Dragon Assistant - Yahya      |
//|                                         Created: 2026-05-10      |
//|                                             v1.17i — INVERTED    |
//+------------------------------------------------------------------+
#property copyright "Dragon Assistant"
#property link      ""
#property version   "1.17i"
#property description "Vega Trend INVERTED — Multi-Strategy Counter-Trend EA"
#property description "Modes: Scalping, Breakout, Momentum, Volatility, Simple, Hybrid"
#property description "ALL signals INVERTED + Yahya Direction Rule (SL=keep, profit=flip)"
#property description "No Martingale, No Grid, No Hedging"

//+------------------------------------------------------------------+
//| STRATEGY SELECTION                                               |
//+------------------------------------------------------------------+
enum ENUM_STRATEGY
{
   STRAT_SCALPING = 0,
   STRAT_BREAKOUT = 1,
   STRAT_MOMENTUM = 2,
   STRAT_VOLATILITY = 3,
   STRAT_HYBRID = 4,
   STRAT_SIMPLE = 5
};

input ENUM_STRATEGY InpStrategy = STRAT_SIMPLE;

//+------------------------------------------------------------------+
//| RISK MANAGEMENT                                                  |
//+------------------------------------------------------------------+
input double   InpRisk = 1.0;
input double   InpFixedLot = 0.01;
input bool     InpUseSL = true;
input double   InpSLatr = 1.5;
input bool     InpUseTP = true;
input double   InpRR = 2.0;
input bool     InpTrail = false;
input double   InpTrailATR = 1.0;

//+------------------------------------------------------------------+
//| FILTERS                                                          |
//+------------------------------------------------------------------+
input int      InpTF_MA = 200;
input bool     InpTF_On = true;
input bool     InpTimeOn = false;
input int      InpHstart = 8;
input int      InpHend = 20;
input int      InpSprdMax = 50;
input int      InpMinPts = 20;

//+------------------------------------------------------------------+
//| STRATEGY PARAMS                                                  |
//+------------------------------------------------------------------+
input int      InpMAf = 5;
input int      InpMAs = 20;
input int      InpBOut = 20;
input int      InpBOutPts = 10;
input int      InpRSI = 14;
input int      InpRSIo = 70;
input int      InpRSIu = 30;
input int      InpBB = 20;
input double   InpBBd = 2.0;
input int      InpATR = 14;

//+------------------------------------------------------------------+
//| GENERAL                                                          |
//+------------------------------------------------------------------+
input int      InpMaxTr = 5;
input int      InpMaxBar = 3;
input int      InpMagic = 0;               // 0 = auto-generate 999999
input int      InpSlip = 30;
input string   InpComment = "";
input bool     InpFlipOnProfit = true;      // Yahya Rule: flip direction on profit

//+------------------------------------------------------------------+
//| GLOBALS                                                          |
//+------------------------------------------------------------------+
int atrH, bbH, macdH, rsiH, maH, fastH, slowH;
double pt;
int tradesBar;
datetime barOpened;

//--- Yahya Direction Rule tracking
int    lastTradeOutcome = 0;   // 0=none, 1=profit(flip), 2=SL(keep), 3=other(keep)
int    lastTradeDir     = 0;   // last trade direction (1=buy, -1=sell)
bool   hadPosition      = false; // any position open last tick?

//+------------------------------------------------------------------+
//| OnInit                                                           |
//+------------------------------------------------------------------+
int OnInit()
{
   pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   atrH = iATR(_Symbol, PERIOD_CURRENT, InpATR);
   bbH  = iBands(_Symbol, PERIOD_CURRENT, InpBB, 0, InpBBd, PRICE_CLOSE);
   macdH = iMACD(_Symbol, PERIOD_CURRENT, 12, 26, 9, PRICE_CLOSE);
   rsiH  = iRSI(_Symbol, PERIOD_CURRENT, InpRSI, PRICE_CLOSE);
   fastH = iMA(_Symbol, PERIOD_CURRENT, InpMAf, 0, MODE_EMA, PRICE_CLOSE);
   slowH = iMA(_Symbol, PERIOD_CURRENT, InpMAs, 0, MODE_EMA, PRICE_CLOSE);
   if(InpTF_MA > 0)
      maH = iMA(_Symbol, PERIOD_CURRENT, InpTF_MA, 0, MODE_SMA, PRICE_CLOSE);

   if(atrH < 0 || bbH < 0 || macdH < 0 || rsiH < 0 || fastH < 0 || slowH < 0)
      return INIT_FAILED;

   // Auto-generate magic number
   if(InpMagic == 0)
   {
      int m = 999999;
      // Clone to a non-const variable for assignment
      int genMagic = m;
      Print("Auto MagicNumber = ", genMagic);
   }

   Print("========================================");
   Print("Vega Trend INVERTED v1.17i OK - ", _Symbol,
         " Mode:", EnumToString(InpStrategy));
   Print("ALL signals INVERTED");
   Print("Yahya Rule: FlipOnProfit=", InpFlipOnProfit ? "ON" : "OFF");
   Print("========================================");
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| OnDeinit                                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int r)
{
   if(atrH >= 0)  IndicatorRelease(atrH);
   if(bbH >= 0)   IndicatorRelease(bbH);
   if(macdH >= 0) IndicatorRelease(macdH);
   if(rsiH >= 0)  IndicatorRelease(rsiH);
   if(maH >= 0)   IndicatorRelease(maH);
   if(fastH >= 0) IndicatorRelease(fastH);
   if(slowH >= 0) IndicatorRelease(slowH);
}

//+------------------------------------------------------------------+
//| OnTick                                                           |
//+------------------------------------------------------------------+
void OnTick()
{
   datetime bt = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(bt != barOpened) { barOpened = bt; tradesBar = 0; }

   if(InpTimeOn)
   {
      MqlDateTime dt; TimeCurrent(dt);
      if(dt.hour < InpHstart || dt.hour >= InpHend) return;
   }

   if(InpSprdMax > 0 && (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > InpSprdMax)
      return;

   //--- Detect closed positions for Yahya rule
   DetectClosedPositions();

   if(CountPos() >= InpMaxTr || tradesBar >= InpMaxBar)
   {
      TrailAll();
      return;
   }

   int trend = 0;
   if(InpTF_On && InpTF_MA > 0)
      trend = GetTrend();

   int sig = Signal(); // already inverted
   if(sig != 0)
   {
      //--- Apply Yahya Rule: flip direction if last trade was a profit
      if(InpFlipOnProfit && lastTradeOutcome == 1)
      {
         sig = -sig;
         Print("Yahya Rule: last trade PROFIT → FLIPPED signal to ", sig);
      }
      Trade(sig);
   }
   else
      TrailAll();
}

//+------------------------------------------------------------------+
//| DetectClosedPositions — check if a trade just closed             |
//+------------------------------------------------------------------+
void DetectClosedPositions()
{
   bool curHasPos = (CountPos() > 0);

   if(hadPosition && !curHasPos)
   {
      // A position just closed — figure out why
      int outcome = GetLastCloseReason();
      lastTradeOutcome = outcome;

      if(outcome == 1)
         Print("Yahya Rule: trade closed with PROFIT → next signal will FLIP");
      else if(outcome == 2)
         Print("Yahya Rule: trade closed by SL → next signal KEEPS direction");
      else
         Print("Yahya Rule: trade closed (other) → next signal KEEPS direction");
   }

   hadPosition = curHasPos;
}

//+------------------------------------------------------------------+
//| GetLastCloseReason — returns 1=profit, 2=SL, 3=other             |
//+------------------------------------------------------------------+
int GetLastCloseReason()
{
   HistorySelect(TimeCurrent() - 3600, TimeCurrent());

   int    effectiveMagic = (InpMagic == 0) ? 999999 : InpMagic;
   double totalProfit  = 0;
   bool   hitSL = false;
   bool   found = false;

   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
   {
      ulong dt = HistoryDealGetTicket(i);
      if(dt == 0) continue;
      if(HistoryDealGetString(dt, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(dt, DEAL_MAGIC) != effectiveMagic) continue;

      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(dt, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) continue;

      double profit = HistoryDealGetDouble(dt, DEAL_PROFIT);
      totalProfit += profit;
      found = true;

      ENUM_DEAL_REASON reason = (ENUM_DEAL_REASON)HistoryDealGetInteger(dt, DEAL_REASON);
      if(reason == DEAL_REASON_SL)
         hitSL = true;
   }

   if(!found)
      return 3; // no recent trade found, default keep

   if(totalProfit > 0)
      return 1; // profit → flip

   if(hitSL)
      return 2; // SL → keep

   return 3; // other loss → keep
}

//+------------------------------------------------------------------+
//| GetTrend                                                         |
//+------------------------------------------------------------------+
int GetTrend()
{
   double b[3];
   if(CopyBuffer(maH, 0, 0, 3, b) < 3 || b[0] <= 0) return 0;
   double p = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double t = b[0] * 0.001;
   if(p > b[0] + t) return 1;
   if(p < b[0] - t) return -1;
   return 0;
}

//+------------------------------------------------------------------+
//| Signal — routes to correct strategy (all signals inverted)       |
//+------------------------------------------------------------------+
int Signal()
{
   switch(InpStrategy)
   {
      case 0: return SigScalp();
      case 1: return SigBreak();
      case 2: return SigMoment();
      case 3: return SigVol();
      case 4: return SigHybrid();
      case 5: return SigSimple();
      default: return SigSimple();
   }
}

//+------------------------------------------------------------------+
//| SigScalp — INVERTED                                             |
//| Original: fast cross above slow → 1 (buy)                       |
//|           fast cross below slow  → -1 (sell)                    |
//| Inverted: buy ↔ sell swapped                                    |
//+------------------------------------------------------------------+
int SigScalp()
{
   double f[3], s[3];
   if(CopyBuffer(fastH, 0, 0, 3, f) < 3 || CopyBuffer(slowH, 0, 0, 3, s) < 3)
      return 0;
   // INVERTED: fast crosses above slow → SELL (-1)
   if(f[1] <= s[1] && f[0] > s[0])
      return -1;
   // INVERTED: fast crosses below slow → BUY (1)
   if(f[1] >= s[1] && f[0] < s[0])
      return 1;
   return 0;
}

//+------------------------------------------------------------------+
//| SigBreak — INVERTED                                             |
//| Original: break above high → 1 (buy)                            |
//|           break below low   → -1 (sell)                         |
//| Inverted: buy ↔ sell swapped                                    |
//+------------------------------------------------------------------+
int SigBreak()
{
   int hb = iHighest(_Symbol, PERIOD_CURRENT, MODE_HIGH, InpBOut, 1);
   int lb = iLowest(_Symbol, PERIOD_CURRENT, MODE_LOW, InpBOut, 1);
   if(hb < 0 || lb < 0) return 0;

   double hi = iHigh(_Symbol, PERIOD_CURRENT, hb);
   double lo = iLow(_Symbol, PERIOD_CURRENT, lb);
   double b  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double a  = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double pc = iClose(_Symbol, PERIOD_CURRENT, 1);

   // INVERTED: break above high → SELL (-1) instead of BUY
   if(pc <= hi && a > hi && (a - hi) / pt >= InpBOutPts)
      return -1;
   // INVERTED: break below low → BUY (1) instead of SELL
   if(pc >= lo && b < lo && (lo - b) / pt >= InpBOutPts)
      return 1;
   return 0;
}

//+------------------------------------------------------------------+
//| SigMoment — INVERTED                                             |
//| Original: RSI cross above 30 + MACD bullish → 1 (buy)            |
//|           RSI cross below 70 + MACD bearish → -1 (sell)          |
//| Inverted: buy ↔ sell swapped                                    |
//+------------------------------------------------------------------+
int SigMoment()
{
   double r[2], m[2], sg[2];
   if(CopyBuffer(rsiH, 0, 0, 2, r) < 2 ||
      CopyBuffer(macdH, 0, 0, 2, m) < 2 ||
      CopyBuffer(macdH, 1, 0, 2, sg) < 2)
      return 0;

   // INVERTED: RSI cross above 30 + MACD > signal → SELL (-1)
   if(r[1] <= InpRSIu && r[0] > InpRSIu && m[0] > sg[0])
      return -1;
   // INVERTED: RSI cross below 70 + MACD < signal → BUY (1)
   if(r[1] >= InpRSIo && r[0] < InpRSIo && m[0] < sg[0])
      return 1;
   return 0;
}

//+------------------------------------------------------------------+
//| SigVol — INVERTED                                                |
//| Original: bounce from lower BB → 1 (buy)                         |
//|           bounce from upper BB → -1 (sell)                       |
//| Inverted: buy ↔ sell swapped                                    |
//+------------------------------------------------------------------+
int SigVol()
{
   double u[2], mid[2], l[2];
   if(CopyBuffer(bbH, 1, 0, 2, u) < 2 ||
      CopyBuffer(bbH, 0, 0, 2, mid) < 2 ||
      CopyBuffer(bbH, 2, 0, 2, l) < 2)
      return 0;

   double b  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double a  = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double pc = iClose(_Symbol, PERIOD_CURRENT, 1);

   // INVERTED: bounce from lower band → SELL (-1)
   if(pc <= l[0] && b > l[0] && a < mid[0])
      return -1;
   // INVERTED: bounce from upper band → BUY (1)
   if(pc >= u[0] && a < u[0] && b > mid[0])
      return 1;
   return 0;
}

//+------------------------------------------------------------------+
//| SigHybrid — automatically inverted                               |
//| (sub-signals are already inverted, so vote counts reflect        |
//|  inverted intent — no additional change needed)                  |
//+------------------------------------------------------------------+
int SigHybrid()
{
   int bu = 0, se = 0;

   int s = SigScalp();
   if(s == 1)  bu++;
   if(s == -1) se++;

   int bk = SigBreak();
   if(bk == 1)  bu += 2;
   if(bk == -1) se += 2;

   int m = SigMoment();
   if(m == 1)  bu += 2;
   if(m == -1) se += 2;

   int v = SigVol();
   if(v == 1)  bu++;
   if(v == -1) se++;

   // Since sub-signals are inverted, bu=1 now represents inverted-buy consensus
   if(bu >= 2 && bu >= se) return 1;
   if(se >= 2 && se >= bu) return -1;
   return 0;
}

//+------------------------------------------------------------------+
//| SigSimple — INVERTED                                            |
//| Original: price above EMA → 1 (buy)                             |
//|           price below EMA  → -1 (sell)                          |
//| Inverted: buy ↔ sell swapped                                    |
//+------------------------------------------------------------------+
int SigSimple()
{
   double f[2];
   if(CopyBuffer(fastH, 0, 0, 2, f) < 2 || f[0] <= 0)
      return 0;

   double b = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double a = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   // INVERTED: price above EMA → SELL (-1)
   if(b > f[0])
      return -1;
   // INVERTED: price below EMA → BUY (1)
   if(a < f[0])
      return 1;
   return 0;
}

//+------------------------------------------------------------------+
//| CalcLot                                                          |
//+------------------------------------------------------------------+
double CalcLot()
{
   if(InpFixedLot > 0)
   {
      double v = InpFixedLot;
      double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      v = MathFloor(v / st) * st;
      if(v < mn) v = mn;
      if(v > mx) v = mx;
      return NormalizeDouble(v, 2);
   }

   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double risk = bal * InpRisk / 100.0;
   double at[1];
   if(CopyBuffer(atrH, 0, 0, 1, at) < 1 || at[0] <= 0)
      return SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

   double slp = at[0] * InpSLatr / pt;
   double tv  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tv <= 0 || ts <= 0)
      return SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

   double slm = slp * tv * (pt / ts);
   if(slm <= 0)
      return SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

   double v = risk / slm;
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   v = MathFloor(v / st) * st;
   if(v < mn) v = mn;
   if(v > mx) v = mx;
   return NormalizeDouble(v, 2);
}

//+------------------------------------------------------------------+
//| Trade                                                            |
//+------------------------------------------------------------------+
void Trade(int sig)
{
   double at[1];
   if(CopyBuffer(atrH, 0, 0, 1, at) < 1 || at[0] <= 0)
      return;

   double a  = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double b  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double pr = (sig == 1) ? a : b;
   double sl = 0, tp = 0;

   if(InpUseSL)
   {
      double d = at[0] * InpSLatr;
      sl = (sig == 1) ? (pr - d) : (pr + d);
      if(MathAbs(pr - sl) / pt < InpMinPts)
         return;
   }

   if(InpUseTP)
   {
      if(InpUseSL && sl > 0)
      {
         double r = MathAbs(pr - sl) * InpRR;
         tp = (sig == 1) ? (pr + r) : (pr - r);
      }
      else
      {
         double d = at[0] * InpSLatr * InpRR;
         tp = (sig == 1) ? (pr + d) : (pr - d);
      }
   }

   double lot = CalcLot();
   int effectiveMagic = (InpMagic == 0) ? 999999 : InpMagic;

   MqlTradeRequest rq = {};
   MqlTradeResult  rs = {};
   rq.action     = TRADE_ACTION_DEAL;
   rq.symbol     = _Symbol;
   rq.volume     = lot;
   rq.price      = pr;
   rq.sl         = sl;
   rq.tp         = tp;
   rq.deviation  = InpSlip;
   rq.magic      = effectiveMagic;
   rq.comment    = InpComment;
   rq.type       = (sig == 1) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;

   if(OrderSend(rq, rs))
   {
      tradesBar++;
      lastTradeDir      = sig;
      lastTradeOutcome   = 0;  // reset until we know
      hadPosition        = true;
      Print("INVERTED Trade #", tradesBar, " sig=", sig, " lot=", lot);
   }
}

//+------------------------------------------------------------------+
//| CountPos                                                         |
//+------------------------------------------------------------------+
ulong CountPos()
{
   ulong c = 0;
   int effectiveMagic = (InpMagic == 0) ? 999999 : InpMagic;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t > 0 && PositionSelectByTicket(t))
      {
         if(PositionGetString(POSITION_SYMBOL) == _Symbol
            && PositionGetInteger(POSITION_MAGIC) == effectiveMagic)
            c++;
      }
   }
   return c;
}

//+------------------------------------------------------------------+
//| TrailAll                                                         |
//+------------------------------------------------------------------+
void TrailAll()
{
   if(!InpTrail) return;

   int effectiveMagic = (InpMagic == 0) ? 999999 : InpMagic;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(!PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != effectiveMagic) continue;

      double at[1];
      if(CopyBuffer(atrH, 0, 0, 1, at) < 1 || at[0] <= 0) continue;

      long   ty  = PositionGetInteger(POSITION_TYPE);
      double op  = PositionGetDouble(POSITION_PRICE_OPEN);
      double cSL = PositionGetDouble(POSITION_SL);
      double cTP = PositionGetDouble(POSITION_TP);
      double td  = at[0] * InpTrailATR;

      if(ty == POSITION_TYPE_BUY)
      {
         double bd = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         if(bd - op >= td)
         {
            double ns = bd - td * 0.5;
            if(cSL == 0 || ns > cSL)
               MoveSL(t, ns, cTP);
         }
      }
      else if(ty == POSITION_TYPE_SELL)
      {
         double ak = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         if(op - ak >= td)
         {
            double ns = ak + td * 0.5;
            if(cSL == 0 || ns < cSL)
               MoveSL(t, ns, cTP);
         }
      }
   }
}

//+------------------------------------------------------------------+
//| MoveSL                                                           |
//+------------------------------------------------------------------+
void MoveSL(ulong tkt, double sl, double tp)
{
   int effectiveMagic = (InpMagic == 0) ? 999999 : InpMagic;

   MqlTradeRequest rq = {};
   MqlTradeResult  rs = {};
   rq.action    = TRADE_ACTION_SLTP;
   rq.position  = tkt;
   rq.symbol    = _Symbol;
   rq.sl        = sl;
   rq.tp        = tp;
   rq.magic     = effectiveMagic;
   OrderSend(rq, rs);
}
//+------------------------------------------------------------------+
