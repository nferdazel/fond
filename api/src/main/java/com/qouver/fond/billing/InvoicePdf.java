package com.qouver.fond.billing;

import com.lowagie.text.Document;
import com.lowagie.text.DocumentException;
import com.lowagie.text.Element;
import com.lowagie.text.Font;
import com.lowagie.text.FontFactory;
import com.lowagie.text.PageSize;
import com.lowagie.text.Paragraph;
import com.lowagie.text.Phrase;
import com.lowagie.text.pdf.PdfPCell;
import com.lowagie.text.pdf.PdfPTable;
import com.lowagie.text.pdf.PdfWriter;

import java.io.ByteArrayOutputStream;
import java.math.BigDecimal;
import java.text.DecimalFormat;
import java.text.DecimalFormatSymbols;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.Locale;

/**
 * Generator PDF invoice (OpenPDF, bukan Chromium).
 *
 * Murni (tanpa DB/HTTP): menerima data, mengembalikan byte[] PDF.
 * Gaya: informatif, tanpa grafis dekoratif. Baris pajak hanya muncul bila
 * taxRate > 0 (non-PKP = tidak tampil). Bilingual ID/EN.
 */
public final class InvoicePdf {

    private static final DecimalFormat MONEY_ID = new DecimalFormat("#,##0.00",
            DecimalFormatSymbols.getInstance(Locale.forLanguageTag("id-ID")));
    private static final DateTimeFormatter DATE_ID = DateTimeFormatter.ofPattern("dd MMM yyyy", Locale.forLanguageTag("id-ID"));
    private static final DateTimeFormatter DATE_EN = DateTimeFormatter.ofPattern("dd MMM yyyy", Locale.ENGLISH);

    private InvoicePdf() {
    }

    /** Label teks per bahasa. */
    private record Labels(String invoice, String from, String to, String number, String issued,
                          String due, String description, String qty, String unitPrice, String amount,
                          String subtotal, String tax, String total, String notes, String terms) {
    }

    private static Labels labels(String lang) {
        if ("en".equalsIgnoreCase(lang)) {
            return new Labels("INVOICE", "From", "To", "Number", "Issued", "Due",
                    "Description", "Qty", "Unit price", "Amount", "Subtotal", "Tax", "Total",
                    "Notes", "Thank you for your business.");
        }
        return new Labels("INVOICE", "Dari", "Kepada", "Nomor", "Tanggal", "Jatuh tempo",
                "Deskripsi", "Jumlah", "Harga satuan", "Total baris", "Subtotal", "Pajak", "Total",
                "Catatan", "Terima kasih.");
    }

    /**
     * @param invoice invoice lengkap (dengan items dan total)
     * @param from    identitas penerbit (nama, alamat, email) baris-per-baris
     * @param lang    "id" atau "en"
     */
    public static byte[] render(Invoice invoice, java.util.List<String> from, String lang) {
        Labels L = labels(lang);
        DateTimeFormatter dateFmt = "en".equalsIgnoreCase(lang) ? DATE_EN : DATE_ID;

        ByteArrayOutputStream out = new ByteArrayOutputStream();
        Document doc = new Document(PageSize.A4, 48, 48, 48, 48);
        try {
            PdfWriter.getInstance(doc, out);
            doc.open();

            Font h1 = FontFactory.getFont(FontFactory.HELVETICA, 20, Font.BOLD);
            Font small = FontFactory.getFont(FontFactory.HELVETICA, 9);
            Font bold = FontFactory.getFont(FontFactory.HELVETICA, 9, Font.BOLD);
            Font body = FontFactory.getFont(FontFactory.HELVETICA, 9);

            Paragraph title = new Paragraph(L.invoice, h1);
            title.setSpacingAfter(4);
            doc.add(title);

            Paragraph meta = new Paragraph(
                    L.number + ": " + invoice.number()
                            + "    |    " + L.issued + ": " + fmt(invoice.issuedAt(), dateFmt)
                            + "    |    " + L.due + ": " + fmt(dueDate(invoice), dateFmt)
                            + " (" + invoice.dueDays() + " " + ("en".equalsIgnoreCase(lang) ? "days" : "hari") + ")",
                    small);
            meta.setSpacingAfter(16);
            doc.add(meta);

            // Dari / Kepada
            PdfPTable parties = new PdfPTable(new float[] { 1, 1 });
            parties.setWidthPercentage(100);
            parties.setSpacingAfter(16);
            parties.addCell(plainCell(L.from + "\n" + String.join("\n", from), bold, body));
            parties.addCell(plainCell(L.to + "\n" + invoice.clientName(), bold, body));
            doc.add(parties);

            // Tabel item
            PdfPTable table = new PdfPTable(new float[] { 4, 1, 1.6f, 1.6f });
            table.setWidthPercentage(100);
            table.setSpacingAfter(8);
            table.addCell(headerCell(L.description, bold));
            table.addCell(headerCell(L.qty, bold));
            table.addCell(headerCell(L.unitPrice, bold));
            table.addCell(headerCell(L.amount, bold));

            var items = invoice.items() == null ? java.util.List.<InvoiceItem>of() : invoice.items();
            for (var it : items) {
                table.addCell(bodyCell(it.description(), body));
                table.addCell(bodyCell(trimNumber(it.quantity()), body, Element.ALIGN_RIGHT));
                table.addCell(bodyCell(money(it.unitPrice(), invoice.currency()), body, Element.ALIGN_RIGHT));
                table.addCell(bodyCell(money(it.amount(), invoice.currency()), body, Element.ALIGN_RIGHT));
            }
            doc.add(table);

            // Ringkasan
            PdfPTable sums = new PdfPTable(new float[] { 4, 2 });
            sums.setWidthPercentage(60);
            sums.setHorizontalAlignment(Element.ALIGN_RIGHT);
            addSumRow(sums, L.subtotal, money(invoice.subtotal(), invoice.currency()), body);
            if (invoice.taxRate() != null && invoice.taxRate().signum() > 0) {
                addSumRow(sums, L.tax, money(invoice.taxAmount(), invoice.currency()), body);
            }
            addSumRow(sums, L.total, money(invoice.total(), invoice.currency()), bold);
            doc.add(sums);

            if (invoice.notes() != null && !invoice.notes().isBlank()) {
                Paragraph notes = new Paragraph(L.notes + ": " + invoice.notes(), small);
                notes.setSpacingBefore(16);
                doc.add(notes);
            }

            Paragraph footer = new Paragraph(L.terms, small);
            footer.setSpacingBefore(24);
            doc.add(footer);

            doc.close();
        } catch (DocumentException e) {
            throw new IllegalStateException("gagal membuat PDF invoice", e);
        }
        return out.toByteArray();
    }

    private static PdfPCell plainCell(String text, Font label, Font body) {
        PdfPCell c = new PdfPCell();
        c.setBorder(com.lowagie.text.Rectangle.NO_BORDER);
        String[] lines = text.split("\n", 2);
        Paragraph p = new Paragraph();
        p.add(new Phrase(lines[0] + "\n", label));
        if (lines.length > 1) {
            p.add(new Phrase(lines[1], body));
        }
        c.addElement(p);
        c.setPadding(0);
        return c;
    }

    private static PdfPCell headerCell(String text, Font font) {
        PdfPCell c = new PdfPCell(new Phrase(text, font));
        c.setBorder(com.lowagie.text.Rectangle.BOTTOM);
        c.setPaddingBottom(4);
        return c;
    }

    private static PdfPCell bodyCell(String text, Font font) {
        PdfPCell c = new PdfPCell(new Phrase(text, font));
        c.setBorder(com.lowagie.text.Rectangle.NO_BORDER);
        c.setPaddingTop(3);
        c.setPaddingBottom(3);
        return c;
    }

    private static PdfPCell bodyCell(String text, Font font, int align) {
        PdfPCell c = bodyCell(text, font);
        c.setHorizontalAlignment(align);
        return c;
    }

    private static void addSumRow(PdfPTable table, String label, String value, Font font) {
        PdfPCell l = new PdfPCell(new Phrase(label, font));
        l.setBorder(com.lowagie.text.Rectangle.NO_BORDER);
        l.setHorizontalAlignment(Element.ALIGN_RIGHT);
        table.addCell(l);
        PdfPCell v = new PdfPCell(new Phrase(value, font));
        v.setBorder(com.lowagie.text.Rectangle.NO_BORDER);
        v.setHorizontalAlignment(Element.ALIGN_RIGHT);
        table.addCell(v);
    }

    private static String money(BigDecimal amount, String currency) {
        BigDecimal a = amount == null ? BigDecimal.ZERO : amount;
        return currency + " " + MONEY_ID.format(a);
    }

    private static String trimNumber(BigDecimal n) {
        if (n == null) {
            return "0";
        }
        return n.stripTrailingZeros().toPlainString();
    }

    private static LocalDate dueDate(Invoice inv) {
        LocalDate base = inv.issuedAt() == null ? LocalDate.now() : inv.issuedAt();
        return base.plusDays(inv.dueDays());
    }

    private static String fmt(LocalDate date, DateTimeFormatter fmt) {
        return date == null ? "-" : fmt.format(date);
    }
}
