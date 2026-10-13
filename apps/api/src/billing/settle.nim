## Penyelarasan status invoice dengan total pembayaran (parity `settleIfPaid` di
## `PaymentService.java`, dipakai lebih dari satu service sejak audit A-38).
##
## Dipanggil setelah pembayaran berubah (create/update/delete di
## `payment_service`) DAN setelah item invoice berubah (`invoice_service.update`).
## Alasan yang kedua: Java sengaja tidak menyentuh status saat update, tetapi UI
## mengekspos edit untuk invoice `paid` dan tidak punya jalan lain untuk
## mengembalikan `paid` → `sent`. Akibatnya invoice yang totalnya dinaikkan tetap
## `paid` walau kurang bayar — masalah konsistensi finansial, bukan sekadar parity.

import std/options

import ../db
import ../money
import invoice_repo as invoiceRepo
import payment_repo as pay

proc settleIfPaid*(db: Db, invoiceId: Option[int]) =
  ## `paid` bila total bayar (basis IDR) >= total tagihan, kembali `sent` bila
  ## kurang. Perbandingan WAJIB di basis IDR supaya pembayaran lintas mata uang
  ## tetap benar (lihat `PaymentResourceTest` Java). Invoice `void` final.
  if invoiceId.isNone:
    return
  let invOpt = invoiceRepo.findById(db, invoiceId.get)
  if invOpt.isNone:
    return
  let inv = invOpt.get
  if inv.status == "void":
    return
  let totalIdr = toIdr(inv.total, inv.exchangeRate)
  let paidIdr = pay.totalPaidIdrForInvoice(db, invoiceId.get)
  if paidIdr.cmp(totalIdr) >= 0:
    if inv.status == "draft":
      # Draft yang dibayar penuh dianggap terbit lebih dulu, agar bila pembayaran
      # dibatalkan status kembalinya konsisten (`sent`), bukan `draft`.
      discard invoiceRepo.updateStatus(db, invoiceId.get, "sent")
    if inv.status != "paid":
      discard invoiceRepo.updateStatus(db, invoiceId.get, "paid")
  elif inv.status == "paid":
    discard invoiceRepo.updateStatus(db, invoiceId.get, "sent")
