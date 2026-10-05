package com.qouver.fond.billing;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;
import static org.hamcrest.CoreMatchers.startsWith;

/**
 * Test generate invoice dari catatan waktu. Butuh DB (CI sediakan postgres).
 */
@QuarkusTest
class InvoiceFromTimeEntriesTest {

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

    @Test
    void generateFromTimeEntriesGroupsByProject() {
        String cookie = loginAsOwner();

        long clientId = given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("{\"name\":\"Klien TE-Inv\",\"defaultCurrency\":\"IDR\"}")
                .when().post("/api/clients").then().statusCode(201)
                .extract().jsonPath().getLong("id");

        long projectId = given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("{\"clientId\":" + clientId + ",\"name\":\"Proyek TE-Inv\",\"hourlyRate\":100000,\"currency\":\"IDR\"}")
                .when().post("/api/projects").then().statusCode(201)
                .extract().jsonPath().getLong("id");

        // dua catatan: 60 menit + 30 menit = 1.5 jam x 100000 = 150000
        long[] ids = new long[2];
        ids[0] = createEntry(cookie, projectId, "2026-10-01", 60);
        ids[1] = createEntry(cookie, projectId, "2026-10-02", 30);

        // daftar siap tagih
        given().cookie("fond_session", cookie)
                .when().get("/api/time-entries/billable?clientId=" + clientId)
                .then().statusCode(200)
                .body("size()", is(2));

        // generate
        long invoiceId = given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"timeEntryIds":[%d,%d]}
                        """.formatted(clientId, ids[0], ids[1]))
                .when().post("/api/invoices/from-time-entries")
                .then().statusCode(201)
                .body("number", startsWith("INV-"))
                .body("subtotal", is(150000.0f))
                .body("items[0].description", is("Tagihan Proyek TE-Inv"))
                .extract().jsonPath().getLong("id");

        // setelah ditagih, tidak ada lagi yang siap tagih
        given().cookie("fond_session", cookie)
                .when().get("/api/time-entries/billable?clientId=" + clientId)
                .then().statusCode(200)
                .body("size()", is(0));

        // time entry yang sudah ditagih tidak bisa dipakai lagi
        given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"timeEntryIds":[%d]}
                        """.formatted(clientId, ids[0]))
                .when().post("/api/invoices/from-time-entries")
                .then().statusCode(400);

        // time entry yang sudah ditagih tidak bisa dihapus
        given().cookie("fond_session", cookie)
                .when().delete("/api/time-entries/" + ids[0])
                .then().statusCode(409);

        // hapus invoice -> time entry terlepas (bisa ditagih lagi)
        given().cookie("fond_session", cookie)
                .when().delete("/api/invoices/" + invoiceId).then().statusCode(204);
        given().cookie("fond_session", cookie)
                .when().get("/api/time-entries/billable?clientId=" + clientId)
                .then().statusCode(200).body("size()", is(2));

        // cleanup
        given().cookie("fond_session", cookie).when().delete("/api/projects/" + projectId);
        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }

    private long createEntry(String cookie, long projectId, String date, int minutes) {
        return given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"projectId":%d,"workDate":"%s","minutes":%d}
                        """.formatted(projectId, date, minutes))
                .when().post("/api/time-entries").then().statusCode(201)
                .extract().jsonPath().getLong("id");
    }
}
