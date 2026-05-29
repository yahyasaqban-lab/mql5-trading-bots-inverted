# MQL5 Trading Bots — INVERTED

> **Counter-intuitive Expert Advisors for MetaTrader 5**

These EAs take standard trading strategies and INVERT them — buying when the original says sell, selling when the original says buy. They also implement **Yahya's Direction Rule**: a dynamic flip system based on trade outcomes.

---

## 🧠 What "Inverted" Means

Standard trading wisdom:
- RSI oversold → buy (expecting mean reversion up)
- EMA crossover bullish → buy (trend following)
- Breakout above resistance → buy (momentum)

**Inverted trading:**
- RSI oversold → **sell** (betting it stays down)
- EMA crossover bullish → **sell** (fade the trend)
- Breakout above resistance → **sell** (fade the breakout)

Basically: if the textbook says "long", we go **short**. If it says "short", we go **long**.

## 💡 Yahya's Direction Rule

After inversion, there's an additional stateful rule that dynamically flips direction:

| Trade Outcome | Next Action |
|---------------|-------------|
| **Profit** | 🔄 FLIP direction |
| **Stop Loss hit** | ➡️ KEEP same direction |
| **Loss (no SL)** | ➡️ KEEP same direction |

### Why?

This creates a **momentum-adaptive** system:
- Winning trades suggest the current direction is working → try the opposite next
- Stop-loss hits suggest a false signal → stick with the current direction
- Regular losses → maintain direction (market might be ranging)

---

## 📂 Files

### `RSI_Martingale_Inverted_EA.mq5`
- **Base strategy:** RSI oversold/overbought with martingale lot sizing
- **Inverted behavior:**
  - BUY when RSI < 30 then crosses above 31 (original buy zone, but also entry from oversold)
  - SELL when RSI > 70 then crosses below 69 (original sell zone)
  - Close BUY at RSI 70
  - Close SELL at RSI 30
- **Martingale:** Doubles lot size after losses (configurable)
- **MagicNumber:** 654321
- **Comment:** "RSI Martingale INVERTED"

### `Vega_Trend_Inverted_EA.mq5`
- **Base strategy:** Multi-strategy trend EA (6 modes)
- **Inverted behavior:** All 6 signal functions produce opposite signals
  - `SigScalp` — EMA cross → opposite
  - `SigBreak` — Breakout → fade
  - `SigMoment` — RSI+MACD momentum → opposite
  - `SigVol` — Bollinger Band bounce → opposite
  - `SigHybrid` — Vote-based composite → auto-inverted through sub-signals
  - `SigSimple` — Price vs EMA → opposite
- **MagicNumber:** 0 → auto-generates 999999
- **Comment:** "Vega Trend INVERTED"
- **No martingale, no grid, no hedging**

---

## 🚀 Quick Start

1. Copy the `.mq5` files to your MT5 `Experts/` folder
2. Copy the `.set` files to your MT5 `Presets/` folder
3. Compile in MetaEditor (F7)
4. Attach to chart and load the appropriate `.set` preset

---

## ⚙️ Key Inputs

### Both EAs
| Parameter | Description |
|-----------|-------------|
| `MagicNumber` | Unique ID to avoid conflicts with other EAs |
| `InpFlipOnProfit` *(Vega only)* | Enable/disable Yahya's direction flip rule |

### RSI Martingale Inverted
| Parameter | Default | Description |
|-----------|---------|-------------|
| `Multiplier` | 2.0 | Lot multiplier after loss |
| `MaxLot` | 10.0 | Maximum lot size cap |
| `RSI_Period` | 14 | RSI calculation period |

### Vega Trend Inverted
| Parameter | Default | Description |
|-----------|---------|-------------|
| `InpStrategy` | SIMPLE | Trading mode (SCALPING/BREAKOUT/MOMENTUM/VOLATILITY/HYBRID/SIMPLE) |
| `InpRisk` | 1.0 | Risk per trade (percentage of balance) |
| `InpFixedLot` | 0.01 | Fixed lot size (overrides risk-based sizing if > 0) |

---

## 📁 Setfiles

The `setfiles/` directory contains presets optimized for the INVERTED strategy:
- `breakout.set` — Fade the breakout mode
- `gold_scalp.set` — Gold-optimized scalping (inverted)
- `hybrid.set` — Multi-strategy voting (inverted)
- `momentum.set` — Anti-momentum / reversal mode
- `volatility.set` — Bollinger Band bounce (inverted)

> ⚠️ These setfiles are copies of the original Vega Trend presets. You may want to re-optimize for the inverted signal logic.

---

## ⚠️ Disclaimer

Trading involves substantial risk of loss. These EAs are experimental "counter-intuitive" strategies. Backtest thoroughly before live deployment. Past performance does not guarantee future results.

---

## 🔗 Related

- Original RSI Martingale EA
- Original Vega Trend EA v1.17
- [MQL5 Documentation](https://www.mql5.com/en/docs)

---

*Dragon Assistant — 2026*
