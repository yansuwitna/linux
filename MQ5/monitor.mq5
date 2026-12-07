//+------------------------------------------------------------------+
//|                                            AccountMonitorEA.mq5  |
//|  Panel saldo/ekuiti/profit, lot & P/L Buy/Sell, tombol close,     |
//|  10 transaksi terakhir, notifikasi kedip + bunyi saat untung.     |
//+------------------------------------------------------------------+
#property copyright "AccountMonitorEA"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>

input bool   InpAllSymbols    = true;          // Hitung semua simbol (false = simbol chart saja)
input double InpProfitTarget  = 0.0;           // Notifikasi jika total profit > nilai ini
input string InpSoundFile     = "alert.wav";   // File suara (folder MT5\Sounds)
input int    InpSoundInterval = 3;             // Interval bunyi (detik)
input color  InpBlinkColor    = clrDarkGreen;  // Warna kedip
input int    InpX             = 10;            // Posisi X panel
input int    InpY             = 25;            // Posisi Y panel
input double InpLot           = 0.01;          // Lot awal (tombol 1)
input double InpMartingale    = 2.0;           // Pengali Martingale per tombol
input ulong  InpMagic         = 20261207;      // Magic number order
input bool   InpFlashTaskbar  = true;          // Taskbar MT5 ikut berkedip (perlu Allow DLL imports)
input double InpAutoCloseProfit = 10000.0;     // Nilai dasar target auto close (tombol N = N x nilai ini)
input bool   InpAutoCloseOn   = false;         // Auto close aktif saat EA dimulai

bool   g_autoClose = false;
double g_target    = 0;
int    g_targetIdx = 0;

#import "user32.dll"
int  FlashWindow(long hWnd, int bInvert);
long GetAncestor(long hWnd, uint gaFlags);
#import

void FlashTaskbar(bool on)
{
   if(!InpFlashTaskbar || !MQLInfoInteger(MQL_DLLS_ALLOWED)) return;
   long root = GetAncestor(ChartGetInteger(0, CHART_WINDOW_HANDLE), 2); // GA_ROOT
   if(root != 0) FlashWindow(root, on ? 1 : 0);
}

#define LOT_BTNS  10
#define HIST_ROWS 10
#define OPEN_ROWS 10

CTrade trade;
string PFX = "AMEA_";
bool   g_soundEnabled = true;
bool   g_blinkEnabled = true;
bool   g_blinkState   = false;
color  g_origBg;
datetime g_lastSound      = 0;
datetime g_lastHistUpdate = 0;

double LotForLevel(int idx) // idx 0..9
{
   double lot  = InpLot * MathPow(InpMartingale, idx);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step > 0) lot = MathRound(lot / step) * step;
   lot = MathMax(vmin, MathMin(vmax, lot));
   return NormalizeDouble(lot, 2);
}

//+------------------------------------------------------------------+
int OnInit()
{
   g_origBg = (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND);
   g_autoClose = InpAutoCloseOn;
   g_target    = InpAutoCloseProfit;
   CreatePanel();
   EventSetMillisecondTimer(500);
   UpdateHistory();
   UpdatePanel();
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   ChartSetInteger(0, CHART_COLOR_BACKGROUND, g_origBg);
   FlashTaskbar(false);
   ObjectsDeleteAll(0, PFX);
   ChartRedraw();
}

void OnTick()  { CheckAutoClose(); UpdatePanel(); }
void OnTrade() { UpdateHistory(); UpdatePanel(); }
void OnTimer()
{
   CheckAutoClose();
   if(TimeLocal() - g_lastHistUpdate >= 5) UpdateHistory();
   UpdatePanel();
   HandleAlert();
}

//+------------------------------------------------------------------+
void CreateLabel(string name, int x, int y, string text, color clr = clrWhite, int size = 10)
{
   string n = PFX + name;
   ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, size);
   ObjectSetString(0, n, OBJPROP_FONT, "Consolas");
   ObjectSetString(0, n, OBJPROP_TEXT, text);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
}

void CreateButton(string name, int x, int y, int w, int h, string text, color bg)
{
   string n = PFX + name;
   ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
   ObjectSetInteger(0, n, OBJPROP_STATE, false);
}

void CreatePanel()
{
   string bg = PFX + "BG";
   ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, InpX - 5);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, InpY - 5);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, 1120);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, 495);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'25,25,35');
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR, clrGray);
   ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);

   // 10 tombol BUY & 10 tombol SELL (lot martingale)
   int bx = InpX + 290;
   for(int i = 0; i < LOT_BTNS; i++)
   {
      string lt = DoubleToString(LotForLevel(i), 2);
      CreateButton("Buy_"  + IntegerToString(i), bx,      InpY + i * 28, 87, 24, "BUY "  + lt, clrRoyalBlue);
      CreateButton("Sell_" + IntegerToString(i), bx + 93, InpY + i * 28, 87, 24, "SELL " + lt, clrCrimson);
      string tp = Fmt(InpAutoCloseProfit * (i + 1));
      CreateButton("TP_" + IntegerToString(i), bx + 186, InpY + i * 28, 104, 24, "TP " + StringSubstr(tp, 0, StringLen(tp) - 3), clrDimGray);
   }

   int y = InpY, dy = 20;
   CreateLabel("Title",   InpX, y, "== ACCOUNT MONITOR ==", clrGold, 11); y += dy + 4;
   CreateLabel("Balance", InpX, y, ""); y += dy;
   CreateLabel("Equity",  InpX, y, ""); y += dy;
   CreateLabel("Profit",  InpX, y, ""); y += dy + 4;
   CreateLabel("BuyLot",  InpX, y, "", clrDodgerBlue); y += dy;
   CreateLabel("BuyPL",   InpX, y, "", clrDodgerBlue); y += dy;
   CreateLabel("SellLot", InpX, y, "", clrTomato); y += dy;
   CreateLabel("SellPL",  InpX, y, "", clrTomato); y += dy + 6;

   CreateButton("BtnCloseAll",  InpX,       y, 280, 24, "CLOSE ALL", clrFireBrick); y += 28;
   CreateButton("BtnCloseBuy",  InpX,       y, 137, 24, "CLOSE BUY", clrRoyalBlue);
   CreateButton("BtnCloseSell", InpX + 143, y, 137, 24, "CLOSE SELL", clrCrimson); y += 28;
   CreateButton("BtnSound",     InpX,       y, 137, 24, "", clrSeaGreen);
   CreateButton("BtnBlink",     InpX + 143, y, 137, 24, "", clrSeaGreen); y += 28;
   CreateButton("BtnAutoTP",    InpX,       y, 280, 24, "", clrDimGray); y += 28;
   CreateButton("BtnCloseProfit", InpX,     y, 280, 24, "CLOSE PROFIT", clrForestGreen);
   UpdateAlertButton();

   // Bagian kanan: transaksi yang sedang berjalan & 10 transaksi terakhir
   int rx = InpX + 595;
   int oy = InpY;
   CreateLabel("OpenTitle", rx, oy, "== TRANSAKSI BERJALAN ==", clrGold, 10); oy += 22;
   CreateLabel("OpenHdr",   rx, oy, "No Waktu       Simbol      Tipe    Lot            P/L", clrSilver, 9); oy += 18;
   for(int i = 0; i < OPEN_ROWS; i++)
      CreateLabel("Open_" + IntegerToString(i), rx, oy + i * 17, "-", clrDimGray, 9);
   oy += OPEN_ROWS * 17 + 5;
   CreateLabel("OpenTotal", rx, oy, "", clrSilver, 9);

   int hy = InpY + 250;
   CreateLabel("HistTitle", rx, hy, "== 10 TRANSAKSI TERAKHIR ==", clrGold, 10); hy += 22;
   CreateLabel("HistHdr",   rx, hy, "No Waktu       Simbol      Tipe    Lot            P/L", clrSilver, 9); hy += 18;
   for(int i = 0; i < HIST_ROWS; i++)
      CreateLabel("Hist_" + IntegerToString(i), rx, hy + i * 17, "-", clrDimGray, 9);
   hy += HIST_ROWS * 17 + 5;
   CreateLabel("HistTotal", rx, hy, "", clrSilver, 9);
}

void UpdateAlertButton()
{
   string s = PFX + "BtnSound", b = PFX + "BtnBlink", a = PFX + "BtnAutoTP";
   ObjectSetString(0, s, OBJPROP_TEXT, g_soundEnabled ? "BUNYI: ON" : "BUNYI: OFF");
   ObjectSetInteger(0, s, OBJPROP_BGCOLOR, g_soundEnabled ? clrSeaGreen : clrDimGray);
   ObjectSetString(0, b, OBJPROP_TEXT, g_blinkEnabled ? "KEDIP: ON" : "KEDIP: OFF");
   ObjectSetInteger(0, b, OBJPROP_BGCOLOR, g_blinkEnabled ? clrSeaGreen : clrDimGray);
   ObjectSetString(0, a, OBJPROP_TEXT, (g_autoClose ? "AUTO CLOSE: ON  @ " : "AUTO CLOSE: OFF @ ") + Fmt(g_target));
   for(int i = 0; i < LOT_BTNS; i++)
      ObjectSetInteger(0, PFX + "TP_" + IntegerToString(i), OBJPROP_BGCOLOR, i == g_targetIdx ? clrDarkOrange : clrDimGray);
   ObjectSetInteger(0, a, OBJPROP_BGCOLOR, g_autoClose ? clrDarkOrange : clrDimGray);
}

void CheckAutoClose()
{
   if(!g_autoClose) return;
   double bl, sl, bp, sp; int cnt;
   CalcPositions(bl, sl, bp, sp, cnt);
   if(cnt > 0 && (bp + sp) >= g_target)
   {
      Print("Auto close: profit ", Fmt(bp + sp), " >= target ", Fmt(g_target));
      ClosePositions(-1);
   }
}

//+------------------------------------------------------------------+
bool PosMatch()
{
   return InpAllSymbols || PositionGetString(POSITION_SYMBOL) == _Symbol;
}

void CalcPositions(double &buyLot, double &sellLot, double &buyPL, double &sellPL, int &count)
{
   buyLot = sellLot = buyPL = sellPL = 0; count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0 || !PosMatch()) continue;
      double pl = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      double v  = PositionGetDouble(POSITION_VOLUME);
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) { buyLot += v; buyPL += pl; }
      else                                                      { sellLot += v; sellPL += pl; }
      count++;
   }
}

void SetText(string name, string text, color clr = clrNONE)
{
   ObjectSetString(0, PFX + name, OBJPROP_TEXT, text);
   if(clr != clrNONE) ObjectSetInteger(0, PFX + name, OBJPROP_COLOR, clr);
}

color PLColor(double v) { return v > 0 ? clrLime : (v < 0 ? clrRed : clrWhite); }

string Fmt(double v) // 1234567.891 -> 1,234,567.89
{
   string s   = DoubleToString(MathAbs(v), 2);
   int    dot = StringFind(s, ".");
   string ip  = StringSubstr(s, 0, dot), dp = StringSubstr(s, dot);
   string out = "";
   int n = StringLen(ip);
   for(int i = 0; i < n; i++)
   {
      if(i > 0 && (n - i) % 3 == 0) out += ",";
      out += StringSubstr(ip, i, 1);
   }
   return (v < 0 ? "-" : "") + out + dp;
}

string PadR(string s, int len)
{
   int n = StringLen(s);
   if(n > len) return StringSubstr(s, 0, len);
   for(int i = n; i < len; i++) s += " ";
   return s;
}

string PadL(string s, int len)
{
   int n = StringLen(s);
   if(n >= len) return s;
   string p = "";
   for(int i = n; i < len; i++) p += " ";
   return p + s;
}

void UpdateHistory()
{
   g_lastHistUpdate = TimeLocal();
   datetime toTime = (TimeCurrent() > TimeLocal() ? TimeCurrent() : TimeLocal()) + 86400;
   if(!HistorySelect(0, toTime)) return;

   int total = HistoryDealsTotal();
   int found = 0, wins = 0, losses = 0;
   double sumPL = 0;

   for(int i = total - 1; i >= 0 && found < HIST_ROWS; i--)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;

      long entry = HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT && entry != DEAL_ENTRY_OUT_BY) continue;

      long type = HistoryDealGetInteger(ticket, DEAL_TYPE);
      if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL) continue;

      string sym = HistoryDealGetString(ticket, DEAL_SYMBOL);
      if(!InpAllSymbols && sym != _Symbol) continue;

      double vol = HistoryDealGetDouble(ticket, DEAL_VOLUME);
      double pl  = HistoryDealGetDouble(ticket, DEAL_PROFIT)
                 + HistoryDealGetDouble(ticket, DEAL_SWAP)
                 + HistoryDealGetDouble(ticket, DEAL_COMMISSION)
                 + HistoryDealGetDouble(ticket, DEAL_FEE);
      datetime dt = (datetime)HistoryDealGetInteger(ticket, DEAL_TIME);

      // Deal penutupan berlawanan dengan arah posisi (SELL menutup BUY, BUY menutup SELL)
      string dir = (type == DEAL_TYPE_SELL) ? "BUY " : "SELL";
      string ts  = TimeToString(dt, TIME_DATE | TIME_MINUTES);
      string tm  = StringSubstr(ts, 8, 2) + "/" + StringSubstr(ts, 5, 2) + " " + StringSubstr(ts, 11, 5);
      string pls = (pl > 0 ? "+" : "") + Fmt(pl);
      string row = PadL(IntegerToString(found + 1), 2) + " "
                 + tm + " "
                 + PadR(sym, 11) + " "
                 + dir + " "
                 + PadL(DoubleToString(vol, 2), 6) + " "
                 + PadL(pls, 14);

      SetText("Hist_" + IntegerToString(found), row, PLColor(pl));
      sumPL += pl;
      if(pl > 0) wins++;
      else if(pl < 0) losses++;
      found++;
   }

   for(int i = found; i < HIST_ROWS; i++)
      SetText("Hist_" + IntegerToString(i), (i == 0 && found == 0) ? "Belum ada riwayat transaksi" : "-", clrDimGray);

   string sumStr = (sumPL > 0 ? "+" : "") + Fmt(sumPL);
   SetText("HistTotal",
           "Total (" + IntegerToString(found) + " trx) : " + sumStr
           + "  |  Win: " + IntegerToString(wins)
           + "  Loss: " + IntegerToString(losses),
           found > 0 ? PLColor(sumPL) : clrSilver);
}

void UpdateOpenPositions()
{
   int shown = 0, totalOpen = 0;
   double sumPL = 0, sumVol = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0 || !PosMatch()) continue;

      string   sym = PositionGetString(POSITION_SYMBOL);
      long     tp  = PositionGetInteger(POSITION_TYPE);
      double   vol = PositionGetDouble(POSITION_VOLUME);
      double   pl  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      datetime dt  = (datetime)PositionGetInteger(POSITION_TIME);

      sumPL += pl;
      sumVol += vol;
      totalOpen++;

      if(shown < OPEN_ROWS)
      {
         string dir = (tp == POSITION_TYPE_BUY) ? "BUY " : "SELL";
         string ts  = TimeToString(dt, TIME_DATE | TIME_MINUTES);
         string tm  = StringSubstr(ts, 8, 2) + "/" + StringSubstr(ts, 5, 2) + " " + StringSubstr(ts, 11, 5);
         string pls = (pl > 0 ? "+" : "") + Fmt(pl);
         string row = PadL(IntegerToString(shown + 1), 2) + " "
                    + tm + " "
                    + PadR(sym, 11) + " "
                    + dir + " "
                    + PadL(DoubleToString(vol, 2), 6) + " "
                    + PadL(pls, 14);
         SetText("Open_" + IntegerToString(shown), row, PLColor(pl));
         shown++;
      }
   }

   for(int i = shown; i < OPEN_ROWS; i++)
      SetText("Open_" + IntegerToString(i), (i == 0 && totalOpen == 0) ? "Tidak ada transaksi berjalan" : "-", clrDimGray);

   string sumStr = (sumPL > 0 ? "+" : "") + Fmt(sumPL);
   SetText("OpenTotal",
           "Total (" + IntegerToString(totalOpen) + " pos) : " + sumStr
           + "  |  Lot: " + DoubleToString(sumVol, 2),
           totalOpen > 0 ? PLColor(sumPL) : clrSilver);
}

void UpdatePanel()
{
   double bl, sl, bp, sp; int cnt;
   CalcPositions(bl, sl, bp, sp, cnt);
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   double total = bp + sp;

   SetText("Balance", "Saldo     : " + Fmt(AccountInfoDouble(ACCOUNT_BALANCE)) + " " + cur);
   SetText("Equity",  "Ekuiti    : " + Fmt(AccountInfoDouble(ACCOUNT_EQUITY)) + " " + cur);
   SetText("Profit",  "Total P/L : " + Fmt(total) + " (" + IntegerToString(cnt) + " posisi)", PLColor(total));
   SetText("BuyLot",  "Lot Buy   : " + Fmt(bl));
   SetText("BuyPL",   "P/L Buy   : " + Fmt(bp), PLColor(bp));
   SetText("SellLot", "Lot Sell  : " + Fmt(sl));
   SetText("SellPL",  "P/L Sell  : " + Fmt(sp), PLColor(sp));
   UpdateOpenPositions();
   ChartRedraw();
}

//+------------------------------------------------------------------+
void HandleAlert()
{
   double bl, sl, bp, sp; int cnt;
   CalcPositions(bl, sl, bp, sp, cnt);
   bool profitable = (cnt > 0 && (bp + sp) > InpProfitTarget);

   if(profitable && g_soundEnabled && TimeLocal() - g_lastSound >= InpSoundInterval)
   {
      PlaySound(InpSoundFile);
      g_lastSound = TimeLocal();
   }

   if(profitable && g_blinkEnabled)
   {
      g_blinkState = !g_blinkState;
      ChartSetInteger(0, CHART_COLOR_BACKGROUND, g_blinkState ? InpBlinkColor : g_origBg);
      FlashTaskbar(true);
   }
   else if(g_blinkState)
   {
      g_blinkState = false;
      ChartSetInteger(0, CHART_COLOR_BACKGROUND, g_origBg);
      FlashTaskbar(false);
   }
}

//+------------------------------------------------------------------+
void ClosePositions(int type) // -1 semua, POSITION_TYPE_BUY / SELL
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PosMatch()) continue;
      if(type != -1 && PositionGetInteger(POSITION_TYPE) != type) continue;
      if(!trade.PositionClose(ticket))
         Print("Gagal close #", ticket, " err=", trade.ResultRetcode(), " ", trade.ResultRetcodeDescription());
   }
}

void CloseProfitPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PosMatch()) continue;
      double pl = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(pl <= 0) continue;
      if(!trade.PositionClose(ticket))
         Print("Gagal close profit #", ticket, " err=", trade.ResultRetcode(), " ", trade.ResultRetcodeDescription());
   }
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id != CHARTEVENT_OBJECT_CLICK) return;

   if(StringFind(sparam, PFX + "Buy_") == 0 || StringFind(sparam, PFX + "Sell_") == 0)
   {
      bool isBuy = StringFind(sparam, PFX + "Buy_") == 0;
      int  idx   = (int)StringToInteger(StringSubstr(sparam, StringLen(PFX + (isBuy ? "Buy_" : "Sell_"))));
      double lot = LotForLevel(idx);
      trade.SetExpertMagicNumber(InpMagic);
      bool ok = isBuy ? trade.Buy(lot, _Symbol, 0, 0, 0, "AMEA L" + IntegerToString(idx + 1))
                      : trade.Sell(lot, _Symbol, 0, 0, 0, "AMEA L" + IntegerToString(idx + 1));
      if(!ok) Print("Gagal ", isBuy ? "BUY " : "SELL ", lot, " err=", trade.ResultRetcode(), " ", trade.ResultRetcodeDescription());
   }

   if(sparam == PFX + "BtnCloseAll") ClosePositions(-1);
   else if(sparam == PFX + "BtnCloseBuy")  ClosePositions(POSITION_TYPE_BUY);
   else if(sparam == PFX + "BtnCloseSell") ClosePositions(POSITION_TYPE_SELL);
   else if(sparam == PFX + "BtnCloseProfit") CloseProfitPositions();
   else if(StringFind(sparam, PFX + "TP_") == 0)
   {
      g_targetIdx = (int)StringToInteger(StringSubstr(sparam, StringLen(PFX + "TP_")));
      g_target    = InpAutoCloseProfit * (g_targetIdx + 1);
      UpdateAlertButton();
   }
   else if(sparam == PFX + "BtnAutoTP")
   {
      g_autoClose = !g_autoClose;
      UpdateAlertButton();
   }
   else if(sparam == PFX + "BtnSound")
   {
      g_soundEnabled = !g_soundEnabled;
      if(!g_soundEnabled) PlaySound(NULL);
      UpdateAlertButton();
   }
   else if(sparam == PFX + "BtnBlink")
   {
      g_blinkEnabled = !g_blinkEnabled;
      if(!g_blinkEnabled) { g_blinkState = false; ChartSetInteger(0, CHART_COLOR_BACKGROUND, g_origBg); FlashTaskbar(false); }
      UpdateAlertButton();
   }

   ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
   UpdatePanel();
}
//+------------------------------------------------------------------+
