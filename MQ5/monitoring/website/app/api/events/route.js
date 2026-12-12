import { addSseClient } from '@/lib/realtime';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export async function GET(request) {
  const encoder = new TextEncoder();
  let unsubscribe = () => {};
  let keepAlive = null;

  const stream = new ReadableStream({
    start(controller) {
      const send = (chunk) => {
        try {
          controller.enqueue(encoder.encode(chunk));
        } catch {
          // Koneksi sudah ditutup; abaikan.
        }
      };

      send(
        `data: ${JSON.stringify({
          type: 'connected',
          at: new Date().toISOString(),
        })}\n\n`
      );

      unsubscribe = addSseClient(send);

      // Keep-alive agar koneksi tidak diputus proxy/Cloudflare.
      keepAlive = setInterval(() => {
        send('data: {"type":"ping"}\n\n');
      }, 25000);

      request.signal.addEventListener('abort', () => {
        if (keepAlive) clearInterval(keepAlive);
        unsubscribe();
        try {
          controller.close();
        } catch {
          // Stream sudah ditutup.
        }
      });
    },
    cancel() {
      if (keepAlive) clearInterval(keepAlive);
      unsubscribe();
    },
  });

  return new Response(stream, {
    headers: {
      'Content-Type': 'text/event-stream; charset=utf-8',
      'Cache-Control': 'no-cache, no-transform',
      Connection: 'keep-alive',
      'X-Accel-Buffering': 'no',
    },
  });
}
