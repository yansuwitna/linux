//+------------------------------------------------------------------+
//|                                                NonAuto_Akun2.mq5 |
//|     EA Analisa Non-Auto (Adopsi akun2.mq5 -> Sinyal File)        |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026"
#property version   "1.00"
#property description "EA penganalisa sinyal (adopsi akun2.mq5) tanpa OrderSend(). Menulis sinyal ke MQL5\\Files\\sinyal.txt untuk dieksekusi Python GUI Automation."

// CATATAN PENTING:
// - EA ini TIDAK memanggil OrderSend() dan TIDAK memakai CTrade.
// - EA tetap berjalan normal meskipun tombol Algo Trading di MT5 NONAKTIF.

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
input group "=== Pengaturan Transaksi (Adopsi akun2.mq5) ==="
input double InpLot                  = 0.01;   // Lot Awal
input double InpJarakTransaksi       = 1000.0;  // Jarak Antar Transaksi (Points)
input double InpModal                = 100000.0; // Modal Awal (Sesuai Mata Uang Akun)
input double InpPersentaseKeuntungan = 1.0;    // Target Keuntungan Berjalan (% Modal, 0=Off)
input bool   InpTungguCandleBaru     = true;   // Tunggu Candle Baru Setelah Close %
input double InpMartingale           = 2;    // Martingale (Pengali Lot)
input double InpPengaliJarak         = 1;    // Pengali Jarak Antar Transaksi
input bool   InpReverseSignal        = false;  // Balik Arah Transaksi (Reverse)

input group "=== Pengaturan Indikator (Adopsi akun2.mq5) ==="
input int    InpBBPeriod             = 20;     // Bollinger Bands Period
input double InpBBDeviation          = 2.0;    // Bollinger Bands Deviation
input int    InpWPRPeriod            = 14;     // Williams' %R Period
input double InpWPRUpper             = -20.0;  // Williams' %R Garis Atas
input double InpWPRLower             = -80.0;  // Williams' %R Garis Bawah

input group "=== Pengaturan Sinyal File (Non-Auto) ==="
input string InpSignalFile              = "sinyal.txt"; // Nama File Sinyal (di MQL5\Files\)
input bool   InpSatuSinyalPerCandle     = true;         // Proteksi Entry Awal 1x Per Candle
input bool   InpMartingaleSatuPerCandle = false;        // Batasi Martingale 1x Per Candle
input bool   InpSatuClosePerCandle      = false;        // Batasi Sinyal CLOSE 1x Per Candle
input int    InpCooldownDetik           = 3;            // Cooldown Minimum Antar Sinyal (Detik)
input bool   InpCloseModeStartStop      = true;         // Mode CLOSE_START / CLOSE_STOP (Loop Cepat Sampai Kosong)
input bool   InpCloseBeruntun           = true;         // Kirim Jumlah Posisi jika CLOSE_START = false

input group "=== Pengaturan Lainnya ==="
input bool                InpPantauSemuaPosisi = true;               // Pantau Semua Posisi Simbol Ini (Disarankan True untuk One Click)
input ulong               InpMagicNumber       = 0;                  // Magic Number (Dipakai hanya jika InpPantauSemuaPosisi = false)
input ENUM_MATA_UANG_MODE InpMataUang          = MATA_UANG_OTOMATIS; // Mata Uang (Otomatis = Sesuai Akun MT5)
input bool                InpShowDecimals      = true;               // Tampilkan Digit Desimal Mata Uang
input double              InpPengaliKeuntungan = 1.0;                // Pengali Keuntungan

input group "=== Pengaturan Tampilan Grafik & Posisi Info ==="
input bool             InpAturWarnaChart     = true;              // Ubah Background Putih & Candle Hijau/Merah
input color            InpBgColor            = clrWhite;          // Warna Background Grafik
input color            InpBullColor          = clrGreen;          // Warna Candle Naik (Bull)
input color            InpBearColor          = clrRed;            // Warna Candle Turun (Bear)
input bool             InpTampilkanIndikator = true;              // Tambah BB & Williams %R ke Grafik
input ENUM_BASE_CORNER InpPanelCorner        = CORNER_LEFT_UPPER; // Sudut Acuan Panel Informasi
input int              InpPanelX             = 10;                // Geser Horizontal Panel X (Pixel)
input int              InpPanelY             = 120;                // Geser Vertikal Panel Y (Pixel)

//--- Global Variables
int      handleBB              = INVALID_HANDLE;
int      handleWPR             = INVALID_HANDLE;
string   g_bbShortName         = "";
string   g_wprShortName        = "";
string   prefix                = "EA_NONAUTO_";
bool     g_closingAll          = false;
bool     g_closingBuyWPR       = false;
bool     g_closingSellWPR      = false;
bool     g_closeStartSent      = false;
bool     g_timerActive         = false;
datetime g_lastCloseStartLocal = 0;
datetime g_lastCloseStopLocal  = 0;
datetime g_lastPctCloseBarTime = 0;

//--- Anti-Spam & Status Sinyal
datetime g_lastSignalBarTime   = 0;
bool     g_entrySentThisCandle = false;
bool     g_closeSentThisCandle = false;
datetime g_lastEntrySignalTime = 0;
datetime g_lastCloseSignalTime = 0;
string   g_lastSignalAction    = "";
string   g_lastSignalPayload   = "";
string   g_lastSignalTimeStr   = "";
string   g_lastSignalText      = "Belum Ada";

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   g_closingAll          = false;
   g_closingBuyWPR       = false;
   g_closingSellWPR      = false;
   g_closeStartSent      = false;
   g_timerActive         = false;
   g_lastCloseStartLocal = 0;
   g_lastCloseStopLocal  = 0;
   g_lastPctCloseBarTime = 0;
   g_lastSignalBarTime   = 0;
   g_entrySentThisCandle = false;
   g_closeSentThisCandle = false;
   g_lastEntrySignalTime = 0;
   g_lastCloseSignalTime = 0;
   g_lastSignalAction    = "";
   g_lastSignalPayload   = "";
   g_lastSignalTimeStr   = "";
   g_lastSignalText      = "Belum Ada";
   g_bbShortName         = "";
   g_wprShortName        = "";

   if(InpAturWarnaChart)
      AturTampilanChart();

   if(InpPersentaseKeuntungan < 0.0)
      Print("Peringatan: InpPersentaseKeuntungan < 0, fitur close persentase dinonaktifkan.");
   else if(InpPersentaseKeuntungan > 0.0 && InpModal <= 0.0)
      Print("Peringatan: InpModal <= 0, fitur close persentase dinonaktifkan.");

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

   // Tambahkan Bollinger Bands dan Williams' %R langsung ke grafik
   if(InpTampilkanIndikator)
      TambahkanIndikatorKeChart();

   string fullSignalPath = TerminalInfoString(TERMINAL_DATA_PATH) + "\\MQL5\\Files\\" + InpSignalFile;
   Print("=== EA Non-Auto (Adopsi akun2.mq5) Aktif ===");
   Print("Mode: Analisa Saja (Tanpa OrderSend). Berjalan meski Algo Trading OFF.");
   Print("Mata Uang Aktif: ", GetKodeMataUang(), " (", GetCurrencyDigits(GetKodeMataUang()), " desimal)");
   Print("Path File Sinyal: ", fullSignalPath);

   // Tampilkan panel grafik langsung saat EA dipasang (sebelum tick masuk)
   int    buyCount = 0, sellCount = 0;
   double buyProfit = 0.0, sellProfit = 0.0;
   double buyLot = 0.0, sellLot = 0.0;
   double lastBuyPrice = 0.0, lastSellPrice = 0.0;
   GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);

   if(!InpPantauSemuaPosisi && (buyCount + sellCount) == 0)
   {
      int symPositions = 0;
      for(int i = 0; i < PositionsTotal(); i++)
      {
         ulong t = PositionGetTicket(i);
         if(t != 0 && PositionGetString(POSITION_SYMBOL) == _Symbol)
            symPositions++;
      }
      if(symPositions > 0)
         Print("Peringatan: Ditemukan ", symPositions, " posisi ", _Symbol,
               " tetapi terfilter oleh InpPantauSemuaPosisi=false (InpMagicNumber=", InpMagicNumber,
               "). Untuk order One Click Trading, ubah InpPantauSemuaPosisi=true atau InpMagicNumber=0.");
   }

   UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot);

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   StopClosingTimer();
   HapusIndikatorDariChart();
   if(handleBB != INVALID_HANDLE)  IndicatorRelease(handleBB);
   if(handleWPR != INVALID_HANDLE) IndicatorRelease(handleWPR);
   handleBB  = INVALID_HANDLE;
   handleWPR = INVALID_HANDLE;
   ObjectsDeleteAll(0, prefix);
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| Timer 100ms saat closing agar CLOSE_STOP langsung dikirim        |
//+------------------------------------------------------------------+
void OnTimer()
{
   if(!g_closingAll && !g_closingBuyWPR && !g_closingSellWPR)
   {
      StopClosingTimer();
      return;
   }

   int    buyCount = 0, sellCount = 0;
   double buyProfit = 0.0, sellProfit = 0.0;
   double buyLot = 0.0, sellLot = 0.0;
   double lastBuyPrice = 0.0, lastSellPrice = 0.0;
   GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);

   ProsesStatusPenutupan(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot);
}

//+------------------------------------------------------------------+
//| Menyesuaikan posisi panel info saat ukuran grafik berubah        |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_CHART_CHANGE)
   {
      int    buyCount = 0, sellCount = 0;
      double buyProfit = 0.0, sellProfit = 0.0;
      double buyLot = 0.0, sellLot = 0.0;
      double lastBuyPrice = 0.0, lastSellPrice = 0.0;
      GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);
      UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot);
   }
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   // Ambil data indikator terbaru (Bollinger Bands & Williams' %R)
   double bbUpper[], bbMiddle[], bbLower[], wpr[];
   ArraySetAsSeries(bbUpper, true);
   ArraySetAsSeries(bbMiddle, true);
   ArraySetAsSeries(bbLower, true);
   ArraySetAsSeries(wpr, true);

   if(CopyBuffer(handleBB, 1, 0, 2, bbUpper) < 2)  return;
   if(CopyBuffer(handleBB, 0, 0, 2, bbMiddle) < 2) return;
   if(CopyBuffer(handleBB, 2, 0, 2, bbLower) < 2)  return;
   if(CopyBuffer(handleWPR, 0, 0, 2, wpr) < 2)     return;

   double upperBB  = bbUpper[0];
   double middleBB = bbMiddle[0];
   double lowerBB  = bbLower[0];
   double wprVal   = wpr[0];

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   // Hitung status posisi terbuka (Order One Click Trading punya Magic = 0)
   int    buyCount = 0, sellCount = 0;
   double buyProfit = 0.0, sellProfit = 0.0;
   double buyLot = 0.0, sellLot = 0.0;
   double lastBuyPrice = 0.0, lastSellPrice = 0.0;

   GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);

   int    totalPositions     = buyCount + sellCount;
   double keuntunganBerjalan = buyProfit + sellProfit;
   double targetKeuntungan   = GetTargetKeuntunganPersen();

   // 1. Cek Kondisi Penutupan (Target % Modal atau Williams' %R)
   if(!g_closingAll && totalPositions > 0 && targetKeuntungan > 0.0 && keuntunganBerjalan >= targetKeuntungan)
   {
      g_closingAll = true;
      Print("Target persentase keuntungan tercapai! Keuntungan berjalan: ", FormatAngka(keuntunganBerjalan),
            " >= Target (", DoubleToString(InpPersentaseKeuntungan, 2), "%): ", FormatAngka(targetKeuntungan));
   }

   if(!g_closingSellWPR && sellCount > 0 && sellProfit > 0.0 && wprVal <= InpWPRLower)
   {
      g_closingSellWPR = true;
      Print("Syarat Close WPR SELL terpenuhi! Profit: ", FormatAngka(sellProfit), " | Jml Posisi: ", sellCount);
   }

   if(!g_closingBuyWPR && buyCount > 0 && buyProfit > 0.0 && wprVal >= InpWPRUpper)
   {
      g_closingBuyWPR = true;
      Print("Syarat Close WPR BUY terpenuhi! Profit: ", FormatAngka(buyProfit), " | Jml Posisi: ", buyCount);
   }

   // Jalankan proses penutupan beruntun & tahan entry baru sampai seluruh posisi kosong dan CLOSE_STOP dikirim
   if(ProsesStatusPenutupan(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot))
      return;

   // Tunggu sebentar jika CLOSE_STOP masih di file atau baru saja dikirim agar Python selesai berhenti sebelum entry baru
   if((g_lastSignalAction == "CLOSE_STOP" && FileIsExist(InpSignalFile)) ||
      (g_lastCloseStopLocal > 0 && (TimeLocal() - g_lastCloseStopLocal) < 1))
   {
      UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot);
      return;
   }

   // 2. Cek Kondisi Entry Awal (Anda bisa mengganti logika analisa di bagian ini jika diperlukan)
   datetime currentBarTime = iTime(_Symbol, _Period, 0);
   bool canEntryNew = (!InpTungguCandleBaru || g_lastPctCloseBarTime == 0 || currentBarTime != g_lastPctCloseBarTime);

   bool openBuy = false, openSell = false;
   EvaluasiAnalisaEntry(ask, bid, upperBB, middleBB, lowerBB, wprVal, openBuy, openSell);

   // Entry SELL awal: hanya jika belum ada transaksi (buyCount == 0 && sellCount == 0)
   if(canEntryNew && buyCount == 0 && sellCount == 0 && openSell)
   {
      double lot = NormalizeLot(InpLot);
      KirimSinyal("SELL", lot);
   }
   // Entry BUY awal: hanya jika belum ada transaksi (buyCount == 0 && sellCount == 0)
   else if(canEntryNew && buyCount == 0 && sellCount == 0 && openBuy)
   {
      double lot = NormalizeLot(InpLot);
      KirimSinyal("BUY", lot);
   }

   // 3. Cek Kondisi Averaging / Martingale
   if(sellCount > 0)
   {
      double requiredDistance = InpJarakTransaksi * MathPow(InpPengaliJarak, sellCount - 1) * _Point;
      if(bid >= lastSellPrice + requiredDistance)
      {
         double nextLot = NormalizeLot(InpLot * MathPow(InpMartingale, sellCount));
         KirimSinyal("SELL", nextLot, !InpMartingaleSatuPerCandle);
      }
   }

   if(buyCount > 0)
   {
      double requiredDistance = InpJarakTransaksi * MathPow(InpPengaliJarak, buyCount - 1) * _Point;
      if(ask <= lastBuyPrice - requiredDistance)
      {
         double nextLot = NormalizeLot(InpLot * MathPow(InpMartingale, buyCount));
         KirimSinyal("BUY", nextLot, !InpMartingaleSatuPerCandle);
      }
   }

   // 4. Update Informasi pada Grafik
   UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot);
}

//+------------------------------------------------------------------+
//| Logika Analisa Entry (Adopsi Bollinger Bands + WPR akun2.mq5)    |
//| Mudah diganti sesuai strategi Anda tanpa mengubah KirimSinyal()  |
//+------------------------------------------------------------------+
void EvaluasiAnalisaEntry(double ask, double bid,
                          double upperBB, double middleBB, double lowerBB, double wprVal,
                          bool &outOpenBuy, bool &outOpenSell)
{
   // Ambang batas 3/4 bagian dari garis tengah ke garis atas/bawah
   double sellThreshold = middleBB + 0.75 * (upperBB - middleBB);
   double buyThreshold  = middleBB - 0.75 * (middleBB - lowerBB);

   // Sinyal analisa awal
   bool signalSell = (bid > sellThreshold && wprVal > InpWPRUpper);
   bool signalBuy  = (ask < buyThreshold && wprVal < InpWPRLower);

   // Balik arah jika InpReverseSignal aktif
   outOpenSell = InpReverseSignal ? signalBuy  : signalSell;
   outOpenBuy  = InpReverseSignal ? signalSell : signalBuy;
}

//+------------------------------------------------------------------+
//| Timer helper untuk pemantauan status penutupan cepat (100ms)     |
//+------------------------------------------------------------------+
void StartClosingTimer()
{
   if(!g_timerActive)
      g_timerActive = EventSetMillisecondTimer(100);
}

void StopClosingTimer()
{
   if(g_timerActive)
   {
      EventKillTimer();
      g_timerActive = false;
   }
}

//+------------------------------------------------------------------+
//| Mengatur siklus CLOSE_START -> pantau posisi -> CLOSE_STOP       |
//+------------------------------------------------------------------+
bool ProsesStatusPenutupan(int buyCount, int sellCount,
                           double buyProfit, double sellProfit,
                           double buyLot, double sellLot)
{
   int  totalPositions = buyCount + sellCount;
   bool wasClosingAny  = (g_closingAll || g_closingBuyWPR || g_closingSellWPR);
   bool closingAllDone = (g_closingAll && totalPositions == 0);
   bool closingBuyDone = (g_closingBuyWPR && buyCount == 0);
   bool closingSelDone = (g_closingSellWPR && sellCount == 0);

   if(g_closingAll && totalPositions == 0)
   {
      g_closingAll = false;
      g_lastPctCloseBarTime = iTime(_Symbol, _Period, 0);
   }
   if(buyCount == 0)  g_closingBuyWPR  = false;
   if(sellCount == 0) g_closingSellWPR = false;

   bool stillClosing = (g_closingAll || g_closingBuyWPR || g_closingSellWPR);

   // Selesai menutup seluruh posisi target -> hentikan timer & kirim CLOSE_STOP
   if(wasClosingAny && !stillClosing && (closingAllDone || closingBuyDone || closingSelDone))
   {
      StopClosingTimer();
      if(InpCloseModeStartStop && g_closeStartSent)
      {
         if(KirimSinyal("CLOSE_STOP", 0, true))
         {
            g_closeStartSent     = false;
            g_lastCloseStopLocal = TimeLocal();
         }
      }
      else
      {
         g_closeStartSent = false;
      }
      UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot);
      return(true);
   }

   if(!stillClosing)
   {
      StopClosingTimer();
      return(false);
   }

   if(InpCloseModeStartStop)
   {
      StartClosingTimer();
      datetime nowLocal = TimeLocal();
      if(!g_closeStartSent || (!FileIsExist(InpSignalFile) && (nowLocal - g_lastCloseStartLocal) >= 12))
      {
         if(KirimSinyal("CLOSE_START", 0, true))
         {
            g_closeStartSent      = true;
            g_lastCloseStartLocal = nowLocal;
         }
      }
   }
   else
   {
      int targetCount = totalPositions;
      if(!g_closingAll)
      {
         if(g_closingSellWPR && !g_closingBuyWPR)      targetCount = sellCount;
         else if(g_closingBuyWPR && !g_closingSellWPR) targetCount = buyCount;
      }
      int jmlTutup = InpCloseBeruntun ? targetCount : 0;
      KirimSinyal("CLOSE", jmlTutup, true);
   }

   UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot);
   return(true);
}

//+------------------------------------------------------------------+
//| Menulis sinyal ke MQL5\Files\sinyal.txt dengan proteksi anti-spam|
//| Format: BUY,0.05 | SELL,0.02 | CLOSE,3 | CLOSE_START,0 | CLOSE_STOP,0 |
//+------------------------------------------------------------------+
bool KirimSinyal(string aksi, double lot, bool bypassCandleLock = false)
{
   string aksiClean = aksi;
   StringTrimLeft(aksiClean);
   StringTrimRight(aksiClean);
   StringToUpper(aksiClean);

   if(aksiClean != "BUY" && aksiClean != "SELL" &&
      aksiClean != "CLOSE" && aksiClean != "CLOSE_START" && aksiClean != "CLOSE_STOP")
   {
      Print("KirimSinyal ditolak: aksi tidak valid (", aksi, ")");
      return(false);
   }

   datetime currentBarTime = iTime(_Symbol, _Period, 0);
   if(currentBarTime == 0)
      return(false);

   // Reset penanda candle baru
   if(currentBarTime != g_lastSignalBarTime)
   {
      g_lastSignalBarTime   = currentBarTime;
      g_entrySentThisCandle = false;
      g_closeSentThisCandle = false;
   }

   bool isClose      = (aksiClean == "CLOSE");
   bool isCloseStart = (aksiClean == "CLOSE_START");
   bool isCloseStop  = (aksiClean == "CLOSE_STOP");
   bool isCloseLike  = (isClose || isCloseStart || isCloseStop);

   // Proteksi per-candle untuk entry (kecuali bypass untuk Martingale) dan CLOSE biasa
   if(!isCloseLike && !bypassCandleLock && InpSatuSinyalPerCandle && g_entrySentThisCandle)
      return(false);

   if(isClose && InpSatuClosePerCandle && g_closeSentThisCandle)
      return(false);

   // Proteksi cooldown detik (CLOSE_STOP bebas cooldown agar langsung menghentikan loop Python)
   datetime nowTime = TimeCurrent();
   if(InpCooldownDetik > 0 && !isCloseStop)
   {
      if(!isCloseLike && g_lastEntrySignalTime > 0 && (nowTime - g_lastEntrySignalTime) < InpCooldownDetik)
         return(false);

      if(isClose && g_lastCloseSignalTime > 0 && (nowTime - g_lastCloseSignalTime) < InpCooldownDetik)
         return(false);
   }

   // Cegah menimpa file sinyal yang belum sempat dibaca Python (sinyal CLOSE/CLOSE_STOP boleh menggantikan entry lama)
   if(FileIsExist(InpSignalFile))
   {
      if(!isCloseLike)
         return(false);

      if(g_lastSignalAction == aksiClean)
         return(false);
   }

   string lotStr = "0";
   if(isClose)
   {
      int closeClicks = (int)MathRound(lot);
      if(closeClicks < 0) closeClicks = 0;
      lotStr = IntegerToString(closeClicks);
   }
   else if(!isCloseLike)
   {
      double normLot = NormalizeLot(lot);
      lotStr = DoubleToString(normLot, GetLotDigits());
   }

   string payload = aksiClean + "," + lotStr;

   int handle = FileOpen(InpSignalFile, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(handle == INVALID_HANDLE)
   {
      Print("Gagal menulis ke ", InpSignalFile, " | Error: ", GetLastError());
      return(false);
   }

   FileWriteString(handle, payload);
   FileFlush(handle);
   FileClose(handle);

   if(isClose)
   {
      g_closeSentThisCandle = true;
      g_lastCloseSignalTime = nowTime;
   }
   else if(isCloseStart)
   {
      g_lastCloseSignalTime = nowTime;
   }
   else if(!isCloseStop)
   {
      g_entrySentThisCandle = true;
      g_lastEntrySignalTime = nowTime;
   }

   g_lastSignalAction  = aksiClean;
   g_lastSignalPayload = payload;
   g_lastSignalTimeStr = TimeToString(TimeLocal(), TIME_SECONDS);
   g_lastSignalText    = payload + " (" + g_lastSignalTimeStr + ")";

   Print("Sinyal ditulis [", InpSignalFile, "]: ", payload);
   return(true);
}

//+------------------------------------------------------------------+
//| Mengambil informasi posisi terbuka (support posisi One Click)    |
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
      if(!InpPantauSemuaPosisi && (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      long   type    = PositionGetInteger(POSITION_TYPE);
      double profit  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      double volume  = PositionGetDouble(POSITION_VOLUME);
      double openPrc = PositionGetDouble(POSITION_PRICE_OPEN);

      if(type == POSITION_TYPE_BUY)
      {
         buyCount++;
         buyProfit += profit;
         buyLot += volume;
         // Gunakan harga open BUY terendah agar averaging tidak bertumpuk di tengah
         if(lastBuyPrice == 0.0 || openPrc < lastBuyPrice)
            lastBuyPrice = openPrc;
      }
      else if(type == POSITION_TYPE_SELL)
      {
         sellCount++;
         sellProfit += profit;
         sellLot += volume;
         // Gunakan harga open SELL tertinggi agar averaging tidak bertumpuk di tengah
         if(lastSellPrice == 0.0 || openPrc > lastSellPrice)
            lastSellPrice = openPrc;
      }
   }
}

//+------------------------------------------------------------------+
//| Menghitung nominal target keuntungan berjalan dari % modal       |
//+------------------------------------------------------------------+
double GetTargetKeuntunganPersen()
{
   if(InpModal <= 0.0 || InpPersentaseKeuntungan <= 0.0)
      return(0.0);

   return(InpModal * (InpPersentaseKeuntungan / 100.0));
}

//+------------------------------------------------------------------+
//| Menentukan jumlah digit desimal Lot berdasarkan volume step      |
//+------------------------------------------------------------------+
int GetLotDigits()
{
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(lotStep <= 0.0) return(2);
   if(lotStep < 0.01) return(3);
   return(2);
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
   if(minLot <= 0.0)  minLot  = 0.01;
   if(maxLot <= 0.0)  maxLot  = 100.0;

   lot = MathFloor((lot / lotStep) + 1e-9) * lotStep;
   if(lot < minLot) lot = minLot;
   if(lot > maxLot) lot = maxLot;

   return NormalizeDouble(lot, GetLotDigits());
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

   string result = (isNeg ? "-" : "") + curPrefix + formattedInt;
   if(digits > 0 && decPart != "")
      result += sepDecimal + decPart;

   return(result);
}

//+------------------------------------------------------------------+
//| Mengatur warna background grafik putih dan candle hijau/merah    |
//+------------------------------------------------------------------+
void AturTampilanChart()
{
   ChartSetInteger(0, CHART_MODE, CHART_CANDLES);
   ChartSetInteger(0, CHART_COLOR_BACKGROUND, InpBgColor);
   ChartSetInteger(0, CHART_COLOR_FOREGROUND, clrBlack);
   ChartSetInteger(0, CHART_COLOR_GRID, C'230,233,238');
   ChartSetInteger(0, CHART_COLOR_CANDLE_BULL, InpBullColor);
   ChartSetInteger(0, CHART_COLOR_CHART_UP, InpBullColor);
   ChartSetInteger(0, CHART_COLOR_CANDLE_BEAR, InpBearColor);
   ChartSetInteger(0, CHART_COLOR_CHART_DOWN, InpBearColor);
   ChartSetInteger(0, CHART_COLOR_CHART_LINE, InpBullColor);
   ChartSetInteger(0, CHART_COLOR_VOLUME, InpBullColor);
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| Menambahkan Bollinger Bands & Williams' %R langsung ke grafik    |
//+------------------------------------------------------------------+
void TambahkanIndikatorKeChart()
{
   int beforeBB = ChartIndicatorsTotal(0, 0);
   if(ChartIndicatorAdd(0, 0, handleBB))
   {
      int afterBB = ChartIndicatorsTotal(0, 0);
      if(afterBB > beforeBB)
         g_bbShortName = ChartIndicatorName(0, 0, afterBB - 1);
   }
   else
   {
      Print("Gagal menampilkan Bollinger Bands ke grafik. Error: ", GetLastError());
   }

   int wprWin = (int)ChartGetInteger(0, CHART_WINDOWS_TOTAL);
   if(ChartIndicatorAdd(0, wprWin, handleWPR))
   {
      int wprCount = ChartIndicatorsTotal(0, wprWin);
      if(wprCount > 0)
         g_wprShortName = ChartIndicatorName(0, wprWin, wprCount - 1);
   }
   else
   {
      Print("Gagal menampilkan Williams' %R ke grafik. Error: ", GetLastError());
   }

   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| Menghapus indikator yang ditambahkan EA agar tidak menumpuk      |
//+------------------------------------------------------------------+
void HapusIndikatorDariChart()
{
   if(g_bbShortName != "")
   {
      ChartIndicatorDelete(0, 0, g_bbShortName);
      g_bbShortName = "";
   }

   if(g_wprShortName != "")
   {
      int totalWins = (int)ChartGetInteger(0, CHART_WINDOWS_TOTAL);
      for(int w = totalWins - 1; w >= 1; w--)
      {
         int totalInd = ChartIndicatorsTotal(0, w);
         for(int i = totalInd - 1; i >= 0; i--)
         {
            if(ChartIndicatorName(0, w, i) == g_wprShortName)
               ChartIndicatorDelete(0, w, g_wprShortName);
         }
      }
      g_wprShortName = "";
   }
}

//+------------------------------------------------------------------+
//| Menghitung teks informasi lot transaksi selanjutnya              |
//+------------------------------------------------------------------+
string GetNextLotInfoText(int buyCount, int sellCount)
{
   int lotDigits = GetLotDigits();

   if(buyCount == 0 && sellCount == 0)
   {
      double initLot = NormalizeLot(InpLot);
      return(DoubleToString(initLot, lotDigits) + " (Entry Awal)");
   }

   if(buyCount > 0 && sellCount == 0)
   {
      double nextBuy = NormalizeLot(InpLot * MathPow(InpMartingale, buyCount));
      return(DoubleToString(nextBuy, lotDigits) + " (BUY #" + IntegerToString(buyCount + 1) + ")");
   }

   if(sellCount > 0 && buyCount == 0)
   {
      double nextSell = NormalizeLot(InpLot * MathPow(InpMartingale, sellCount));
      return(DoubleToString(nextSell, lotDigits) + " (SELL #" + IntegerToString(sellCount + 1) + ")");
   }

   double nextBuy  = NormalizeLot(InpLot * MathPow(InpMartingale, buyCount));
   double nextSell = NormalizeLot(InpLot * MathPow(InpMartingale, sellCount));
   return(DoubleToString(nextBuy, lotDigits) + " (B#" + IntegerToString(buyCount + 1) +
          ") | " + DoubleToString(nextSell, lotDigits) + " (S#" + IntegerToString(sellCount + 1) + ")");
}

//+------------------------------------------------------------------+
//| Menampilkan informasi di grafik dengan background                |
//+------------------------------------------------------------------+
void UpdateChartInfo(int buyCount, int sellCount,
                     double buyProfit, double sellProfit,
                     double buyLot, double sellLot)
{
   double balance         = AccountInfoDouble(ACCOUNT_BALANCE);
   double keuntunganTotal = balance - InpModal;
   double keuntunganReal  = keuntunganTotal * InpPengaliKeuntungan;

   string jenisTransaksi = "Tidak Ada";
   if(buyCount > 0 && sellCount > 0)      jenisTransaksi = "BUY & SELL";
   else if(buyCount > 0)                  jenisTransaksi = "BUY";
   else if(sellCount > 0)                 jenisTransaksi = "SELL";

   int    jmlTransaksi     = buyCount + sellCount;
   int    lotDigits        = GetLotDigits();
   double totalLot         = buyLot + sellLot;
   double keuntunganGrup   = buyProfit + sellProfit;
   double targetKeuntungan = GetTargetKeuntunganPersen();
   string targetText       = (targetKeuntungan > 0.0)
                             ? (FormatAngka(targetKeuntungan) + " (" + DoubleToString(InpPersentaseKeuntungan, 2) + "%)")
                             : "Nonaktif";

   bool   algoOn      = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED);
   string modeText    = algoOn ? "Sinyal File (Algo ON)" : "Sinyal File (Algo OFF)";
   string curCode     = GetKodeMataUang();
   string curMode     = (InpMataUang == MATA_UANG_OTOMATIS) ? " (Otomatis)" : " (Manual)";
   string nextLotText = GetNextLotInfoText(buyCount, sellCount);

   bool   fileWaiting = FileIsExist(InpSignalFile);
   string txtFileInfo = "Belum Ada (" + InpSignalFile + ")";
   if(g_lastSignalPayload != "")
   {
      if(fileWaiting)
         txtFileInfo = g_lastSignalPayload + " -> Menunggu Python (" + InpSignalFile + ")";
      else
         txtFileInfo = g_lastSignalPayload + " @ " + g_lastSignalTimeStr + " (Sudah diambil)";
   }
   else if(fileWaiting)
   {
      txtFileInfo = "File ada di " + InpSignalFile + " (Menunggu Python)";
   }

   string txtTitle = "INFORMASI EA NON-AUTO (AKUN2)";
   string txtL0    = "Mata Uang Akun   : " + curCode + curMode;
   string txtL1    = "Modal            : " + FormatAngka(InpModal);
   string txtL2    = "Keuntungan Total : " + FormatAngka(keuntunganTotal);
   string txtL3    = "Keuntungan Real  : " + FormatAngka(keuntunganReal);
   string txtL4    = StringFormat("Jenis Transaksi  : %s", jenisTransaksi);
   string txtL5    = StringFormat("Jml Transaksi    : %d (B:%d | S:%d)", jmlTransaksi, buyCount, sellCount);
   string txtL6    = "Lot Digunakan    : " + DoubleToString(totalLot, lotDigits);
   string txtL7    = "Lot Selanjutnya  : " + nextLotText;
   string txtL8    = "Keuntungan Grup  : " + FormatAngka(keuntunganGrup) + " (B:" + FormatAngka(buyProfit) + " | S:" + FormatAngka(sellProfit) + ")";
   string txtL9    = "Target Profit %  : " + targetText;
   string txtL10   = "Mode Eksekusi    : " + modeText;
   string txtL11   = "Dikirim ke txt   : " + txtFileInfo;

   int maxChars = StringLen(txtTitle);
   maxChars = MathMax(maxChars, StringLen(txtL0));
   maxChars = MathMax(maxChars, StringLen(txtL1));
   maxChars = MathMax(maxChars, StringLen(txtL2));
   maxChars = MathMax(maxChars, StringLen(txtL3));
   maxChars = MathMax(maxChars, StringLen(txtL4));
   maxChars = MathMax(maxChars, StringLen(txtL5));
   maxChars = MathMax(maxChars, StringLen(txtL6));
   maxChars = MathMax(maxChars, StringLen(txtL7));
   maxChars = MathMax(maxChars, StringLen(txtL8));
   maxChars = MathMax(maxChars, StringLen(txtL9));
   maxChars = MathMax(maxChars, StringLen(txtL10));
   maxChars = MathMax(maxChars, StringLen(txtL11));

   // Hitung lebar/posisi panel secara dinamis agar angka mata uang panjang (mis. IDR/USC) tetap muat
   int panelW = MathMax(420, maxChars * 7 + 30);
   int panelH = 258;
   int chartW = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS, 0);
   int chartH = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS, 0);

   int panelX = InpPanelX;
   int panelY = InpPanelY;

   if(InpPanelCorner == CORNER_RIGHT_UPPER || InpPanelCorner == CORNER_RIGHT_LOWER)
      panelX = MathMax(0, chartW - panelW - InpPanelX);

   if(InpPanelCorner == CORNER_LEFT_LOWER || InpPanelCorner == CORNER_RIGHT_LOWER)
      panelY = MathMax(0, chartH - panelH - InpPanelY);

   // Background panel
   string bgName = prefix + "BG";
   if(ObjectFind(0, bgName) < 0)
   {
      ObjectCreate(0, bgName, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bgName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bgName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bgName, OBJPROP_BGCOLOR, C'25,28,36');
      ObjectSetInteger(0, bgName, OBJPROP_COLOR, clrDodgerBlue);
      ObjectSetInteger(0, bgName, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, bgName, OBJPROP_BACK, false);
      ObjectSetInteger(0, bgName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bgName, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(0, bgName, OBJPROP_XDISTANCE, panelX);
   ObjectSetInteger(0, bgName, OBJPROP_YDISTANCE, panelY);
   ObjectSetInteger(0, bgName, OBJPROP_XSIZE, panelW);
   ObjectSetInteger(0, bgName, OBJPROP_YSIZE, panelH);

   // Warna profit dinamis
   color totalClr   = (keuntunganTotal >= 0) ? clrLimeGreen : clrTomato;
   color realClr    = (keuntunganReal >= 0)  ? clrLimeGreen : clrTomato;
   color grupClr    = (keuntunganGrup >= 0)  ? clrLimeGreen : clrTomato;
   color targetClr  = (targetKeuntungan > 0.0) ? clrKhaki : clrSilver;
   color modeClr    = algoOn ? clrKhaki : clrDeepSkyBlue;
   color nextLotClr = (jmlTransaksi > 0) ? clrGold : clrLightSkyBlue;
   color txtClr     = fileWaiting ? clrOrange : clrAqua;

   int textX  = panelX + 12;
   int startY = panelY + 10;
   int stepY  = 18;

   SetLabel("Title", txtTitle, textX, startY, clrGold, 10);
   SetLabel("L0",  txtL0,  textX, startY + stepY * 1, clrSilver);
   SetLabel("L1",  txtL1,  textX, startY + stepY * 2);
   SetLabel("L2",  txtL2,  textX, startY + stepY * 3, totalClr);
   SetLabel("L3",  txtL3,  textX, startY + stepY * 4, realClr);
   SetLabel("L4",  txtL4,  textX, startY + stepY * 5);
   SetLabel("L5",  txtL5,  textX, startY + stepY * 6);
   SetLabel("L6",  txtL6,  textX, startY + stepY * 7);
   SetLabel("L7",  txtL7,  textX, startY + stepY * 8, nextLotClr);
   SetLabel("L8",  txtL8,  textX, startY + stepY * 9, grupClr);
   SetLabel("L9",  txtL9,  textX, startY + stepY * 10, targetClr);
   SetLabel("L10", txtL10, textX, startY + stepY * 11, modeClr);
   SetLabel("L11", txtL11, textX, startY + stepY * 12, txtClr);

   ChartRedraw(0);
}
//+------------------------------------------------------------------+
