# normalize.jq — mask field yang memang berubah antar-jalan + jq -S mengurutkan
# kunci objek. Array TIDAK diurutkan (urutan list adalah bagian kontrak).
#
# Field volatile: id turunan (ditentukan urutan seed/DB), timestamp (now()),
# metrik host & durasi (berubah tiap detik), status hasil probe jaringan,
# token acak. Nilai diganti placeholder agar bentuk tetap dibandingkan.
def maskval:
  if . == "id" or . == "clientId" or . == "projectId" or . == "invoiceId"
     or . == "monitorId" or . == "sortOrder" then "<id>"
  elif . == "createdAt" or . == "updatedAt" or . == "checkedAt"
     or . == "at" or . == "lastSeenAt" then "<ts>"
  elif . == "load1" or . == "load5" or . == "load15"
     or . == "memTotalKb" or . == "memAvailableKb"
     or . == "diskTotalBytes" or . == "diskFreeBytes"
     or . == "latencyMs" or . == "millis" or . == "uptime24h"
     or . == "lateDays" then "<num>"
  elif . == "statusCode" then "<code>"
  elif . == "up" or . == "overdue" then "<bool>"
  elif . == "pushToken" then "<token>"
  else null
  end;

walk(
  if type == "object" then
    # ServiceHealth = punya "millis"; status/up/millis-nya hasil probe jaringan.
    if has("millis") then
      with_entries(
        if .key == "status" or .key == "millis" then .value = "<num>"
        elif .key == "up" then .value = "<bool>"
        else . end)
    else
      with_entries(
        # `up` di monitor adalah boolean, tapi di ringkasan `checks.up` adalah
        # jumlah monitor yang hidup. Hanya nilai boolean yang di-mask, supaya
        # angka itu tetap ikut dibandingkan.
        if .key == "up" and (.value | type) == "boolean" then .value = "<bool>"
        else .value = ((.key | maskval) // .value) end)
    end
  else .
  end
)
