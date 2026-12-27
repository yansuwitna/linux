//+------------------------------------------------------------------+
//|                                                      akun2v2.mq5 |
//|                                  Copyright 2026, EA Developer    |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026"
#property version   "2.00"
#property strict

#include <Trade\Trade.mqh>

//--- Input Parameters
input group "=== 1. Pengaturan Modal & Target ==="
input double InpModal                = 1000.0; // Modal Awal (USD)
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
input int    InpBBPeriod             = 20;     // Bollinger Bands Period
input double InpBBDeviation          = 2.0;    // Bollinger Bands Deviation
input int    InpWPRPeriod            = 14;     // Williams' %R Period
input double InpWPRUpper             = -20.0;  // Williams' %R Garis Atas
input double InpWPRLower             = -80.0;  // Williams' %R Garis Bawah

input group "=== 6. Pengaturan Lainnya ==="
input ulong  InpMagicNumber          = 123456; // Magic Number
input ulong  InpSlippage             = 30;     // Slippage (Points)
input bool   InpShowDecimals         = true;   // Tampilkan 2 Digit Desimal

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

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   g_closingAll          = false;
   g_lastPctCloseBarTime = 0;
   g_sellWaitStart       = 0;
   g_buyWaitStart        = 0;

   if(InpPersentaseKeuntungan < 0.0)
      Print("Peringatan: InpPersentaseKeuntungan < 0, fitur close persentase dinonaktifkan.");
   else if(InpPersentaseKeuntungan > 0.0 && InpModal <= 0.0)
      Print("Peringatan: InpModal <= 0, fitur close persentase dinonaktifkan.");

   if(InpWaktuTungguDetik < 0)
      Print("Peringatan: InpWaktuTungguDetik < 0, waktu tunggu dianggap nonaktif (0 detik).");

   if(InpMaxLayer < 0)
      Print("Peringatan: InpMaxLayer < 0, dianggap tanpa batas.");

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

   // Timer 1 detik agar countdown waktu tunggu tetap akurat walau tick jeda
   EventSetTimer(1);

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
//| Logika utama EA (dipanggil dari OnTick dan OnTimer)              |
//+------------------------------------------------------------------+
void ProcessEA()
{
   // Ambil data indikator terbaru
   double bbUpper[], bbMiddle[], bbLower[], wpr[];
   ArraySetAsSeries(bbUpper, true);
   ArraySetAsSeries(bbMiddle, true);
   ArraySetAsSeries(bbLower, true);
   ArraySetAsSeries(wpr, true);

   if(CopyBuffer(handleBB, 1, 0, 2, bbUpper) < 2) return;
   if(CopyBuffer(handleBB, 0, 0, 2, bbMiddle) < 2) return;
   if(CopyBuffer(handleBB, 2, 0, 2, bbLower) < 2) return;
   if(CopyBuffer(handleWPR, 0, 0, 2, wpr) < 2) return;

   double upperBB  = bbUpper[0];
   double middleBB = bbMiddle[0];
   double lowerBB  = bbLower[0];
   double wprVal   = wpr[0];

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) return;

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
      g_closingAll = false;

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
      CloseAllPositions();
      GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);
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
                         atrBlocked, atrPoints, atrReason, spreadBlocked, currentSpread);
         return;
      }
   }

   // Ketentuan penutupan per tipe saat profit > 0 & WPR menyentuh batas lawan
   if(sellCount > 0 && sellProfit > 0.0 && wprVal <= InpWPRLower)
   {
      CloseAllByType(POSITION_TYPE_SELL);
      g_sellWaitStart = 0;
      GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);
   }

   if(buyCount > 0 && buyProfit > 0.0 && wprVal >= InpWPRUpper)
   {
      CloseAllByType(POSITION_TYPE_BUY);
      g_buyWaitStart = 0;
      GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);
   }

   // 2. Cek Kondisi Entry Awal (hanya jika belum ada posisi dan filter ATR & Spread aman)
   datetime currentBarTime = iTime(_Symbol, _Period, 0);
   bool canEntryNew = (!InpTungguCandleBaru || g_lastPctCloseBarTime == 0 || currentBarTime != g_lastPctCloseBarTime);

   double sellThreshold = middleBB + 0.75 * (upperBB - middleBB);
   double buyThreshold  = middleBB - 0.75 * (middleBB - lowerBB);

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

   // 4. Update Informasi pada Grafik
   UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot,
                   atrBlocked, atrPoints, atrReason, spreadBlocked, currentSpread);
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
//| Menutup posisi EA (semua tipe atau tipe tertentu)                |
//+------------------------------------------------------------------+
void ClosePositions(bool filterByType, ENUM_POSITION_TYPE posType = POSITION_TYPE_BUY)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;

      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(filterByType && PositionGetInteger(POSITION_TYPE) != posType) continue;

      if(!trade.PositionClose(ticket))
      {
         Print("Gagal menutup posisi #", ticket,
               " | Retcode: ", trade.ResultRetcode(),
               " | Deskripsi: ", trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
//| Menutup semua posisi berdasarkan tipe (BUY / SELL)               |
//+------------------------------------------------------------------+
void CloseAllByType(ENUM_POSITION_TYPE posType)
{
   ClosePositions(true, posType);
}

//+------------------------------------------------------------------+
//| Menutup semua posisi terbuka milik EA                            |
//+------------------------------------------------------------------+
void CloseAllPositions()
{
   ClosePositions(false);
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
//| Helper format angka dengan pemisah ribuan titik (.)              |
//+------------------------------------------------------------------+
string FormatAngka(double value)
{
   int digits = InpShowDecimals ? 2 : 0;
   bool isNeg = (value < 0);
   double absVal = MathAbs(value);

   string raw = DoubleToString(absVal, digits);
   string intPart = raw;
   string decPart = "";

   int dotPos = StringFind(raw, ".");
   if(dotPos >= 0)
   {
      intPart = StringSubstr(raw, 0, dotPos);
      decPart = StringSubstr(raw, dotPos + 1);
   }

   string formattedInt = "";
   int len = StringLen(intPart);
   int count = 0;
   for(int i = len - 1; i >= 0; i--)
   {
      if(count > 0 && count % 3 == 0)
         formattedInt = "." + formattedInt;
      formattedInt = StringSubstr(intPart, i, 1) + formattedInt;
      count++;
   }

   string result = (isNeg ? "-" : "") + formattedInt;
   if(InpShowDecimals && decPart != "")
      result += "," + decPart;

   return result;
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
//| Menampilkan informasi di grafik dengan background                |
//+------------------------------------------------------------------+
void UpdateChartInfo(int buyCount, int sellCount,
                     double buyProfit, double sellProfit,
                     double buyLot, double sellLot,
                     bool atrBlocked, double atrPoints, string atrReason,
                     bool spreadBlocked, long currentSpread)
{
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

   // Background panel
   string bgName = prefix + "BG";
   int panelX = 10, panelY = 20, panelW = 415, panelH = 248;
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

   // Warna dinamis
   color totalClr  = (keuntunganTotal >= 0) ? clrLimeGreen : clrTomato;
   color realClr   = (keuntunganReal >= 0)  ? clrLimeGreen : clrTomato;
   color grupClr   = (keuntunganGrup >= 0)  ? clrLimeGreen : clrTomato;
   color targetClr = targetAktif ? clrKhaki : clrSilver;
   color atrClr    = !InpGunakanATR ? clrSilver : (atrBlocked ? clrTomato : clrLimeGreen);
   color spreadClr = (!InpGunakanSpreadFilter || InpMaxSpreadPoints <= 0) ? clrSilver : (spreadBlocked ? clrTomato : clrLimeGreen);
   color waitClr   = (g_buyWaitStart > 0 || g_sellWaitStart > 0) ? clrGold : clrSilver;

   int textX  = panelX + 12;
   int startY = panelY + 10;
   int stepY  = 18;

   SetLabel("Title", "INFORMASI ROBOT EA v2", textX, startY, clrGold, 10);
   SetLabel("L1",  "Modal            : " + FormatAngka(InpModal), textX, startY + stepY * 1);
   SetLabel("L2",  "Keuntungan Total : " + FormatAngka(keuntunganTotal), textX, startY + stepY * 2, totalClr);
   SetLabel("L3",  "Keuntungan Real  : " + FormatAngka(keuntunganReal), textX, startY + stepY * 3, realClr);
   SetLabel("L4",  StringFormat("Jenis Transaksi  : %s", jenisTransaksi), textX, startY + stepY * 4);
   SetLabel("L5",  StringFormat("Jml Transaksi    : %d (B:%d%s | S:%d%s)", jmlTransaksi, buyCount, maxLayerText, sellCount, maxLayerText), textX, startY + stepY * 5);
   SetLabel("L6",  StringFormat("Lot Digunakan    : %.2f", totalLot), textX, startY + stepY * 6);
   SetLabel("L7",  "Keuntungan Grup  : " + FormatAngka(keuntunganGrup) + " (B:" + FormatAngka(buyProfit) + " | S:" + FormatAngka(sellProfit) + ")", textX, startY + stepY * 7, grupClr);
   SetLabel("L8",  "Target Profit %  : " + targetText, textX, startY + stepY * 8, targetClr);
   SetLabel("L9",  "Filter ATR       : " + atrText, textX, startY + stepY * 9, atrClr);
   SetLabel("L10", "Filter Spread    : " + spreadText, textX, startY + stepY * 10, spreadClr);
   SetLabel("L11", "Tunggu Order #2+ : " + waitText, textX, startY + stepY * 11, waitClr);

   ChartRedraw(0);
}
//+------------------------------------------------------------------+
