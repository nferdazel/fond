package com.qouver.fond.billing;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;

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
                .when().post("/api/auth/bootstrap")
                .then().statusCode(org.hamcrest.Matchers.anyOf(is(200), is(409)));

        return given().contentType(ContentType.JSON)
                .body("""
                        {"username":"owner","password":"rahasia-kuat-123"}
                        """)
                .when().post("/api/auth/login")
                .then().statusCode(200)
                .extract().cookie("fond_session");
    }

    private long createClient(String cookie, String name) {
        return given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("{\"name\":\"" + name + "\"}")
                .when().post("/api/clients").then().statusCode(201)
                .extract().jsonPath().getLong("id");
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
        long invoiceId = given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"currency":"IDR","items":[{"description":"Kerja","quantity":1,"unitPrice":200000}]}
                        """.formatted(clientId))
                .when().post("/api/invoices").then().statusCode(201)
                .extract().jsonPath().getLong("id");

        // kirim dulu (draft -> sent)
        given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("{\"status\":\"sent\"}")
                .when().patch("/api/invoices/" + invoiceId + "/status").then().statusCode(200);

        // bayar sebagian -> tetap sent
        long paymentId = given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"invoiceId":%d,"paidAt":"2026-10-05","amount":100000,"currency":"IDR"}
                        """.formatted(invoiceId))
                .when().post("/api/payments").then().statusCode(201)
                .body("amountIdr", is(100000.0f))
                .extract().jsonPath().getLong("id");

        given().cookie("fond_session", cookie)
                .when().get("/api/invoices/" + invoiceId)
                .then().statusCode(200).body("status", is("sent"));

        // tambah pelunasan -> paid
        given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"invoiceId":%d,"paidAt":"2026-10-06","amount":100000,"currency":"IDR"}
                        """.formatted(invoiceId))
                .when().post("/api/payments").then().statusCode(201);

        given().cookie("fond_session", cookie)
                .when().get("/api/invoices/" + invoiceId)
                .then().statusCode(200).body("status", is("paid"));

        // daftar pembayaran invoice ini
        given().cookie("fond_session", cookie)
                .when().get("/api/payments?invoiceId=" + invoiceId)
                .then().statusCode(200).body("size()", is(2));

        // hapus satu pembayaran -> tidak lagi lunas
        given().cookie("fond_session", cookie)
                .when().delete("/api/payments/" + paymentId).then().statusCode(204);

        given().cookie("fond_session", cookie)
                .when().get("/api/invoices/" + invoiceId)
                .then().statusCode(200).body("status", is("sent"));

        // hapus sisa pembayaran agar invoice bisa dihapus nanti
        long remainingPaymentId = given().cookie("fond_session", cookie)
                .when().get("/api/payments?invoiceId=" + invoiceId)
                .then().statusCode(200).body("size()", is(1))
                .extract().jsonPath().getLong("[0].id");

        // invoice yang masih punya pembayaran tidak boleh dihapus (409)
        given().cookie("fond_session", cookie)
                .when().delete("/api/invoices/" + invoiceId).then().statusCode(409);

        // cleanup
        given().cookie("fond_session", cookie).when().delete("/api/payments/" + remainingPaymentId);
        given().cookie("fond_session", cookie).when().delete("/api/invoices/" + invoiceId);
        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }
}
