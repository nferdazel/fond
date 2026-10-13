## Notifikasi Telegram (pengganti alarm Uptime Kuma) — porting `Notifier.java`.
##
## Kalau token/chat-id tidak diset: **no-op** — pesan tetap dicatat di log,
## tidak ada percobaan kirim. Kegagalan kirim TIDAK pernah menaikkan exception:
## alarm yang gagal terkirim tidak boleh menghentikan pengecekan.
##
## `telegramApiBase` sengaja bisa diganti supaya jalur HTTP-nya bisa diuji
## terhadap server stub lokal; nilai bawaannya sama seperti Java
## (`https://api.telegram.org`).

import std/[asyncdispatch, json, options, strutils]

import ../config
import ../log
import httpx
import repository

var telegramApiBase* = "https://api.telegram.org"

proc apiBase(): string {.gcsafe.} =
  ## Baca global dengan klaim eksplisit: `telegramApiBase` hanya diubah test
  ## (sebelum server jalan), jadi tidak ada akses bersamaan saat runtime.
  {.cast(gcsafe).}:
    result = telegramApiBase

proc pesanDown*(m: Monitor, cause: Option[string]): string =
  ## Teks persis seperti Java: emoji + nama + (penyebab) + newline + url.
  "🔴 DOWN: " & m.name &
    (if cause.isSome: " (" & cause.get & ")" else: "") & "\n" & m.url

proc pesanUp*(m: Monitor): string =
  "🟢 UP: " & m.name & "\n" & m.url

proc pesanMacet*(ageSec: int): string =
  "⚠️ fond monitor: scheduler tampak MACET (tidak ada cek baru " &
    $ageSec & " dtk)."

proc kirim*(cfg: Config, teks: string) {.async, gcsafe.} =
  ## Catat selalu, kirim bila Telegram terkonfigurasi.
  log.info("monitor event: " & teks.replace("\n", " | "))

  if cfg.telegramBotToken.len == 0 or cfg.telegramChatId.len == 0:
    log.warn("Notifier: Telegram belum dikonfigurasi " &
      "(FOND_TELEGRAM_BOT_TOKEN / FOND_TELEGRAM_CHAT_ID kosong)")
    return

  var payload = newJObject()
  payload["chat_id"] = %cfg.telegramChatId
  payload["text"] = %teks

  let hasil = await mintaAsync("POST",
    apiBase() & "/bot" & cfg.telegramBotToken & "/sendMessage", $payload)

  if hasil.code >= 200 and hasil.code < 300:
    log.info("Notifier: Telegram terkirim (HTTP " & $hasil.code & ")")
  elif hasil.code == 0:
    log.warn("Notifier: gagal kirim Telegram: " & hasil.error)
  else:
    log.warn("Notifier: Telegram gagal (HTTP " & $hasil.code & "): " &
      hasil.body)

proc kirimDown*(cfg: Config, m: Monitor, cause: Option[string]) {.async, gcsafe.} =
  await kirim(cfg, pesanDown(m, cause))

proc kirimUp*(cfg: Config, m: Monitor) {.async, gcsafe.} =
  await kirim(cfg, pesanUp(m))

proc kirimMacet*(cfg: Config, ageSec: int) {.async, gcsafe.} =
  await kirim(cfg, pesanMacet(ageSec))
