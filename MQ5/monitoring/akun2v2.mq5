//+------------------------------------------------------------------+
//|                                                      akun2v2.mq5 |
//|                                  Copyright 2026, EA Developer    |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026"
#property version   "2.00"
#property strict

#include <Trade\Trade.mqh>

//--- Enum Mode Mata Uang
enum ENUM_MATA_UANG_MODE
{
   MATA_UANG_OTOMATIS = 0, // Otomatis Sesuai Akun MT5
   MATA_UANG_USD      = 1, // USD ($)
   MATA_UANG_IDR      = 2, // IDR (Rp)
   MATA_UANG_USC      = 3, // USC (Cent)
   MATA_UANG_EUR      = 4, // EUR
   MATA_UANG_GBP      = 5, // GBP
   MATA_UANG_JPY      = 6  // JPY
};

//--- Input Parameters
input group "=== 1. Pengaturan Modal & Target ==="
input double InpModal                = 1000.0; // Modal Awal (Sesuai Mata Uang Akun)
input double InpPersentaseKeuntungan = 1.0;    // Target Keuntungan per Transaksi (% Modal, 0=Off)
input bool   InpTungguCandleBaru     = true;   // Tunggu Candle Baru Setelah Close %
input double InpPengaliKeuntungan    = 1.0;    // Pengali Keuntungan (Tampilan)

input group "=== 2. Pengaturan Lot, Grid & Martingale ==="
input double InpLot                  = 0.01;   // Lot Awal
input double InpJarakTransaksi       = 100.0;  // Jarak Antar Transaksi (Points)
input double InpPengaliJarak         = 1.2;    // Pengali Jarak Antar Transaksi
input double InpMartingale           = 1.5;    // Martingale (Pengali Lot)
input int    InpWaktuTungguDetik     = 5;      // Waktu Tunggu Transaksi ke-2+ (Detik, 0=Off)
input int    InpMaxLayer             = 8;      // Maksimal Layer per Arah (0=Tanpa Batas)
input bool   InpReverseSignal        = false;  // Balik Arah Transaksi (Reverse)

input group "=== 3. Pengaturan Filter ATR (Anti-Spike) ==="
input bool   InpGunakanATR           = true;   // Aktifkan Filter ATR (true=Aktif, false=Nonaktif)
input int    InpAtrPeriod            = 14;     // Periode ATR
input double InpAtrRiseRatio         = 1.25;   // Rasio Lonjakan ATR[0]/ATR[1] (0=Off)
input double InpAtrSpikeMult         = 3.0;    // Pengali Spike True Range Candle[0] vs ATR[1] (0=Off)
input double InpMaxAtrPoints         = 0.0;    // Batas Maksimal ATR Berjalan (Points, 0=Off)

input group "=== 4. Pengaturan Filter Spread ==="
input bool   InpGunakanSpreadFilter  = true;   // Aktifkan Filter Spread (true=Aktif, false=Nonaktif)
input int    InpMaxSpreadPoints      = 100;    // Maksimal Spread Diizinkan (Points, 0=Off)

input group "=== 5. Pengaturan Indikator (BB & WPR) ==="
input int    InpBBPeriod                  = 20;     // Bollinger Bands Period
input double InpBBDeviation               = 2.0;    // Bollinger Bands Deviation
input double InpBBZonaRasio               = 0.75;   // Rasio Batas Zona BB (0.75 = 75% dari Mid)
input int    InpWPRPeriod                 = 14;     // Williams' %R Period
input double InpWPRUpper                  = -20.0;  // Williams' %R Garis Atas
input double InpWPRLower                  = -80.0;  // Williams' %R Garis Bawah
input bool   InpGunakanCloseIndikator     = true;   // Aktifkan Close Indikator WPR (true=Aktif, false=Nonaktif)
input bool   InpCloseIndikatorWajibProfit = true;   // Close Indikator Wajib Profit > 0 (true=Ya, false=Bebas)

input group "=== 6. Pengaturan Lainnya ==="
input ulong               InpMagicNumber  = 123456;             // Magic Number
input ulong               InpSlippage     = 30;                 // Slippage (Points)
input ENUM_MATA_UANG_MODE InpMataUang     = MATA_UANG_OTOMATIS; // Mata Uang (Otomatis = Sesuai Akun MT5)
input bool                InpShowDecimals = true;               // Tampilkan Digit Desimal Mata Uang

input group "=== 7. Website Laporan Close All ==="
input string InpWebsiteUrl           = "http://grafik.siakd.id/api/reports"; // URL API website (laporan close all)
input string InpWebsiteKey           = "1234567890"; // API Key website (opsional, header X-API-Key)

//--- Global Variables
CTrade   trade;
int      handleBB              = INVALID_HANDLE;
int      handleWPR             = INVALID_HANDLE;
int      handleATR             = INVALID_HANDLE;
string   prefix                = "EA_INFO_";
bool     g_closingAll          = false;
datetime g_lastPctCloseBarTime = 0;
datetime g_sellWaitStart       = 0;
datetime g_buyWaitStart        = 0;
bool     g_groupActive         = false;
double   g_maxLoss             = 0.0;
double   g_maxMarginUsed       = 0.0;
long     g_firstType           = -1;
double   g_firstPrice          = 0.0;
string   g_firstSymbol         = "";
double   g_maxAdversePoints    = 0.0;
bool     g_closeBatchActive    = false;
int      g_closeBatchCount     = 0;
double   g_closeBatchLot       = 0.0;
double   g_closeBatchBalanceBefore = 0.0;
bool     g_infoVisible         = true;

//+------------------------------------------------------------------+
//| Cek apakah indikator dengan prefix nama sudah ada di grafik      |
//+------------------------------------------------------------------+
bool HasIndicator(string indPrefix)
{
   int wins = (int)ChartGetInteger(0, CHART_WINDOWS_TOTAL);
   for(int w = 0; w < wins; w++)
   {
      int total = ChartIndicatorsTotal(0, w);
      for(int i = 0; i < total; i++)
         if(StringFind(ChartIndicatorName(0, w, i), indPrefix) == 0) return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Atur tampilan grafik: latar putih, candle hijau (naik) & merah   |
//+------------------------------------------------------------------+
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
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   g_closingAll          = false;
   g_lastPctCloseBarTime = 0;
   g_sellWaitStart       = 0;
   g_buyWaitStart        = 0;
   ResetGroupStats();
   ResetCloseBatch();

   if(InpPersentaseKeuntungan < 0.0)
      Print("Peringatan: InpPersentaseKeuntungan < 0, fitur close persentase dinonaktifkan.");
   else if(InpPersentaseKeuntungan > 0.0 && InpModal <= 0.0)
      Print("Peringatan: InpModal <= 0, fitur close persentase dinonaktifkan.");

   if(InpWaktuTungguDetik < 0)
      Print("Peringatan: InpWaktuTungguDetik < 0, waktu tunggu dianggap nonaktif (0 detik).");

   if(InpMaxLayer < 0)
      Print("Peringatan: InpMaxLayer < 0, dianggap tanpa batas.");

   if(InpBBZonaRasio < 0.0)
      Print("Peringatan: InpBBZonaRasio < 0, dianggap 0.0 (batas di garis tengah BB).");

   if(InpGunakanATR && InpAtrPeriod < 1)
   {
      Print("Error: InpAtrPeriod harus >= 1 saat Filter ATR diaktifkan.");
      return(INIT_FAILED);
   }

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpSlippage);

   // Inisialisasi Indikator Bollinger Bands
   handleBB = iBands(_Symbol, _Period, InpBBPeriod, 0, InpBBDeviation, PRICE_CLOSE);
   if(handleBB == INVALID_HANDLE)
   {
      Print("Gagal membuat handle Bollinger Bands. Error: ", GetLastError());
      return(INIT_FAILED);
   }

   // Inisialisasi Indikator Williams' %R
   handleWPR = iWPR(_Symbol, _Period, InpWPRPeriod);
   if(handleWPR == INVALID_HANDLE)
   {
      Print("Gagal membuat handle Williams' %R. Error: ", GetLastError());
      return(INIT_FAILED);
   }

   // Inisialisasi Indikator ATR (jika diaktifkan)
   if(InpGunakanATR)
   {
      handleATR = iATR(_Symbol, _Period, InpAtrPeriod);
      if(handleATR == INVALID_HANDLE)
      {
         Print("Gagal membuat handle ATR. Error: ", GetLastError());
         return(INIT_FAILED);
      }
   }

   // Bersihkan objek panel lama jika ada perubahan tata letak dari versi sebelumnya
   ObjectsDeleteAll(0, prefix);

   // Ubah tampilan grafik & tampilkan indikator Bollinger Bands + WPR
   SetupChartAppearance();
   if(!HasIndicator("Bands("))
      ChartIndicatorAdd(0, 0, handleBB);
   if(!HasIndicator("%R("))
      ChartIndicatorAdd(0, (int)ChartGetInteger(0, CHART_WINDOWS_TOTAL), handleWPR);

   EnsureToggleButton();
   RefreshChartDisplay();
   if(!g_infoVisible)
      SetInfoVisibility(false);
   ChartRedraw(0);

   // Timer 1 detik agar countdown waktu tunggu tetap akurat walau tick jeda
   EventSetTimer(1);

   Print("Mata Uang Aktif: ", GetKodeMataUang(), " (", GetCurrencyDigits(GetKodeMataUang()), " desimal)");

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   if(handleBB  != INVALID_HANDLE) IndicatorRelease(handleBB);
   if(handleWPR != INVALID_HANDLE) IndicatorRelease(handleWPR);
   if(handleATR != INVALID_HANDLE) IndicatorRelease(handleATR);
   ObjectsDeleteAll(0, prefix);
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   ProcessEA();
}

//+------------------------------------------------------------------+
//| Expert timer function (1 detik)                                  |
//+------------------------------------------------------------------+
void OnTimer()
{
   ProcessEA();
}

//+------------------------------------------------------------------+
//| Event klik tombol pada grafik                                    |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id != CHARTEVENT_OBJECT_CLICK)
      return;

   if(sparam == prefix + "BtnToggleInfo")
   {
      g_infoVisible = !g_infoVisible;
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      if(g_infoVisible)
      {
         RefreshChartDisplay();
         SetInfoVisibility(true);
         EnsureToggleButton();
      }
      else
      {
         SetInfoVisibility(false);
         EnsureToggleButton();
      }
      ChartRedraw(0);
   }
}

//+------------------------------------------------------------------+
//| Membaca snapshot indikator dan harga pasar terkini               |
//+------------------------------------------------------------------+
bool ReadMarketSnapshot(double &upperBB, double &middleBB, double &lowerBB,
                        double &wprVal, double &bid, double &ask)
{
   double bbUpper[], bbMiddle[], bbLower[], wpr[];
   ArraySetAsSeries(bbUpper, true);
   ArraySetAsSeries(bbMiddle, true);
   ArraySetAsSeries(bbLower, true);
   ArraySetAsSeries(wpr, true);

   if(CopyBuffer(handleBB, 1, 0, 2, bbUpper) < 2) return(false);
   if(CopyBuffer(handleBB, 0, 0, 2, bbMiddle) < 2) return(false);
   if(CopyBuffer(handleBB, 2, 0, 2, bbLower) < 2) return(false);
   if(CopyBuffer(handleWPR, 0, 0, 2, wpr) < 2) return(false);

   upperBB  = bbUpper[0];
   middleBB = bbMiddle[0];
   lowerBB  = bbLower[0];
   wprVal   = wpr[0];

   ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) return(false);

   return(true);
}

//+------------------------------------------------------------------+
//| Memperbarui panel informasi grafik tanpa memicu eksekusi trading |
//+------------------------------------------------------------------+
void RefreshChartDisplay()
{
   double upperBB = 0.0, middleBB = 0.0, lowerBB = 0.0, wprVal = 0.0, bid = 0.0, ask = 0.0;
   if(!ReadMarketSnapshot(upperBB, middleBB, lowerBB, wprVal, bid, ask))
      return;

   bool   atrBlocked = false;
   double atrPoints  = 0.0;
   string atrReason  = "";
   CheckAtrFilter(atrBlocked, atrPoints, atrReason);

   bool   spreadBlocked = false;
   long   currentSpread = 0;
   CheckSpreadFilter(ask, bid, spreadBlocked, currentSpread);

   int    buyCount = 0, sellCount = 0;
   double buyProfit = 0.0, sellProfit = 0.0;
   double buyLot = 0.0, sellLot = 0.0;
   double lastBuyPrice = 0.0, lastSellPrice = 0.0;
   GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);

   UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot,
                   lastBuyPrice, lastSellPrice,
                   atrBlocked, atrPoints, atrReason, spreadBlocked, currentSpread,
                   upperBB, middleBB, lowerBB, wprVal, bid, ask);
}

//+------------------------------------------------------------------+
//| Logika utama EA (dipanggil dari OnTick dan OnTimer)              |
//+------------------------------------------------------------------+
void ProcessEA()
{
   double upperBB = 0.0, middleBB = 0.0, lowerBB = 0.0, wprVal = 0.0, bid = 0.0, ask = 0.0;
   if(!ReadMarketSnapshot(upperBB, middleBB, lowerBB, wprVal, bid, ask))
      return;

   // Evaluasi Filter ATR & Filter Spread (Opsi 1: blokir Entry Awal & Martingale, TIDAK blokir Close)
   bool   atrBlocked = false;
   double atrPoints  = 0.0;
   string atrReason  = "";
   CheckAtrFilter(atrBlocked, atrPoints, atrReason);

   bool   spreadBlocked = false;
   long   currentSpread = 0;
   CheckSpreadFilter(ask, bid, spreadBlocked, currentSpread);

   bool entryAllowed = (!atrBlocked && !spreadBlocked);

   // Hitung status posisi terbuka
   int    buyCount = 0, sellCount = 0;
   double buyProfit = 0.0, sellProfit = 0.0;
   double buyLot = 0.0, sellLot = 0.0;
   double lastBuyPrice = 0.0, lastSellPrice = 0.0;

   GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);

   int    totalPositions     = buyCount + sellCount;
   double keuntunganBerjalan = buyProfit + sellProfit;
   double targetKeuntungan   = GetTargetKeuntunganPersen(totalPositions);

   if(totalPositions == 0)
   {
      g_closingAll = false;
      ResetCloseBatch();
   }
   RefreshGroupStats(totalPositions, keuntunganBerjalan);

   // 1. Cek Kondisi Penutupan (Close All)
   if(!g_closingAll && totalPositions > 0 && targetKeuntungan > 0.0 && keuntunganBerjalan >= targetKeuntungan)
   {
      double targetPersenAktif = GetTargetPersenAktif(totalPositions);
      g_closingAll = true;
      Print("Target persentase keuntungan tercapai! Keuntungan berjalan: ", FormatAngka(keuntunganBerjalan),
            " >= Target (", totalPositions, " trx x ", DoubleToString(InpPersentaseKeuntungan, 2),
            "% = ", DoubleToString(targetPersenAktif, 2), "%): ", FormatAngka(targetKeuntungan));
   }

   if(g_closingAll)
   {
      ExecuteCloseAndReport(false, POSITION_TYPE_BUY, buyCount, sellCount, buyProfit, sellProfit,
                            buyLot, sellLot, lastBuyPrice, lastSellPrice);
      totalPositions = buyCount + sellCount;

      if(totalPositions == 0)
      {
         g_closingAll          = false;
         g_lastPctCloseBarTime = iTime(_Symbol, _Period, 0);
         g_sellWaitStart       = 0;
         g_buyWaitStart        = 0;
      }
      else
      {
         UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot,
                         lastBuyPrice, lastSellPrice,
                         atrBlocked, atrPoints, atrReason, spreadBlocked, currentSpread,
                         upperBB, middleBB, lowerBB, wprVal, bid, ask);
         return;
      }
   }

   // Ketentuan penutupan per tipe berdasarkan indikator WPR (dapat diaktifkan/nonaktifkan)
   if(InpGunakanCloseIndikator)
   {
      TryCloseByIndicatorSide(POSITION_TYPE_SELL, wprVal,
                              buyCount, sellCount, buyProfit, sellProfit,
                              buyLot, sellLot, lastBuyPrice, lastSellPrice,
                              g_sellWaitStart);

      TryCloseByIndicatorSide(POSITION_TYPE_BUY, wprVal,
                              buyCount, sellCount, buyProfit, sellProfit,
                              buyLot, sellLot, lastBuyPrice, lastSellPrice,
                              g_buyWaitStart);
   }

   // 2. Cek Kondisi Entry Awal (hanya jika belum ada posisi dan filter ATR & Spread aman)
   datetime currentBarTime = iTime(_Symbol, _Period, 0);
   bool canEntryNew = (!InpTungguCandleBaru || g_lastPctCloseBarTime == 0 || currentBarTime != g_lastPctCloseBarTime);

   double bbRatio       = GetBBZoneRatio();
   double sellThreshold = middleBB + bbRatio * (upperBB - middleBB);
   double buyThreshold  = middleBB - bbRatio * (middleBB - lowerBB);

   bool signalSell = (bid > sellThreshold && wprVal > InpWPRUpper);
   bool signalBuy  = (ask < buyThreshold && wprVal < InpWPRLower);

   bool openSell = InpReverseSignal ? signalBuy  : signalSell;
   bool openBuy  = InpReverseSignal ? signalSell : signalBuy;

   if(entryAllowed && canEntryNew && buyCount == 0 && sellCount == 0)
   {
      if(openSell)
      {
         double lot = NormalizeLot(InpLot);
         if(trade.Sell(lot, _Symbol, bid, 0, 0, "EA Sell Awal"))
            GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);
      }
      else if(openBuy)
      {
         double lot = NormalizeLot(InpLot);
         if(trade.Buy(lot, _Symbol, ask, 0, 0, "EA Buy Awal"))
            GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);
      }
   }

   // 3. Cek Kondisi Averaging / Martingale (transaksi ke-2, ke-3, dst. dengan waktu tunggu & reset)
   bool tradedMartingale = false;
   if(ProcessMartingaleSide(POSITION_TYPE_SELL, sellCount, lastSellPrice, bid, entryAllowed, g_sellWaitStart))
      tradedMartingale = true;

   if(ProcessMartingaleSide(POSITION_TYPE_BUY, buyCount, lastBuyPrice, ask, entryAllowed, g_buyWaitStart))
      tradedMartingale = true;

   if(tradedMartingale)
      GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);

   RefreshGroupStats(buyCount + sellCount, buyProfit + sellProfit);

   // 4. Update Informasi pada Grafik
   UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot,
                   lastBuyPrice, lastSellPrice,
                   atrBlocked, atrPoints, atrReason, spreadBlocked, currentSpread,
                   upperBB, middleBB, lowerBB, wprVal, bid, ask);
}

//+------------------------------------------------------------------+
//| Cek Filter ATR (Opsi 1: deteksi lonjakan & spike candle berjalan)|
//+------------------------------------------------------------------+
void CheckAtrFilter(bool &isBlocked, double &atrPointsOut, string &statusReason)
{
   isBlocked    = false;
   atrPointsOut = 0.0;
   statusReason = "Nonaktif";

   if(!InpGunakanATR)
      return;

   if(handleATR == INVALID_HANDLE)
   {
      isBlocked    = true;
      statusReason = "Handle ATR invalid";
      return;
   }

   double atr[];
   ArraySetAsSeries(atr, true);
   if(CopyBuffer(handleATR, 0, 0, 2, atr) < 2)
   {
      isBlocked    = true;
      statusReason = "Memuat data ATR";
      return;
   }

   double atr0 = atr[0];
   double atr1 = atr[1];
   atrPointsOut = (_Point > 0.0) ? (atr0 / _Point) : 0.0;

   if(InpMaxAtrPoints > 0.0 && atrPointsOut >= InpMaxAtrPoints)
   {
      isBlocked    = true;
      statusReason = "ATR > Max";
      return;
   }

   if(atr1 > 0.0)
   {
      if(InpAtrRiseRatio > 0.0 && atr0 >= atr1 * InpAtrRiseRatio)
      {
         isBlocked    = true;
         statusReason = "Lonjakan ATR";
         return;
      }

      if(InpAtrSpikeMult > 0.0)
      {
         double high0  = iHigh(_Symbol, _Period, 0);
         double low0   = iLow(_Symbol, _Period, 0);
         double close1 = iClose(_Symbol, _Period, 1);
         double tr0    = MathMax(high0 - low0,
                         MathMax(MathAbs(high0 - close1), MathAbs(low0 - close1)));

         if(tr0 >= atr1 * InpAtrSpikeMult)
         {
            isBlocked    = true;
            statusReason = "Spike Candle";
            return;
         }
      }
   }

   statusReason = "Aman";
}

//+------------------------------------------------------------------+
//| Cek Filter Spread aktual (points)                                |
//+------------------------------------------------------------------+
void CheckSpreadFilter(double ask, double bid, bool &isBlocked, long &spreadPointsOut)
{
   spreadPointsOut = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(spreadPointsOut <= 0 && _Point > 0.0 && ask > bid)
      spreadPointsOut = (long)MathRound((ask - bid) / _Point);

   if(!InpGunakanSpreadFilter || InpMaxSpreadPoints <= 0)
   {
      isBlocked = false;
      return;
   }

   isBlocked = (spreadPointsOut > InpMaxSpreadPoints);
}

//+------------------------------------------------------------------+
//| Kelola Martingale per sisi dengan waktu tunggu & auto-reset      |
//+------------------------------------------------------------------+
bool ProcessMartingaleSide(ENUM_POSITION_TYPE posType,
                           int posCount,
                           double lastPrice,
                           double currentPrice,
                           bool entryAllowed,
                           datetime &waitStartTime)
{
   if(posCount <= 0 || lastPrice <= 0.0)
   {
      waitStartTime = 0;
      return false;
   }

   // Batas maksimal layer per arah (0 = tanpa batas)
   if(InpMaxLayer > 0 && posCount >= InpMaxLayer)
   {
      waitStartTime = 0;
      return false;
   }

   double requiredDistance = InpJarakTransaksi * MathPow(InpPengaliJarak, posCount - 1) * _Point;
   bool   distanceMet      = (posType == POSITION_TYPE_SELL)
                             ? (currentPrice >= lastPrice + requiredDistance)
                             : (currentPrice <= lastPrice - requiredDistance);

   bool allConditionsMet = (distanceMet && entryAllowed);

   // Jika syarat batal di tengah jalan (jarak balik atau ATR/Spread memblokir), reset timer
   if(!allConditionsMet)
   {
      if(waitStartTime != 0)
      {
         Print("Waktu tunggu ", (posType == POSITION_TYPE_SELL ? "SELL" : "BUY"),
               " #", IntegerToString(posCount + 1), " dibatalkan/reset (syarat tidak lagi terpenuhi).");
         waitStartTime = 0;
      }
      return false;
   }

   // Evaluasi waktu tunggu jika InpWaktuTungguDetik > 0
   if(InpWaktuTungguDetik > 0)
   {
      datetime now = TimeCurrent();
      if(waitStartTime == 0)
      {
         waitStartTime = now;
         Print("Syarat ", (posType == POSITION_TYPE_SELL ? "SELL" : "BUY"),
               " #", IntegerToString(posCount + 1), " terpenuhi. Memulai waktu tunggu ",
               InpWaktuTungguDetik, " detik...");
         return false;
      }

      if(now < waitStartTime)
      {
         waitStartTime = now;
         return false;
      }

      long elapsed = (long)(now - waitStartTime);
      if(elapsed < InpWaktuTungguDetik)
         return false;
   }

   // Eksekusi transaksi martingale berikutnya
   double nextLot = NormalizeLot(InpLot * MathPow(InpMartingale, posCount));
   string sideStr = (posType == POSITION_TYPE_SELL) ? "Sell" : "Buy";
   string comment = "EA " + sideStr + " Martingale #" + IntegerToString(posCount + 1);

   bool sent = (posType == POSITION_TYPE_SELL)
               ? trade.Sell(nextLot, _Symbol, currentPrice, 0, 0, comment)
               : trade.Buy(nextLot, _Symbol, currentPrice, 0, 0, comment);

   // Reset timer setelah percobaan eksekusi (transaksi berikutnya mulai hitung tunggu baru)
   waitStartTime = 0;

   if(!sent)
   {
      Print("Gagal eksekusi ", comment,
            " | Retcode: ", trade.ResultRetcode(),
            " | Deskripsi: ", trade.ResultRetcodeDescription());
      return false;
   }

   uint retcode = trade.ResultRetcode();
   if(retcode != TRADE_RETCODE_DONE && retcode != TRADE_RETCODE_DONE_PARTIAL)
   {
      Print("Order ", comment, " tidak selesai penuh. Retcode: ", retcode,
            " | ", trade.ResultRetcodeDescription());
      return false;
   }

   return true;
}

//+------------------------------------------------------------------+
//| Mengambil informasi posisi terbuka berdasarkan Magic Number       |
//+------------------------------------------------------------------+
void GetPositionsInfo(int &buyCount, int &sellCount,
                      double &buyProfit, double &sellProfit,
                      double &buyLot, double &sellLot,
                      double &lastBuyPrice, double &lastSellPrice)
{
   buyCount = 0;
   sellCount = 0;
   buyProfit = 0.0;
   sellProfit = 0.0;
   buyLot = 0.0;
   sellLot = 0.0;
   lastBuyPrice = 0.0;
   lastSellPrice = 0.0;

   int total = PositionsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;

      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      long   type    = PositionGetInteger(POSITION_TYPE);
      double profit  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      double volume  = PositionGetDouble(POSITION_VOLUME);
      double openPrc = PositionGetDouble(POSITION_PRICE_OPEN);

      if(type == POSITION_TYPE_BUY)
      {
         buyCount++;
         buyProfit += profit;
         buyLot += volume;
         // Gunakan harga open BUY terendah agar transaksi baru tidak terbuka di antara posisi yang ada
         if(lastBuyPrice == 0.0 || openPrc < lastBuyPrice)
            lastBuyPrice = openPrc;
      }
      else if(type == POSITION_TYPE_SELL)
      {
         sellCount++;
         sellProfit += profit;
         sellLot += volume;
         // Gunakan harga open SELL tertinggi agar transaksi baru tidak terbuka di antara posisi yang ada
         if(lastSellPrice == 0.0 || openPrc > lastSellPrice)
            lastSellPrice = openPrc;
      }
   }
}

//+------------------------------------------------------------------+
//| Menghitung persentase target aktif sesuai jumlah transaksi       |
//+------------------------------------------------------------------+
double GetTargetPersenAktif(int totalPositions)
{
   if(InpModal <= 0.0 || InpPersentaseKeuntungan <= 0.0 || totalPositions <= 0)
      return(0.0);

   return(InpPersentaseKeuntungan * totalPositions);
}

//+------------------------------------------------------------------+
//| Menghitung nominal target keuntungan berjalan dari % modal       |
//+------------------------------------------------------------------+
double GetTargetKeuntunganPersen(int totalPositions)
{
   double targetPersen = GetTargetPersenAktif(totalPositions);
   if(targetPersen <= 0.0)
      return(0.0);

   return((InpModal * targetPersen) / 100.0);
}

//+------------------------------------------------------------------+
//| Cek posisi milik EA (simbol chart + Magic Number)                |
//+------------------------------------------------------------------+
bool IsOwnPosition()
{
   return (PositionGetString(POSITION_SYMBOL) == _Symbol &&
           PositionGetInteger(POSITION_MAGIC) == (long)InpMagicNumber);
}

//+------------------------------------------------------------------+
//| Statistik grup transaksi & pengiriman laporan close all website   |
//+------------------------------------------------------------------+
double CalcMarginUsed()
{
   double margin = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0 || !IsOwnPosition()) continue;
      string sym   = PositionGetString(POSITION_SYMBOL);
      double vol   = PositionGetDouble(POSITION_VOLUME);
      double price = PositionGetDouble(POSITION_PRICE_OPEN);
      long   type  = PositionGetInteger(POSITION_TYPE);
      double one   = 0.0;
      ENUM_ORDER_TYPE orderType = (type == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      if(OrderCalcMargin(orderType, sym, vol, price, one)) margin += one;
   }
   return margin;
}

bool GetFirstPosition(long &posType, double &openPrice, string &symbol)
{
   posType = -1;
   openPrice = 0.0;
   symbol = "";
   datetime openTime = 0;
   ulong bestTicket = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsOwnPosition()) continue;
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

void UpdateAdverseDistance()
{
   if(g_firstSymbol == "" || g_firstPrice <= 0.0) return;
   double point = SymbolInfoDouble(g_firstSymbol, SYMBOL_POINT);
   if(point <= 0.0) return;

   double adverse = 0.0;
   if(g_firstType == POSITION_TYPE_BUY)
   {
      double bid = SymbolInfoDouble(g_firstSymbol, SYMBOL_BID);
      if(bid > 0.0) adverse = g_firstPrice - bid;
   }
   else if(g_firstType == POSITION_TYPE_SELL)
   {
      double ask = SymbolInfoDouble(g_firstSymbol, SYMBOL_ASK);
      if(ask > 0.0) adverse = ask - g_firstPrice;
   }
   if(adverse <= 0.0) return;

   double points = adverse / point;
   if(points > g_maxAdversePoints) g_maxAdversePoints = points;
}

void ResetGroupStats()
{
   g_groupActive      = false;
   g_maxLoss          = 0.0;
   g_maxMarginUsed    = 0.0;
   g_firstType        = -1;
   g_firstPrice       = 0.0;
   g_firstSymbol      = "";
   g_maxAdversePoints = 0.0;
}

void RefreshGroupStats(int count, double totalPL)
{
   if(count <= 0)
   {
      ResetGroupStats();
      return;
   }
   if(!g_groupActive)
   {
      g_groupActive = true;
      g_maxLoss     = MathMin(0.0, totalPL);
   }
   if(g_firstPrice <= 0.0 || g_firstSymbol == "")
   {
      long firstType; double firstPrice; string firstSymbol;
      if(GetFirstPosition(firstType, firstPrice, firstSymbol))
      {
         g_firstType   = firstType;
         g_firstPrice  = firstPrice;
         g_firstSymbol = firstSymbol;
      }
   }
   if(totalPL < g_maxLoss) g_maxLoss = totalPL;
   double marginUsed = CalcMarginUsed();
   if(marginUsed > g_maxMarginUsed) g_maxMarginUsed = marginUsed;
   UpdateAdverseDistance();
}

void BeginCloseBatch()
{
   if(!g_closeBatchActive)
   {
      g_closeBatchActive        = true;
      g_closeBatchCount         = 0;
      g_closeBatchLot           = 0.0;
      g_closeBatchBalanceBefore = AccountInfoDouble(ACCOUNT_BALANCE);
   }
}

void ResetCloseBatch()
{
   g_closeBatchActive        = false;
   g_closeBatchCount         = 0;
   g_closeBatchLot           = 0.0;
   g_closeBatchBalanceBefore = 0.0;
}

string JsonEscape(string s)
{
   StringReplace(s, "\\", "\\\\");
   StringReplace(s, "\"", "\\\"");
   StringReplace(s, "\r", "");
   StringReplace(s, "\n", " ");
   return s;
}

string BuildInputsJson()
{
   string s = "{";
   s += "\"InpModal\":\""            + DoubleToString(InpModal, 2) + "\",";
   s += "\"InpProfitMultiplier\":\"" + DoubleToString(InpPengaliKeuntungan, 4) + "\"";
   s += "}";
   return s;
}

void SendCloseAllReport(int closedCount, double totalLot, double closeProfit,
                        double maxLoss, double marginUsed, double maxAdversePoints)
{
   if(InpWebsiteUrl == "") return;
   if(MQLInfoInteger(MQL_TESTER)) return;

   string body = "{"
      + "\"account\":" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + ","
      + "\"account_name\":\"" + JsonEscape(AccountInfoString(ACCOUNT_NAME)) + "\","
      + "\"server\":\"" + JsonEscape(AccountInfoString(ACCOUNT_SERVER)) + "\","
      + "\"currency\":\"" + JsonEscape(GetKodeMataUang()) + "\","
      + "\"symbol\":\"" + JsonEscape(_Symbol) + "\","
      + "\"magic\":" + IntegerToString((long)InpMagicNumber) + ","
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
   if(len > 0) ArrayResize(data, len - 1);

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
//| Menutup posisi EA (semua tipe atau tipe tertentu)                |
//+------------------------------------------------------------------+
void ClosePositions(bool filterByType, ENUM_POSITION_TYPE posType, int &closedCount, double &closedLot)
{
   closedCount = 0;
   closedLot   = 0.0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsOwnPosition()) continue;
      if(filterByType && PositionGetInteger(POSITION_TYPE) != posType) continue;

      double vol = PositionGetDouble(POSITION_VOLUME);
      if(!trade.PositionClose(ticket))
      {
         Print("Gagal menutup posisi #", ticket,
               " | Retcode: ", trade.ResultRetcode(),
               " | Deskripsi: ", trade.ResultRetcodeDescription());
         continue;
      }

      closedCount++;
      closedLot += vol;
   }
}

void ExecuteCloseAndReport(bool filterByType, ENUM_POSITION_TYPE posType,
                           int &buyCount, int &sellCount,
                           double &buyProfit, double &sellProfit,
                           double &buyLot, double &sellLot,
                           double &lastBuyPrice, double &lastSellPrice)
{
   RefreshGroupStats(buyCount + sellCount, buyProfit + sellProfit);
   BeginCloseBatch();

   int    closedNow = 0;
   double lotNow    = 0.0;
   ClosePositions(filterByType, posType, closedNow, lotNow);
   g_closeBatchCount += closedNow;
   g_closeBatchLot   += lotNow;

   GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);
   if(buyCount + sellCount == 0)
   {
      if(g_closeBatchCount > 0)
      {
         double closeProfit = AccountInfoDouble(ACCOUNT_BALANCE) - g_closeBatchBalanceBefore;
         SendCloseAllReport(g_closeBatchCount, g_closeBatchLot, closeProfit,
                            MathAbs(g_maxLoss), g_maxMarginUsed, g_maxAdversePoints);
      }
      ResetCloseBatch();
      ResetGroupStats();
   }
}

//+------------------------------------------------------------------+
//| Menutup posisi satu sisi berdasarkan sinyal indikator WPR         |
//+------------------------------------------------------------------+
void TryCloseByIndicatorSide(ENUM_POSITION_TYPE posType,
                             double wprVal,
                             int &buyCount, int &sellCount,
                             double &buyProfit, double &sellProfit,
                             double &buyLot, double &sellLot,
                             double &lastBuyPrice, double &lastSellPrice,
                             datetime &waitStart)
{
   int    sideCount  = (posType == POSITION_TYPE_SELL) ? sellCount  : buyCount;
   double sideProfit = (posType == POSITION_TYPE_SELL) ? sellProfit : buyProfit;
   if(sideCount <= 0)
      return;

   if(InpCloseIndikatorWajibProfit && sideProfit <= 0.0)
      return;

   bool wprTriggered = (posType == POSITION_TYPE_SELL)
                       ? (wprVal <= InpWPRLower)
                       : (wprVal >= InpWPRUpper);
   if(!wprTriggered)
      return;

   int prevSideCount = sideCount;
   ExecuteCloseAndReport(true, posType, buyCount, sellCount, buyProfit, sellProfit,
                         buyLot, sellLot, lastBuyPrice, lastSellPrice);

   int newSideCount = (posType == POSITION_TYPE_SELL) ? sellCount : buyCount;
   if(newSideCount < prevSideCount)
   {
      string sideName = (posType == POSITION_TYPE_SELL) ? "SELL" : "BUY";
      string condOp   = (posType == POSITION_TYPE_SELL) ? "<=" : ">=";
      double limitVal = (posType == POSITION_TYPE_SELL) ? InpWPRLower : InpWPRUpper;
      Print("Close Indikator ", sideName, " dieksekusi: WPR (", DoubleToString(wprVal, 2),
            ") ", condOp, " ", DoubleToString(limitVal, 2),
            " | Profit ", sideName, ": ", FormatAngka(sideProfit));
      waitStart = 0;
   }
}

//+------------------------------------------------------------------+
//| Menutup semua posisi berdasarkan tipe (BUY / SELL)               |
//+------------------------------------------------------------------+
void CloseAllByType(ENUM_POSITION_TYPE posType)
{
   int closedCount = 0;
   double closedLot = 0.0;
   ClosePositions(true, posType, closedCount, closedLot);
}

//+------------------------------------------------------------------+
//| Menutup semua posisi terbuka milik EA                            |
//+------------------------------------------------------------------+
void CloseAllPositions()
{
   int closedCount = 0;
   double closedLot = 0.0;
   ClosePositions(false, POSITION_TYPE_BUY, closedCount, closedLot);
}

//+------------------------------------------------------------------+
//| Normalisasi ukuran Lot sesuai aturan broker                      |
//+------------------------------------------------------------------+
double NormalizeLot(double lot)
{
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(lotStep <= 0.0) lotStep = 0.01;
   if(minLot <= 0.0)  minLot  = lotStep;

   lot = MathFloor(lot / lotStep) * lotStep;
   if(lot < minLot) lot = minLot;
   if(maxLot > 0.0 && lot > maxLot) lot = maxLot;

   int volDigits = 2;
   if(lotStep < 1.0)
      volDigits = (int)MathRound(-MathLog10(lotStep));
   if(volDigits < 0) volDigits = 0;
   if(volDigits > 8) volDigits = 8;

   return NormalizeDouble(lot, volDigits);
}

//+------------------------------------------------------------------+
//| Helper membuat / memperbarui persegi background                  |
//+------------------------------------------------------------------+
void SetRect(string name, int x, int y, int w, int h, color bgColor, color borderColor, int borderWidth = 1)
{
   string objName = prefix + name;
   if(ObjectFind(0, objName) < 0)
   {
      ObjectCreate(0, objName, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, objName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, objName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, objName, OBJPROP_BACK, false);
      ObjectSetInteger(0, objName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, objName, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(0, objName, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, objName, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, objName, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, objName, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, objName, OBJPROP_BGCOLOR, bgColor);
   ObjectSetInteger(0, objName, OBJPROP_COLOR, borderColor);
   ObjectSetInteger(0, objName, OBJPROP_WIDTH, borderWidth);
}

//+------------------------------------------------------------------+
//| Helper membuat atau memperbarui label teks                       |
//+------------------------------------------------------------------+
void SetLabel(string name, string text, int x, int y, color clr = clrWhite, int fontSize = 9, string font = "Consolas")
{
   string objName = prefix + name;
   if(ObjectFind(0, objName) < 0)
   {
      ObjectCreate(0, objName, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, objName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, objName, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, objName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, objName, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(0, objName, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, objName, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, objName, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, objName, OBJPROP_FONTSIZE, fontSize);
   ObjectSetString(0, objName, OBJPROP_FONT, font);
   ObjectSetString(0, objName, OBJPROP_TEXT, text);
}

//+------------------------------------------------------------------+
//| Helper menggambar satu baris tabel (Label | : | Nilai)           |
//+------------------------------------------------------------------+
void SetTableRow(string id, string label, string value, int x, int y, int colonOffset, int valueOffset,
                 color valueColor = clrWhite, color labelColor = C'200,210,224', int fontSize = 9)
{
   SetLabel(id + "_K", label, x, y, labelColor, fontSize, "Consolas");
   SetLabel(id + "_C", ":", x + colonOffset, y, C'120,135,155', fontSize, "Consolas");
   SetLabel(id + "_V", value, x + valueOffset, y, valueColor, fontSize, "Consolas");
}

//+------------------------------------------------------------------+
//| Helper membuat / memperbarui tombol tampil-sembunyi panel info   |
//+------------------------------------------------------------------+
void EnsureToggleButton()
{
   string btnName = prefix + "BtnToggleInfo";
   if(ObjectFind(0, btnName) < 0)
   {
      ObjectCreate(0, btnName, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, btnName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, btnName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, btnName, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, btnName, OBJPROP_BACK, false);
   }
   ObjectSetInteger(0, btnName, OBJPROP_XDISTANCE, 16);
   ObjectSetInteger(0, btnName, OBJPROP_YDISTANCE, 23);
   ObjectSetInteger(0, btnName, OBJPROP_XSIZE, 114);
   ObjectSetInteger(0, btnName, OBJPROP_YSIZE, 20);
   ObjectSetInteger(0, btnName, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0, btnName, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, btnName, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, btnName, OBJPROP_BORDER_COLOR, C'56,139,253');
   ObjectSetInteger(0, btnName, OBJPROP_BGCOLOR, g_infoVisible ? C'48,62,84' : C'38,95,180');
   ObjectSetString(0, btnName, OBJPROP_TEXT, g_infoVisible ? "Sembunyikan" : "Tampilkan Info");
   ObjectSetInteger(0, btnName, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, btnName, OBJPROP_STATE, false);
}

//+------------------------------------------------------------------+
//| Mengatur visibilitas seluruh objek panel (kecuali tombol toggle) |
//+------------------------------------------------------------------+
void SetInfoVisibility(bool visible)
{
   string btnName = prefix + "BtnToggleInfo";
   long   tf      = visible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS;
   int    total   = ObjectsTotal(0, 0, -1);
   for(int i = 0; i < total; i++)
   {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, prefix) != 0) continue;
      if(name == btnName) continue;
      ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, tf);
   }
}

//+------------------------------------------------------------------+
//| Helper menggambar garis pemisah antar kelompok informasi         |
//+------------------------------------------------------------------+
void DrawGroupDivider(string id, int x, int &y, int w, color clr)
{
   y += 2;
   SetRect(id, x, y, w, 1, clr, clr, 0);
   y += 5;
}

//+------------------------------------------------------------------+
//| Mendeteksi kode mata uang akun secara otomatis / sesuai input    |
//+------------------------------------------------------------------+
string GetKodeMataUang()
{
   switch(InpMataUang)
   {
      case MATA_UANG_USD: return("USD");
      case MATA_UANG_IDR: return("IDR");
      case MATA_UANG_USC: return("USC");
      case MATA_UANG_EUR: return("EUR");
      case MATA_UANG_GBP: return("GBP");
      case MATA_UANG_JPY: return("JPY");
      default: break;
   }

   string accCur = AccountInfoString(ACCOUNT_CURRENCY);
   StringTrimLeft(accCur);
   StringTrimRight(accCur);
   StringToUpper(accCur);

   if(accCur == "")
      return("USD");

   return(accCur);
}

//+------------------------------------------------------------------+
//| Menentukan simbol/awalan tampilan untuk mata uang                |
//+------------------------------------------------------------------+
string GetSimbolMataUang(string cur)
{
   if(cur == "USD") return("$ ");
   if(cur == "IDR") return("Rp ");
   return(cur + " ");
}

//+------------------------------------------------------------------+
//| Menentukan jumlah digit desimal mata uang                        |
//+------------------------------------------------------------------+
int GetCurrencyDigits(string cur)
{
   if(!InpShowDecimals)
      return(0);

   if(cur == "JPY")
      return(0);

   int accDigits = -1;
   if(InpMataUang == MATA_UANG_OTOMATIS)
   {
      string accCur = AccountInfoString(ACCOUNT_CURRENCY);
      StringTrimLeft(accCur);
      StringTrimRight(accCur);
      if(accCur != "")
         accDigits = (int)AccountInfoInteger(ACCOUNT_CURRENCY_DIGITS);
   }

   // Sebagian broker mengembalikan ACCOUNT_CURRENCY_DIGITS = 0 untuk USD; pastikan tetap 2 desimal
   if(cur == "USD" || cur == "USC" || cur == "EUR" || cur == "GBP" ||
      cur == "AUD" || cur == "CAD" || cur == "CHF" || cur == "SGD" || cur == "NZD")
   {
      return(accDigits >= 2 ? MathMin(accDigits, 4) : 2);
   }

   if(accDigits >= 0)
      return(MathMin(accDigits, 4));

   return(2);
}

//+------------------------------------------------------------------+
//| Helper sisip pemisah ribuan pada bagian bilangan bulat           |
//+------------------------------------------------------------------+
string FormatThousandInt(string intPart, string sepThousand)
{
   string formattedInt = "";
   int len   = StringLen(intPart);
   int count = 0;
   for(int i = len - 1; i >= 0; i--)
   {
      if(count > 0 && count % 3 == 0)
         formattedInt = sepThousand + formattedInt;
      formattedInt = StringSubstr(intPart, i, 1) + formattedInt;
      count++;
   }
   return(formattedInt);
}

//+------------------------------------------------------------------+
//| Helper format angka sesuai mata uang akun MT5                    |
//+------------------------------------------------------------------+
string FormatAngka(double value)
{
   string cur     = GetKodeMataUang();
   int    digits  = GetCurrencyDigits(cur);
   bool   isNeg   = (value < 0.0);
   double absVal  = MathAbs(value);

   string raw     = DoubleToString(absVal, digits);
   string intPart = raw;
   string decPart = "";

   int dotPos = StringFind(raw, ".");
   if(dotPos >= 0)
   {
      intPart = StringSubstr(raw, 0, dotPos);
      decPart = StringSubstr(raw, dotPos + 1);
   }

   bool   useDotThousand = (cur == "IDR" || cur == "EUR");
   string sepThousand    = useDotThousand ? "." : ",";
   string sepDecimal     = useDotThousand ? "," : ".";
   string curPrefix      = GetSimbolMataUang(cur);

   string formattedInt = FormatThousandInt(intPart, sepThousand);

   string result = (isNeg ? "-" : "") + curPrefix + formattedInt;
   if(digits > 0 && decPart != "")
      result += sepDecimal + decPart;

   return(result);
}

//+------------------------------------------------------------------+
//| Helper format nilai poin dengan pemisah ribuan                   |
//+------------------------------------------------------------------+
string FormatPoin(double value, bool showPlusSign = false)
{
   long rounded = (long)MathRound(value);
   string sign = "";
   if(rounded < 0)
   {
      sign = "-";
      rounded = -rounded;
   }
   else if(showPlusSign && rounded > 0)
   {
      sign = "+";
   }

   string cur = GetKodeMataUang();
   string sepThousand = (cur == "IDR" || cur == "EUR") ? "." : ",";
   return(sign + FormatThousandInt(IntegerToString(rounded), sepThousand));
}

//+------------------------------------------------------------------+
//| Menghitung jarak poin dari transaksi pertama ke garis pasar      |
//+------------------------------------------------------------------+
void FormatFirstDistanceInfo(int jmlTransaksi, string &textOut, color &clrOut)
{
   textOut = "-";
   clrOut  = clrSilver;

   if(jmlTransaksi <= 0)
      return;

   long   firstType   = -1;
   double firstPrice  = 0.0;
   string firstSymbol = "";
   if(!GetFirstPosition(firstType, firstPrice, firstSymbol))
      return;

   double point = SymbolInfoDouble(firstSymbol, SYMBOL_POINT);
   double marketPrice = (firstType == POSITION_TYPE_BUY)
                        ? SymbolInfoDouble(firstSymbol, SYMBOL_BID)
                        : SymbolInfoDouble(firstSymbol, SYMBOL_ASK);

   if(point <= 0.0 || firstPrice <= 0.0 || marketPrice <= 0.0)
      return;

   double diffPoints = (firstType == POSITION_TYPE_BUY)
                       ? ((marketPrice - firstPrice) / point)
                       : ((firstPrice - marketPrice) / point);
   long roundedPoints = (long)MathRound(diffPoints);

   string dirLabel = (roundedPoints > 0) ? "Profit"
                   : ((roundedPoints < 0) ? "Lawan" : "Impas");
   string sideCode = (firstType == POSITION_TYPE_BUY) ? "Bid" : "Ask";
   string ptsStr   = FormatPoin((double)roundedPoints, true);
   string maxStr   = FormatPoin(g_maxAdversePoints, false);

   textOut = StringFormat("%s pt (%s %s | Max: %s pt)", ptsStr, sideCode, dirLabel, maxStr);
   clrOut  = (roundedPoints > 0) ? clrLimeGreen
           : ((roundedPoints < 0) ? clrTomato : clrWhite);
}

//+------------------------------------------------------------------+
//| Helper teks countdown waktu tunggu                               |
//+------------------------------------------------------------------+
string FormatWaitStatus(datetime now)
{
   if(InpWaktuTungguDetik <= 0)
      return "Nonaktif (0 dtk)";

   string parts = "";
   if(g_buyWaitStart > 0)
   {
      long el = MathMax(0, (long)(now - g_buyWaitStart));
      parts += StringFormat("BUY %d/%d dtk", (int)el, InpWaktuTungguDetik);
   }
   if(g_sellWaitStart > 0)
   {
      if(parts != "") parts += " | ";
      long el = MathMax(0, (long)(now - g_sellWaitStart));
      parts += StringFormat("SELL %d/%d dtk", (int)el, InpWaktuTungguDetik);
   }

   if(parts == "")
      return StringFormat("Standby (%d dtk)", InpWaktuTungguDetik);

   return parts;
}

//+------------------------------------------------------------------+
//| Rasio batas zona Bollinger Bands aman (>= 0.0)                   |
//+------------------------------------------------------------------+
double GetBBZoneRatio()
{
   return(InpBBZonaRasio < 0.0 ? 0.0 : InpBBZonaRasio);
}

//+------------------------------------------------------------------+
//| Format informasi indikator Bollinger Bands, WPR & Sinyal Entry   |
//+------------------------------------------------------------------+
void FormatIndicatorInfo(double upperBB, double middleBB, double lowerBB,
                         double wprVal, double bid, double ask, bool entryAllowed,
                         string &valBBZone,
                         string &valBB, color &clrBB,
                         string &valWPR, color &clrWPR,
                         string &valSig, color &clrSig)
{
   double bbRatio    = GetBBZoneRatio();
   double zonePct    = bbRatio * 100.0;
   string zonePctStr = (MathAbs(zonePct - MathRound(zonePct)) < 0.05)
                       ? DoubleToString(zonePct, 0)
                       : DoubleToString(zonePct, 1);
   string ratioStr   = (MathAbs(bbRatio * 100.0 - MathRound(bbRatio * 100.0)) < 0.001)
                       ? DoubleToString(bbRatio, 2)
                       : DoubleToString(bbRatio, 3);
   valBBZone         = StringFormat("%s%% dari Mid (Rasio %s)", zonePctStr, ratioStr);

   double upperSpan     = upperBB - middleBB;
   double lowerSpan     = middleBB - lowerBB;
   double sellThreshold = middleBB + bbRatio * upperSpan;
   double buyThreshold  = middleBB - bbRatio * lowerSpan;

   int    bbRawDir = 0;
   string bbState  = "Netral (0.0%)";
   clrBB           = clrSilver;
   if(ask < buyThreshold)
   {
      double pctDown = (lowerSpan > 0.0) ? ((middleBB - ask) / lowerSpan) * 100.0 : 0.0;
      bbRawDir = 1;
      bbState  = StringFormat("Zona BUY (%.1f%% > %s%%)", pctDown, zonePctStr);
      clrBB    = clrLimeGreen;
   }
   else if(bid > sellThreshold)
   {
      double pctUp = (upperSpan > 0.0) ? ((bid - middleBB) / upperSpan) * 100.0 : 0.0;
      bbRawDir = -1;
      bbState  = StringFormat("Zona SELL (%.1f%% > %s%%)", pctUp, zonePctStr);
      clrBB    = clrTomato;
   }
   else if(bid > middleBB)
   {
      double pctUp = (upperSpan > 0.0) ? ((bid - middleBB) / upperSpan) * 100.0 : 0.0;
      bbState = StringFormat("Atas Mid (%.1f%%)", pctUp);
   }
   else if(ask < middleBB)
   {
      double pctDown = (lowerSpan > 0.0) ? ((middleBB - ask) / lowerSpan) * 100.0 : 0.0;
      bbState = StringFormat("Bawah Mid (%.1f%%)", pctDown);
   }

   valBB = bbState;

   int    wprRawDir = 0;
   string wprState  = "Netral";
   clrWPR           = clrSilver;
   if(wprVal < InpWPRLower)
   {
      wprRawDir = 1;
      wprState  = "Oversold (BUY)";
      clrWPR    = clrLimeGreen;
   }
   else if(wprVal > InpWPRUpper)
   {
      wprRawDir = -1;
      wprState  = "Overbought (SELL)";
      clrWPR    = clrTomato;
   }

   valWPR = StringFormat("%.2f | %s", wprVal, wprState);

   bool rawSell = (bbRawDir == -1 && wprRawDir == -1);
   bool rawBuy  = (bbRawDir == 1  && wprRawDir == 1);
   bool sigSell = InpReverseSignal ? rawBuy  : rawSell;
   bool sigBuy  = InpReverseSignal ? rawSell : rawBuy;

   valSig = "WAIT / Netral";
   clrSig = clrSilver;
   if(sigBuy)
   {
      valSig = entryAllowed ? "SINYAL BUY" : "BUY (Blokir Filter)";
      clrSig = entryAllowed ? clrLimeGreen : clrOrange;
   }
   else if(sigSell)
   {
      valSig = entryAllowed ? "SINYAL SELL" : "SELL (Blokir Filter)";
      clrSig = entryAllowed ? clrTomato : clrOrange;
   }
   else if((bbRawDir != 0 || wprRawDir != 0) && bbRawDir != -wprRawDir)
   {
      int effDir = InpReverseSignal ? -(bbRawDir + wprRawDir) : (bbRawDir + wprRawDir);
      valSig = (effDir > 0) ? "Konfirmasi BUY..." : "Konfirmasi SELL...";
      clrSig = clrGold;
   }

   if(InpReverseSignal && (sigBuy || sigSell))
      valSig += " [Rev]";
}

//+------------------------------------------------------------------+
//| Format status penutupan posisi berdasarkan indikator WPR         |
//+------------------------------------------------------------------+
void FormatCloseIndicatorStatus(int buyCount, int sellCount,
                                double buyProfit, double sellProfit,
                                double wprVal,
                                string &valOut, color &clrOut)
{
   if(!InpGunakanCloseIndikator)
   {
      valOut = "Nonaktif";
      clrOut = clrSilver;
      return;
   }

   string profitMode = InpCloseIndikatorWajibProfit ? "Profit>0" : "Bebas P/L";
   bool   waitSell   = (InpCloseIndikatorWajibProfit && sellCount > 0 && sellProfit <= 0.0 && wprVal <= InpWPRLower);
   bool   waitBuy    = (InpCloseIndikatorWajibProfit && buyCount  > 0 && buyProfit  <= 0.0 && wprVal >= InpWPRUpper);

   if(waitSell || waitBuy)
   {
      string waitSide = (waitSell && waitBuy) ? "BUY & SELL" : (waitSell ? "SELL" : "BUY");
      valOut = StringFormat("Aktif (%s | Tunggu %s > 0)", profitMode, waitSide);
      clrOut = clrGold;
      return;
   }

   string upperStr = DoubleToString(InpWPRUpper, (MathAbs(InpWPRUpper - MathRound(InpWPRUpper)) < 0.05) ? 0 : 1);
   string lowerStr = DoubleToString(InpWPRLower, (MathAbs(InpWPRLower - MathRound(InpWPRLower)) < 0.05) ? 0 : 1);
   valOut = StringFormat("Aktif (%s | B>=%s S<=%s)", profitMode, upperStr, lowerStr);
   clrOut = clrLimeGreen;
}

//+------------------------------------------------------------------+
//| Helper format detail transaksi terakhir & harga bergerak per sisi|
//+------------------------------------------------------------------+
void FormatSideMoveDetail(string sideTag, int posCount, double lastPrice,
                          double currentPrice, bool isSell,
                          string &lastOut, string &moveOut, bool &readyOut)
{
   string pxStr  = DoubleToString(lastPrice, _Digits);
   string curStr = DoubleToString(currentPrice, _Digits);
   string pfx    = isSell ? "Bid " : "Ask ";

   if(InpMaxLayer > 0 && posCount >= InpMaxLayer)
   {
      lastOut  = StringFormat("%s#%d %s (Max Layer)", sideTag, posCount, pxStr);
      moveOut  = StringFormat("%s%s (Max Layer)", pfx, curStr);
      readyOut = false;
      return;
   }

   double reqPts       = InpJarakTransaksi * MathPow(InpPengaliJarak, posCount - 1);
   double reqDist      = reqPts * _Point;
   double triggerPrice = isSell ? (lastPrice + reqDist) : (lastPrice - reqDist);
   double movedPts     = (_Point > 0.0)
                         ? ((isSell ? (currentPrice - lastPrice) : (lastPrice - currentPrice)) / _Point)
                         : 0.0;
   long   movedRound   = (long)MathRound(movedPts);
   long   reqRound     = (long)MathRound(reqPts);

   readyOut = (isSell ? (currentPrice >= triggerPrice) : (currentPrice <= triggerPrice));

   lastOut = StringFormat("%s#%d %s (Next: %s)", sideTag, posCount, pxStr, DoubleToString(triggerPrice, _Digits));
   moveOut = StringFormat("%s%s (%s / %s pt%s)",
                          pfx, curStr,
                          FormatPoin((double)movedRound, false),
                          FormatPoin((double)reqRound, false),
                          (readyOut ? " | Siap" : ""));
}

//+------------------------------------------------------------------+
//| Format informasi transaksi terakhir & harga bergerak di grafik   |
//+------------------------------------------------------------------+
void FormatFilterMartingaleInfo(int buyCount, int sellCount,
                                double lastBuyPrice, double lastSellPrice,
                                double bid, double ask,
                                string &valLastTrx, color &clrLastTrx,
                                string &valMovePrice, color &clrMovePrice)
{
   valLastTrx   = "-";
   clrLastTrx   = clrSilver;
   valMovePrice = StringFormat("Bid %s | Ask %s",
                               DoubleToString(bid, _Digits),
                               DoubleToString(ask, _Digits));
   clrMovePrice = clrWhite;

   if(buyCount > 0 && sellCount > 0)
   {
      string bLast = "", bMove = "", sLast = "", sMove = "";
      bool bReady = false, sReady = false;
      FormatSideMoveDetail("B", buyCount,  lastBuyPrice,  ask, false, bLast, bMove, bReady);
      FormatSideMoveDetail("S", sellCount, lastSellPrice, bid, true,  sLast, sMove, sReady);

      valLastTrx   = StringFormat("B#%d %s | S#%d %s",
                                  buyCount,  DoubleToString(lastBuyPrice, _Digits),
                                  sellCount, DoubleToString(lastSellPrice, _Digits));
      clrLastTrx   = clrGold;
      clrMovePrice = (bReady || sReady) ? clrLimeGreen : clrWhite;
      return;
   }

   if(buyCount > 0 && lastBuyPrice > 0.0)
   {
      bool bReady = false;
      FormatSideMoveDetail("BUY ", buyCount, lastBuyPrice, ask, false, valLastTrx, valMovePrice, bReady);
      clrLastTrx   = clrAqua;
      clrMovePrice = bReady ? clrLimeGreen : clrWhite;
      return;
   }

   if(sellCount > 0 && lastSellPrice > 0.0)
   {
      bool sReady = false;
      FormatSideMoveDetail("SELL ", sellCount, lastSellPrice, bid, true, valLastTrx, valMovePrice, sReady);
      clrLastTrx   = clrLightSalmon;
      clrMovePrice = sReady ? clrLimeGreen : clrWhite;
   }
}

//+------------------------------------------------------------------+
//| Menampilkan informasi di grafik dengan background                |
//+------------------------------------------------------------------+
void UpdateChartInfo(int buyCount, int sellCount,
                     double buyProfit, double sellProfit,
                     double buyLot, double sellLot,
                     double lastBuyPrice, double lastSellPrice,
                     bool atrBlocked, double atrPoints, string atrReason,
                     bool spreadBlocked, long currentSpread,
                     double upperBB, double middleBB, double lowerBB,
                     double wprVal, double bid, double ask)
{
   if(!g_infoVisible)
   {
      if(ObjectFind(0, prefix + "BtnToggleInfo") < 0)
      {
         EnsureToggleButton();
         ChartRedraw(0);
      }
      return;
   }

   double balance         = AccountInfoDouble(ACCOUNT_BALANCE);
   double keuntunganTotal = balance - InpModal;
   double keuntunganReal  = keuntunganTotal * InpPengaliKeuntungan;

   string jenisTransaksi = "Tidak Ada";
   if(buyCount > 0 && sellCount > 0)      jenisTransaksi = "BUY & SELL";
   else if(buyCount > 0)                  jenisTransaksi = "BUY";
   else if(sellCount > 0)                 jenisTransaksi = "SELL";

   int    jmlTransaksi     = buyCount + sellCount;
   double totalLot         = buyLot + sellLot;
   double keuntunganGrup   = buyProfit + sellProfit;
   bool   targetAktif      = (InpModal > 0.0 && InpPersentaseKeuntungan > 0.0);
   double targetPersen     = GetTargetPersenAktif(jmlTransaksi);
   double targetKeuntungan = GetTargetKeuntunganPersen(jmlTransaksi);
   string targetText       = "Nonaktif";
   if(targetAktif)
   {
      if(jmlTransaksi > 0)
         targetText = FormatAngka(targetKeuntungan) + " (" + DoubleToString(targetPersen, 2) + "% / " + IntegerToString(jmlTransaksi) + " trx)";
      else
         targetText = FormatAngka(0.0) + " (0.00% | " + DoubleToString(InpPersentaseKeuntungan, 2) + "%/trx)";
   }

   string maxLayerText = (InpMaxLayer > 0) ? ("/" + IntegerToString(InpMaxLayer)) : "";

   string atrText = !InpGunakanATR
                    ? "Nonaktif"
                    : StringFormat("%s (%.0f pt)", atrReason, atrPoints);

   string spreadText = (!InpGunakanSpreadFilter || InpMaxSpreadPoints <= 0)
                       ? StringFormat("%d pt (Filter Off)", (int)currentSpread)
                       : StringFormat("%d / %d pt (%s)", (int)currentSpread, InpMaxSpreadPoints,
                                      (spreadBlocked ? "BLOKIR" : "Aman"));

   string waitText = FormatWaitStatus(TimeCurrent());
   string firstDistText = "-";
   color  firstDistClr  = clrSilver;
   FormatFirstDistanceInfo(jmlTransaksi, firstDistText, firstDistClr);

   string valLastTrx = "-", valMovePrice = "-";
   color  clrLastTrx = clrSilver, clrMovePrice = clrWhite;
   FormatFilterMartingaleInfo(buyCount, sellCount, lastBuyPrice, lastSellPrice, bid, ask,
                              valLastTrx, clrLastTrx, valMovePrice, clrMovePrice);

   string valBBZone = "-", valBB = "-", valWPR = "-", valSig = "-", valCloseInd = "-";
   color  clrBB = clrSilver, clrWPR = clrSilver, clrSig = clrSilver, clrCloseInd = clrSilver;
   FormatIndicatorInfo(upperBB, middleBB, lowerBB, wprVal, bid, ask, (!atrBlocked && !spreadBlocked),
                       valBBZone, valBB, clrBB, valWPR, clrWPR, valSig, clrSig);
   FormatCloseIndicatorStatus(buyCount, sellCount, buyProfit, sellProfit, wprVal, valCloseInd, clrCloseInd);

   string curCode  = GetKodeMataUang();
   string curMode  = (InpMataUang == MATA_UANG_OTOMATIS) ? " (Otomatis)" : " (Manual)";

   string valCur    = curCode + curMode;
   string valModal  = FormatAngka(InpModal);
   string valTotal  = FormatAngka(keuntunganTotal);
   string valReal   = FormatAngka(keuntunganReal);
   string valJenis  = jenisTransaksi;
   string valJml    = StringFormat("%d (B:%d%s | S:%d%s)", jmlTransaksi, buyCount, maxLayerText, sellCount, maxLayerText);
   string valLot    = StringFormat("%.2f", totalLot);
   string valGrup   = FormatAngka(keuntunganGrup) + " (B:" + FormatAngka(buyProfit) + " | S:" + FormatAngka(sellProfit) + ")";
   string valTarget = targetText;
   string valAtr    = atrText;
   string valSpread = spreadText;
   string valWait   = waitText;
   string valFirst  = firstDistText;

   string titleText = "INFORMASI ROBOT EA v2  [" + curCode + "]";

   string allVals[20];
   allVals[0]  = valCur;
   allVals[1]  = valModal;
   allVals[2]  = valTotal;
   allVals[3]  = valReal;
   allVals[4]  = valJenis;
   allVals[5]  = valJml;
   allVals[6]  = valLot;
   allVals[7]  = valGrup;
   allVals[8]  = valTarget;
   allVals[9]  = valAtr;
   allVals[10] = valSpread;
   allVals[11] = valLastTrx;
   allVals[12] = valMovePrice;
   allVals[13] = valWait;
   allVals[14] = valFirst;
   allVals[15] = valBBZone;
   allVals[16] = valBB;
   allVals[17] = valWPR;
   allVals[18] = valSig;
   allVals[19] = valCloseInd;

   int maxValChars = 0;
   for(int i = 0; i < 20; i++)
      maxValChars = MathMax(maxValChars, StringLen(allVals[i]));

   // Tata letak panel tabel berkelompok
   int panelX      = 10;
   int panelY      = 20;
   int padX        = 12;
   int headerH     = 26;
   int groupHdrH   = 14;
   int rowH        = 16;
   int colonOffset = 144;
   int valueOffset = 158;
   int panelW      = MathMax(460, padX + valueOffset + maxValChars * 7 + padX + 12);
   panelW          = MathMax(panelW, 138 + StringLen(titleText) * 8 + padX);
   int panelH      = headerH + 6 + (5 * groupHdrH) + (20 * rowH) + (4 * 7) + 6;

   color bgMain     = C'20,25,33';
   color bgHeader   = C'31,42,58';
   color borderClr  = C'56,139,253';
   color dividerClr = C'48,58,74';
   color groupClr   = C'110,175,255';

   bool hdrIsNew = (ObjectFind(0, prefix + "HDR") < 0);
   SetRect("BG",  panelX, panelY, panelW, panelH, bgMain, borderClr, 1);
   SetRect("HDR", panelX, panelY, panelW, headerH, bgHeader, borderClr, 1);
   if(hdrIsNew && ObjectFind(0, prefix + "BtnToggleInfo") >= 0)
      ObjectDelete(0, prefix + "BtnToggleInfo");
   EnsureToggleButton();
   SetLabel("Title", titleText, panelX + 138, panelY + 5, clrGold, 10);

   // Warna dinamis
   color totalClr  = (keuntunganTotal >= 0) ? clrLimeGreen : clrTomato;
   color realClr   = (keuntunganReal >= 0)  ? clrLimeGreen : clrTomato;
   color jenisClr  = (buyCount > 0 && sellCount > 0) ? clrGold
                   : (buyCount > 0 ? clrAqua : (sellCount > 0 ? clrLightSalmon : clrSilver));
   color grupClr   = (keuntunganGrup >= 0)  ? clrLimeGreen : clrTomato;
   color targetClr = targetAktif ? clrKhaki : clrSilver;
   color atrClr    = !InpGunakanATR ? clrSilver : (atrBlocked ? clrTomato : clrLimeGreen);
   color spreadClr = (!InpGunakanSpreadFilter || InpMaxSpreadPoints <= 0) ? clrSilver : (spreadBlocked ? clrTomato : clrLimeGreen);
   color waitClr   = (g_buyWaitStart > 0 || g_sellWaitStart > 0) ? clrGold : clrSilver;

   int tx   = panelX + padX;
   int ry   = panelY + headerH + 6;
   int divW = panelW - (padX * 2);

   // Kelompok 1: Akun & Modal
   SetLabel("G1", "AKUN & MODAL", tx, ry, groupClr, 8); ry += groupHdrH;
   SetTableRow("R1", "Mata Uang Akun",   valCur,   tx, ry, colonOffset, valueOffset, clrAqua);  ry += rowH;
   SetTableRow("R2", "Modal",            valModal, tx, ry, colonOffset, valueOffset, clrWhite); ry += rowH;
   SetTableRow("R3", "Keuntungan Total", valTotal, tx, ry, colonOffset, valueOffset, totalClr); ry += rowH;
   SetTableRow("R4", "Keuntungan Real",  valReal,  tx, ry, colonOffset, valueOffset, realClr);  ry += rowH;

   DrawGroupDivider("DIV1", tx, ry, divW, dividerClr);

   // Kelompok 2: Transaksi & Posisi
   SetLabel("G2", "TRANSAKSI", tx, ry, groupClr, 8); ry += groupHdrH;
   SetTableRow("R5", "Jenis Transaksi",  valJenis, tx, ry, colonOffset, valueOffset, jenisClr);     ry += rowH;
   SetTableRow("R6", "Jml Transaksi",    valJml,   tx, ry, colonOffset, valueOffset, clrWhite);     ry += rowH;
   SetTableRow("R7", "Lot Digunakan",    valLot,   tx, ry, colonOffset, valueOffset, clrWhite);     ry += rowH;
   SetTableRow("R8", "Jarak Trx #1",     valFirst, tx, ry, colonOffset, valueOffset, firstDistClr); ry += rowH;

   DrawGroupDivider("DIV2", tx, ry, divW, dividerClr);

   // Kelompok 3: Profit Grup & Target
   SetLabel("G3", "PROFIT & TARGET", tx, ry, groupClr, 8); ry += groupHdrH;
   SetTableRow("R9",  "Keuntungan Grup", valGrup,   tx, ry, colonOffset, valueOffset, grupClr);   ry += rowH;
   SetTableRow("R10", "Target Profit %", valTarget, tx, ry, colonOffset, valueOffset, targetClr); ry += rowH;

   DrawGroupDivider("DIV3", tx, ry, divW, dividerClr);

   // Kelompok 4: Filter & Waktu Tunggu
   SetLabel("G4", "FILTER & JEDA", tx, ry, groupClr, 8); ry += groupHdrH;
   SetTableRow("R11", "Filter ATR",       valAtr,       tx, ry, colonOffset, valueOffset, atrClr);       ry += rowH;
   SetTableRow("R12", "Filter Spread",    valSpread,    tx, ry, colonOffset, valueOffset, spreadClr);    ry += rowH;
   SetTableRow("R13", "Trx Terakhir",     valLastTrx,   tx, ry, colonOffset, valueOffset, clrLastTrx);   ry += rowH;
   SetTableRow("R14", "Harga Bergerak",   valMovePrice, tx, ry, colonOffset, valueOffset, clrMovePrice); ry += rowH;
   SetTableRow("R15", "Tunggu Order #2+", valWait,      tx, ry, colonOffset, valueOffset, waitClr);      ry += rowH;

   DrawGroupDivider("DIV4", tx, ry, divW, dividerClr);

   // Kelompok 5: Indikator & Sinyal Entry
   SetLabel("G5", "INDIKATOR & SINYAL", tx, ry, groupClr, 8); ry += groupHdrH;
   SetTableRow("R16", "Batas Zona BB",                                            valBBZone, tx, ry, colonOffset, valueOffset, clrKhaki); ry += rowH;
   SetTableRow("R17", StringFormat("BB (%d, %.1f)", InpBBPeriod, InpBBDeviation), valBB,     tx, ry, colonOffset, valueOffset, clrBB);    ry += rowH;
   SetTableRow("R18", StringFormat("WPR (%d)", InpWPRPeriod),                     valWPR,    tx, ry, colonOffset, valueOffset, clrWPR);   ry += rowH;
   SetTableRow("R19", "Sinyal Entry",                                             valSig,      tx, ry, colonOffset, valueOffset, clrSig);   ry += rowH;
   SetTableRow("R20", "Close Indikator",                                          valCloseInd, tx, ry, colonOffset, valueOffset, clrCloseInd);

   ChartRedraw(0);
}
//+------------------------------------------------------------------+
