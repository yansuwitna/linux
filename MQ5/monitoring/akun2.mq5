//+------------------------------------------------------------------+
//|                                                        robot.mq5 |
//|                                  Copyright 2026, EA Developer    |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>

//--- Input Parameters
input group "=== Pengaturan Transaksi ==="
input double InpLot                  = 0.01;   // Lot Awal
input double InpJarakTransaksi       = 100.0;  // Jarak Antar Transaksi (Points)
input double InpModal                = 1000.0; // Modal Awal (USD)
input double InpPersentaseKeuntungan = 1.0;    // Target Keuntungan Berjalan (% Modal, 0=Off)
input bool   InpTungguCandleBaru     = true;   // Tunggu Candle Baru Setelah Close %
input double InpMartingale           = 1.5;    // Martingale (Pengali Lot)
input double InpPengaliJarak         = 1.2;    // Pengali Jarak Antar Transaksi
input bool   InpReverseSignal        = false;  // Balik Arah Transaksi (Reverse)

input group "=== Pengaturan Indikator ==="
input int    InpBBPeriod           = 20;     // Bollinger Bands Period
input double InpBBDeviation        = 2.0;    // Bollinger Bands Deviation
input int    InpWPRPeriod          = 14;     // Williams' %R Period
input double InpWPRUpper           = -20.0;  // Williams' %R Garis Atas
input double InpWPRLower           = -80.0;  // Williams' %R Garis Bawah

input group "=== Pengaturan Lainnya ==="
input ulong  InpMagicNumber        = 123456; // Magic Number
input ulong  InpSlippage           = 30;     // Slippage (Points)
input bool   InpShowDecimals       = true;   // Tampilkan 2 Digit Desimal
input double InpPengaliKeuntungan  = 1.0;    // Pengali Keuntungan

//--- Global Variables
CTrade   trade;
int      handleBB;
int      handleWPR;
string   prefix                = "EA_INFO_";
bool     g_closingAll          = false;
datetime g_lastPctCloseBarTime = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   g_closingAll = false;
   g_lastPctCloseBarTime = 0;

   if(InpPersentaseKeuntungan < 0.0)
      Print("Peringatan: InpPersentaseKeuntungan < 0, fitur close persentase dinonaktifkan.");
   else if(InpPersentaseKeuntungan > 0.0 && InpModal <= 0.0)
      Print("Peringatan: InpModal <= 0, fitur close persentase dinonaktifkan.");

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

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(handleBB != INVALID_HANDLE) IndicatorRelease(handleBB);
   if(handleWPR != INVALID_HANDLE) IndicatorRelease(handleWPR);
   ObjectsDeleteAll(0, prefix);
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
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

   // Hitung status posisi terbuka
   int    buyCount = 0, sellCount = 0;
   double buyProfit = 0.0, sellProfit = 0.0;
   double buyLot = 0.0, sellLot = 0.0;
   double lastBuyPrice = 0.0, lastSellPrice = 0.0;

   GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);

   int    totalPositions     = buyCount + sellCount;
   double keuntunganBerjalan = buyProfit + sellProfit;
   double targetKeuntungan   = GetTargetKeuntunganPersen();

   if(totalPositions == 0)
      g_closingAll = false;

   // 1. Cek Kondisi Penutupan (Close All)
   // Ketentuan baru: tutup semua posisi jika keuntungan berjalan >= modal * persentase keuntungan
   if(!g_closingAll && totalPositions > 0 && targetKeuntungan > 0.0 && keuntunganBerjalan >= targetKeuntungan)
   {
      g_closingAll = true;
      Print("Target persentase keuntungan tercapai! Keuntungan berjalan: ", FormatAngka(keuntunganBerjalan),
            " >= Target (", DoubleToString(InpPersentaseKeuntungan, 2), "%): ", FormatAngka(targetKeuntungan));
   }

   if(g_closingAll)
   {
      CloseAllPositions();
      GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);
      totalPositions = buyCount + sellCount;

      if(totalPositions == 0)
      {
         g_closingAll = false;
         g_lastPctCloseBarTime = iTime(_Symbol, _Period, 0);
      }
      else
      {
         UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot);
         return;
      }
   }

   // Ketentuan penutupan lama:
   // Transaksi SELL tertutup semua jika mendapat keuntungan dan William menyentuh garis bawah
   if(sellCount > 0 && sellProfit > 0.0 && wprVal <= InpWPRLower)
   {
      CloseAllByType(POSITION_TYPE_SELL);
      GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);
   }

   // Transaksi BUY tertutup semua jika mendapat keuntungan dan William menyentuh garis atas
   if(buyCount > 0 && buyProfit > 0.0 && wprVal >= InpWPRUpper)
   {
      CloseAllByType(POSITION_TYPE_BUY);
      GetPositionsInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot, lastBuyPrice, lastSellPrice);
   }

   // 2. Cek Kondisi Entry Awal
   datetime currentBarTime = iTime(_Symbol, _Period, 0);
   bool canEntryNew = (!InpTungguCandleBaru || g_lastPctCloseBarTime == 0 || currentBarTime != g_lastPctCloseBarTime);

   // Ambang batas 3/4 bagian dari garis tengah ke garis atas/bawah
   double sellThreshold = middleBB + 0.75 * (upperBB - middleBB);
   double buyThreshold  = middleBB - 0.75 * (middleBB - lowerBB);

   // Sinyal analisa awal
   bool signalSell = (bid > sellThreshold && wprVal > InpWPRUpper);
   bool signalBuy  = (ask < buyThreshold && wprVal < InpWPRLower);

   // Balik arah jika InpReverseSignal aktif
   bool openSell = InpReverseSignal ? signalBuy  : signalSell;
   bool openBuy  = InpReverseSignal ? signalSell : signalBuy;

   // Entry SELL awal: hanya jika belum ada transaksi (buyCount == 0 && sellCount == 0)
   if(canEntryNew && buyCount == 0 && sellCount == 0 && openSell)
   {
      double lot = NormalizeLot(InpLot);
      trade.Sell(lot, _Symbol, bid, 0, 0, "EA Sell Awal");
   }

   // Entry BUY awal: hanya jika belum ada transaksi (buyCount == 0 && sellCount == 0)
   if(canEntryNew && buyCount == 0 && sellCount == 0 && openBuy)
   {
      double lot = NormalizeLot(InpLot);
      trade.Buy(lot, _Symbol, ask, 0, 0, "EA Buy Awal");
   }

   // 3. Cek Kondisi Averaging / Martingale
   if(sellCount > 0)
   {
      double requiredDistance = InpJarakTransaksi * MathPow(InpPengaliJarak, sellCount - 1) * _Point;
      if(bid >= lastSellPrice + requiredDistance)
      {
         double nextLot = NormalizeLot(InpLot * MathPow(InpMartingale, sellCount));
         trade.Sell(nextLot, _Symbol, bid, 0, 0, "EA Sell Martingale #" + IntegerToString(sellCount + 1));
      }
   }

   if(buyCount > 0)
   {
      double requiredDistance = InpJarakTransaksi * MathPow(InpPengaliJarak, buyCount - 1) * _Point;
      if(ask <= lastBuyPrice - requiredDistance)
      {
         double nextLot = NormalizeLot(InpLot * MathPow(InpMartingale, buyCount));
         trade.Buy(nextLot, _Symbol, ask, 0, 0, "EA Buy Martingale #" + IntegerToString(buyCount + 1));
      }
   }

   // 4. Update Informasi pada Grafik
   UpdateChartInfo(buyCount, sellCount, buyProfit, sellProfit, buyLot, sellLot);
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

      long type       = PositionGetInteger(POSITION_TYPE);
      double profit   = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      double volume   = PositionGetDouble(POSITION_VOLUME);
      double openPrc  = PositionGetDouble(POSITION_PRICE_OPEN);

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
//| Menghitung nominal target keuntungan berjalan dari % modal       |
//+------------------------------------------------------------------+
double GetTargetKeuntunganPersen()
{
   if(InpModal <= 0.0 || InpPersentaseKeuntungan <= 0.0)
      return(0.0);

   return(InpModal * (InpPersentaseKeuntungan / 100.0));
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

   lot = MathFloor(lot / lotStep) * lotStep;
   if(lot < minLot) lot = minLot;
   if(lot > maxLot) lot = maxLot;

   return NormalizeDouble(lot, 2);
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
//| Menampilkan informasi di grafik dengan background                |
//+------------------------------------------------------------------+
void UpdateChartInfo(int buyCount, int sellCount,
                     double buyProfit, double sellProfit,
                     double buyLot, double sellLot)
{
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double keuntunganTotal = balance - InpModal;
   double keuntunganReal  = keuntunganTotal * InpPengaliKeuntungan;

   string jenisTransaksi = "Tidak Ada";
   if(buyCount > 0 && sellCount > 0)      jenisTransaksi = "BUY & SELL";
   else if(buyCount > 0)                  jenisTransaksi = "BUY";
   else if(sellCount > 0)                 jenisTransaksi = "SELL";

   int    jmlTransaksi     = buyCount + sellCount;
   double totalLot         = buyLot + sellLot;
   double keuntunganGrup   = buyProfit + sellProfit;
   double targetKeuntungan = GetTargetKeuntunganPersen();
   string targetText       = (targetKeuntungan > 0.0)
                             ? (FormatAngka(targetKeuntungan) + " (" + DoubleToString(InpPersentaseKeuntungan, 2) + "%)")
                             : "Nonaktif";

   // Background panel
   string bgName = prefix + "BG";
   int panelX = 10, panelY = 20, panelW = 360, panelH = 191;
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
   color totalClr  = (keuntunganTotal >= 0) ? clrLimeGreen : clrTomato;
   color realClr   = (keuntunganReal >= 0)  ? clrLimeGreen : clrTomato;
   color grupClr   = (keuntunganGrup >= 0)  ? clrLimeGreen : clrTomato;
   color targetClr = (targetKeuntungan > 0.0) ? clrKhaki : clrSilver;

   int textX = panelX + 12;
   int startY = panelY + 10;
   int stepY = 18;

   SetLabel("Title", "INFORMASI ROBOT EA", textX, startY, clrGold, 10);
   SetLabel("L1", "Modal            : " + FormatAngka(InpModal), textX, startY + stepY * 1);
   SetLabel("L2", "Keuntungan Total : " + FormatAngka(keuntunganTotal), textX, startY + stepY * 2, totalClr);
   SetLabel("L3", "Keuntungan Real  : " + FormatAngka(keuntunganReal), textX, startY + stepY * 3, realClr);
   SetLabel("L4", StringFormat("Jenis Transaksi  : %s", jenisTransaksi), textX, startY + stepY * 4);
   SetLabel("L5", StringFormat("Jml Transaksi    : %d (B:%d | S:%d)", jmlTransaksi, buyCount, sellCount), textX, startY + stepY * 5);
   SetLabel("L6", StringFormat("Lot Digunakan    : %.2f", totalLot), textX, startY + stepY * 6);
   SetLabel("L7", "Keuntungan Grup  : " + FormatAngka(keuntunganGrup) + " (B:" + FormatAngka(buyProfit) + " | S:" + FormatAngka(sellProfit) + ")", textX, startY + stepY * 7, grupClr);
   SetLabel("L8", "Target Profit %  : " + targetText, textX, startY + stepY * 8, targetClr);

   ChartRedraw(0);
}
//+------------------------------------------------------------------+
