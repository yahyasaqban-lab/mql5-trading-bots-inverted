//+------------------------------------------------------------------+
//|                                  RSI_Martingale_Inverted_EA.mq5  |
//|                                    Dragon Assistant - Yahya      |
//|                                         Created: 2026-05-10      |
//|   INVERTED: Counter-intuitive RSI strategy + Yahya Direction Rule|
//|   - Original BUY zone (RSI<30 → cross up)  →  INVERTED BUY       |
//|   - Original SELL zone (RSI>70 → cross down) → INVERTED SELL     |
//|   - Close BUY at RSI 70, Close SELL at RSI 30                    |
//|   - Yahya Rule: SL hit = keep same direction                     |
//|   - Yahya Rule: Profit = flip direction                          |
//+------------------------------------------------------------------+
#property copyright "Dragon Assistant"
#property link      ""
#property version   "1.00"
#property strict

//--- Input Parameters
input int      RSI_Period = 14;           // RSI Period
input double   InitialLot = 0.01;         // Initial Lot Size
input double   Multiplier = 2.0;          // Lot Multiplier on Loss
input double   MaxLot = 10.0;             // Maximum Lot Size
input int      RSI_Oversold = 30;         // RSI Oversold Level
input int      RSI_Overbought = 70;       // RSI Overbought Level
input int      RSI_BuyTrigger = 31;       // RSI Cross-Above Trigger
input int      RSI_SellTrigger = 69;      // RSI Cross-Below Trigger
input int      RSI_ResetLevel = 40;       // RSI Reset for Re-entry
input int      RSI_ResetLevelSell = 60;   // RSI Reset for Re-entry (sell zone)
input int      MagicNumber = 654321;      // Magic Number
input int      Slippage = 30;             // Max Slippage (points)

//--- Global Variables
int rsiHandle;
double rsiBuffer[];
double prevRSI = 0;
double currentRSI = 0;

//--- State flags: we keep the same flag names but their roles are INVERTED
bool buyAllowed = true;        // Can place new buy signal
bool sellAllowed = true;       // Can place new sell signal
bool wasBelow30 = false;       // RSI visited oversold → preps for INVERTED BUY entry
bool wasAbove70 = false;       // RSI visited overbought → preps for INVERTED SELL entry
bool buyResetDone = false;     // RSI touched reset level after a sell
bool sellResetDone = false;    // RSI touched reset level after a buy

//--- Martingale tracking
double lastBuyLot = 0;
double lastSellLot = 0;
bool lastBuyWasLoss = false;
bool lastSellWasLoss = false;

//--- YAHYA RULE: direction flip tracking
// lastBuyOutcome / lastSellOutcome:
//   0 = no outcome yet
//   1 = closed with PROFIT → flip direction next time
//   2 = closed with SL hit → keep same direction
//   3 = closed with loss (no SL) → keep same direction
int    lastBuyOutcome    = 0;
int    lastSellOutcome   = 0;

//--- Track whether a position existed last tick (to detect closure)
bool   hadBuyPos  = false;
bool   hadSellPos = false;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   rsiHandle = iRSI(_Symbol, PERIOD_CURRENT, RSI_Period, PRICE_CLOSE);
   if(rsiHandle == INVALID_HANDLE)
   {
      Print("Error creating RSI indicator!");
      return(INIT_FAILED);
   }
   ArraySetAsSeries(rsiBuffer, true);

   Print("========================================");
   Print("RSI Martingale INVERTED EA initialized");
   Print("MagicNumber: ", MagicNumber);
   Print("INVERTED signals + Yahya Direction Rule");
   Print("  → BUY  when RSI < 30 then crosses above 31");
   Print("  → SELL when RSI > 70 then crosses below 69");
   Print("  → Close BUY at RSI 70, Close SELL at RSI 30");
   Print("  → Profit on close → FLIP direction");
   Print("  → SL hit on close  → KEEP direction");
   Print("========================================");

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(rsiHandle != INVALID_HANDLE)
      IndicatorRelease(rsiHandle);
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   if(CopyBuffer(rsiHandle, 0, 0, 3, rsiBuffer) < 3)
      return;

   prevRSI    = rsiBuffer[1];
   currentRSI = rsiBuffer[0];

   // Detect closed positions & apply Yahya rule
   DetectClosedPositions();

   // Update state
   CheckPositions();
   UpdateStateFlags();
   CheckBuySignal();
   CheckSellSignal();
   CheckExitSignals();
}

//+------------------------------------------------------------------+
//| Detect closed positions & apply Yahya direction rule             |
//+------------------------------------------------------------------+
void DetectClosedPositions()
{
   bool currHasBuy  = false;
   bool currHasSell = false;

   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      long t = PositionGetInteger(POSITION_TYPE);
      if(t == POSITION_TYPE_BUY)      currHasBuy  = true;
      else if(t == POSITION_TYPE_SELL) currHasSell = true;
   }

   //--- BUY position just closed?
   if(hadBuyPos && !currHasBuy)
   {
      int outcome = GetLastCloseReason(POSITION_TYPE_BUY);
      lastBuyOutcome = outcome;
      if(outcome == 1)
         Print("Yahya Rule: BUY closed with PROFIT → will FLIP on next BUY signal");
      else if(outcome == 2)
         Print("Yahya Rule: BUY closed by SL → will KEEP direction on next BUY signal");
      else
         Print("Yahya Rule: BUY closed (no SL) → will KEEP direction on next BUY signal");
   }

   //--- SELL position just closed?
   if(hadSellPos && !currHasSell)
   {
      int outcome = GetLastCloseReason(POSITION_TYPE_SELL);
      lastSellOutcome = outcome;
      if(outcome == 1)
         Print("Yahya Rule: SELL closed with PROFIT → will FLIP on next SELL signal");
      else if(outcome == 2)
         Print("Yahya Rule: SELL closed by SL → will KEEP direction on next SELL signal");
      else
         Print("Yahya Rule: SELL closed (no SL) → will KEEP direction on next SELL signal");
   }

   hadBuyPos  = currHasBuy;
   hadSellPos = currHasSell;
}

//+------------------------------------------------------------------+
//| Get reason of last close for a direction                         |
//| Returns: 1 = profit (TP/flip), 2 = SL hit (keep), 3 = other      |
//+------------------------------------------------------------------+
int GetLastCloseReason(ENUM_POSITION_TYPE posType)
{
   // Look through recent history deals for our symbol & magic
   HistorySelect(TimeCurrent() - 3600, TimeCurrent());

   double totalProfit = 0;
   bool   hitSL = false;

   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
   {
      ulong dt = HistoryDealGetTicket(i);
      if(dt == 0) continue;
      if(HistoryDealGetString(dt, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(dt, DEAL_MAGIC) != MagicNumber) continue;

      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(dt, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
         continue;

      long dealType = HistoryDealGetInteger(dt, DEAL_TYPE);
      ENUM_POSITION_TYPE dType = POSITION_TYPE_BUY;
      if(dealType == DEAL_TYPE_SELL) dType = POSITION_TYPE_SELL;

      if(dType != posType) continue; // skip opposite direction

      double profit = HistoryDealGetDouble(dt, DEAL_PROFIT);
      totalProfit += profit;
   }

   // Now re-scan to check DEAL_REASON for the most recent OUT deal
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
   {
      ulong dt = HistoryDealGetTicket(i);
      if(dt == 0) continue;
      if(HistoryDealGetString(dt, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(dt, DEAL_MAGIC) != MagicNumber) continue;

      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(dt, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
         continue;

      long dealType = HistoryDealGetInteger(dt, DEAL_TYPE);
      ENUM_POSITION_TYPE dType = POSITION_TYPE_BUY;
      if(dealType == DEAL_TYPE_SELL) dType = POSITION_TYPE_SELL;

      if(dType != posType) continue;

      ENUM_DEAL_REASON reason = (ENUM_DEAL_REASON)HistoryDealGetInteger(dt, DEAL_REASON);
      if(reason == DEAL_REASON_SL)
         hitSL = true;

      break; // only check the most recent OUT deal
   }

   if(totalProfit > 0)
      return 1; // profit → flip
   if(hitSL)
      return 2; // SL hit → keep
   return 3; // loss (no SL) → keep
}

//+------------------------------------------------------------------+
//| Update state tracking flags                                      |
//+------------------------------------------------------------------+
void UpdateStateFlags()
{
   //--- Track overbought visits (for INVERTED SELL signals)
   if(currentRSI > RSI_Overbought)
      wasAbove70 = true;

   //--- Track oversold visits (for INVERTED BUY signals)
   if(currentRSI < RSI_Oversold)
      wasBelow30 = true;

   //--- Reset for sell re-entry: RSI comes back to 60 after a SELL was placed
   if(currentRSI <= RSI_ResetLevelSell && !sellAllowed)
      sellResetDone = true;

   //--- Reset for buy re-entry: RSI comes back to 40 after a BUY was placed
   if(currentRSI >= RSI_ResetLevel && !buyAllowed)
      buyResetDone = true;

   //--- Re-arm sell signal: after sell was closed + reset, RSI goes above 70 again
   if(sellResetDone && currentRSI > RSI_Overbought)
   {
      wasAbove70    = true;
      sellAllowed   = true;
      sellResetDone = false;
   }

   //--- Re-arm buy signal: after buy was closed + reset, RSI goes below 30 again
   if(buyResetDone && currentRSI < RSI_Oversold)
   {
      wasBelow30   = true;
      buyAllowed   = true;
      buyResetDone = false;
   }
}

//+------------------------------------------------------------------+
//| Check for buy signal — INVERTED                                  |
//| Entry: RSI was below 30, now crosses above 31                    |
//| Yahya Rule: if lastBuyOutcome=1 (profit) skip & flip to sell    |
//+------------------------------------------------------------------+
void CheckBuySignal()
{
   if(!wasBelow30 || !sellAllowed)
      return;

   if(prevRSI > RSI_BuyTrigger || currentRSI <= RSI_BuyTrigger)
      return;

   // --- RSI crossed above trigger ---

   // Yahya Rule: last buy closed with profit → don't buy, sell instead
   if(lastBuyOutcome == 1)
   {
      Print("Yahya Rule: last BUY profit → FLIP direction → opening SELL instead");
      double lot = CalculateSellLotSize();
      if(OpenSell(lot))
      {
         wasAbove70  = false;
         buyAllowed  = false;
         lastBuyOutcome = 0; // consumed
         lastSellOutcome = 0;
         Print("INVERTED SELL opened (via flip) at RSI=", currentRSI, " Lot=", lot);
      }
      return;
   }

   // Normal inverted BUY
   double lotSize = CalculateBuyLotSize();
   if(OpenBuy(lotSize))
   {
      wasBelow30 = false;
      sellAllowed = false;
      lastBuyOutcome  = 0;
      lastSellOutcome = 0;
      Print("INVERTED BUY opened at RSI=", currentRSI, " Lot=", lotSize);
   }
}

//+------------------------------------------------------------------+
//| Check for sell signal — INVERTED                                 |
//| Entry: RSI was above 70, now crosses below 69                    |
//| Yahya Rule: if lastSellOutcome=1 (profit) skip & flip to buy    |
//+------------------------------------------------------------------+
void CheckSellSignal()
{
   if(!wasAbove70 || !buyAllowed)
      return;

   if(prevRSI < RSI_SellTrigger || currentRSI >= RSI_SellTrigger)
      return;

   // --- RSI crossed below trigger ---

   // Yahya Rule: last sell closed with profit → don't sell, buy instead
   if(lastSellOutcome == 1)
   {
      Print("Yahya Rule: last SELL profit → FLIP direction → opening BUY instead");
      double lot = CalculateBuyLotSize();
      if(OpenBuy(lot))
      {
         wasBelow30   = false;
         sellAllowed  = false;
         lastSellOutcome = 0; // consumed
         lastBuyOutcome  = 0;
         Print("INVERTED BUY opened (via flip) at RSI=", currentRSI, " Lot=", lot);
      }
      return;
   }

   // Normal inverted SELL
   double lotSize = CalculateSellLotSize();
   if(OpenSell(lotSize))
   {
      wasAbove70  = false;
      buyAllowed  = false;
      lastSellOutcome = 0;
      lastBuyOutcome  = 0;
      Print("INVERTED SELL opened at RSI=", currentRSI, " Lot=", lotSize);
   }
}

//+------------------------------------------------------------------+
//| Check for exit signals                                           |
//+------------------------------------------------------------------+
void CheckExitSignals()
{
   // Close BUY positions when RSI hits overbought (70)
   if(currentRSI >= RSI_Overbought)
      CloseAllBuys();

   // Close SELL positions when RSI hits oversold (30)
   if(currentRSI <= RSI_Oversold)
      CloseAllSells();
}

//+------------------------------------------------------------------+
//| Calculate buy lot size with martingale                           |
//+------------------------------------------------------------------+
double CalculateBuyLotSize()
{
   double lot = InitialLot;
   if(lastBuyWasLoss && lastBuyLot > 0)
      lot = lastBuyLot * Multiplier;
   if(lot > MaxLot)
      lot = MaxLot;

   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLotAllowed = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   lot = MathFloor(lot / lotStep) * lotStep;
   lot = MathMax(lot, minLot);
   lot = MathMin(lot, maxLotAllowed);
   return lot;
}

//+------------------------------------------------------------------+
//| Calculate sell lot size with martingale                          |
//+------------------------------------------------------------------+
double CalculateSellLotSize()
{
   double lot = InitialLot;
   if(lastSellWasLoss && lastSellLot > 0)
      lot = lastSellLot * Multiplier;
   if(lot > MaxLot)
      lot = MaxLot;

   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLotAllowed = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   lot = MathFloor(lot / lotStep) * lotStep;
   lot = MathMax(lot, minLot);
   lot = MathMin(lot, maxLotAllowed);
   return lot;
}

//+------------------------------------------------------------------+
//| Open buy position                                                |
//+------------------------------------------------------------------+
bool OpenBuy(double lot)
{
   MqlTradeRequest request = {};
   MqlTradeResult  result  = {};

   request.action    = TRADE_ACTION_DEAL;
   request.symbol    = _Symbol;
   request.volume    = lot;
   request.type      = ORDER_TYPE_BUY;
   request.price     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   request.deviation = Slippage;
   request.magic     = MagicNumber;
   request.comment   = "RSI Martingale INVERTED";
   request.type_filling = ORDER_FILLING_IOC;

   if(!OrderSend(request, result))
   {
      Print("OrderSend BUY error: ", GetLastError());
      return false;
   }
   if(result.retcode != TRADE_RETCODE_DONE && result.retcode != TRADE_RETCODE_PLACED)
   {
      Print("OrderSend BUY failed, retcode=", result.retcode);
      return false;
   }

   lastBuyLot = lot;
   return true;
}

//+------------------------------------------------------------------+
//| Open sell position                                               |
//+------------------------------------------------------------------+
bool OpenSell(double lot)
{
   MqlTradeRequest request = {};
   MqlTradeResult  result  = {};

   request.action    = TRADE_ACTION_DEAL;
   request.symbol    = _Symbol;
   request.volume    = lot;
   request.type      = ORDER_TYPE_SELL;
   request.price     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   request.deviation = Slippage;
   request.magic     = MagicNumber;
   request.comment   = "RSI Martingale INVERTED";
   request.type_filling = ORDER_FILLING_IOC;

   if(!OrderSend(request, result))
   {
      Print("OrderSend SELL error: ", GetLastError());
      return false;
   }
   if(result.retcode != TRADE_RETCODE_DONE && result.retcode != TRADE_RETCODE_PLACED)
   {
      Print("OrderSend SELL failed, retcode=", result.retcode);
      return false;
   }

   lastSellLot = lot;
   return true;
}

//+------------------------------------------------------------------+
//| Close all buy positions                                          |
//+------------------------------------------------------------------+
void CloseAllBuys()
{
   double totalProfit = 0;
   double totalLots   = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      if(PositionGetInteger(POSITION_TYPE) != POSITION_TYPE_BUY) continue;

      totalProfit += PositionGetDouble(POSITION_PROFIT);
      totalLots   += PositionGetDouble(POSITION_VOLUME);
      ClosePosition(ticket);
   }

   if(totalLots > 0)
   {
      if(totalProfit < 0)
      {
         lastBuyWasLoss = true;
         Print("BUY cycle closed with LOSS: ", totalProfit,
               " → next lot: ", (lastBuyLot > 0 ? lastBuyLot * Multiplier : InitialLot));
      }
      else
      {
         lastBuyWasLoss = false;
         lastBuyLot     = 0;
         Print("BUY cycle closed with PROFIT: ", totalProfit);
      }
   }
}

//+------------------------------------------------------------------+
//| Close all sell positions                                         |
//+------------------------------------------------------------------+
void CloseAllSells()
{
   double totalProfit = 0;
   double totalLots   = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      if(PositionGetInteger(POSITION_TYPE) != POSITION_TYPE_SELL) continue;

      totalProfit += PositionGetDouble(POSITION_PROFIT);
      totalLots   += PositionGetDouble(POSITION_VOLUME);
      ClosePosition(ticket);
   }

   if(totalLots > 0)
   {
      if(totalProfit < 0)
      {
         lastSellWasLoss = true;
         Print("SELL cycle closed with LOSS: ", totalProfit,
               " → next lot: ", (lastSellLot > 0 ? lastSellLot * Multiplier : InitialLot));
      }
      else
      {
         lastSellWasLoss = false;
         lastSellLot     = 0;
         Print("SELL cycle closed with PROFIT: ", totalProfit);
      }
   }
}

//+------------------------------------------------------------------+
//| Close position by ticket                                         |
//+------------------------------------------------------------------+
bool ClosePosition(ulong ticket)
{
   MqlTradeRequest request = {};
   MqlTradeResult  result  = {};

   if(!PositionSelectByTicket(ticket))
      return false;

   request.action     = TRADE_ACTION_DEAL;
   request.position   = ticket;
   request.symbol     = PositionGetString(POSITION_SYMBOL);
   request.volume     = PositionGetDouble(POSITION_VOLUME);
   request.deviation  = Slippage;
   request.magic      = MagicNumber;
   request.type_filling = ORDER_FILLING_IOC;

   if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
   {
      request.type  = ORDER_TYPE_SELL;
      request.price = SymbolInfoDouble(request.symbol, SYMBOL_BID);
   }
   else
   {
      request.type  = ORDER_TYPE_BUY;
      request.price = SymbolInfoDouble(request.symbol, SYMBOL_ASK);
   }

   if(!OrderSend(request, result))
   {
      Print("Close position error: ", GetLastError());
      return false;
   }
   return (result.retcode == TRADE_RETCODE_DONE);
}

//+------------------------------------------------------------------+
//| Check existing positions (debug logging)                         |
//+------------------------------------------------------------------+
void CheckPositions()
{
   int buyCount  = 0;
   int sellCount = 0;

   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
         buyCount++;
      else if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL)
         sellCount++;
   }

   static int lastBuyCount  = 0;
   static int lastSellCount = 0;

   if(buyCount != lastBuyCount || sellCount != lastSellCount)
   {
      Print("Positions - BUY:", buyCount, " SELL:", sellCount, " RSI:", DoubleToString(currentRSI, 2));
      lastBuyCount  = buyCount;
      lastSellCount = sellCount;
   }
}
//+------------------------------------------------------------------+
