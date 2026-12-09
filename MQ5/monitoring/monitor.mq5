//+------------------------------------------------------------------+
//|                                            AccountMonitorEA.mq5  |
//|  Panel saldo/ekuiti/profit, lot & P/L Buy/Sell, tombol close,     |
//|  10 transaksi terakhir, notifikasi kedip + bunyi saat untung.     |
//+------------------------------------------------------------------+
#property copyright "AccountMonitorEA"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>

input bool   InpAllSymbols    = false;         // Hitung semua simbol (false = simbol chart saja)
input bool   InpFilterMagic   = true;          // Filter berdasarkan Magic Number (isolasi per grafik)
input double InpModal         = 1000000000.0;  // Modal awal akun
input double InpProfitMultiplier = 1.0;        // Pengali keuntungan (misal 0.01 untuk akun cent)
input double InpProfitTarget  = 0.0;           // Notifikasi jika total profit > nilai ini
input string InpSoundFile     = "alert.wav";   // File suara (folder MT5\Sounds)
input int    InpSoundInterval = 3;             // Interval bunyi (detik)
input color  InpBlinkColor    = clrDarkGreen;  // Warna kedip
input bool   InpShowPanel     = true;          // Tampilkan Panel Info Grafik
input int    InpX             = 200;           // Posisi X panel
input int    InpY             = 25;            // Posisi Y panel
input double InpLot           = 0.01;          // Lot awal (tombol 1)
input double InpMartingale    = 2.0;           // Pengali Martingale per tombol
input int    InpMaxMartingale = 100;           // Jumlah maksimal Martingale auto trade (seterusnya pakai lot terakhir)
input ulong  InpMagic         = 20261207;      // Magic number order
input bool   InpFlashTaskbar  = false;         // Taskbar MT5 ikut berkedip (perlu Allow DLL imports)
input double InpAutoCloseProfit = 10000.0;     // Nilai dasar target auto close (tombol N = N x nilai ini)
input double InpAutoCloseLoss   = 0.0;         // Batas kerugian auto close semua transaksi (0 = nonaktif)
input bool   InpAutoCloseOn   = true;          // Auto close aktif saat EA dimulai
input bool   InpAutoTradeOn   = false;         // Auto trade aktif saat EA dimulai
input int    InpBBPeriod      = 20;            // Periode Bollinger Bands
input double InpBBDev         = 2.0;           // Deviasi Bollinger Bands
input int    InpWPRPeriod     = 1;             // Periode Williams %R
input double InpWPROverbought = -20.0;         // Level Overbought WPR (SELL)
input double InpWPROversold   = -80.0;         // Level Oversold WPR (BUY)
input ENUM_TIMEFRAMES InpWebTF1 = PERIOD_M1;   // Timeframe Grafik Web 1
input ENUM_TIMEFRAMES InpWebTF2 = PERIOD_M5;   // Timeframe Grafik Web 2
input ENUM_TIMEFRAMES InpWebTF3 = PERIOD_M15;  // Timeframe Grafik Web 3
input double InpAutoDistance   = 300.0;        // Jarak antar transaksi otomatis (poin)
input bool   InpAutoStrongOnly = false;        // Auto trade hanya saat STRONG (false = ANALISA BUY/SELL)

bool   g_autoClose = false;
bool   g_autoTrade = false;
double g_target    = 0;
int    g_targetIdx = 0;
int    g_hBB       = INVALID_HANDLE;
int    g_hWPR      = INVALID_HANDLE;
ENUM_TIMEFRAMES g_webTF[3];
int    g_hBB_Web[3]  = {INVALID_HANDLE, INVALID_HANDLE, INVALID_HANDLE};
int    g_hWPR_Web[3] = {INVALID_HANDLE, INVALID_HANDLE, INVALID_HANDLE};

// Uncomment baris di bawah jika ingin mengaktifkan kedip taskbar di Windows (tidak didukung di Strategy Tester / Linux)
// #define USE_DLL_FLASH

#ifdef USE_DLL_FLASH
#import "user32.dll"
int  FlashWindow(long hWnd, int bInvert);
long GetAncestor(long hWnd, uint gaFlags);
#import
#endif

void FlashTaskbar(bool on)
{
#ifdef USE_DLL_FLASH
   if(!InpFlashTaskbar || !MQLInfoInteger(MQL_DLLS_ALLOWED)) return;
   long root = GetAncestor(ChartGetInteger(0, CHART_WINDOW_HANDLE), 2); // GA_ROOT
   if(root != 0) FlashWindow(root, on ? 1 : 0);
#endif
}

#define LOT_BTNS  10
#define HIST_ROWS 10
#define OPEN_ROWS 10

CTrade trade;
string PFX = "AMEA_";
bool   g_soundEnabled = true;
bool   g_blinkEnabled = true;
bool   g_blinkState   = false;
bool   g_minimized    = false;
color  g_origBg;
datetime g_lastSound      = 0;
datetime g_lastHistUpdate = 0;
datetime g_lastWebExport  = 0;

string JsonEsc(string s)
{
   StringReplace(s, "\\", "\\\\");
   StringReplace(s, "\"", "\\\"");
   return s;
}

string BuildCandlesJson(ENUM_TIMEFRAMES tf, int hBB, int hWPR, int digits)
{
   string out = "[";
   MqlRates rates[];
   ArraySetAsSeries(rates, false);
   int bars = CopyRates(_Symbol, tf, 0, 60, rates);
   if(bars > 0 && hBB != INVALID_HANDLE && hWPR != INVALID_HANDLE)
   {
      double cMid[], cUp[], cLow[], cWpr[];
      ArraySetAsSeries(cMid, false);
      ArraySetAsSeries(cUp,  false);
      ArraySetAsSeries(cLow, false);
      ArraySetAsSeries(cWpr, false);
      int nM = CopyBuffer(hBB,  0, 0, bars, cMid);
      int nU = CopyBuffer(hBB,  1, 0, bars, cUp);
      int nL = CopyBuffer(hBB,  2, 0, bars, cLow);
      int nW = CopyBuffer(hWPR, 0, 0, bars, cWpr);
      int n  = MathMin(bars, MathMin(MathMin(nM, nU), MathMin(nL, nW)));
      for(int i = 0; i < n; i++)
      {
         string ts = TimeToString(rates[i].time, TIME_MINUTES);
         if(i > 0) out += ",";
         out += "[\"" + ts + "\","
            + DoubleToString(rates[i].open,  digits) + ","
            + DoubleToString(rates[i].high,  digits) + ","
            + DoubleToString(rates[i].low,   digits) + ","
            + DoubleToString(rates[i].close, digits) + ","
            + DoubleToString(cUp[i],  digits) + ","
            + DoubleToString(cMid[i], digits) + ","
            + DoubleToString(cLow[i], digits) + ","
            + DoubleToString(cWpr[i], 2) + "]";
      }
   }
   return out + "]";
}

void ExportWebState()
{
   double bl, sl, bp, sp; int cnt;
   CalcPositions(bl, sl, bp, sp, cnt);
   string cur   = AccountInfoString(ACCOUNT_CURRENCY);
   double bal   = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq    = AccountInfoDouble(ACCOUNT_EQUITY);
   double total = bp + sp;

   // Analisa BB & WPR
   string bbTxt = "Menunggu data...", wprTxt = "Menunggu data...", mainTxt = "WAIT / NETRAL";
   string bbTone = "neutral", wprTone = "neutral", mainTone = "neutral";
   double bbLowVal = 0, bbUpVal = 0, wprVal = 0;
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(g_hBB != INVALID_HANDLE && g_hWPR != INVALID_HANDLE)
   {
      double bbMid[1], bbUp[1], bbLow[1], wpr[1];
      if(CopyBuffer(g_hBB, 0, 0, 1, bbMid) > 0 && CopyBuffer(g_hBB, 1, 0, 1, bbUp) > 0 &&
         CopyBuffer(g_hBB, 2, 0, 1, bbLow) > 0 && CopyBuffer(g_hWPR, 0, 0, 1, wpr) > 0)
      {
         double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         bbLowVal = bbLow[0]; bbUpVal = bbUp[0]; wprVal = wpr[0];
         int bbSig = 0, wprSig = 0;
         if(price <= bbLow[0])      { bbSig =  1; bbTxt = "BUY (Lower Band)";  bbTone = "buy"; }
         else if(price >= bbUp[0])  { bbSig = -1; bbTxt = "SELL (Upper Band)"; bbTone = "sell"; }
         else if(price < bbMid[0])  { bbTxt = "NETRAL (Bawah Mid)"; }
         else if(price > bbMid[0])  { bbTxt = "NETRAL (Atas Mid)"; }
         else                       { bbTxt = "NETRAL"; }

         if(wpr[0] <= InpWPROversold)        { wprSig =  1; wprTxt = "BUY (Oversold)";    wprTone = "buy"; }
         else if(wpr[0] >= InpWPROverbought) { wprSig = -1; wprTxt = "SELL (Overbought)"; wprTone = "sell"; }
         else                                { wprTxt = "NETRAL"; }

         if(bbSig == 1 && wprSig == 1)           { mainTxt = "STRONG BUY";  mainTone = "strong_buy"; }
         else if(bbSig == -1 && wprSig == -1)    { mainTxt = "STRONG SELL"; mainTone = "strong_sell"; }
         else if((bbSig == 1 || wprSig == 1) && bbSig != -1 && wprSig != -1)
                                                 { mainTxt = "ANALISA: BUY";  mainTone = "buy"; }
         else if((bbSig == -1 || wprSig == -1) && bbSig != 1 && wprSig != 1)
                                                 { mainTxt = "ANALISA: SELL"; mainTone = "sell"; }
      }
   }

   // Transaksi berjalan
   string openJson = "[";
   int openShown = 0, openTotal = 0;
   double openPL = 0, openVol = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0 || !PosMatch()) continue;
      string   sym = PositionGetString(POSITION_SYMBOL);
      long     tp  = PositionGetInteger(POSITION_TYPE);
      double   vol = PositionGetDouble(POSITION_VOLUME);
      double   op  = PositionGetDouble(POSITION_PRICE_OPEN);
      double   pl  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      datetime dt  = (datetime)PositionGetInteger(POSITION_TIME);
      openPL += pl; openVol += vol; openTotal++;
      if(openShown < OPEN_ROWS)
      {
         string ts = TimeToString(dt, TIME_DATE | TIME_MINUTES);
         string tm = StringSubstr(ts, 8, 2) + "/" + StringSubstr(ts, 5, 2) + " " + StringSubstr(ts, 11, 5);
         if(openShown > 0) openJson += ",";
         openJson += "{\"no\":" + IntegerToString(openShown + 1)
                   + ",\"time\":\"" + tm + "\""
                   + ",\"symbol\":\"" + JsonEsc(sym) + "\""
                   + ",\"type\":\"" + (tp == POSITION_TYPE_BUY ? "BUY" : "SELL") + "\""
                   + ",\"lot\":" + DoubleToString(vol, 2)
                   + ",\"price\":" + DoubleToString(op, digits)
                   + ",\"pl\":" + DoubleToString(pl, 2) + "}";
         openShown++;
      }
   }
   openJson += "]";

   // 10 transaksi terakhir
   string histJson = "[";
   int histFound = 0, wins = 0, losses = 0;
   double histPL = 0;
   datetime toTime = (TimeCurrent() > TimeLocal() ? TimeCurrent() : TimeLocal()) + 86400;
   if(HistorySelect(0, toTime))
   {
      int htot = HistoryDealsTotal();
      for(int i = htot - 1; i >= 0 && histFound < HIST_ROWS; i--)
      {
         ulong ticket = HistoryDealGetTicket(i);
         if(ticket == 0) continue;
         long entry = HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT && entry != DEAL_ENTRY_OUT_BY) continue;
         long type = HistoryDealGetInteger(ticket, DEAL_TYPE);
         if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL) continue;
         string sym = HistoryDealGetString(ticket, DEAL_SYMBOL);
         if(!DealMatch(ticket)) continue;
         double vol = HistoryDealGetDouble(ticket, DEAL_VOLUME);
         double pl  = HistoryDealGetDouble(ticket, DEAL_PROFIT) + HistoryDealGetDouble(ticket, DEAL_SWAP)
                    + HistoryDealGetDouble(ticket, DEAL_COMMISSION) + HistoryDealGetDouble(ticket, DEAL_FEE);
         datetime dt = (datetime)HistoryDealGetInteger(ticket, DEAL_TIME);
         string ts = TimeToString(dt, TIME_DATE | TIME_MINUTES);
         string tm = StringSubstr(ts, 8, 2) + "/" + StringSubstr(ts, 5, 2) + " " + StringSubstr(ts, 11, 5);
         if(histFound > 0) histJson += ",";
         histJson += "{\"no\":" + IntegerToString(histFound + 1)
                   + ",\"time\":\"" + tm + "\""
                   + ",\"symbol\":\"" + JsonEsc(sym) + "\""
                   + ",\"type\":\"" + (type == DEAL_TYPE_SELL ? "BUY" : "SELL") + "\""
                   + ",\"lot\":" + DoubleToString(vol, 2)
                   + ",\"pl\":" + DoubleToString(pl, 2) + "}";
         histPL += pl;
         if(pl > 0) wins++; else if(pl < 0) losses++;
         histFound++;
      }
   }
   histJson += "]";

   string lotsJson = "[", tpsJson = "[";
   for(int i = 0; i < LOT_BTNS; i++)
   {
      if(i > 0) { lotsJson += ","; tpsJson += ","; }
      lotsJson += DoubleToString(LotForLevel(i), 2);
      tpsJson  += DoubleToString(InpAutoCloseProfit * (i + 1), 2);
   }
   lotsJson += "]"; tpsJson += "]";

   // Data 3 grafik web sesuai input timeframe (hanya tampil di web)
   string chartsJson = "[";
   for(int c = 0; c < 3; c++)
   {
      string tfName = EnumToString(g_webTF[c]);
      StringReplace(tfName, "PERIOD_", "");
      if(c > 0) chartsJson += ",";
      chartsJson += "{\"tf\":\"" + tfName + "\",\"candles\":"
                  + BuildCandlesJson(g_webTF[c], g_hBB_Web[c], g_hWPR_Web[c], digits) + "}";
   }
   chartsJson += "]";

   string json = "{"
      + "\"updated\":\"" + TimeToString(TimeLocal(), TIME_DATE | TIME_SECONDS) + "\","
      + "\"symbol\":\"" + JsonEsc(_Symbol) + "\","
      + "\"timeframe\":\"" + EnumToString(_Period) + "\","
      + "\"digits\":" + IntegerToString(digits) + ","
      + "\"bid\":" + DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_BID), digits) + ","
      + "\"charts\":" + chartsJson + ","
      + "\"currency\":\"" + JsonEsc(cur) + "\","
      + "\"balance\":" + DoubleToString(bal, 2) + ","
      + "\"equity\":" + DoubleToString(eq, 2) + ","
      + "\"modal\":" + DoubleToString(InpModal, 2) + ","
      + "\"profit_multiplier\":" + DoubleToString(InpProfitMultiplier, 4) + ","
      + "\"real_profit\":" + DoubleToString((bal - InpModal) * InpProfitMultiplier, 2) + ","
      + "\"total_pl\":" + DoubleToString(total, 2) + ","
      + "\"pos_count\":" + IntegerToString(cnt) + ","
      + "\"buy_lot\":" + DoubleToString(bl, 2) + ","
      + "\"buy_pl\":" + DoubleToString(bp, 2) + ","
      + "\"sell_lot\":" + DoubleToString(sl, 2) + ","
      + "\"sell_pl\":" + DoubleToString(sp, 2) + ","
      + "\"sound_on\":" + (g_soundEnabled ? "true" : "false") + ","
      + "\"blink_on\":" + (g_blinkEnabled ? "true" : "false") + ","
      + "\"auto_close\":" + (g_autoClose ? "true" : "false") + ","
      + "\"target\":" + DoubleToString(g_target, 2) + ","
      + "\"target_idx\":" + IntegerToString(g_targetIdx) + ","
      + "\"lot_levels\":" + lotsJson + ","
      + "\"tp_levels\":" + tpsJson + ","
      + "\"analysis\":{"
         + "\"bb_period\":" + IntegerToString(InpBBPeriod) + ","
         + "\"bb_dev\":" + DoubleToString(InpBBDev, 1) + ","
         + "\"bb_text\":\"" + JsonEsc(bbTxt) + "\","
         + "\"bb_low\":\"" + DoubleToString(bbLowVal, digits) + "\","
         + "\"bb_up\":\"" + DoubleToString(bbUpVal, digits) + "\","
         + "\"bb_tone\":\"" + bbTone + "\","
         + "\"wpr_period\":" + IntegerToString(InpWPRPeriod) + ","
         + "\"wpr_text\":\"" + JsonEsc(wprTxt) + "\","
         + "\"wpr_val\":" + DoubleToString(wprVal, 2) + ","
         + "\"wpr_tone\":\"" + wprTone + "\","
         + "\"signal\":\"" + JsonEsc(mainTxt) + "\","
         + "\"signal_tone\":\"" + mainTone + "\""
      + "},"
      + "\"open_positions\":" + openJson + ","
      + "\"open_total_count\":" + IntegerToString(openTotal) + ","
      + "\"open_total_pl\":" + DoubleToString(openPL, 2) + ","
      + "\"open_total_lot\":" + DoubleToString(openVol, 2) + ","
      + "\"history\":" + histJson + ","
      + "\"hist_count\":" + IntegerToString(histFound) + ","
      + "\"hist_pl\":" + DoubleToString(histPL, 2) + ","
      + "\"hist_wins\":" + IntegerToString(wins) + ","
      + "\"hist_losses\":" + IntegerToString(losses)
      + "}";

   int fh = FileOpen("monitor_web_state.json", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh != INVALID_HANDLE)
   {
      FileWriteString(fh, json);
      FileClose(fh);
   }
   g_lastWebExport = TimeLocal();
}

void ProcessWebCommands()
{
   if(!FileIsExist("monitor_web_cmd.txt", FILE_COMMON)) return;
   int fh = FileOpen("monitor_web_cmd.txt", FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh == INVALID_HANDLE) return;
   string cmd = "";
   if(!FileIsEnding(fh)) cmd = FileReadString(fh);
   FileClose(fh);
   FileDelete("monitor_web_cmd.txt", FILE_COMMON);

   StringTrimLeft(cmd);
   StringTrimRight(cmd);
   if(cmd == "") return;

   if(StringFind(cmd, "BUY:") == 0 || StringFind(cmd, "SELL:") == 0)
   {
      bool isBuy = (StringFind(cmd, "BUY:") == 0);
      int  idx   = (int)StringToInteger(StringSubstr(cmd, isBuy ? 4 : 5));
      if(idx >= 0 && idx < LOT_BTNS)
      {
         double lot = LotForLevel(idx);
         trade.SetExpertMagicNumber(InpMagic);
         bool ok = isBuy ? trade.Buy(lot, _Symbol, 0, 0, 0, "AMEA L" + IntegerToString(idx + 1))
                         : trade.Sell(lot, _Symbol, 0, 0, 0, "AMEA L" + IntegerToString(idx + 1));
         if(!ok) Print("Web gagal ", isBuy ? "BUY " : "SELL ", lot, " err=", trade.ResultRetcode(), " ", trade.ResultRetcodeDescription());
      }
   }
   else if(StringFind(cmd, "TP:") == 0)
   {
      int idx = (int)StringToInteger(StringSubstr(cmd, 3));
      if(idx >= 0 && idx < LOT_BTNS)
      {
         g_targetIdx = idx;
         g_target    = InpAutoCloseProfit * (g_targetIdx + 1);
         UpdateAlertButton();
      }
   }
   else if(cmd == "CLOSE_ALL")    ClosePositions(-1);
   else if(cmd == "CLOSE_BUY")    ClosePositions(POSITION_TYPE_BUY);
   else if(cmd == "CLOSE_SELL")   ClosePositions(POSITION_TYPE_SELL);
   else if(cmd == "CLOSE_PROFIT") CloseProfitPositions();
   else if(cmd == "TOGGLE_AUTO")  { g_autoClose = !g_autoClose; UpdateAlertButton(); }
   else if(cmd == "TOGGLE_SOUND")
   {
      g_soundEnabled = !g_soundEnabled;
      if(!g_soundEnabled) PlaySound(NULL);
      UpdateAlertButton();
   }
   else if(cmd == "TOGGLE_BLINK")
   {
      g_blinkEnabled = !g_blinkEnabled;
      if(!g_blinkEnabled) { g_blinkState = false; ChartSetInteger(0, CHART_COLOR_BACKGROUND, g_origBg); FlashTaskbar(false); }
      UpdateAlertButton();
   }

   UpdatePanel();
   ExportWebState();
}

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

bool HasIndicator(string prefix)
{
   int wins = (int)ChartGetInteger(0, CHART_WINDOWS_TOTAL);
   for(int w = 0; w < wins; w++)
   {
      int total = ChartIndicatorsTotal(0, w);
      for(int i = 0; i < total; i++)
         if(StringFind(ChartIndicatorName(0, w, i), prefix) == 0) return true;
   }
   return false;
}

void SetupChartAppearance()
{
   ChartSetInteger(0, CHART_MODE, CHART_CANDLES);
   ChartSetInteger(0, CHART_COLOR_BACKGROUND, clrWhite);
   ChartSetInteger(0, CHART_COLOR_FOREGROUND, clrBlack);
   ChartSetInteger(0, CHART_COLOR_GRID, clrLightGray);
   ChartSetInteger(0, CHART_COLOR_CHART_UP, clrGreen);
   ChartSetInteger(0, CHART_COLOR_CANDLE_BULL, clrGreen);
   ChartSetInteger(0, CHART_COLOR_CHART_DOWN, clrRed);
   ChartSetInteger(0, CHART_COLOR_CANDLE_BEAR, clrRed);
}

//+------------------------------------------------------------------+
int OnInit()
{
   SetupChartAppearance();
   g_origBg = clrWhite;
   g_autoClose = InpAutoCloseOn;
   g_autoTrade = InpAutoTradeOn;
   g_target    = InpAutoCloseProfit;
   g_hBB       = iBands(_Symbol, PERIOD_CURRENT, InpBBPeriod, 0, InpBBDev, PRICE_CLOSE);
   g_hWPR      = iWPR(_Symbol, PERIOD_CURRENT, InpWPRPeriod);
   g_webTF[0]  = InpWebTF1;
   g_webTF[1]  = InpWebTF2;
   g_webTF[2]  = InpWebTF3;
   for(int i = 0; i < 3; i++)
   {
      g_hBB_Web[i]  = iBands(_Symbol, g_webTF[i], InpBBPeriod, 0, InpBBDev, PRICE_CLOSE);
      g_hWPR_Web[i] = iWPR(_Symbol, g_webTF[i], InpWPRPeriod);
   }
   if(g_hBB  != INVALID_HANDLE && !HasIndicator("Bands("))
      ChartIndicatorAdd(0, 0, g_hBB);
   if(g_hWPR != INVALID_HANDLE && !HasIndicator("%R("))
      ChartIndicatorAdd(0, (int)ChartGetInteger(0, CHART_WINDOWS_TOTAL), g_hWPR);
   CreatePanel();
   EventSetMillisecondTimer(500);
   UpdateHistory();
   UpdatePanel();
   ExportWebState();
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_hBB  != INVALID_HANDLE) IndicatorRelease(g_hBB);
   if(g_hWPR != INVALID_HANDLE) IndicatorRelease(g_hWPR);
   for(int i = 0; i < 3; i++)
   {
      if(g_hBB_Web[i]  != INVALID_HANDLE) IndicatorRelease(g_hBB_Web[i]);
      if(g_hWPR_Web[i] != INVALID_HANDLE) IndicatorRelease(g_hWPR_Web[i]);
   }
   ChartSetInteger(0, CHART_COLOR_BACKGROUND, g_origBg);
   FlashTaskbar(false);
   ObjectsDeleteAll(0, PFX);
   ChartRedraw();
}

void OnTick()  { CheckAutoClose(); CheckAutoTrade(); UpdatePanel(); }
void OnTrade() { UpdateHistory(); UpdatePanel(); }
void OnTimer()
{
   ProcessWebCommands();
   CheckAutoClose();
   CheckAutoTrade();
   if(TimeLocal() - g_lastHistUpdate >= 5) UpdateHistory();
   UpdatePanel();
   HandleAlert();
   if(TimeLocal() - g_lastWebExport >= 1) ExportWebState();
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
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, InpShowPanel ? 1220 : 320);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, InpShowPanel ? 530  : 92);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'25,25,35');
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR, clrGray);
   ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);

   if(!InpShowPanel)
   {
      int dy = 20;
      CreateLabel("Balance",    InpX, InpY,          "", clrWhite, 9);
      CreateLabel("Equity",     InpX, InpY + dy,     "", clrWhite, 9);
      CreateLabel("Profit",     InpX, InpY + dy * 2, "", clrWhite, 9);
      CreateLabel("RealProfit", InpX, InpY + dy * 3, "", clrWhite, 9);
      return;
   }

   // 10 tombol BUY & 10 tombol SELL (lot martingale)
   int bx = InpX + 295;
   for(int i = 0; i < LOT_BTNS; i++)
   {
      string lt = DoubleToString(LotForLevel(i), 2);
      CreateButton("Buy_"  + IntegerToString(i), bx,      InpY + i * 28, 87, 24, "BUY "  + lt, clrRoyalBlue);
      CreateButton("Sell_" + IntegerToString(i), bx + 93, InpY + i * 28, 87, 24, "SELL " + lt, clrCrimson);
      string tp = Fmt(InpAutoCloseProfit * (i + 1));
      CreateButton("TP_" + IntegerToString(i), bx + 186, InpY + i * 28, 104, 24, "TP " + StringSubstr(tp, 0, StringLen(tp) - 3), clrDimGray);
   }

   // Header & tombol kontrol di bagian atas
   CreateLabel("Title",   InpX, InpY, "== ACCOUNT MONITOR ==", clrGold, 10);
   CreateButton("BtnMinimize", InpX + 245, InpY - 2, 35, 20, "-", clrDimGray);

   int y = InpY + 26;
   CreateButton("BtnCloseAll",    InpX,       y, 280, 24, "CLOSE ALL", clrFireBrick); y += 28;
   CreateButton("BtnCloseBuy",    InpX,       y, 137, 24, "CLOSE BUY", clrRoyalBlue);
   CreateButton("BtnCloseSell",   InpX + 143, y, 137, 24, "CLOSE SELL", clrCrimson); y += 28;
   CreateButton("BtnSound",       InpX,       y, 137, 24, "", clrSeaGreen);
   CreateButton("BtnBlink",       InpX + 143, y, 137, 24, "", clrSeaGreen); y += 28;
   CreateButton("BtnAutoTP",      InpX,       y, 280, 24, "", clrDimGray); y += 28;
   CreateButton("BtnCloseProfit", InpX,       y, 280, 24, "CLOSE PROFIT", clrForestGreen); y += 28;
   CreateButton("BtnAutoTrade",   InpX,       y, 280, 24, "", clrDimGray);
   UpdateAlertButton();

   // Teks info akun di bawah semua tombol (2 kolom agar tidak melewati kotak / menutupi tombol)
   int iy = InpY + 288, dy = 20;
   CreateLabel("Balance",    InpX,       iy,          "", clrWhite,      9);
   CreateLabel("Equity",     InpX,       iy + dy,     "", clrWhite,      9);
   CreateLabel("Profit",     InpX,       iy + dy * 2, "", clrWhite,      9);
   CreateLabel("RealProfit", InpX,       iy + dy * 3, "", clrWhite,      9);
   CreateLabel("BuyLot",  InpX + 310, iy,          "", clrDodgerBlue, 9);
   CreateLabel("BuyPL",   InpX + 310, iy + dy,     "", clrDodgerBlue, 9);
   CreateLabel("SellLot", InpX + 310, iy + dy * 2, "", clrTomato,     9);
   CreateLabel("SellPL",  InpX + 310, iy + dy * 3, "", clrTomato,     9);

   // Area analisa Bollinger Bands & Williams %R di bawah teks info akun
   int sy = InpY + 376;
   string sbg = PFX + "SigBox";
   ObjectCreate(0, sbg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, sbg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, sbg, OBJPROP_XDISTANCE, InpX);
   ObjectSetInteger(0, sbg, OBJPROP_YDISTANCE, sy);
   ObjectSetInteger(0, sbg, OBJPROP_XSIZE, 585);
   ObjectSetInteger(0, sbg, OBJPROP_YSIZE, 140);
   ObjectSetInteger(0, sbg, OBJPROP_BGCOLOR, C'35,35,48');
   ObjectSetInteger(0, sbg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, sbg, OBJPROP_COLOR, clrDimGray);
   ObjectSetInteger(0, sbg, OBJPROP_SELECTABLE, false);

   CreateLabel("SigTitle", InpX + 12, sy + 8,  "== ANALISA BOLLINGER BANDS & WILLIAMS %R ==", clrGold, 9);
   CreateLabel("SigBB",    InpX + 12, sy + 28, "BB  : Menunggu data...", clrSilver, 8);
   CreateLabel("SigWPR",   InpX + 12, sy + 46, "WPR : Menunggu data...", clrSilver, 8);
   CreateLabel("SigMain",  InpX + 12, sy + 72, "WAIT / NETRAL", clrSilver, 26);
   ObjectSetString(0, PFX + "SigMain", OBJPROP_FONT, "Arial Black");

   // Bagian kanan: transaksi yang sedang berjalan & 10 transaksi terakhir
   int rx = InpX + 605;
   int oy = InpY;
   CreateLabel("OpenTitle", rx, oy, "== TRANSAKSI BERJALAN ==", clrGold, 9); oy += 22;
   CreateLabel("OpenHdr",   rx, oy, "No Waktu       Simbol      Tipe    Lot            P/L", clrSilver, 8); oy += 18;
   for(int i = 0; i < OPEN_ROWS; i++)
      CreateLabel("Open_" + IntegerToString(i), rx, oy + i * 17, "-", clrDimGray, 8);
   oy += OPEN_ROWS * 17 + 6;
   CreateLabel("OpenTotal", rx, oy, "", clrSilver, 8);

   int hy = InpY + 260;
   CreateLabel("HistTitle", rx, hy, "== 10 TRANSAKSI TERAKHIR ==", clrGold, 9); hy += 22;
   CreateLabel("HistHdr",   rx, hy, "No Waktu       Simbol      Tipe    Lot            P/L", clrSilver, 8); hy += 18;
   for(int i = 0; i < HIST_ROWS; i++)
      CreateLabel("Hist_" + IntegerToString(i), rx, hy + i * 17, "-", clrDimGray, 8);
   hy += HIST_ROWS * 17 + 6;
   CreateLabel("HistTotal", rx, hy, "", clrSilver, 8);
}

void ApplyMinimize()
{
   string bg   = PFX + "BG";
   string tit  = PFX + "Title";
   string bmin = PFX + "BtnMinimize";

   ObjectSetInteger(0, bg, OBJPROP_XSIZE, g_minimized ? 290 : 1220);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, g_minimized ? 28  : 530);
   ObjectSetString(0, bmin, OBJPROP_TEXT, g_minimized ? "+" : "-");
   ObjectSetInteger(0, bmin, OBJPROP_BGCOLOR, g_minimized ? clrDarkOrange : clrDimGray);

   int total = ObjectsTotal(0, 0, -1);
   for(int i = 0; i < total; i++)
   {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, PFX) != 0) continue;
      if(name == bg || name == tit || name == bmin) continue;
      ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, g_minimized ? OBJ_NO_PERIODS : OBJ_ALL_PERIODS);
   }
   ChartRedraw();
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
   string at = PFX + "BtnAutoTrade";
   ObjectSetString(0, at, OBJPROP_TEXT, g_autoTrade ? "AUTO TRADE: ON" : "AUTO TRADE: OFF");
   ObjectSetInteger(0, at, OBJPROP_BGCOLOR, g_autoTrade ? clrSeaGreen : clrDimGray);
}

void CheckAutoTrade()
{
   if(!g_autoTrade) return;
   if(g_hBB == INVALID_HANDLE || g_hWPR == INVALID_HANDLE) return;

   double bbUp[1], bbLow[1], wpr[1];
   if(CopyBuffer(g_hBB,  1, 0, 1, bbUp)  <= 0 ||
      CopyBuffer(g_hBB,  2, 0, 1, bbLow) <= 0 ||
      CopyBuffer(g_hWPR, 0, 0, 1, wpr)   <= 0)
      return;

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   int bbSig = 0, wprSig = 0;
   if(bid <= bbLow[0])                 bbSig =  1;
   else if(bid >= bbUp[0])             bbSig = -1;

   if(wpr[0] <= InpWPROversold)        wprSig =  1;
   else if(wpr[0] >= InpWPROverbought) wprSig = -1;

   int sig = 0;
   if(InpAutoStrongOnly)
   {
      if(bbSig == 1 && wprSig == 1)        sig =  1;
      else if(bbSig == -1 && wprSig == -1) sig = -1;
   }
   else
   {
      if((bbSig == 1 || wprSig == 1) && bbSig != -1 && wprSig != -1)      sig =  1;
      else if((bbSig == -1 || wprSig == -1) && bbSig != 1 && wprSig != 1) sig = -1;
   }
   if(sig == 0) return;

   long targetType = (sig == 1) ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
   double curPrice = (sig == 1) ? ask : bid;
   double minDist  = InpAutoDistance * _Point;
   int sameCount   = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(InpFilterMagic && (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetInteger(POSITION_TYPE) != targetType) return;
      sameCount++;
      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      if(minDist > 0 && MathAbs(curPrice - openPrice) < minDist)
         return;
   }

   int maxLvl = MathMax(1, InpMaxMartingale) - 1;
   int lvl = MathMin(sameCount, maxLvl);
   double lot = LotForLevel(lvl);
   trade.SetExpertMagicNumber(InpMagic);
   bool ok = (sig == 1) ? trade.Buy(lot, _Symbol, 0, 0, 0, "AMEA AUTO L" + IntegerToString(lvl + 1))
                        : trade.Sell(lot, _Symbol, 0, 0, 0, "AMEA AUTO L" + IntegerToString(lvl + 1));
   if(!ok) Print("Auto trade gagal ", (sig == 1 ? "BUY " : "SELL "), lot, " err=", trade.ResultRetcode(), " ", trade.ResultRetcodeDescription());
}

void CheckAutoClose()
{
   double maxLoss   = MathAbs(InpAutoCloseLoss);
   bool checkProfit = g_autoClose;
   bool checkLoss   = (maxLoss > 0.0);
   if(!checkProfit && !checkLoss) return;

   double bl, sl, bp, sp; int cnt;
   CalcPositions(bl, sl, bp, sp, cnt);
   if(cnt <= 0) return;

   double total = bp + sp;
   if(checkProfit && total >= g_target)
   {
      Print("Auto close: profit ", Fmt(total), " >= target ", Fmt(g_target));
      ClosePositions(-1);
      return;
   }
   if(checkLoss && total <= -maxLoss)
   {
      Print("Auto close loss: kerugian ", Fmt(total), " <= -", Fmt(maxLoss));
      ClosePositions(-1);
   }
}

//+------------------------------------------------------------------+
bool PosMatch()
{
   if(!InpAllSymbols && PositionGetString(POSITION_SYMBOL) != _Symbol) return false;
   if(InpFilterMagic && (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) return false;
   return true;
}

bool DealMatch(ulong ticket)
{
   if(!InpAllSymbols && HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol) return false;
   if(InpFilterMagic && (ulong)HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagic) return false;
   return true;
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
   if(!InpShowPanel) return;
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
      if(!DealMatch(ticket)) continue;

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

void UpdateAnalysis()
{
   if(g_hBB == INVALID_HANDLE || g_hWPR == INVALID_HANDLE) return;

   double bbMid[1], bbUp[1], bbLow[1], wpr[1];
   if(CopyBuffer(g_hBB,  0, 0, 1, bbMid) <= 0 ||
      CopyBuffer(g_hBB,  1, 0, 1, bbUp)  <= 0 ||
      CopyBuffer(g_hBB,  2, 0, 1, bbLow) <= 0 ||
      CopyBuffer(g_hWPR, 0, 0, 1, wpr)   <= 0)
      return;

   double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   int digits   = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

   int bbSig = 0;
   string bbTxt = "NETRAL";
   color  bbClr = clrSilver;
   if(price <= bbLow[0])      { bbSig =  1; bbTxt = "BUY (Lower Band)";  bbClr = clrLime; }
   else if(price >= bbUp[0])  { bbSig = -1; bbTxt = "SELL (Upper Band)"; bbClr = clrRed; }
   else if(price < bbMid[0])  { bbTxt = "NETRAL (Bawah Mid)"; }
   else if(price > bbMid[0])  { bbTxt = "NETRAL (Atas Mid)"; }

   int wprSig = 0;
   string wprTxt = "NETRAL";
   color  wprClr = clrSilver;
   if(wpr[0] <= InpWPROversold)        { wprSig =  1; wprTxt = "BUY (Oversold)";    wprClr = clrLime; }
   else if(wpr[0] >= InpWPROverbought) { wprSig = -1; wprTxt = "SELL (Overbought)"; wprClr = clrRed; }

   SetText("SigBB",
           "BB(" + IntegerToString(InpBBPeriod) + "," + DoubleToString(InpBBDev, 1) + ") : "
           + PadR(bbTxt, 19)
           + " | L:" + DoubleToString(bbLow[0], digits)
           + " U:" + DoubleToString(bbUp[0], digits),
           bbClr);
   SetText("SigWPR",
           "WPR(" + IntegerToString(InpWPRPeriod) + ")   : "
           + PadR(wprTxt, 19)
           + " | Nilai: " + DoubleToString(wpr[0], 2),
           wprClr);

   string mainTxt = "WAIT / NETRAL";
   color  mainClr = clrGold;
   if(bbSig == 1 && wprSig == 1)           { mainTxt = "STRONG BUY";  mainClr = clrLime; }
   else if(bbSig == -1 && wprSig == -1)    { mainTxt = "STRONG SELL"; mainClr = clrRed; }
   else if((bbSig == 1 || wprSig == 1) && bbSig != -1 && wprSig != -1)
                                           { mainTxt = "ANALISA: BUY";  mainClr = clrDodgerBlue; }
   else if((bbSig == -1 || wprSig == -1) && bbSig != 1 && wprSig != 1)
                                           { mainTxt = "ANALISA: SELL"; mainClr = clrTomato; }

   SetText("SigMain", mainTxt, mainClr);
}

void UpdatePanel()
{
   double bl, sl, bp, sp; int cnt;
   CalcPositions(bl, sl, bp, sp, cnt);
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   double total = bp + sp;

   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double realProfit = (bal - InpModal) * InpProfitMultiplier;

   SetText("Balance",    "Saldo     : " + Fmt(bal) + " " + cur);
   SetText("Equity",     "Ekuiti    : " + Fmt(AccountInfoDouble(ACCOUNT_EQUITY)) + " " + cur);
   SetText("Profit",     "Total P/L : " + Fmt(total) + " (" + IntegerToString(cnt) + " posisi)", PLColor(total));
   SetText("RealProfit", "Keuntungan: " + (realProfit > 0 ? "+" : "") + Fmt(realProfit), PLColor(realProfit));
   if(!InpShowPanel) { ChartRedraw(); return; }
   SetText("BuyLot",  "Lot Buy   : " + Fmt(bl));
   SetText("BuyPL",   "P/L Buy   : " + Fmt(bp), PLColor(bp));
   SetText("SellLot", "Lot Sell  : " + Fmt(sl));
   SetText("SellPL",  "P/L Sell  : " + Fmt(sp), PLColor(sp));
   UpdateOpenPositions();
   UpdateAnalysis();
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

   if(sparam == PFX + "BtnMinimize")
   {
      g_minimized = !g_minimized;
      ApplyMinimize();
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      return;
   }
   else if(sparam == PFX + "BtnCloseAll") ClosePositions(-1);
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
   else if(sparam == PFX + "BtnAutoTrade")
   {
      g_autoTrade = !g_autoTrade;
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
