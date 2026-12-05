#!/usr/bin/env python3
"""normalize.py — fallback bila `jq` tidak tersedia.

Mask field volatile (lihat normalize.jq) dan urutkan kunci objek. Array
dibiarkan apa adanya (urutan list bagian kontrak). Dipakai oleh lib.sh.
"""
import json
import sys

MASK = {
    "id": "<id>",
    "clientId": "<id>",
    "projectId": "<id>",
    "invoiceId": "<id>",
    "monitorId": "<id>",
    "sortOrder": "<id>",
    "createdAt": "<ts>",
    "updatedAt": "<ts>",
    "checkedAt": "<ts>",
    "at": "<ts>",
    "lastSeenAt": "<ts>",
    "load1": "<num>",
    "load5": "<num>",
    "load15": "<num>",
    "memTotalKb": "<num>",
    "memAvailableKb": "<num>",
    "diskTotalBytes": "<num>",
    "diskFreeBytes": "<num>",
    "latencyMs": "<num>",
    "millis": "<num>",
    "lateDays": "<num>",
    "uptime24h": "<num>",
    "statusCode": "<code>",
    "up": "<bool>",
    "overdue": "<bool>",
    "pushToken": "<token>",
}


def mask(node):
    if isinstance(node, dict):
        if "millis" in node:
            # ServiceHealth: hasil probe jaringan (status/up/millis) volatile.
            out = {}
            for k, v in node.items():
                if k in ("status", "millis"):
                    out[k] = "<num>"
                elif k == "up":
                    out[k] = "<bool>"
                else:
                    out[k] = mask(v)
            return out
        out = {}
        for k, v in node.items():
            # `up` di monitor boolean, tapi `checks.up` di ringkasan angka.
            if k == "up" and isinstance(v, bool):
                out[k] = "<bool>"
            elif k in MASK:
                out[k] = MASK[k]
            else:
                out[k] = mask(v)
        return out
    if isinstance(node, list):
        return [mask(x) for x in node]
    return node


def main(path):
    with open(path, encoding="utf-8") as fh:
        data = json.load(fh)
    json.dump(mask(data), sys.stdout, sort_keys=True, indent=2, ensure_ascii=False)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main(sys.argv[1])
