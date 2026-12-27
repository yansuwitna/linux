//+------------------------------------------------------------------+
//|                                                        akun3.mq5 |
//|   Dual Entry + Grid 2 Arah Tersembunyi + TP Per Sisi + Panel     |
//|   Copyright 2026                                                 |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>

//--- Enum Mata Uang
enum ENUM_MATA_UANG
{
   MATA_UANG_USD = 0, // USD ($)
   MATA_UANG_IDR = 1  // IDR (Rp)
};

//==================================================================
// 1. PENGATURAN UTAMA (MODAL, GRID & LOT)
//==================================================================
input group "=== 1. Pengaturan Utama ==="
input double         InpModal                  = 1000000000;    // Modal Awal
input double         InpJarakGrid              = 10000;         // Jarak Grid (Points)
input double         InpLot                    = 0.01;          // Lot Awal
input double         InpMartingale             = 2;             // Martingler (Pengali Lot)
input int            InpMartingaleSame         = 1;             // Martingler Sama (Tx per Level Lot)
input double         InpPengaliKeuntungan      = 0.01;          // Pengali Keuntungan Real (Tampilan)
input ENUM_MATA_UANG InpMataUang               = MATA_UANG_IDR; // Mata Uang (USD / IDR)

//==================================================================
// 2. PENGATURAN TARGET & KELIPATAN KEUNTUNGAN
//==================================================================
input group "=== 2. Target & Kelipatan Keuntungan ==="
input double         InpTutupKeuntungan        = 1000000;       // Tutup Keuntungan Dasar per Sisi (Buy/Sell)
input bool           InpGunakanKelipatanProfit = true;          // Aktifkan Kelipatan per Jumlah Tx (true=Aktif, false=Tetap)

//==================================================================
// 3. PENGATURAN WAKTU JEDA TRANSAKSI #2, #3, DST. (OPSI B)
//==================================================================
input group "=== 3. Waktu Jeda Transaksi #2+ ==="
input bool           InpGunakanJeda            = true;          // Aktifkan Waktu Jeda Tx #2+ (true=Aktif, false=Nonaktif)
input int            InpWaktuJedaDetik         = 5;             // Durasi Jeda Konfirmasi Level (Detik, 0=Off)

//==================================================================
// 4. PENGATURAN FILTER ATR (ANTI-SPIKE TRANSAKSI #2+)
//==================================================================
input group "=== 4. Filter ATR (Anti-Spike Tx #2+) ==="
input bool           InpGunakanATR             = true;          // Aktifkan Filter ATR Tx #2+ (true=Aktif, false=Nonaktif)
input int            InpAtrPeriod              = 14;            // Periode ATR
input double         InpAtrRiseRatio           = 1.25;          // Rasio Lonjakan ATR[0]/ATR[1] (0=Off)
input double         InpAtrSpikeMult           = 3.0;           // Pengali Spike True Range Candle[0] vs ATR[1] (0=Off)
input double         InpMaxAtrPoints           = 0.0;           // Batas Maksimal ATR Berjalan (Points, 0=Off)

//==================================================================
// 5. PENGATURAN GRID & TAMPILAN
//==================================================================
input group "=== 5. Pengaturan Grid & Tampilan ==="
input int            InpMaxGridLevel           = 50;            // Maksimal Level Grid per Sisi
input ulong          InpMagicNumber            = 20260303;      // Magic Number
input ulong          InpSlippage               = 30;            // Slippage (Points)
input bool           InpTampilDesimal            = false;         // Tampilkan 2 Digit Desimal
input int            InpPanelX                 = 12;            // Posisi X Tabel Info
input int            InpPanelY                 = 200;           // Posisi Y Tabel Info

//--- Struct Status Posisi & Pending Order
struct SGridState
{
   int    buyCount;
   int    sellCount;
   double buyLot;
   double sellLot;
   double buyProfit;
   double sellProfit;
   double highestBuyPos;
   double lowestBuyPos;
   double highestSellPos;
   double lowestSellPos;

   int    buyStopCount;
   int    sellStopCount;
   double highestBuyStop;
   double lowestSellStop;
};

//--- Global Variables
CTrade   trade;
string   g_prefix            = "AKUN3_";
int      g_handleATR         = INVALID_HANDLE;
bool     g_closingBuy        = false;
bool     g_closingSell       = false;
double   g_nextBuyUp         = 0.0;
double   g_nextBuyDown       = 0.0;
double   g_nextSellUp        = 0.0;
double   g_nextSellDown      = 0.0;
string   g_gvBuyUpKey        = "";
string   g_gvBuyDownKey      = "";
string   g_gvSellUpKey       = "";
string   g_gvSellDownKey     = "";
datetime g_lastErrorTime     = 0;
datetime g_lastBuyRetryTime  = 0;
datetime g_lastSellRetryTime = 0;
datetime g_buyWaitStart      = 0;
datetime g_sellWaitStart     = 0;
int      g_buyWaitDir        = 0;
int      g_sellWaitDir       = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   g_closingBuy        = false;
   g_closingSell       = false;
   g_lastBuyRetryTime  = 0;
   g_lastSellRetryTime = 0;
   g_buyWaitStart      = 0;
   g_sellWaitStart     = 0;
   g_buyWaitDir        = 0;
   g_sellWaitDir       = 0;

   if(InpJarakGrid <= 0.0)
   {
      Print("ERROR: InpJarakGrid harus lebih besar dari 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpLot <= 0.0)
   {
      Print("ERROR: InpLot harus lebih besar dari 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMartingale <= 0.0)
   {
      Print("ERROR: InpMartingale harus lebih besar dari 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMartingaleSame < 1)
   {
      Print("ERROR: InpMartingaleSame minimal 1.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpGunakanATR && InpAtrPeriod < 1)
   {
      Print("ERROR: InpAtrPeriod minimal 1 saat Filter ATR diaktifkan.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpGunakanJeda && InpWaktuJedaDetik < 0)
   {
      Print("PERINGATAN: InpWaktuJedaDetik < 0, waktu jeda dianggap nonaktif (0 detik).");
   }

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpSlippage);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetAsyncMode(false);

   if(InpGunakanATR)
   {
      g_handleATR = iATR(_Symbol, _Period, InpAtrPeriod);
      if(g_handleATR == INVALID_HANDLE)
      {
         Print("ERROR: Gagal membuat handle ATR. Error: ", GetLastError());
         return(INIT_FAILED);
      }
   }

   // Kunci GlobalVariable terminal untuk menjaga level tersembunyi saat EA restart/ganti timeframe
   BuildGlobalVarKeys();

   // Bersihkan objek panel lama jika ada perubahan jumlah baris dari versi sebelumnya
   ObjectsDeleteAll(0, g_prefix);

   // Peringatan jika akun bukan Hedging
   long marginMode = AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(marginMode != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
   {
      Print("PERINGATAN: Akun bukan mode HEDGING. Strategi grid Buy & Sell bersamaan paling optimal pada akun Hedging.");
   }

   // Kumpulkan kondisi akun saat ini dan siapkan level tersembunyi
   SGridState st;
   CollectGridState(st);

   if(st.buyStopCount > 0 || st.sellStopCount > 0)
   {
      Print("PERINGATAN: Ditemukan ", st.buyStopCount + st.sellStopCount,
            " pending order lama dengan Magic ", InpMagicNumber,
            ". EA ini sekarang menggunakan level tersembunyi (tanpa pending order).");
   }

   if(st.buyCount > 0)
      RestoreBuyVirtualGrid(st);
   else
      ResetBuyVirtualGrid();

   if(st.sellCount > 0)
      RestoreSellVirtualGrid(st);
   else
      ResetSellVirtualGrid();

   bool   atrBlocked = false;
   double atrPoints  = 0.0;
   string atrReason  = "";
   CheckAtrFilter(atrBlocked, atrPoints, atrReason);

   // Tampilkan tabel info segera saat EA dipasang
   UpdateChartInfo(st, atrBlocked, atrPoints, atrReason);

   // Timer 1 detik agar countdown waktu jeda tetap akurat walau tick sepi
   EventSetTimer(1);

   Print("EA akun3.mq5 (Dual Entry + TP Per Sisi + Grid 2 Arah Tersembunyi) berhasil diinisialisasi | Simbol: ", _Symbol,
         " | Grid: ", InpJarakGrid, " pts",
         " | Lot: ", InpLot,
         " | Martingler: ", InpMartingale,
         " | Sama: ", InpMartingaleSame,
         " | Target Dasar/Sisi: ", FormatUang(InpTutupKeuntungan),
         " | Kelipatan Tx: ", (InpGunakanKelipatanProfit ? "Aktif" : "Tetap"),
         " | Jeda Tx #2+: ", (IsWaitActive() ? (IntegerToString(InpWaktuJedaDetik) + " dtk") : "Nonaktif"),
         " | Filter ATR Tx #2+: ", (InpGunakanATR ? ("Aktif (P=" + IntegerToString(InpAtrPeriod) + ")") : "Nonaktif"));

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_handleATR != INVALID_HANDLE)
   {
      IndicatorRelease(g_handleATR);
      g_handleATR = INVALID_HANDLE;
   }
   ObjectsDeleteAll(0, g_prefix);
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
//| Expert timer function (1 detik untuk countdown waktu jeda)       |
//+------------------------------------------------------------------+
void OnTimer()
{
   ProcessEA();
}

//+------------------------------------------------------------------+
//| Logika utama EA (dipanggil dari OnTick dan OnTimer)              |
//+------------------------------------------------------------------+
void ProcessEA()
{
   SGridState st;
   CollectGridState(st);

   bool canTrade = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) &&
                   (bool)MQLInfoInteger(MQL_TRADE_ALLOWED);

   // Evaluasi Filter ATR (hanya memblokir transaksi #2, #3, dst.; tidak memblokir #1 & Close)
   bool   atrBlocked = false;
   double atrPoints  = 0.0;
   string atrReason  = "";
   CheckAtrFilter(atrBlocked, atrPoints, atrReason);

   // Jalankan sisi BUY & SELL secara independen (TP & penutupan per sisi, entry #1 langsung saat sisi kosong)
   bool changedBuy  = ProcessBuySide(st, canTrade, atrBlocked);
   bool changedSell = ProcessSellSide(st, canTrade, atrBlocked);

   if(changedBuy || changedSell)
      CollectGridState(st);

   // Perbarui tabel informasi di grafik
   UpdateChartInfo(st, atrBlocked, atrPoints, atrReason);
}

//+------------------------------------------------------------------+
//| Kumpulkan informasi posisi terbuka & pending order               |
//+------------------------------------------------------------------+
void CollectGridState(SGridState &st)
{
   st.buyCount       = 0;
   st.sellCount      = 0;
   st.buyLot         = 0.0;
   st.sellLot        = 0.0;
   st.buyProfit      = 0.0;
   st.sellProfit     = 0.0;
   st.highestBuyPos  = 0.0;
   st.lowestBuyPos   = 0.0;
   st.highestSellPos = 0.0;
   st.lowestSellPos  = 0.0;

   st.buyStopCount   = 0;
   st.sellStopCount  = 0;
   st.highestBuyStop = 0.0;
   st.lowestSellStop = 0.0;

   // Posisi terbuka
   int posTotal = PositionsTotal();
   for(int i = 0; i < posTotal; i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      long   type   = PositionGetInteger(POSITION_TYPE);
      double volume = PositionGetDouble(POSITION_VOLUME);
      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      double openPx = PositionGetDouble(POSITION_PRICE_OPEN);

      if(type == POSITION_TYPE_BUY)
      {
         st.buyCount++;
         st.buyLot    += volume;
         st.buyProfit += profit;
         if(st.highestBuyPos == 0.0 || openPx > st.highestBuyPos)
            st.highestBuyPos = openPx;
         if(st.lowestBuyPos == 0.0 || openPx < st.lowestBuyPos)
            st.lowestBuyPos = openPx;
      }
      else if(type == POSITION_TYPE_SELL)
      {
         st.sellCount++;
         st.sellLot    += volume;
         st.sellProfit += profit;
         if(st.highestSellPos == 0.0 || openPx > st.highestSellPos)
            st.highestSellPos = openPx;
         if(st.lowestSellPos == 0.0 || openPx < st.lowestSellPos)
            st.lowestSellPos = openPx;
      }
   }

   // Pending order
   int ordTotal = OrdersTotal();
   for(int i = 0; i < ordTotal; i++)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;

      long   type   = OrderGetInteger(ORDER_TYPE);
      double openPx = OrderGetDouble(ORDER_PRICE_OPEN);

      if(type == ORDER_TYPE_BUY_STOP)
      {
         st.buyStopCount++;
         if(st.highestBuyStop == 0.0 || openPx > st.highestBuyStop)
            st.highestBuyStop = openPx;
      }
      else if(type == ORDER_TYPE_SELL_STOP)
      {
         st.sellStopCount++;
         if(st.lowestSellStop == 0.0 || openPx < st.lowestSellStop)
            st.lowestSellStop = openPx;
      }
   }
}

//+------------------------------------------------------------------+
//| Bangun nama GlobalVariable terminal yang aman (<= 63 karakter)   |
//+------------------------------------------------------------------+
void BuildGlobalVarKeys()
{
   string magicPart = IntegerToString((long)InpMagicNumber);
   string baseBU    = "A3BU_" + magicPart + "_";
   string baseBD    = "A3BD_" + magicPart + "_";
   string baseSU    = "A3SU_" + magicPart + "_";
   string baseSD    = "A3SD_" + magicPart + "_";
   string sym       = _Symbol;

   int maxPrefixLen = MathMax(MathMax(StringLen(baseBU), StringLen(baseBD)),
                              MathMax(StringLen(baseSU), StringLen(baseSD)));
   int maxSymLen = 63 - maxPrefixLen;
   if(maxSymLen < 1) maxSymLen = 1;
   if(StringLen(sym) > maxSymLen)
      sym = StringSubstr(sym, 0, maxSymLen);

   g_gvBuyUpKey    = baseBU + sym;
   g_gvBuyDownKey  = baseBD + sym;
   g_gvSellUpKey   = baseSU + sym;
   g_gvSellDownKey = baseSD + sym;
}

//+------------------------------------------------------------------+
//| Simpan satu level grid tersembunyi ke GlobalVariable terminal    |
//+------------------------------------------------------------------+
void SaveSideVirtualGrid(string key, double price)
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   if(key != "" && price > 0.0)
      GlobalVariableSet(key, price);
}

//+------------------------------------------------------------------+
//| Reset & hapus satu level grid tersembunyi                        |
//+------------------------------------------------------------------+
void ResetSideVirtualGrid(string key, double &priceVar)
{
   priceVar = 0.0;
   if(MQLInfoInteger(MQL_TESTER)) return;
   if(key != "" && GlobalVariableCheck(key))
      GlobalVariableDel(key);
}

//+------------------------------------------------------------------+
//| Reset kedua batas (atas & bawah) grid BUY & timer jeda           |
//+------------------------------------------------------------------+
void ResetBuyVirtualGrid()
{
   ResetSideVirtualGrid(g_gvBuyUpKey, g_nextBuyUp);
   ResetSideVirtualGrid(g_gvBuyDownKey, g_nextBuyDown);
   ResetWaitState(g_buyWaitStart, g_buyWaitDir);
}

//+------------------------------------------------------------------+
//| Reset kedua batas (atas & bawah) grid SELL & timer jeda          |
//+------------------------------------------------------------------+
void ResetSellVirtualGrid()
{
   ResetSideVirtualGrid(g_gvSellUpKey, g_nextSellUp);
   ResetSideVirtualGrid(g_gvSellDownKey, g_nextSellDown);
   ResetWaitState(g_sellWaitStart, g_sellWaitDir);
}

//+------------------------------------------------------------------+
//| Pulihkan level grid 2 arah tersembunyi sisi BUY                  |
//+------------------------------------------------------------------+
void RestoreBuyVirtualGrid(const SGridState &st)
{
   double gridStep = InpJarakGrid * _Point;

   double savedUp   = 0.0;
   double savedDown = 0.0;
   if(!MQLInfoInteger(MQL_TESTER))
   {
      if(g_gvBuyUpKey != "" && GlobalVariableCheck(g_gvBuyUpKey))
         savedUp = GlobalVariableGet(g_gvBuyUpKey);
      if(g_gvBuyDownKey != "" && GlobalVariableCheck(g_gvBuyDownKey))
         savedDown = GlobalVariableGet(g_gvBuyDownKey);
   }

   if(g_nextBuyUp <= 0.0)
   {
      if(savedUp > 0.0)
         g_nextBuyUp = NormalizePrice(savedUp);
      else if(st.highestBuyPos > 0.0)
         g_nextBuyUp = NormalizePrice(st.highestBuyPos + gridStep);
   }

   if(g_nextBuyDown <= 0.0)
   {
      if(savedDown > 0.0)
         g_nextBuyDown = NormalizePrice(savedDown);
      else if(st.lowestBuyPos > 0.0)
      {
         double downPx = NormalizePrice(st.lowestBuyPos - gridStep);
         g_nextBuyDown = (downPx > 0.0) ? downPx : 0.0;
      }
   }

   if(g_nextBuyUp > 0.0)   SaveSideVirtualGrid(g_gvBuyUpKey, g_nextBuyUp);
   if(g_nextBuyDown > 0.0) SaveSideVirtualGrid(g_gvBuyDownKey, g_nextBuyDown);
}

//+------------------------------------------------------------------+
//| Pulihkan level grid 2 arah tersembunyi sisi SELL                 |
//+------------------------------------------------------------------+
void RestoreSellVirtualGrid(const SGridState &st)
{
   double gridStep = InpJarakGrid * _Point;

   double savedUp   = 0.0;
   double savedDown = 0.0;
   if(!MQLInfoInteger(MQL_TESTER))
   {
      if(g_gvSellUpKey != "" && GlobalVariableCheck(g_gvSellUpKey))
         savedUp = GlobalVariableGet(g_gvSellUpKey);
      if(g_gvSellDownKey != "" && GlobalVariableCheck(g_gvSellDownKey))
         savedDown = GlobalVariableGet(g_gvSellDownKey);
   }

   if(g_nextSellUp <= 0.0)
   {
      if(savedUp > 0.0)
         g_nextSellUp = NormalizePrice(savedUp);
      else if(st.highestSellPos > 0.0)
         g_nextSellUp = NormalizePrice(st.highestSellPos + gridStep);
   }

   if(g_nextSellDown <= 0.0)
   {
      if(savedDown > 0.0)
         g_nextSellDown = NormalizePrice(savedDown);
      else if(st.lowestSellPos > 0.0)
      {
         double downPx = NormalizePrice(st.lowestSellPos - gridStep);
         g_nextSellDown = (downPx > 0.0) ? downPx : 0.0;
      }
   }

   if(g_nextSellUp > 0.0)   SaveSideVirtualGrid(g_gvSellUpKey, g_nextSellUp);
   if(g_nextSellDown > 0.0) SaveSideVirtualGrid(g_gvSellDownKey, g_nextSellDown);
}

//+------------------------------------------------------------------+
//| Buka BUY #1 langsung & set batas grid BUY atas & bawah           |
//+------------------------------------------------------------------+
bool OpenInitialBuy(SGridState &st)
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick) || tick.ask <= 0.0)
      return false;

   double gridStep = InpJarakGrid * _Point;
   double lot      = CalcLot(0);
   string comment  = "A3_B_1";

   bool sent    = trade.Buy(lot, _Symbol, 0.0, 0.0, 0.0, comment);
   uint retcode = trade.ResultRetcode();
   if(sent && (retcode == TRADE_RETCODE_DONE || retcode == TRADE_RETCODE_DONE_PARTIAL))
   {
      double fillPx = trade.ResultPrice();
      if(fillPx <= 0.0) fillPx = tick.ask;

      st.buyCount   = 1;
      g_nextBuyUp   = NormalizePrice(fillPx + gridStep);
      double downPx = NormalizePrice(fillPx - gridStep);
      g_nextBuyDown = (downPx > 0.0) ? downPx : 0.0;

      SaveSideVirtualGrid(g_gvBuyUpKey, g_nextBuyUp);
      SaveSideVirtualGrid(g_gvBuyDownKey, g_nextBuyDown);

      Print("Buka BUY #1 | Fill: ", DoubleToString(fillPx, _Digits),
            " | Lot: ", DoubleToString(lot, VolumeDigits()),
            " | Atas: ", DoubleToString(g_nextBuyUp, _Digits),
            " | Bawah: ", DoubleToString(g_nextBuyDown, _Digits));
      return true;
   }

   LogThrottled("Gagal buka BUY #1 lot=" + DoubleToString(lot, VolumeDigits()) +
                " | " + IntegerToString((long)retcode) +
                " " + trade.ResultRetcodeDescription());
   g_lastBuyRetryTime = TimeCurrent() + 1;
   return false;
}

//+------------------------------------------------------------------+
//| Buka SELL #1 langsung & set batas grid SELL atas & bawah         |
//+------------------------------------------------------------------+
bool OpenInitialSell(SGridState &st)
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick) || tick.bid <= 0.0)
      return false;

   double gridStep = InpJarakGrid * _Point;
   double lot      = CalcLot(0);
   string comment  = "A3_S_1";

   bool sent    = trade.Sell(lot, _Symbol, 0.0, 0.0, 0.0, comment);
   uint retcode = trade.ResultRetcode();
   if(sent && (retcode == TRADE_RETCODE_DONE || retcode == TRADE_RETCODE_DONE_PARTIAL))
   {
      double fillPx = trade.ResultPrice();
      if(fillPx <= 0.0) fillPx = tick.bid;

      st.sellCount   = 1;
      g_nextSellUp   = NormalizePrice(fillPx + gridStep);
      double downPx  = NormalizePrice(fillPx - gridStep);
      g_nextSellDown = (downPx > 0.0) ? downPx : 0.0;

      SaveSideVirtualGrid(g_gvSellUpKey, g_nextSellUp);
      SaveSideVirtualGrid(g_gvSellDownKey, g_nextSellDown);

      Print("Buka SELL #1 | Fill: ", DoubleToString(fillPx, _Digits),
            " | Lot: ", DoubleToString(lot, VolumeDigits()),
            " | Atas: ", DoubleToString(g_nextSellUp, _Digits),
            " | Bawah: ", DoubleToString(g_nextSellDown, _Digits));
      return true;
   }

   LogThrottled("Gagal buka SELL #1 lot=" + DoubleToString(lot, VolumeDigits()) +
                " | " + IntegerToString((long)retcode) +
                " " + trade.ResultRetcodeDescription());
   g_lastSellRetryTime = TimeCurrent() + 1;
   return false;
}

//+------------------------------------------------------------------+
//| Cek apakah waktu jeda transaksi #2+ sedang aktif                 |
//+------------------------------------------------------------------+
bool IsWaitActive()
{
   return(InpGunakanJeda && InpWaktuJedaDetik > 0);
}

//+------------------------------------------------------------------+
//| Reset state timer waktu jeda untuk satu sisi                     |
//+------------------------------------------------------------------+
void ResetWaitState(datetime &waitStart, int &waitDir)
{
   waitStart = 0;
   waitDir   = 0;
}

//+------------------------------------------------------------------+
//| Hitung target tutup keuntungan per sisi (tetap atau linear)      |
//+------------------------------------------------------------------+
double CalcSideTargetProfit(int sideCount)
{
   if(InpTutupKeuntungan <= 0.0)
      return(0.0);
   if(!InpGunakanKelipatanProfit)
      return(InpTutupKeuntungan);
   if(sideCount <= 0)
      return(0.0);
   return(InpTutupKeuntungan * (double)sideCount);
}

//+------------------------------------------------------------------+
//| Cek Filter ATR (deteksi lonjakan ATR & spike candle berjalan)    |
//+------------------------------------------------------------------+
void CheckAtrFilter(bool &isBlocked, double &atrPointsOut, string &statusReason)
{
   isBlocked    = false;
   atrPointsOut = 0.0;
   statusReason = "Nonaktif";

   if(!InpGunakanATR)
      return;

   if(g_handleATR == INVALID_HANDLE)
   {
      isBlocked    = true;
      statusReason = "Handle ATR invalid";
      return;
   }

   double atr[];
   ArraySetAsSeries(atr, true);
   if(CopyBuffer(g_handleATR, 0, 0, 2, atr) < 2)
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
         if(high0 > 0.0 && low0 > 0.0 && close1 > 0.0)
         {
            double tr0 = MathMax(high0 - low0,
                         MathMax(MathAbs(high0 - close1), MathAbs(low0 - close1)));
            if(tr0 >= atr1 * InpAtrSpikeMult)
            {
               isBlocked    = true;
               statusReason = "Spike Candle";
               return;
            }
         }
      }
   }

   statusReason = "Aman";
}

//+------------------------------------------------------------------+
//| Evaluasi timer konfirmasi level bertahan (Opsi B) untuk Tx #2+   |
//+------------------------------------------------------------------+
bool CheckWaitTimer(string sideLabel, int nextIdx, string dirLabel, int curDir,
                    bool conditionsMet, bool atrBlocked, datetime now,
                    datetime &waitStart, int &waitDir)
{
   if(!conditionsMet)
   {
      if(waitStart != 0)
      {
         string reason = atrBlocked ? "Filter ATR memblokir" : "harga keluar dari level grid";
         Print("Jeda ", sideLabel, " #", IntegerToString(nextIdx),
               " dibatalkan/reset (", reason, ").");
         ResetWaitState(waitStart, waitDir);
      }
      return(false);
   }

   if(!IsWaitActive())
   {
      ResetWaitState(waitStart, waitDir);
      return(true);
   }

   if(waitStart != 0 && curDir != waitDir)
   {
      Print("Jeda ", sideLabel, " #", IntegerToString(nextIdx),
            " di-reset karena arah trigger berubah ke [", dirLabel, "].");
      ResetWaitState(waitStart, waitDir);
   }

   if(waitStart == 0)
   {
      waitStart = now;
      waitDir   = curDir;
      Print("Syarat ", sideLabel, " #", IntegerToString(nextIdx),
            " [", dirLabel, "] terpenuhi. Memulai waktu jeda ",
            InpWaktuJedaDetik, " detik...");
      return(false);
   }

   if(now < waitStart)
   {
      waitStart = now;
      return(false);
   }

   long elapsed = (long)(now - waitStart);
   if(elapsed < InpWaktuJedaDetik)
      return(false);

   return(true);
}

//+------------------------------------------------------------------+
//| Kelola siklus BUY independen (TP, close, re-entry, grid 2 arah)  |
//+------------------------------------------------------------------+
bool ProcessBuySide(SGridState &st, bool canTrade, bool atrBlocked)
{
   bool     changed   = false;
   datetime now       = TimeCurrent();
   double   gridStep  = InpJarakGrid * _Point;
   int      maxLevels = MathMax(1, InpMaxGridLevel);
   double   targetBuy = CalcSideTargetProfit(st.buyCount);

   // 1. Jika sedang menutup semua BUY (retry sampai seluruh transaksi BUY benar-benar tertutup)
   if(g_closingBuy)
   {
      ResetWaitState(g_buyWaitStart, g_buyWaitDir);
      if(!canTrade) return false;

      if(st.buyStopCount > 0) DeleteSidePendingOrders(ORDER_TYPE_BUY_STOP);
      if(st.buyCount > 0)     CloseSidePositions(POSITION_TYPE_BUY);
      changed = true;

      int remPos = 0, remPend = 0;
      CountSideOrders(POSITION_TYPE_BUY, ORDER_TYPE_BUY_STOP, remPos, remPend);
      st.buyCount     = remPos;
      st.buyStopCount = remPend;

      if(remPos > 0 || remPend > 0)
         return true;

      // Semua transaksi BUY sudah tertutup -> reset & langsung beli BUY #1 baru (tidak diblokir ATR/jeda)
      g_closingBuy       = false;
      g_lastBuyRetryTime = 0;
      ResetBuyVirtualGrid();
      Print("Semua transaksi BUY selesai ditutup. Membuka BUY baru...");
      OpenInitialBuy(st);
      return true;
   }

   // 2. Cek apakah profit sisi BUY sudah mencapai target (hanya BUY yang ditutup)
   if(st.buyCount > 0 && targetBuy > 0.0 && st.buyProfit >= targetBuy)
   {
      ResetWaitState(g_buyWaitStart, g_buyWaitDir);
      if(!canTrade) return false;

      Print("TARGET BUY TERCAPAI! Profit BUY: ", FormatUang(st.buyProfit),
            " >= Target (", st.buyCount, " tx): ", FormatUang(targetBuy),
            " | Menutup semua posisi BUY saja...");

      g_closingBuy = true;
      if(st.buyStopCount > 0) DeleteSidePendingOrders(ORDER_TYPE_BUY_STOP);
      CloseSidePositions(POSITION_TYPE_BUY);
      changed = true;

      int remPos = 0, remPend = 0;
      CountSideOrders(POSITION_TYPE_BUY, ORDER_TYPE_BUY_STOP, remPos, remPend);
      st.buyCount     = remPos;
      st.buyStopCount = remPend;

      if(remPos == 0 && remPend == 0)
      {
         g_closingBuy       = false;
         g_lastBuyRetryTime = 0;
         ResetBuyVirtualGrid();
         Print("Semua transaksi BUY selesai ditutup. Membuka BUY baru...");
         OpenInitialBuy(st);
      }
      return true;
   }

   if(!canTrade)
   {
      ResetWaitState(g_buyWaitStart, g_buyWaitDir);
      return false;
   }

   // 3. Jika belum ada transaksi BUY sama sekali -> langsung buka BUY #1 (tidak diblokir ATR/jeda)
   if(st.buyCount == 0)
   {
      if(g_nextBuyUp > 0.0 || g_nextBuyDown > 0.0 || g_buyWaitStart != 0)
         ResetBuyVirtualGrid();

      if(now >= g_lastBuyRetryTime)
         changed = OpenInitialBuy(st) || changed;
      return changed;
   }

   // 4. BUY aktif -> pantau grid 2 arah tersembunyi sisi BUY (transaksi #2, #3, dst. pakai Filter ATR & Jeda)
   if(st.buyCount >= maxLevels)
   {
      ResetWaitState(g_buyWaitStart, g_buyWaitDir);
      return changed;
   }

   if(g_nextBuyUp <= 0.0 || g_nextBuyDown <= 0.0)
      RestoreBuyVirtualGrid(st);

   MqlTick tick;
   while(now >= g_lastBuyRetryTime && st.buyCount < maxLevels)
   {
      if(!SymbolInfoTick(_Symbol, tick) || tick.ask <= 0.0)
         break;

      bool   hitUp    = (g_nextBuyUp > 0.0 && tick.ask >= g_nextBuyUp);
      bool   hitDown  = (g_nextBuyDown > 0.0 && tick.ask <= g_nextBuyDown);
      bool   gridMet  = (hitUp || hitDown);
      int    curDir   = hitUp ? 1 : (hitDown ? -1 : 0);
      string dirLabel = hitUp ? "NAIK" : (hitDown ? "TURUN" : "");

      bool conditionsMet = (gridMet && !atrBlocked);
      if(!CheckWaitTimer("BUY", st.buyCount + 1, dirLabel, curDir, conditionsMet, atrBlocked, now,
                         g_buyWaitStart, g_buyWaitDir))
         break;

      double triggerPrice = hitUp ? g_nextBuyUp : g_nextBuyDown;
      double lot          = CalcLot(st.buyCount);
      string comment      = "A3_B_" + IntegerToString(st.buyCount + 1);

      bool sent    = trade.Buy(lot, _Symbol, 0.0, 0.0, 0.0, comment);
      uint retcode = trade.ResultRetcode();

      // Reset timer setelah percobaan eksekusi (transaksi berikutnya mulai hitung jeda baru)
      ResetWaitState(g_buyWaitStart, g_buyWaitDir);

      if(sent && (retcode == TRADE_RETCODE_DONE || retcode == TRADE_RETCODE_DONE_PARTIAL))
      {
         st.buyCount++;
         changed = true;
         double fillPx = trade.ResultPrice();
         if(fillPx <= 0.0) fillPx = tick.ask;

         if(hitUp)
         {
            g_nextBuyUp = NormalizePrice(triggerPrice + gridStep);
            SaveSideVirtualGrid(g_gvBuyUpKey, g_nextBuyUp);
         }
         else
         {
            double downPx = NormalizePrice(triggerPrice - gridStep);
            g_nextBuyDown = (downPx > 0.0) ? downPx : 0.0;
            SaveSideVirtualGrid(g_gvBuyDownKey, g_nextBuyDown);
         }

         Print("Trigger BUY #", st.buyCount, " [", dirLabel, "]",
               " | Level: ", DoubleToString(triggerPrice, _Digits),
               " | Fill: ", DoubleToString(fillPx, _Digits),
               " | Lot: ", DoubleToString(lot, VolumeDigits()));

         if(IsWaitActive())
            break;
      }
      else
      {
         LogThrottled("Gagal BUY #" + IntegerToString(st.buyCount + 1) +
                      " [" + dirLabel + "]" +
                      " level=" + DoubleToString(triggerPrice, _Digits) +
                      " lot=" + DoubleToString(lot, VolumeDigits()) +
                      " | " + IntegerToString((long)retcode) +
                      " " + trade.ResultRetcodeDescription());
         g_lastBuyRetryTime = now + 1;
         break;
      }
   }

   return changed;
}

//+------------------------------------------------------------------+
//| Kelola siklus SELL independen (TP, close, re-entry, grid 2 arah) |
//+------------------------------------------------------------------+
bool ProcessSellSide(SGridState &st, bool canTrade, bool atrBlocked)
{
   bool     changed    = false;
   datetime now        = TimeCurrent();
   double   gridStep   = InpJarakGrid * _Point;
   int      maxLevels  = MathMax(1, InpMaxGridLevel);
   double   targetSell = CalcSideTargetProfit(st.sellCount);

   // 1. Jika sedang menutup semua SELL (retry sampai seluruh transaksi SELL benar-benar tertutup)
   if(g_closingSell)
   {
      ResetWaitState(g_sellWaitStart, g_sellWaitDir);
      if(!canTrade) return false;

      if(st.sellStopCount > 0) DeleteSidePendingOrders(ORDER_TYPE_SELL_STOP);
      if(st.sellCount > 0)     CloseSidePositions(POSITION_TYPE_SELL);
      changed = true;

      int remPos = 0, remPend = 0;
      CountSideOrders(POSITION_TYPE_SELL, ORDER_TYPE_SELL_STOP, remPos, remPend);
      st.sellCount     = remPos;
      st.sellStopCount = remPend;

      if(remPos > 0 || remPend > 0)
         return true;

      // Semua transaksi SELL sudah tertutup -> reset & langsung jual SELL #1 baru (tidak diblokir ATR/jeda)
      g_closingSell       = false;
      g_lastSellRetryTime = 0;
      ResetSellVirtualGrid();
      Print("Semua transaksi SELL selesai ditutup. Membuka SELL baru...");
      OpenInitialSell(st);
      return true;
   }

   // 2. Cek apakah profit sisi SELL sudah mencapai target (hanya SELL yang ditutup)
   if(st.sellCount > 0 && targetSell > 0.0 && st.sellProfit >= targetSell)
   {
      ResetWaitState(g_sellWaitStart, g_sellWaitDir);
      if(!canTrade) return false;

      Print("TARGET SELL TERCAPAI! Profit SELL: ", FormatUang(st.sellProfit),
            " >= Target (", st.sellCount, " tx): ", FormatUang(targetSell),
            " | Menutup semua posisi SELL saja...");

      g_closingSell = true;
      if(st.sellStopCount > 0) DeleteSidePendingOrders(ORDER_TYPE_SELL_STOP);
      CloseSidePositions(POSITION_TYPE_SELL);
      changed = true;

      int remPos = 0, remPend = 0;
      CountSideOrders(POSITION_TYPE_SELL, ORDER_TYPE_SELL_STOP, remPos, remPend);
      st.sellCount     = remPos;
      st.sellStopCount = remPend;

      if(remPos == 0 && remPend == 0)
      {
         g_closingSell       = false;
         g_lastSellRetryTime = 0;
         ResetSellVirtualGrid();
         Print("Semua transaksi SELL selesai ditutup. Membuka SELL baru...");
         OpenInitialSell(st);
      }
      return true;
   }

   if(!canTrade)
   {
      ResetWaitState(g_sellWaitStart, g_sellWaitDir);
      return false;
   }

   // 3. Jika belum ada transaksi SELL sama sekali -> langsung buka SELL #1 (tidak diblokir ATR/jeda)
   if(st.sellCount == 0)
   {
      if(g_nextSellUp > 0.0 || g_nextSellDown > 0.0 || g_sellWaitStart != 0)
         ResetSellVirtualGrid();

      if(now >= g_lastSellRetryTime)
         changed = OpenInitialSell(st) || changed;
      return changed;
   }

   // 4. SELL aktif -> pantau grid 2 arah tersembunyi sisi SELL (transaksi #2, #3, dst. pakai Filter ATR & Jeda)
   if(st.sellCount >= maxLevels)
   {
      ResetWaitState(g_sellWaitStart, g_sellWaitDir);
      return changed;
   }

   if(g_nextSellUp <= 0.0 || g_nextSellDown <= 0.0)
      RestoreSellVirtualGrid(st);

   MqlTick tick;
   while(now >= g_lastSellRetryTime && st.sellCount < maxLevels)
   {
      if(!SymbolInfoTick(_Symbol, tick) || tick.bid <= 0.0)
         break;

      bool   hitUp    = (g_nextSellUp > 0.0 && tick.bid >= g_nextSellUp);
      bool   hitDown  = (g_nextSellDown > 0.0 && tick.bid <= g_nextSellDown);
      bool   gridMet  = (hitUp || hitDown);
      int    curDir   = hitUp ? 1 : (hitDown ? -1 : 0);
      string dirLabel = hitUp ? "NAIK" : (hitDown ? "TURUN" : "");

      bool conditionsMet = (gridMet && !atrBlocked);
      if(!CheckWaitTimer("SELL", st.sellCount + 1, dirLabel, curDir, conditionsMet, atrBlocked, now,
                         g_sellWaitStart, g_sellWaitDir))
         break;

      double triggerPrice = hitUp ? g_nextSellUp : g_nextSellDown;
      double lot          = CalcLot(st.sellCount);
      string comment      = "A3_S_" + IntegerToString(st.sellCount + 1);

      bool sent    = trade.Sell(lot, _Symbol, 0.0, 0.0, 0.0, comment);
      uint retcode = trade.ResultRetcode();

      // Reset timer setelah percobaan eksekusi (transaksi berikutnya mulai hitung jeda baru)
      ResetWaitState(g_sellWaitStart, g_sellWaitDir);

      if(sent && (retcode == TRADE_RETCODE_DONE || retcode == TRADE_RETCODE_DONE_PARTIAL))
      {
         st.sellCount++;
         changed = true;
         double fillPx = trade.ResultPrice();
         if(fillPx <= 0.0) fillPx = tick.bid;

         if(hitUp)
         {
            g_nextSellUp = NormalizePrice(triggerPrice + gridStep);
            SaveSideVirtualGrid(g_gvSellUpKey, g_nextSellUp);
         }
         else
         {
            double downPx  = NormalizePrice(triggerPrice - gridStep);
            g_nextSellDown = (downPx > 0.0) ? downPx : 0.0;
            SaveSideVirtualGrid(g_gvSellDownKey, g_nextSellDown);
         }

         Print("Trigger SELL #", st.sellCount, " [", dirLabel, "]",
               " | Level: ", DoubleToString(triggerPrice, _Digits),
               " | Fill: ", DoubleToString(fillPx, _Digits),
               " | Lot: ", DoubleToString(lot, VolumeDigits()));

         if(IsWaitActive())
            break;
      }
      else
      {
         LogThrottled("Gagal SELL #" + IntegerToString(st.sellCount + 1) +
                      " [" + dirLabel + "]" +
                      " level=" + DoubleToString(triggerPrice, _Digits) +
                      " lot=" + DoubleToString(lot, VolumeDigits()) +
                      " | " + IntegerToString((long)retcode) +
                      " " + trade.ResultRetcodeDescription());
         g_lastSellRetryTime = now + 1;
         break;
      }
   }

   return changed;
}

//+------------------------------------------------------------------+
//| Hitung sisa posisi & pending order untuk satu sisi saja          |
//+------------------------------------------------------------------+
void CountSideOrders(ENUM_POSITION_TYPE posType, ENUM_ORDER_TYPE pendType, int &posCount, int &pendCount)
{
   posCount  = 0;
   pendCount = 0;

   int posTotal = PositionsTotal();
   for(int i = 0; i < posTotal; i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == posType)
         posCount++;
   }

   int ordTotal = OrdersTotal();
   for(int i = 0; i < ordTotal; i++)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      if((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE) == pendType)
         pendCount++;
   }
}

//+------------------------------------------------------------------+
//| Hapus pending order lama untuk satu sisi (BUY_STOP / SELL_STOP)  |
//+------------------------------------------------------------------+
void DeleteSidePendingOrders(ENUM_ORDER_TYPE pendType)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      if((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE) != pendType) continue;

      if(!trade.OrderDelete(ticket))
      {
         LogThrottled("Gagal hapus pending #" + IntegerToString((long)ticket) +
                      " | " + IntegerToString(trade.ResultRetcode()) +
                      " " + trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
//| Tutup seluruh posisi terbuka untuk satu sisi (BUY atau SELL)     |
//+------------------------------------------------------------------+
void CloseSidePositions(ENUM_POSITION_TYPE posType)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != posType) continue;

      if(!trade.PositionClose(ticket))
      {
         LogThrottled("Gagal tutup posisi #" + IntegerToString((long)ticket) +
                      " | " + IntegerToString(trade.ResultRetcode()) +
                      " " + trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
//| Hitung Lot dengan Martingler dan Martingler Sama                 |
//+------------------------------------------------------------------+
double CalcLot(int idx)
{
   int same   = MathMax(1, InpMartingaleSame);
   int level  = idx / same;
   double lot = InpLot * MathPow(InpMartingale, level);

   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(lotStep > 0.0)
      lot = MathRound(lot / lotStep) * lotStep;
   if(lot < minLot) lot = minLot;
   if(lot > maxLot) lot = maxLot;

   return NormalizeDouble(lot, VolumeDigits());
}

//+------------------------------------------------------------------+
//| Ambil jumlah digit desimal Lot sesuai broker                     |
//+------------------------------------------------------------------+
int VolumeDigits()
{
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0.0) return 2;

   int digits = 0;
   while(digits < 8 && MathAbs(step - MathRound(step)) > 1e-8)
   {
      step *= 10.0;
      digits++;
   }
   return digits;
}

//+------------------------------------------------------------------+
//| Normalisasi harga sesuai Tick Size simbol                        |
//+------------------------------------------------------------------+
double NormalizePrice(double price)
{
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize > 0.0)
      price = MathRound(price / tickSize) * tickSize;
   return NormalizeDouble(price, _Digits);
}

//+------------------------------------------------------------------+
//| Log error dibatasi agar tidak membanjiri tab Experts             |
//+------------------------------------------------------------------+
void LogThrottled(string msg)
{
   datetime now = TimeCurrent();
   if(now - g_lastErrorTime >= 5)
   {
      Print(msg);
      g_lastErrorTime = now;
   }
}

//+------------------------------------------------------------------+
//| Format angka mata uang fleksibel (USD / IDR)                     |
//+------------------------------------------------------------------+
string FormatUang(double value)
{
   int    digits  = InpTampilDesimal ? 2 : 0;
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

   string sepThousand = (InpMataUang == MATA_UANG_IDR) ? "." : ",";
   string sepDecimal  = (InpMataUang == MATA_UANG_IDR) ? "," : ".";
   string symbol      = (InpMataUang == MATA_UANG_IDR) ? "Rp " : "$ ";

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

   string result = (isNeg ? "-" : "") + symbol + formattedInt;
   if(InpTampilDesimal && decPart != "")
      result += sepDecimal + decPart;

   return result;
}

//+------------------------------------------------------------------+
//| Helper membuat / memperbarui persegi background                  |
//+------------------------------------------------------------------+
void SetRect(string name, int x, int y, int w, int h, color bgColor, color borderColor, int borderWidth = 1)
{
   string objName = g_prefix + name;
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
//| Helper membuat / memperbarui label teks                          |
//+------------------------------------------------------------------+
void SetText(string name, string text, int x, int y, color clr, int fontSize = 9, string font = "Consolas")
{
   string objName = g_prefix + name;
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
   SetText(id + "_K", label, x, y, labelColor, fontSize, "Consolas");
   SetText(id + "_C", ":", x + colonOffset, y, C'120,135,155', fontSize, "Consolas");
   SetText(id + "_V", value, x + valueOffset, y, valueColor, fontSize, "Consolas");
}

//+------------------------------------------------------------------+
//| Format teks target profit per sisi beserta indikator kelipatan   |
//+------------------------------------------------------------------+
string FormatSideTargetText(int sideCount, double targetVal, color &clrOut)
{
   if(InpTutupKeuntungan <= 0.0)
   {
      clrOut = clrSilver;
      return "Nonaktif";
   }

   if(!InpGunakanKelipatanProfit)
   {
      clrOut = clrKhaki;
      return FormatUang(targetVal) + " (Tetap)";
   }

   if(sideCount > 0)
   {
      clrOut = clrKhaki;
      return FormatUang(targetVal) + " (" + IntegerToString(sideCount) + "x)";
   }

   clrOut = clrSilver;
   return FormatUang(0.0) + " (0x)";
}

//+------------------------------------------------------------------+
//| Format teks kurang profit untuk mencapai target per sisi         |
//+------------------------------------------------------------------+
string FormatKurangText(int sideCount, double kurangVal, color &clrOut)
{
   if(InpTutupKeuntungan <= 0.0)
   {
      clrOut = clrSilver;
      return "Nonaktif";
   }

   if(InpGunakanKelipatanProfit && sideCount == 0)
   {
      clrOut = clrSilver;
      return FormatUang(0.0);
   }

   clrOut = (kurangVal <= 0.0) ? clrLimeGreen : clrGold;
   return FormatUang(kurangVal);
}

//+------------------------------------------------------------------+
//| Format teks countdown waktu jeda transaksi #2+                   |
//+------------------------------------------------------------------+
string FormatWaitStatus(datetime now, color &clrOut)
{
   if(!IsWaitActive())
   {
      clrOut = clrSilver;
      return "Nonaktif";
   }

   string parts = "";
   if(g_buyWaitStart > 0)
   {
      long el = MathMax(0, (long)(now - g_buyWaitStart));
      parts += StringFormat("B:%d/%ds", (int)el, InpWaktuJedaDetik);
   }
   if(g_sellWaitStart > 0)
   {
      if(parts != "") parts += " | ";
      long el = MathMax(0, (long)(now - g_sellWaitStart));
      parts += StringFormat("S:%d/%ds", (int)el, InpWaktuJedaDetik);
   }

   if(parts != "")
   {
      clrOut = clrGold;
      return parts;
   }

   clrOut = clrSilver;
   return StringFormat("Standby (%d dtk)", InpWaktuJedaDetik);
}

//+------------------------------------------------------------------+
//| Format teks status per sisi (Buy / Sell)                         |
//+------------------------------------------------------------------+
string FormatSideStatus(bool canTrade, bool isClosing, string closingText,
                        int sideCount, datetime waitStart, bool atrBlocked,
                        int maxLevels, datetime now, color &clrOut)
{
   if(!canTrade)
   {
      clrOut = clrOrangeRed;
      return "AUTOTRADE NONAKTIF";
   }
   if(isClosing)
   {
      clrOut = clrGold;
      return closingText;
   }
   if(sideCount > 0 && sideCount >= maxLevels)
   {
      clrOut = clrAqua;
      return "AKTIF (MAX LEVEL)";
   }
   if(sideCount > 0 && atrBlocked)
   {
      clrOut = clrOrange;
      return "AKTIF (ATR BLOKIR #2+)";
   }
   if(sideCount > 0 && waitStart > 0)
   {
      long el = MathMax(0, (long)(now - waitStart));
      clrOut = clrGold;
      return StringFormat("JEDA #%d (%d/%d dtk)", sideCount + 1, (int)el, InpWaktuJedaDetik);
   }
   if(sideCount > 0)
   {
      clrOut = clrLimeGreen;
      return "AKTIF";
   }

   clrOut = clrKhaki;
   return "MENUNGGU BUKA";
}

//+------------------------------------------------------------------+
//| Tampilkan informasi EA dalam tabel ber-background di grafik      |
//+------------------------------------------------------------------+
void UpdateChartInfo(const SGridState &st, bool atrBlocked, double atrPoints, string atrReason)
{
   // Lewati redraw saat backtest non-visual agar pengujian cepat
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))
      return;

   datetime now            = TimeCurrent();
   int      maxLevels      = MathMax(1, InpMaxGridLevel);
   double   saldo          = AccountInfoDouble(ACCOUNT_BALANCE);
   double   keuntungan     = saldo - InpModal;
   double   keuntunganReal = keuntungan * InpPengaliKeuntungan;
   double   keuntunganTotal = st.buyProfit + st.sellProfit;
   double   targetBuy      = CalcSideTargetProfit(st.buyCount);
   double   targetSell     = CalcSideTargetProfit(st.sellCount);
   double   kurangBuy      = targetBuy - st.buyProfit;
   double   kurangSell     = targetSell - st.sellProfit;

   int    volDig   = VolumeDigits();
   string curLabel = (InpMataUang == MATA_UANG_IDR) ? "IDR" : "USD";

   bool canTrade = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) &&
                   (bool)MQLInfoInteger(MQL_TRADE_ALLOWED);

   color  targetBuyClr  = clrKhaki;
   color  targetSellClr = clrKhaki;
   string targetBuyText  = FormatSideTargetText(st.buyCount, targetBuy, targetBuyClr);
   string targetSellText = FormatSideTargetText(st.sellCount, targetSell, targetSellClr);

   color  kurangBuyClr  = clrGold;
   color  kurangSellClr = clrGold;
   string kurangBuyText  = FormatKurangText(st.buyCount, kurangBuy, kurangBuyClr);
   string kurangSellText = FormatKurangText(st.sellCount, kurangSell, kurangSellClr);

   string atrText = !InpGunakanATR
                    ? "Nonaktif"
                    : (atrBlocked
                       ? StringFormat("BLOKIR: %s (%.0f pt)", atrReason, atrPoints)
                       : StringFormat("%s (%.0f pt)", atrReason, atrPoints));
   color  atrClr  = !InpGunakanATR ? clrSilver : (atrBlocked ? clrTomato : clrLimeGreen);

   color  waitClr  = clrSilver;
   string waitText = FormatWaitStatus(now, waitClr);

   color  statusBuyClr   = clrKhaki;
   color  statusSellClr  = clrKhaki;
   string statusBuyText  = FormatSideStatus(canTrade, g_closingBuy, "MENUTUP BUY...",
                                            st.buyCount, g_buyWaitStart, atrBlocked,
                                            maxLevels, now, statusBuyClr);
   string statusSellText = FormatSideStatus(canTrade, g_closingSell, "MENUTUP SELL...",
                                            st.sellCount, g_sellWaitStart, atrBlocked,
                                            maxLevels, now, statusSellClr);

   int x           = InpPanelX;
   int y           = InpPanelY;
   int panelW      = 445;
   int rowH        = 19;
   int padX        = 12;
   int headerH     = 28;
   int colonOffset = 148;
   int valueOffset = 162;

   // Tinggi panel dinamis sesuai jumlah baris (17 baris) + 4 garis pemisah
   int panelH = headerH + 8 + (rowH * 17) + (4 * 8) + 4;

   color bgMain     = C'20,25,33';
   color bgHeader   = C'31,42,58';
   color borderClr  = C'56,139,253';
   color dividerClr = C'48,58,74';

   SetRect("BG",     x, y, panelW, panelH, bgMain, borderClr, 1);
   SetRect("HDR",    x, y, panelW, headerH, bgHeader, borderClr, 1);
   SetText("TITLE",  "TABEL INFO EA AKUN 3  [" + curLabel + "]", x + padX, y + 6, clrGold, 10, "Consolas");

   color profitClr   = (keuntungan >= 0.0)      ? clrLimeGreen : clrTomato;
   color realClr     = (keuntunganReal >= 0.0)  ? clrLimeGreen : clrTomato;
   color buyPnlClr   = (st.buyProfit >= 0.0)    ? clrLimeGreen : clrTomato;
   color sellPnlClr  = (st.sellProfit >= 0.0)   ? clrLimeGreen : clrTomato;
   color totalPnlClr = (keuntunganTotal >= 0.0) ? clrLimeGreen : clrTomato;

   int tx = x + padX;
   int ry = y + headerH + 8;

   // Bagian 1: Akun
   SetTableRow("R1", "Modal",           FormatUang(InpModal),       tx, ry, colonOffset, valueOffset, clrWhite);    ry += rowH;
   SetTableRow("R2", "Saldo",           FormatUang(saldo),          tx, ry, colonOffset, valueOffset, clrWhite);    ry += rowH;
   SetTableRow("R3", "Keuntungan",      FormatUang(keuntungan),     tx, ry, colonOffset, valueOffset, profitClr);   ry += rowH;
   SetTableRow("R4", "Keuntungan Real", FormatUang(keuntunganReal), tx, ry, colonOffset, valueOffset, realClr);     ry += rowH;

   ry += 3;
   SetRect("DIV1", tx, ry, panelW - (padX * 2), 1, dividerClr, dividerClr, 0);
   ry += 5;

   // Bagian 2: Transaksi
   string buyInfo  = DoubleToString(st.buyLot, volDig)  + " Lot | " + IntegerToString(st.buyCount)  + " Transaksi";
   string sellInfo = DoubleToString(st.sellLot, volDig) + " Lot | " + IntegerToString(st.sellCount) + " Transaksi";

   SetTableRow("R5", "Transaksi Buy",  buyInfo,  tx, ry, colonOffset, valueOffset, clrAqua);        ry += rowH;
   SetTableRow("R6", "Transaksi Sell", sellInfo, tx, ry, colonOffset, valueOffset, clrLightSalmon); ry += rowH;

   ry += 3;
   SetRect("DIV2", tx, ry, panelW - (padX * 2), 1, dividerClr, dividerClr, 0);
   ry += 5;

   // Bagian 3: Target & Keuntungan per Sisi
   SetTableRow("R7",  "Keuntungan Buy",  FormatUang(st.buyProfit),    tx, ry, colonOffset, valueOffset, buyPnlClr);     ry += rowH;
   SetTableRow("R8",  "Keuntungan Sell", FormatUang(st.sellProfit),   tx, ry, colonOffset, valueOffset, sellPnlClr);    ry += rowH;
   SetTableRow("R9",  "Target Buy",      targetBuyText,               tx, ry, colonOffset, valueOffset, targetBuyClr);  ry += rowH;
   SetTableRow("R10", "Target Sell",     targetSellText,              tx, ry, colonOffset, valueOffset, targetSellClr); ry += rowH;
   SetTableRow("R11", "Kurang Buy",      kurangBuyText,               tx, ry, colonOffset, valueOffset, kurangBuyClr);  ry += rowH;
   SetTableRow("R12", "Kurang Sell",     kurangSellText,              tx, ry, colonOffset, valueOffset, kurangSellClr); ry += rowH;
   SetTableRow("R13", "Total Floating",  FormatUang(keuntunganTotal), tx, ry, colonOffset, valueOffset, totalPnlClr);   ry += rowH;

   ry += 3;
   SetRect("DIV3", tx, ry, panelW - (padX * 2), 1, dividerClr, dividerClr, 0);
   ry += 5;

   // Bagian 4: Filter ATR & Waktu Jeda (Tx #2+)
   SetTableRow("R14", "Filter ATR (#2+)", atrText,  tx, ry, colonOffset, valueOffset, atrClr);  ry += rowH;
   SetTableRow("R15", "Jeda Tx (#2+)",    waitText, tx, ry, colonOffset, valueOffset, waitClr); ry += rowH;

   ry += 3;
   SetRect("DIV4", tx, ry, panelW - (padX * 2), 1, dividerClr, dividerClr, 0);
   ry += 5;

   // Bagian 5: Status per Sisi
   SetTableRow("R16", "Status Buy",  statusBuyText,  tx, ry, colonOffset, valueOffset, statusBuyClr);  ry += rowH;
   SetTableRow("R17", "Status Sell", statusSellText, tx, ry, colonOffset, valueOffset, statusSellClr);

   ChartRedraw(0);
}
//+------------------------------------------------------------------+
