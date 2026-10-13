package com.qouver.fond.billing;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

/**
 * Test pembayaran + sinkronisasi status invoice. Butuh DB (CI sediakan postgres).
 */
@QuarkusTest
class PaymentResourceTest {

    private String loginAsOwner() {
        given().contentType(ContentType.JSON)
                .body("""
                        {"username":"owner","displayName":"Owner","password":"rahasia-kuat-123"}
                        """)
                .when()
                .post("/api/auth/bootstrap")
                .then()
                .statusCode(org.hamcrest.Matchers.anyOf(is(200), is(409)));

        return given().contentType(ContentType.JSON)
                .body("""
                        {"username":"owner","password":"rahasia-kuat-123"}
                        """)
                .when()
                .post("/api/auth/login")
                .then()
                .statusCode(200)
                .extract()
                .cookie("fond_session");
    }

    private long createClient(String cookie, String name) {
        return given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("{\"name\":\"" + name + "\"}")
                .when()
                .post("/api/clients")
                .then()
                .statusCode(201)
                .extract()
                .jsonPath()
                .getLong("id");
    }

    @Test
    void listRequiresLogin() {
        given().when().get("/api/payments").then().statusCode(401);
    }

    @Test
    void paymentSettlesAndUnsettlesInvoice() {
        String cookie = loginAsOwner();
        long clientId = createClient(cookie, "Klien Bayar");

        // invoice total 200000 IDR
        long invoiceId = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"currency":"IDR","items":[{"description":"Kerja","quantity":1,"unitPrice":200000}]}
                        """.formatted(clientId))
                .when()
                .post("/api/invoices")
                .then()
                .statusCode(201)
                .extract()
                .jsonPath()
                .getLong("id");

        // kirim dulu (draft -> sent)
        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("{\"status\":\"sent\"}")
                .when()
                .patch("/api/invoices/" + invoiceId + "/status")
                .then()
                .statusCode(200);

        // bayar sebagian -> tetap sent
        long paymentId = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"invoiceId":%d,"paidAt":"2026-10-05","amount":100000,"currency":"IDR"}
                        """.formatted(invoiceId))
                .when()
                .post("/api/payments")
                .then()
                .statusCode(201)
                .body("amountIdr", is(100000.0f))
                .extract()
                .jsonPath()
                .getLong("id");

        given().cookie("fond_session", cookie)
                .when()
                .get("/api/invoices/" + invoiceId)
                .then()
                .statusCode(200)
                .body("status", is("sent"));

        // tambah pelunasan -> paid
        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"invoiceId":%d,"paidAt":"2026-10-06","amount":100000,"currency":"IDR"}
                        """.formatted(invoiceId))
                .when()
                .post("/api/payments")
                .then()
                .statusCode(201);

        given().cookie("fond_session", cookie)
                .when()
                .get("/api/invoices/" + invoiceId)
                .then()
                .statusCode(200)
                .body("status", is("paid"));

        // daftar pembayaran invoice ini
        given().cookie("fond_session", cookie)
                .when()
                .get("/api/payments?invoiceId=" + invoiceId)
                .then()
                .statusCode(200)
                .body("size()", is(2));

        // hapus satu pembayaran -> tidak lagi lunas
        given().cookie("fond_session", cookie)
                .when()
                .delete("/api/payments/" + paymentId)
                .then()
                .statusCode(204);

        given().cookie("fond_session", cookie)
                .when()
                .get("/api/invoices/" + invoiceId)
                .then()
                .statusCode(200)
                .body("status", is("sent"));

        // hapus sisa pembayaran agar invoice bisa dihapus nanti
        long remainingPaymentId = given().cookie("fond_session", cookie)
                .when()
                .get("/api/payments?invoiceId=" + invoiceId)
                .then()
                .statusCode(200)
                .body("size()", is(1))
                .extract()
                .jsonPath()
                .getLong("[0].id");

        // invoice yang masih punya pembayaran tidak boleh dihapus (409)
        given().cookie("fond_session", cookie)
                .when()
                .delete("/api/invoices/" + invoiceId)
                .then()
                .statusCode(409);

        // cleanup
        given().cookie("fond_session", cookie).when().delete("/api/payments/" + remainingPaymentId);
        given().cookie("fond_session", cookie).when().delete("/api/invoices/" + invoiceId);
        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }

    /**
     * Sinkronisasi status harus dihitung pada basis IDR, bukan membandingkan
     * angka mentah lintas mata uang. Invoice USD 10 @ kurs 15500 (= 155.000 IDR);
     * pembayaran dalam IDR harus dihitung setara, bukan "100000 >= 10".
     */
    @Test
    void crossCurrencyPaymentSettlesOnIdrBasis() {
        String cookie = loginAsOwner();
        long clientId = createClient(cookie, "Klien Valas");

        long invoiceId = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"currency":"USD","exchangeRate":15500,"items":[{"description":"Kerja","quantity":1,"unitPrice":10}]}
                        """.formatted(clientId))
                .when()
                .post("/api/invoices")
                .then()
                .statusCode(201)
                .extract()
                .jsonPath()
                .getLong("id");

        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("{\"status\":\"sent\"}")
                .when()
                .patch("/api/invoices/" + invoiceId + "/status")
                .then()
                .statusCode(200);

        // Bayar sebagian (100.000 IDR dari 155.000 IDR) -> tetap sent.
        long firstPaymentId = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"invoiceId":%d,"paidAt":"2026-10-05","amount":100000,"currency":"IDR"}
                        """.formatted(invoiceId))
                .when()
                .post("/api/payments")
                .then()
                .statusCode(201)
                .extract()
                .jsonPath()
                .getLong("id");

        given().cookie("fond_session", cookie)
                .when()
                .get("/api/invoices/" + invoiceId)
                .then()
                .statusCode(200)
                .body("status", is("sent"));

        // Lunasi sisanya (55.000 IDR) -> paid.
        long secondPaymentId = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"invoiceId":%d,"paidAt":"2026-10-06","amount":55000,"currency":"IDR"}
                        """.formatted(invoiceId))
                .when()
                .post("/api/payments")
                .then()
                .statusCode(201)
                .extract()
                .jsonPath()
                .getLong("id");

        given().cookie("fond_session", cookie)
                .when()
                .get("/api/invoices/" + invoiceId)
                .then()
                .statusCode(200)
                .body("status", is("paid"));

        // cleanup
        given().cookie("fond_session", cookie).when().delete("/api/payments/" + firstPaymentId);
        given().cookie("fond_session", cookie).when().delete("/api/payments/" + secondPaymentId);
        given().cookie("fond_session", cookie).when().delete("/api/invoices/" + invoiceId);
        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }

    /**
     * Arah balik: invoice IDR dibayar dalam valas. Bug lama (bandingkan angka
     * mentah) tak pernah menandai lunas; basis IDR harus menandainya paid.
     */
    @Test
    void foreignPaymentSettlesIdrInvoice() {
        String cookie = loginAsOwner();
        long clientId = createClient(cookie, "Klien IDR Valas");

        long invoiceId = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"currency":"IDR","items":[{"description":"Kerja","quantity":1,"unitPrice":100000}]}
                        """.formatted(clientId))
                .when()
                .post("/api/invoices")
                .then()
                .statusCode(201)
                .extract()
                .jsonPath()
                .getLong("id");

        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("{\"status\":\"sent\"}")
                .when()
                .patch("/api/invoices/" + invoiceId + "/status")
                .then()
                .statusCode(200);

        // USD 10 @ 15500 = 155.000 IDR >= 100.000 IDR -> lunas.
        long paymentId = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"invoiceId":%d,"paidAt":"2026-10-05","amount":10,"currency":"USD","exchangeRate":15500}
                        """.formatted(invoiceId))
                .when()
                .post("/api/payments")
                .then()
                .statusCode(201)
                .body("amountIdr", is(155000.0f))
                .extract()
                .jsonPath()
                .getLong("id");

        given().cookie("fond_session", cookie)
                .when()
                .get("/api/invoices/" + invoiceId)
                .then()
                .statusCode(200)
                .body("status", is("paid"));

        // cleanup
        given().cookie("fond_session", cookie).when().delete("/api/payments/" + paymentId);
        given().cookie("fond_session", cookie).when().delete("/api/invoices/" + invoiceId);
        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }

    /**
     * Invoice draft yang dibayar penuh harus ter-settle. Sebelumnya settleIfPaid
     * keluar lebih awal untuk draft, sehingga statusnya macet di draft selamanya.
     */
    @Test
    void fullyPaidDraftBecomesPaid() {
        String cookie = loginAsOwner();
        long clientId = createClient(cookie, "Klien Draft Lunas");

        long invoiceId = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"currency":"IDR","items":[{"description":"Kerja","quantity":1,"unitPrice":50000}]}
                        """.formatted(clientId))
                .when()
                .post("/api/invoices")
                .then()
                .statusCode(201)
                .body("status", is("draft"))
                .extract()
                .jsonPath()
                .getLong("id");

        // Bayar penuh tanpa lebih dulu mengirim (draft).
        long paymentId = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"invoiceId":%d,"paidAt":"2026-10-05","amount":50000,"currency":"IDR"}
                        """.formatted(invoiceId))
                .when()
                .post("/api/payments")
                .then()
                .statusCode(201)
                .extract()
                .jsonPath()
                .getLong("id");

        given().cookie("fond_session", cookie)
                .when()
                .get("/api/invoices/" + invoiceId)
                .then()
                .statusCode(200)
                .body("status", is("paid"));

        // Hapus pembayaran -> kembali ke sent (bukan draft), konsisten dgn alur terbit.
        given().cookie("fond_session", cookie).when().delete("/api/payments/" + paymentId);
        given().cookie("fond_session", cookie)
                .when()
                .get("/api/invoices/" + invoiceId)
                .then()
                .statusCode(200)
                .body("status", is("sent"));

        given().cookie("fond_session", cookie).when().delete("/api/invoices/" + invoiceId);
        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }
}
