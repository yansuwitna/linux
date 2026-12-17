//+------------------------------------------------------------------+
//|                                            AccountMonitorEA.mq5  |
//|  Panel saldo/ekuiti/profit, lot & P/L Buy/Sell, tombol close,     |
//|  10 transaksi terakhir, notifikasi kedip + bunyi saat untung.     |
//+------------------------------------------------------------------+
#property copyright "AccountMonitorEA"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>

input group "=== 1. Umum & Filter ==="
input bool   InpAllSymbols    = false;         // Hitung semua simbol (false = simbol chart saja)
input bool   InpFilterMagic   = true;          // Filter berdasarkan Magic Number (isolasi per grafik)
input double InpModal         = 1000000000.0;  // Modal awal akun
input double InpProfitMultiplier = 0.01;        // Pengali keuntungan (misal 0.01 untuk akun cent)

input group "=== 2. Notifikasi & Panel ==="
input double InpProfitTarget  = 1000000000.0;  // Notifikasi jika total profit > nilai ini
input string InpSoundFile     = "alert.wav";   // File suara (folder MT5\Sounds)
input int    InpSoundInterval = 3;             // Interval bunyi (detik)
input color  InpBlinkColor    = clrDarkGreen;  // Warna kedip
input bool   InpShowPanel     = false;         // Tampilkan Panel Info Grafik
input bool   InpShowComma     = false;         // Tampilkan koma pemisah ribuan (true = Ya, false = Tidak)
input bool   InpShowDecimals  = true;          // Tampilkan 2 digit di belakang koma (true = Ya, false = Tidak)
input int    InpX             = 200;           // Posisi X panel
input int    InpY             = 25;            // Posisi Y panel
input bool   InpFlashTaskbar  = false;         // Taskbar MT5 ikut berkedip (perlu Allow DLL imports)

input group "=== 3. Trading & Martingale ==="
input double InpLot           = 0.01;          // Lot awal (tombol 1)
input double InpMartingale    = 2.0;           // Pengali Martingale per tombol
input int    InpMartingaleSame = 1;            // Jml Martingale Sama (transaksi per level lot)
input int    InpMaxMartingale = 1000;           // Jumlah maksimal Martingale auto trade (seterusnya pakai lot terakhir)
input ulong  InpMagic         = 20261207;      // Magic number order

input group "=== 4. Auto Close ==="
input double InpAutoCloseProfit = 100000.0;     // Nilai dasar target auto close (tombol N = N x nilai ini)
input double InpAutoCloseLoss   = 0.0;         // Batas kerugian auto close semua transaksi (0 = nonaktif)
input bool   InpEarlyClose      = true;        // Tutup Awal
input int    InpEarlyTrades     = 5;           // Jml Transaksi (maksimal untuk tutup awal)
input double InpEarlyProfit     = 50000.0;      // Total Keuntungan Tutup Awal
input bool   InpAutoCloseOn   = true;          // Auto close aktif saat EA dimulai

input group "=== 5. Auto Trade & Indikator ==="
input bool   InpAutoTradeOn   = true;          // Auto trade aktif saat EA dimulai
input int    InpBBPeriod      = 20;            // Periode Bollinger Bands
input double InpBBDev         = 2.0;           // Deviasi Bollinger Bands
input int    InpWPRPeriod     = 1;             // Periode Williams %R
input double InpWPROverbought = -20.0;         // Level Overbought WPR (SELL)
input double InpWPROversold   = -80.0;         // Level Oversold WPR (BUY)
input double InpAutoDistance   = 3000.0;        // Jarak antar transaksi otomatis (poin)
input double InpGridMultiplier = 1.0;          // Pengali jarak grid antar transaksi (1 = tetap, 1.5 = membesar)
input bool   InpAutoStrongOnly = false;        // Auto trade hanya saat STRONG (false = ANALISA BUY/SELL)

input group "=== 6. Website Laporan Close All ==="
input string InpWebsiteUrl     = "http://grafik.siakd.id/api/reports"; // URL API website (laporan close all)
input string InpWebsiteKey     = "1234567890"; // API Key website (opsional, header X-API-Key)

bool   g_autoClose = false;
bool   g_autoTrade = false;
double g_target    = 0;
int    g_targetIdx = 0;
int    g_hBB       = INVALID_HANDLE;
int    g_hWPR      = INVALID_HANDLE;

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
datetime g_chartStart     = 0;    // Waktu EA mulai tampil di grafik
datetime g_groupStart     = 0;    // Waktu transaksi pertama grup berjalan
bool     g_groupActive    = false;
double   g_maxLoss        = 0;    // P/L terendah grup berjalan (<= 0)
double   g_marginUsed     = 0;    // Margin terpakai grup berjalan saat ini
double   g_maxMarginUsed  = 0;    // Margin terbesar terpakai selama grup berjalan
long     g_firstType      = -1;   // Arah transaksi pertama grup (POSITION_TYPE_BUY/SELL)
double   g_firstPrice     = 0;    // Harga buka transaksi pertama grup
string   g_firstSymbol    = "";   // Simbol transaksi pertama grup
double   g_maxAdversePoints = 0;  // Jarak poin berlawanan tertinggi dari transaksi pertama

double LotForLevel(int idx) // idx transaksi (0..): lot sama diulang InpMartingaleSame kali
{
   int same   = MathMax(1, InpMartingaleSame);
   int level  = idx / same; // pembagian bulat: 0,1 -> level 0; 2,3 -> level 1; dst.
   double lot = InpLot * MathPow(InpMartingale, level);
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
   g_chartStart = TimeLocal();
   g_origBg = clrWhite;
   g_autoClose = InpAutoCloseOn;
   g_autoTrade = InpAutoTradeOn;
   g_target    = InpAutoCloseProfit;
   g_hBB       = iBands(_Symbol, PERIOD_CURRENT, InpBBPeriod, 0, InpBBDev, PRICE_CLOSE);
   g_hWPR      = iWPR(_Symbol, PERIOD_CURRENT, InpWPRPeriod);
   if(g_hBB  != INVALID_HANDLE && !HasIndicator("Bands("))
      ChartIndicatorAdd(0, 0, g_hBB);
   if(g_hWPR != INVALID_HANDLE && !HasIndicator("%R("))
      ChartIndicatorAdd(0, (int)ChartGetInteger(0, CHART_WINDOWS_TOTAL), g_hWPR);
   CreatePanel();
   EventSetMillisecondTimer(500);
   UpdateHistory();
   UpdatePanel();
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_hBB  != INVALID_HANDLE) IndicatorRelease(g_hBB);
   if(g_hWPR != INVALID_HANDLE) IndicatorRelease(g_hWPR);
   ChartSetInteger(0, CHART_COLOR_BACKGROUND, g_origBg);
   FlashTaskbar(false);
   ObjectsDeleteAll(0, PFX);
   ChartRedraw();
}

void OnTick()  { CheckAutoClose(); CheckAutoTrade(); UpdatePanel(); }
void OnTrade() { UpdateHistory(); UpdatePanel(); }
void OnTimer()
{
   CheckAutoClose();
   CheckAutoTrade();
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
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, InpShowPanel ? 1220 : 320);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, InpShowPanel ? 530  : 192);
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
      CreateLabel("ChartTime",  InpX, InpY + dy * 4, "", clrSilver, 9);
      CreateLabel("MarginUsed", InpX, InpY + dy * 5, "", clrWhite, 9);
      CreateLabel("MaxLoss",    InpX, InpY + dy * 6, "", clrWhite, 9);
      CreateLabel("Direction",  InpX, InpY + dy * 7, "", clrWhite, 9);
      CreateLabel("MaxAdverse", InpX, InpY + dy * 8, "", clrWhite, 9);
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
      CreateButton("TP_" + IntegerToString(i), bx + 186, InpY + i * 28, 104, 24, "TP " + tp, clrDimGray);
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

// Jarak poin yang wajib dicapai sebelum transaksi berikutnya dibuka.
// existingCount = jumlah transaksi searah yang sudah terbuka:
//   1 transaksi  -> InpAutoDistance
//   2 transaksi  -> InpAutoDistance x InpGridMultiplier
//   3 transaksi  -> InpAutoDistance x InpGridMultiplier^2, dan seterusnya.
double GridDistancePoints(int existingCount)
{
   if(existingCount <= 0 || InpAutoDistance <= 0) return 0;
   double mult = (InpGridMultiplier > 0) ? InpGridMultiplier : 1.0;
   return InpAutoDistance * MathPow(mult, existingCount - 1);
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
   int sameCount   = 0;
   double lastPrice = 0;
   ulong  lastTimeMsc = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(InpFilterMagic && (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetInteger(POSITION_TYPE) != targetType) return;
      sameCount++;
      // Patokan grid = transaksi searah yang paling akhir dibuka.
      // Pakai resolusi milidetik agar tidak tertukar jika ada transaksi
      // lain yang terbuka pada detik yang sama.
      ulong openTimeMsc = (ulong)PositionGetInteger(POSITION_TIME_MSC);
      if(sameCount == 1 || openTimeMsc >= lastTimeMsc)
      {
         lastTimeMsc = openTimeMsc;
         lastPrice   = PositionGetDouble(POSITION_PRICE_OPEN);
      }
   }

   // Grid satu arah: transaksi berikutnya hanya dibuka saat harga
   // bergerak MELAWAN posisi yang sudah ada sejauh jarak grid dari
   // transaksi terakhir (BUY: harga turun, SELL: harga naik).
   // Gerakan searah keuntungan tidak membuka transaksi baru; posisi
   // dibiarkan menunggu target auto close tercapai.
   double minDist = GridDistancePoints(sameCount) * _Point;
   if(sameCount > 0 && minDist > 0)
   {
      if(sig == 1  && curPrice > lastPrice - minDist) return;
      if(sig == -1 && curPrice < lastPrice + minDist) return;
   }

   int same    = MathMax(1, InpMartingaleSame);
   int maxLvl  = (MathMax(1, InpMaxMartingale) - 1) * same;
   int lvl     = MathMin(sameCount, maxLvl);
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
   bool earlyClose  = (InpEarlyClose && InpEarlyTrades > 0);
   if(!checkProfit && !checkLoss && !earlyClose) return;

   double bl, sl, bp, sp; int cnt;
   CalcPositions(bl, sl, bp, sp, cnt);
   if(cnt <= 0) return;

   double total = bp + sp;
   RefreshGroupStats(cnt, total);

   // Tutup Awal: jika jumlah transaksi masih <= batas, tutup semua saat
   // total keuntungan mencapai target awal. Jika transaksi lebih banyak,
   // gunakan teknik auto close lama di bawah.
   if(earlyClose && cnt <= InpEarlyTrades && total >= InpEarlyProfit)
   {
      Print("Tutup awal: ", cnt, " trx, profit ", Fmt(total),
            " >= ", Fmt(InpEarlyProfit));
      ClosePositions(-1);
      return;
   }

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

// Margin terpakai posisi yang cocok filter (dihitung per posisi agar
// tetap sesuai filter simbol/magic, bukan margin seluruh akun).
double CalcMarginUsed()
{
   double margin = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0 || !PosMatch()) continue;
      string sym   = PositionGetString(POSITION_SYMBOL);
      double vol   = PositionGetDouble(POSITION_VOLUME);
      double price = PositionGetDouble(POSITION_PRICE_OPEN);
      long   type  = PositionGetInteger(POSITION_TYPE);
      double one   = 0;
      ENUM_ORDER_TYPE orderType = (type == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      if(OrderCalcMargin(orderType, sym, vol, price, one)) margin += one;
   }
   return margin;
}

datetime EarliestPositionTime()
{
   datetime earliest = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0 || !PosMatch()) continue;
      datetime t = (datetime)PositionGetInteger(POSITION_TIME);
      if(earliest == 0 || t < earliest) earliest = t;
   }
   return earliest;
}

// Transaksi pertama grup: waktu buka paling awal (seri: tiket terkecil).
bool GetFirstPosition(datetime &openTime, long &posType, double &openPrice, string &symbol)
{
   openTime = 0; posType = -1; openPrice = 0; symbol = "";
   ulong bestTicket = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PosMatch()) continue;
      datetime t = (datetime)PositionGetInteger(POSITION_TIME);
      if(openTime == 0 || t < openTime || (t == openTime && ticket < bestTicket))
      {
         openTime   = t;
         bestTicket = ticket;
         posType    = PositionGetInteger(POSITION_TYPE);
         openPrice  = PositionGetDouble(POSITION_PRICE_OPEN);
         symbol     = PositionGetString(POSITION_SYMBOL);
      }
   }
   return openTime > 0;
}

// Jarak poin ke arah berlawanan dari harga buka transaksi pertama.
// BUY diukur dari Bid turun, SELL diukur dari Ask naik (harga keluar posisi).
void UpdateAdverseDistance()
{
   if(g_firstSymbol == "" || g_firstPrice <= 0) return;
   double point = SymbolInfoDouble(g_firstSymbol, SYMBOL_POINT);
   if(point <= 0) return;

   double adverse = 0;
   if(g_firstType == POSITION_TYPE_BUY)
   {
      double bid = SymbolInfoDouble(g_firstSymbol, SYMBOL_BID);
      if(bid > 0) adverse = g_firstPrice - bid;
   }
   else if(g_firstType == POSITION_TYPE_SELL)
   {
      double ask = SymbolInfoDouble(g_firstSymbol, SYMBOL_ASK);
      if(ask > 0) adverse = ask - g_firstPrice;
   }
   if(adverse <= 0) return;
   double points = adverse / point;
   if(points > g_maxAdversePoints) g_maxAdversePoints = points;
}

void ResetGroupStats()
{
   g_groupActive      = false;
   g_groupStart       = 0;
   g_maxLoss          = 0;
   g_marginUsed       = 0;
   g_maxMarginUsed    = 0;
   g_firstType        = -1;
   g_firstPrice       = 0;
   g_firstSymbol      = "";
   g_maxAdversePoints = 0;
}

// Perbarui statistik grup transaksi berjalan. Grup baru dimulai dari
// keadaan tanpa posisi (setelah semua transaksi ditutup). Kerugian
// terbesar dan margin terbesar tidak diturunkan lagi selama grup sama,
// walaupun P/L berjalan kemudian membaik atau menjadi untung.
void RefreshGroupStats(int count, double totalPL)
{
   if(count <= 0) { ResetGroupStats(); return; }
   if(!g_groupActive)
   {
      g_groupActive = true;
      g_maxLoss     = MathMin(0.0, totalPL);
      datetime firstTime; long firstType; double firstPrice; string firstSymbol;
      if(GetFirstPosition(firstTime, firstType, firstPrice, firstSymbol))
      {
         g_groupStart  = firstTime;
         g_firstType   = firstType;
         g_firstPrice  = firstPrice;
         g_firstSymbol = firstSymbol;
      }
      else
         g_groupStart = EarliestPositionTime();
   }
   if(totalPL < g_maxLoss) g_maxLoss = totalPL;
   g_marginUsed = CalcMarginUsed();
   if(g_marginUsed > g_maxMarginUsed) g_maxMarginUsed = g_marginUsed;
   UpdateAdverseDistance();
}

string FmtPoints(double v)
{
   string s = Fmt(MathRound(v));
   int dot = StringFind(s, ".");
   return dot > 0 ? StringSubstr(s, 0, dot) : s;
}

string FormatElapsed(long seconds)
{
   if(seconds < 0) seconds = 0;
   long days = seconds / 86400;
   long rest = seconds % 86400;
   string tail = StringFormat("%02d:%02d:%02d", (int)(rest / 3600), (int)((rest % 3600) / 60), (int)(rest % 60));
   return days > 0 ? (IntegerToString((long)days) + " hari " + tail) : tail;
}

void SetText(string name, string text, color clr = clrNONE)
{
   ObjectSetString(0, PFX + name, OBJPROP_TEXT, text);
   if(clr != clrNONE) ObjectSetInteger(0, PFX + name, OBJPROP_COLOR, clr);
}

color PLColor(double v) { return v > 0 ? clrLime : (v < 0 ? clrRed : clrWhite); }

string Fmt(double v) // 1234567.891 -> 1,234,567.89 (koma hanya jika InpShowComma = Ya, desimal hanya jika InpShowDecimals = Ya)
{
   int digits = InpShowDecimals ? 2 : 0;
   if(!InpShowComma) return DoubleToString(v, digits);
   string s   = DoubleToString(MathAbs(v), digits);
   int    dot = StringFind(s, ".");
   string ip  = (dot >= 0) ? StringSubstr(s, 0, dot) : s;
   string dp  = (dot >= 0) ? StringSubstr(s, dot) : "";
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

   RefreshGroupStats(cnt, total);

   SetText("Balance",    "Saldo     : " + Fmt(bal) + " " + cur);
   SetText("Equity",     "Ekuiti    : " + Fmt(AccountInfoDouble(ACCOUNT_EQUITY)) + " " + cur);
   SetText("Profit",     "Total P/L : " + Fmt(total) + " (" + IntegerToString(cnt) + " posisi)", PLColor(total));
   SetText("RealProfit", "Keuntungan: " + (realProfit > 0 ? "+" : "") + Fmt(realProfit), PLColor(realProfit));
   if(!InpShowPanel)
   {
      string startStr = (g_chartStart > 0)
         ? TimeToString(g_chartStart, TIME_DATE | TIME_MINUTES) : "-";
      if(g_chartStart > 0)
         startStr = StringSubstr(startStr, 8, 2) + "/" + StringSubstr(startStr, 5, 2)
                  + " " + StringSubstr(startStr, 11, 5);
      string elapsed = (g_chartStart > 0)
         ? FormatElapsed((long)(TimeLocal() - g_chartStart)) : "-";
      SetText("ChartTime",  "Waktu Grafik : " + startStr + " (" + elapsed + ")", clrSilver);
      SetText("MarginUsed", "Margin Pakai : " + Fmt(g_marginUsed) + " " + cur);
      SetText("MaxLoss",    "Rugi Terbesar: " + Fmt(g_maxLoss) + " " + cur,
              g_maxLoss < 0 ? clrRed : clrWhite);
      string dirText = "-";
      color  dirColor = clrWhite;
      if(bl > 0 && sl > 0)      { dirText = "BUY & SELL"; dirColor = clrGold; }
      else if(bl > 0)           { dirText = "BUY";        dirColor = clrDodgerBlue; }
      else if(sl > 0)           { dirText = "SELL";       dirColor = clrTomato; }
      SetText("Direction",  "Arah Trx     : " + dirText, dirColor);
      SetText("MaxAdverse", "Jarak Lawan Max: " + FmtPoints(g_maxAdversePoints) + " poin",
              g_maxAdversePoints > 0 ? clrRed : clrWhite);
      ChartRedraw();
      return;
   }
   SetText("BuyLot",  "Lot Buy   : " + DoubleToString(bl, 2));
   SetText("BuyPL",   "P/L Buy   : " + Fmt(bp), PLColor(bp));
   SetText("SellLot", "Lot Sell  : " + DoubleToString(sl, 2));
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
string JsonEscape(string s)
{
   StringReplace(s, "\\", "\\\\");
   StringReplace(s, "\"", "\\\"");
   StringReplace(s, "\r", "");
   StringReplace(s, "\n", " ");
   return s;
}

// Susun semua input EA sebagai JSON (API key disamarkan)
string BuildInputsJson()
{
   string s = "{";
   s += "\"InpAllSymbols\":\""       + (InpAllSymbols ? "true" : "false") + "\",";
   s += "\"InpFilterMagic\":\""      + (InpFilterMagic ? "true" : "false") + "\",";
   s += "\"InpModal\":\""            + DoubleToString(InpModal, 2) + "\",";
   s += "\"InpProfitMultiplier\":\"" + DoubleToString(InpProfitMultiplier, 4) + "\",";
   s += "\"InpProfitTarget\":\""     + DoubleToString(InpProfitTarget, 2) + "\",";
   s += "\"InpSoundFile\":\""        + JsonEscape(InpSoundFile) + "\",";
   s += "\"InpSoundInterval\":\""    + IntegerToString(InpSoundInterval) + "\",";
   s += "\"InpBlinkColor\":\""       + ColorToString(InpBlinkColor, true) + "\",";
   s += "\"InpShowPanel\":\""        + (InpShowPanel ? "true" : "false") + "\",";
   s += "\"InpShowComma\":\""        + (InpShowComma ? "true" : "false") + "\",";
   s += "\"InpShowDecimals\":\""     + (InpShowDecimals ? "true" : "false") + "\",";
   s += "\"InpX\":\""                + IntegerToString(InpX) + "\",";
   s += "\"InpY\":\""                + IntegerToString(InpY) + "\",";
   s += "\"InpLot\":\""              + DoubleToString(InpLot, 2) + "\",";
   s += "\"InpMartingale\":\""       + DoubleToString(InpMartingale, 2) + "\",";
   s += "\"InpMartingaleSame\":\""   + IntegerToString(InpMartingaleSame) + "\",";
   s += "\"InpMaxMartingale\":\""    + IntegerToString(InpMaxMartingale) + "\",";
   s += "\"InpMagic\":\""            + IntegerToString((long)InpMagic) + "\",";
   s += "\"InpFlashTaskbar\":\""     + (InpFlashTaskbar ? "true" : "false") + "\",";
   s += "\"InpAutoCloseProfit\":\""  + DoubleToString(InpAutoCloseProfit, 2) + "\",";
   s += "\"InpAutoCloseLoss\":\""    + DoubleToString(InpAutoCloseLoss, 2) + "\",";
   s += "\"InpEarlyClose\":\""       + (InpEarlyClose ? "true" : "false") + "\",";
   s += "\"InpEarlyTrades\":\""      + IntegerToString(InpEarlyTrades) + "\",";
   s += "\"InpEarlyProfit\":\""      + DoubleToString(InpEarlyProfit, 2) + "\",";
   s += "\"InpAutoCloseOn\":\""      + (InpAutoCloseOn ? "true" : "false") + "\",";
   s += "\"InpAutoTradeOn\":\""      + (InpAutoTradeOn ? "true" : "false") + "\",";
   s += "\"InpBBPeriod\":\""         + IntegerToString(InpBBPeriod) + "\",";
   s += "\"InpBBDev\":\""            + DoubleToString(InpBBDev, 2) + "\",";
   s += "\"InpWPRPeriod\":\""        + IntegerToString(InpWPRPeriod) + "\",";
   s += "\"InpWPROverbought\":\""    + DoubleToString(InpWPROverbought, 2) + "\",";
   s += "\"InpWPROversold\":\""      + DoubleToString(InpWPROversold, 2) + "\",";
   s += "\"InpAutoDistance\":\""     + DoubleToString(InpAutoDistance, 2) + "\",";
   s += "\"InpGridMultiplier\":\""   + DoubleToString(InpGridMultiplier, 2) + "\",";
   s += "\"InpAutoStrongOnly\":\""   + (InpAutoStrongOnly ? "true" : "false") + "\",";
   s += "\"InpWebsiteUrl\":\""       + JsonEscape(InpWebsiteUrl) + "\",";
   s += "\"InpWebsiteKey\":\""       + (InpWebsiteKey == "" ? "" : "********") + "\"";
   s += "}";
   return s;
}

// Kirim laporan ke website saat semua posisi ditutup.
// maxLoss = kerugian terbesar grup (nilai positif), marginUsed = margin
// terbesar yang pernah dipakai grup transaksi tersebut,
// maxAdversePoints = jarak poin berlawanan tertinggi dari transaksi pertama.
void SendCloseAllReport(int closedCount, double totalLot, double closeProfit,
                        double maxLoss, double marginUsed, double maxAdversePoints)
{
   if(InpWebsiteUrl == "") return;
   if(MQLInfoInteger(MQL_TESTER)) return; // WebRequest tidak tersedia di Strategy Tester

   string body = "{"
      + "\"account\":" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + ","
      + "\"account_name\":\"" + JsonEscape(AccountInfoString(ACCOUNT_NAME)) + "\","
      + "\"server\":\"" + JsonEscape(AccountInfoString(ACCOUNT_SERVER)) + "\","
      + "\"currency\":\"" + JsonEscape(AccountInfoString(ACCOUNT_CURRENCY)) + "\","
      + "\"symbol\":\"" + JsonEscape(_Symbol) + "\","
      + "\"magic\":" + IntegerToString((long)InpMagic) + ","
      + "\"closed_count\":" + IntegerToString(closedCount) + ","
      + "\"total_lot\":" + DoubleToString(totalLot, 2) + ","
      + "\"close_profit\":" + DoubleToString(closeProfit, 2) + ","
      + "\"max_loss\":" + DoubleToString(maxLoss, 2) + ","
      + "\"margin_used\":" + DoubleToString(marginUsed, 2) + ","
      + "\"max_adverse_points\":" + DoubleToString(maxAdversePoints, 2) + ","
      + "\"balance\":" + DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2) + ","
      + "\"equity\":" + DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2) + ","
      + "\"inputs\":" + BuildInputsJson() + ","
      + "\"closed_at\":\"" + TimeToString(TimeLocal(), TIME_DATE | TIME_SECONDS) + "\""
      + "}";

   string headers = "Content-Type: application/json\r\n";
   if(InpWebsiteKey != "") headers += "X-API-Key: " + InpWebsiteKey + "\r\n";

   char data[], result[];
   string resultHeaders;
   int len = StringToCharArray(body, data, 0, WHOLE_ARRAY, CP_UTF8);
   if(len > 0) ArrayResize(data, len - 1); // buang null terminator

   ResetLastError();
   int code = WebRequest("POST", InpWebsiteUrl, headers, 5000, data, result, resultHeaders);
   if(code == -1)
      Print("Website: gagal kirim laporan (err=", GetLastError(),
            "). Tambahkan URL ke Tools > Options > Expert Advisors > Allow WebRequest.");
   else if(code >= 200 && code < 300)
      Print("Website: laporan close all terkirim (", closedCount,
            " trx, total lot ", DoubleToString(totalLot, 2), ").");
   else
      Print("Website: server membalas HTTP ", code, " ", CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8));
}

//+------------------------------------------------------------------+
void ClosePositions(int type) // -1 semua, POSITION_TYPE_BUY / SELL
{
   int    closedCount = 0;
   double closedLot   = 0;
   double balanceBefore = AccountInfoDouble(ACCOUNT_BALANCE);

   // Ambil statistik grup sebelum posisi ditutup (setelah ditutup margin
   // kembali 0 dan P/L berjalan hilang).
   double reportMaxLoss = 0, reportMarginUsed = 0, reportMaxAdverse = 0;
   if(type == -1)
   {
      double bl, sl, bp, sp; int cnt;
      CalcPositions(bl, sl, bp, sp, cnt);
      RefreshGroupStats(cnt, bp + sp);
      reportMaxLoss    = MathAbs(g_maxLoss);
      reportMarginUsed = g_maxMarginUsed;
      reportMaxAdverse = g_maxAdversePoints;
   }

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PosMatch()) continue;
      if(type != -1 && PositionGetInteger(POSITION_TYPE) != type) continue;
      double vol = PositionGetDouble(POSITION_VOLUME);
      if(!trade.PositionClose(ticket))
      {
         Print("Gagal close #", ticket, " err=", trade.ResultRetcode(), " ", trade.ResultRetcodeDescription());
         continue;
      }
      if(type == -1) { closedCount++; closedLot += vol; }
   }

   // Laporkan ke website setelah semua posisi berhasil ditutup.
   // Profit dihitung dari selisih saldo sebelum dan sesudah proses close.
   if(type == -1 && closedCount > 0)
   {
      double closeProfit = AccountInfoDouble(ACCOUNT_BALANCE) - balanceBefore;
      SendCloseAllReport(closedCount, closedLot, closeProfit,
                         reportMaxLoss, reportMarginUsed, reportMaxAdverse);

      // Grup selesai hanya jika tidak ada lagi posisi yang cocok filter.
      // Jika masih ada yang gagal ditutup, grup yang sama masih berjalan.
      double bl, sl, bp, sp; int remain;
      CalcPositions(bl, sl, bp, sp, remain);
      if(remain <= 0) ResetGroupStats();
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
