//+------------------------------------------------------------------+
//|                                                        akun3.mq5 |
//|   Grid Buy Stop / Sell Stop Martingale EA + Panel Info Tabel     |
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

//--- Input Utama
input group "=== Pengaturan Utama ==="
input double         InpModal             = 1000.0;        // Modal Awal
input double         InpJarakAwal         = 100.0;         // Jarak Awal dari Harga (Points)
input double         InpJarakGrid         = 200.0;         // Jarak Grid (Points)
input int            InpJumlahGrid        = 5;             // Jumlah Grid (per Sisi Buy/Sell)
input double         InpLot               = 0.01;          // Lot Awal
input double         InpMartingale        = 1.5;           // Martingler (Pengali Lot)
input int            InpMartingaleSame    = 1;             // Martingler Sama (Tx per Level Lot)
input double         InpTutupKeuntungan   = 10.0;          // Tutup Keuntungan (Target Profit)
input double         InpPengaliKeuntungan = 1.0;           // Pengali Keuntungan
input ENUM_MATA_UANG InpMataUang          = MATA_UANG_USD; // Mata Uang (USD / IDR)

//--- Input Pendukung
input group "=== Pengaturan Grid & Tampilan ==="
input int            InpMaxGridLevel      = 50;            // Maksimal Level Grid per Sisi
input ulong          InpMagicNumber       = 20260303;      // Magic Number
input ulong          InpSlippage          = 30;            // Slippage (Points)
input bool           InpTampilDesimal     = true;          // Tampilkan 2 Digit Desimal
input int            InpPanelX            = 12;            // Posisi X Tabel Info
input int            InpPanelY            = 24;            // Posisi Y Tabel Info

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
   double lowestSellPos;

   int    buyStopCount;
   int    sellStopCount;
   double highestBuyStop;
   double lowestSellStop;
};

//--- Global Variables
CTrade   trade;
string   g_prefix        = "AKUN3_";
bool     g_closingAll    = false;
datetime g_lastErrorTime = 0;
datetime g_lastOrderTime = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   if(InpJarakAwal < 0.0)
   {
      Print("ERROR: InpJarakAwal tidak boleh negatif.");
      return(INIT_PARAMETERS_INCORRECT);
   }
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
   if(InpJumlahGrid < 1)
   {
      Print("ERROR: InpJumlahGrid minimal 1.");
      return(INIT_PARAMETERS_INCORRECT);
   }

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpSlippage);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetAsyncMode(false);

   // Peringatan jika akun bukan Hedging
   long marginMode = AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(marginMode != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
   {
      Print("PERINGATAN: Akun bukan mode HEDGING. Strategi grid Buy Stop & Sell Stop bersamaan paling optimal pada akun Hedging.");
   }

   // Tampilkan tabel info segera saat EA dipasang
   SGridState st;
   CollectGridState(st);
   UpdateChartInfo(st);

   Print("EA akun3.mq5 berhasil diinisialisasi | Simbol: ", _Symbol,
         " | Jarak Awal: ", InpJarakAwal, " pts",
         " | Grid: ", InpJarakGrid, " pts",
         " | Lot: ", InpLot,
         " | Martingler: ", InpMartingale,
         " | Sama: ", InpMartingaleSame,
         " | Target: ", FormatUang(InpTutupKeuntungan));

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   ObjectsDeleteAll(0, g_prefix);
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   SGridState st;
   CollectGridState(st);

   int totalPos     = st.buyCount + st.sellCount;
   int totalPending = st.buyStopCount + st.sellStopCount;
   double totalProfit = st.buyProfit + st.sellProfit;

   // 1. Jika sedang proses tutup semua (retry jika sempat gagal di tick sebelumnya)
   if(g_closingAll)
   {
      if(totalPending > 0) DeleteAllPendingOrders();
      if(totalPos > 0)     CloseAllPositions();

      CollectGridState(st);
      if(st.buyCount + st.sellCount == 0 && st.buyStopCount + st.sellStopCount == 0)
      {
         g_closingAll = false;
         Print("Semua posisi & pending order berhasil ditutup. Siap membuat grid baru.");
      }

      UpdateChartInfo(st);
      return;
   }

   // 2. Cek apakah target keuntungan sudah tercapai (baik harga naik maupun turun)
   if(totalPos > 0 && InpTutupKeuntungan > 0.0 && totalProfit >= InpTutupKeuntungan)
   {
      Print("TARGET TERCAPAI! Total Profit: ", FormatUang(totalProfit),
            " >= Target: ", FormatUang(InpTutupKeuntungan),
            " | Menutup semua posisi & pending order...");

      g_closingAll = true;

      // Hapus pending order terlebih dahulu agar tidak terpicu saat proses close
      DeleteAllPendingOrders();
      CloseAllPositions();

      CollectGridState(st);
      if(st.buyCount + st.sellCount == 0 && st.buyStopCount + st.sellStopCount == 0)
         g_closingAll = false;

      UpdateChartInfo(st);
      return;
   }

   // 3. Cek izin trading sebelum pasang order
   bool canTrade = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) &&
                   (bool)MQLInfoInteger(MQL_TRADE_ALLOWED);

   if(canTrade && TimeCurrent() >= g_lastOrderTime)
   {
      // Kondisi A: Kosong (belum ada posisi terbuka)
      if(totalPos == 0)
      {
         if(st.buyStopCount == 0 && st.sellStopCount == 0)
         {
            // Belum ada grid sama sekali -> buat Buy Stop di atas harga & Sell Stop di bawah harga
            PlaceInitialGrid();
            CollectGridState(st);
         }
         else if(st.buyStopCount == 0 || st.sellStopCount == 0)
         {
            // Sisa pending order pincang tanpa posisi terbuka -> bersihkan lalu buat grid ulang
            Print("Pending order tidak seimbang tanpa posisi terbuka. Membuat ulang grid...");
            DeleteAllPendingOrders();
            CollectGridState(st);
            if(st.buyStopCount == 0 && st.sellStopCount == 0)
            {
               PlaceInitialGrid();
               CollectGridState(st);
            }
         }
      }
      // Kondisi B: Grid sudah aktif -> perpanjang grid Buy Stop / Sell Stop jika ada yang terpicu
      else
      {
         MaintainActiveGrid(st);
         CollectGridState(st);
      }
   }

   // 4. Perbarui tabel informasi di grafik
   UpdateChartInfo(st);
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
      }
      else if(type == POSITION_TYPE_SELL)
      {
         st.sellCount++;
         st.sellLot    += volume;
         st.sellProfit += profit;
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
//| Pasang grid awal: Buy Stop tepat di atas & Sell Stop di bawah    |
//+------------------------------------------------------------------+
void PlaceInitialGrid()
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) return;

   double gridStep  = InpJarakGrid * _Point;
   double startStep = InpJarakAwal * _Point;
   double minDist   = GetMinStopDistance();
   double firstDist = MathMax(startStep, minDist);

   int levels = MathMax(1, InpJumlahGrid);
   bool anyFail = false;

   for(int i = 0; i < levels; i++)
   {
      double lot = CalcLot(i);

      // Buy Stop tepat di atas garis harga (Ask)
      double buyPrice = NormalizePrice(ask + firstDist + i * gridStep);
      if(buyPrice < ask + minDist)
         buyPrice = NormalizePrice(ask + minDist);

      string buyComment = "A3_BS_" + IntegerToString(i + 1);
      if(!trade.BuyStop(lot, buyPrice, _Symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, buyComment))
      {
         LogThrottled("Gagal BuyStop #" + IntegerToString(i + 1) +
                      " harga=" + DoubleToString(buyPrice, _Digits) +
                      " lot=" + DoubleToString(lot, VolumeDigits()) +
                      " | " + IntegerToString(trade.ResultRetcode()) +
                      " " + trade.ResultRetcodeDescription());
         anyFail = true;
      }

      // Sell Stop tepat di bawah garis harga (Bid)
      double sellPrice = NormalizePrice(bid - firstDist - i * gridStep);
      if(sellPrice > bid - minDist)
         sellPrice = NormalizePrice(bid - minDist);

      string sellComment = "A3_SS_" + IntegerToString(i + 1);
      if(!trade.SellStop(lot, sellPrice, _Symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, sellComment))
      {
         LogThrottled("Gagal SellStop #" + IntegerToString(i + 1) +
                      " harga=" + DoubleToString(sellPrice, _Digits) +
                      " lot=" + DoubleToString(lot, VolumeDigits()) +
                      " | " + IntegerToString(trade.ResultRetcode()) +
                      " " + trade.ResultRetcodeDescription());
         anyFail = true;
      }
   }

   if(anyFail)
      g_lastOrderTime = TimeCurrent() + 2;
}

//+------------------------------------------------------------------+
//| Perpanjang grid Buy Stop & Sell Stop saat transaksi berjalan     |
//+------------------------------------------------------------------+
void MaintainActiveGrid(SGridState &st)
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) return;

   double gridStep  = InpJarakGrid * _Point;
   double startStep = InpJarakAwal * _Point;
   double minDist   = GetMinStopDistance();
   double firstDist = MathMax(startStep, minDist);
   int    targetLevels = MathMax(1, InpJumlahGrid);
   int    maxLevels    = MathMax(targetLevels, InpMaxGridLevel);
   bool   anyFail      = false;

   // --- Perpanjang sisi BUY STOP (di atas garis harga tertinggi Buy) ---
   int    buyTotal    = st.buyCount + st.buyStopCount;
   double maxBuyPrice = MathMax(st.highestBuyPos, st.highestBuyStop);

   while(st.buyStopCount < targetLevels && buyTotal < maxLevels)
   {
      double nextBuyPrice = (maxBuyPrice > 0.0)
                            ? NormalizePrice(maxBuyPrice + gridStep)
                            : NormalizePrice(ask + firstDist);

      if(nextBuyPrice < ask + minDist)
         nextBuyPrice = NormalizePrice(ask + firstDist);

      double lot = CalcLot(buyTotal);
      string comment = "A3_BS_" + IntegerToString(buyTotal + 1);

      if(trade.BuyStop(lot, nextBuyPrice, _Symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, comment))
      {
         st.buyStopCount++;
         buyTotal++;
         maxBuyPrice = nextBuyPrice;
      }
      else
      {
         LogThrottled("Gagal tambah BuyStop #" + IntegerToString(buyTotal + 1) +
                      " | " + IntegerToString(trade.ResultRetcode()) +
                      " " + trade.ResultRetcodeDescription());
         anyFail = true;
         break;
      }
   }

   // --- Perpanjang sisi SELL STOP (di bawah garis harga terendah Sell) ---
   int sellTotal = st.sellCount + st.sellStopCount;
   double minSellPrice = 0.0;
   if(st.lowestSellPos > 0.0 && st.lowestSellStop > 0.0)
      minSellPrice = MathMin(st.lowestSellPos, st.lowestSellStop);
   else if(st.lowestSellPos > 0.0)
      minSellPrice = st.lowestSellPos;
   else if(st.lowestSellStop > 0.0)
      minSellPrice = st.lowestSellStop;

   while(st.sellStopCount < targetLevels && sellTotal < maxLevels)
   {
      double nextSellPrice = (minSellPrice > 0.0)
                             ? NormalizePrice(minSellPrice - gridStep)
                             : NormalizePrice(bid - firstDist);

      if(nextSellPrice > bid - minDist)
         nextSellPrice = NormalizePrice(bid - firstDist);

      double lot = CalcLot(sellTotal);
      string comment = "A3_SS_" + IntegerToString(sellTotal + 1);

      if(trade.SellStop(lot, nextSellPrice, _Symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, comment))
      {
         st.sellStopCount++;
         sellTotal++;
         minSellPrice = nextSellPrice;
      }
      else
      {
         LogThrottled("Gagal tambah SellStop #" + IntegerToString(sellTotal + 1) +
                      " | " + IntegerToString(trade.ResultRetcode()) +
                      " " + trade.ResultRetcodeDescription());
         anyFail = true;
         break;
      }
   }

   if(anyFail)
      g_lastOrderTime = TimeCurrent() + 2;
}

//+------------------------------------------------------------------+
//| Hapus semua pending order untuk simbol & magic EA ini            |
//+------------------------------------------------------------------+
void DeleteAllPendingOrders()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;

      if(!trade.OrderDelete(ticket))
      {
         LogThrottled("Gagal hapus pending #" + IntegerToString((long)ticket) +
                      " | " + IntegerToString(trade.ResultRetcode()) +
                      " " + trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
//| Tutup semua posisi terbuka untuk simbol & magic EA ini           |
//+------------------------------------------------------------------+
void CloseAllPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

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
//| Jarak minimum stop order sesuai aturan broker                    |
//+------------------------------------------------------------------+
double GetMinStopDistance()
{
   long stopsLevel  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   long minPoints   = MathMax(stopsLevel, freezeLevel);
   if(minPoints < 1) minPoints = 1;
   return (double)minPoints * _Point;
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
//| Tampilkan informasi EA dalam tabel ber-background di grafik      |
//+------------------------------------------------------------------+
void UpdateChartInfo(const SGridState &st)
{
   // Lewati redraw saat backtest non-visual agar pengujian cepat
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))
      return;

   double saldo            = AccountInfoDouble(ACCOUNT_BALANCE);
   double keuntungan       = saldo - InpModal;
   double keuntunganReal   = keuntungan * InpPengaliKeuntungan;
   double keuntunganTotal  = st.buyProfit + st.sellProfit;
   double keuntunganKurang = InpTutupKeuntungan - keuntunganTotal;

   int    volDig           = VolumeDigits();
   string curLabel         = (InpMataUang == MATA_UANG_IDR) ? "IDR" : "USD";

   bool   canTrade = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) &&
                     (bool)MQLInfoInteger(MQL_TRADE_ALLOWED);
   string statusText = "MENUNGGU GRID";
   color  statusClr  = clrKhaki;
   if(!canTrade)
   {
      statusText = "AUTOTRADE NONAKTIF";
      statusClr  = clrOrangeRed;
   }
   else if(g_closingAll)
   {
      statusText = "MENUTUP SEMUA...";
      statusClr  = clrGold;
   }
   else if(st.buyCount + st.sellCount > 0)
   {
      statusText = "GRID AKTIF";
      statusClr  = clrLimeGreen;
   }
   else if(st.buyStopCount > 0 || st.sellStopCount > 0)
   {
      statusText = "MENUNGGU TRIGGER";
      statusClr  = clrDeepSkyBlue;
   }

   int x           = InpPanelX;
   int y           = InpPanelY;
   int panelW      = 392;
   int rowH        = 19;
   int padX        = 12;
   int headerH     = 28;
   int colonOffset = 148;
   int valueOffset = 162;

   // Tinggi panel dinamis sesuai jumlah baris + 3 garis pemisah
   int panelH = headerH + 8 + (rowH * 13) + 26;

   color bgMain     = C'20,25,33';
   color bgHeader   = C'31,42,58';
   color borderClr  = C'56,139,253';
   color dividerClr = C'48,58,74';

   SetRect("BG",     x, y, panelW, panelH, bgMain, borderClr, 1);
   SetRect("HDR",    x, y, panelW, headerH, bgHeader, borderClr, 1);
   SetText("TITLE",  "TABEL INFO EA AKUN 3  [" + curLabel + "]", x + padX, y + 6, clrGold, 10, "Consolas");

   color profitClr     = (keuntungan >= 0.0)      ? clrLimeGreen : clrTomato;
   color realClr       = (keuntunganReal >= 0.0)  ? clrLimeGreen : clrTomato;
   color buyPnlClr     = (st.buyProfit >= 0.0)    ? clrLimeGreen : clrTomato;
   color sellPnlClr    = (st.sellProfit >= 0.0)   ? clrLimeGreen : clrTomato;
   color totalPnlClr   = (keuntunganTotal >= 0.0) ? clrLimeGreen : clrTomato;
   color kurangClr     = (keuntunganKurang <= 0.0)? clrLimeGreen : clrGold;

   int tx = x + padX;
   int ry = y + headerH + 8;

   // Bagian 1: Akun
   SetTableRow("R1", "Modal",           FormatUang(InpModal),         tx, ry, colonOffset, valueOffset, clrWhite);       ry += rowH;
   SetTableRow("R2", "Saldo",           FormatUang(saldo),            tx, ry, colonOffset, valueOffset, clrWhite);       ry += rowH;
   SetTableRow("R3", "Keuntungan",      FormatUang(keuntungan),       tx, ry, colonOffset, valueOffset, profitClr);    ry += rowH;
   SetTableRow("R4", "Keuntungan Real", FormatUang(keuntunganReal),   tx, ry, colonOffset, valueOffset, realClr);      ry += rowH;

   ry += 3;
   SetRect("DIV1", tx, ry, panelW - (padX * 2), 1, dividerClr, dividerClr, 0);
   ry += 5;

   // Bagian 2: Transaksi
   string buyInfo  = DoubleToString(st.buyLot, volDig)  + " Lot | " + IntegerToString(st.buyCount)  + " Transaksi";
   string sellInfo = DoubleToString(st.sellLot, volDig) + " Lot | " + IntegerToString(st.sellCount) + " Transaksi";
   string pendInfo = "B:" + IntegerToString(st.buyStopCount) + " Stop | S:" + IntegerToString(st.sellStopCount) + " Stop";

   SetTableRow("R5", "Transaksi Buy",  buyInfo,  tx, ry, colonOffset, valueOffset, clrAqua);        ry += rowH;
   SetTableRow("R6", "Transaksi Sell", sellInfo, tx, ry, colonOffset, valueOffset, clrLightSalmon); ry += rowH;
   SetTableRow("R7", "Pending Grid",   pendInfo, tx, ry, colonOffset, valueOffset, C'175,186,202'); ry += rowH;

   ry += 3;
   SetRect("DIV2", tx, ry, panelW - (padX * 2), 1, dividerClr, dividerClr, 0);
   ry += 5;

   // Bagian 3: Keuntungan
   SetTableRow("R8",  "Keuntungan Buy",    FormatUang(st.buyProfit),       tx, ry, colonOffset, valueOffset, buyPnlClr);   ry += rowH;
   SetTableRow("R9",  "Keuntungan Sell",   FormatUang(st.sellProfit),      tx, ry, colonOffset, valueOffset, sellPnlClr);  ry += rowH;
   SetTableRow("R10", "Keuntungan Total",  FormatUang(keuntunganTotal),    tx, ry, colonOffset, valueOffset, totalPnlClr); ry += rowH;
   SetTableRow("R11", "Target Keuntungan", FormatUang(InpTutupKeuntungan), tx, ry, colonOffset, valueOffset, clrKhaki);    ry += rowH;
   SetTableRow("R12", "Keuntungan Kurang", FormatUang(keuntunganKurang),   tx, ry, colonOffset, valueOffset, kurangClr);   ry += rowH;

   ry += 3;
   SetRect("DIV3", tx, ry, panelW - (padX * 2), 1, dividerClr, dividerClr, 0);
   ry += 5;

   // Bagian 4: Status
   SetTableRow("R13", "Status", statusText, tx, ry, colonOffset, valueOffset, statusClr);

   ChartRedraw(0);
}
//+------------------------------------------------------------------+
