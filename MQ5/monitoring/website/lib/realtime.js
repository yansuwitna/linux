// Penyimpanan klien SSE. Disimpan di globalThis agar dipakai bersama oleh
// route POST (pengirim laporan) dan route GET /api/events (koneksi browser).
const globalForRealtime = globalThis;

if (!globalForRealtime.__monitorSseClients) {
  globalForRealtime.__monitorSseClients = new Set();
}

export function addSseClient(send) {
  globalForRealtime.__monitorSseClients.add(send);
  return () => {
    globalForRealtime.__monitorSseClients.delete(send);
  };
}

export function broadcastSse(payload) {
  const chunk = `data: ${JSON.stringify(payload)}\n\n`;

  for (const send of globalForRealtime.__monitorSseClients) {
    try {
      send(chunk);
    } catch {
      globalForRealtime.__monitorSseClients.delete(send);
    }
  }
}
