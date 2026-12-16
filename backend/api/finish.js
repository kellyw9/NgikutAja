// GET /api/finish: tujuan "Finish" Snap (callbacks.finish di /api/snap).
// Midtrans membuka halaman ini setelah pembayaran selesai, dibatalkan, atau ditinggal.
// Halaman ini membuka aplikasi NgikutAja lagi; status pesanan tetap dari /api/notify.
const PACKAGE = 'com.example.ngikutaja';

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

function finishPage(query = {}) {
  const orderId = typeof query.order_id === 'string' && /^[A-Za-z0-9_.~-]{1,50}$/.test(query.order_id) ? query.order_id : '';
  const status = String(query.transaction_status || '');
  const paid = status === 'settlement' || status === 'capture';
  const waiting = status === 'pending';
  const title = paid ? 'Pembayaran diterima' : waiting ? 'Menunggu pembayaran' : 'Kembali ke NgikutAja';
  const text = paid
    ? 'Status pesanan di aplikasi berubah sendiri dalam beberapa detik.'
    : waiting
      ? 'Selesaikan pembayaran sesuai petunjuk Midtrans. Status di aplikasi berubah setelah pembayaran diterima.'
      : 'Buka aplikasi untuk melihat status pesanan.';
  const qs = orderId ? `?order_id=${encodeURIComponent(orderId)}` : '';
  // Chrome di Android membuka aplikasi lewat intent://; browser lain memakai skema ngikutaja://.
  const intent = `intent://bayar-selesai${qs}#Intent;scheme=ngikutaja;package=${PACKAGE};end`;
  return `<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)}</title>
<style>
  body { margin: 0; font-family: system-ui, sans-serif; background: #FAF3EA; color: #0C4A57; }
  main { max-width: 420px; margin: 0 auto; padding: 64px 24px; }
  h1 { font-size: 24px; margin: 0 0 8px; }
  p { font-size: 16px; line-height: 1.5; color: #4A6569; margin: 0 0 24px; }
  a.btn { display: block; text-align: center; background: #0C4A57; color: #fff; text-decoration: none;
          font-weight: 600; font-size: 16px; padding: 14px 16px; border-radius: 12px; }
  a.btn:focus-visible { outline: 3px solid #258C9B; outline-offset: 2px; }
  small { display: block; margin-top: 16px; color: #4A6569; }
</style>
</head>
<body>
<main>
  <h1>${esc(title)}</h1>
  <p>${esc(text)}</p>
  <a class="btn" id="open" href="${esc(intent)}">Buka NgikutAja</a>
  ${orderId ? `<small>Pesanan ${esc(orderId)}</small>` : ''}
</main>
<script>location.replace(${JSON.stringify(intent)});</script>
</body>
</html>`;
}

module.exports = (req, res) => {
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.status(200).send(finishPage(req.query || {}));
};
module.exports.finishPage = finishPage;
