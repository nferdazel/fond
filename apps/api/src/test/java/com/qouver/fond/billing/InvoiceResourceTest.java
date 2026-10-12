package com.qouver.fond.billing;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;
import static org.hamcrest.CoreMatchers.startsWith;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

/**
 * Test CRUD invoice. Butuh DB (CI sediakan postgres).
 */
@QuarkusTest
class InvoiceResourceTest {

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
        given().when().get("/api/invoices").then().statusCode(401);
    }

    @Test
    void createRequiresItems() {
        String cookie = loginAsOwner();
        long clientId = createClient(cookie, "INV no-item");
        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"currency":"IDR","items":[]}
                        """.formatted(clientId))
                .when()
                .post("/api/invoices")
                .then()
                .statusCode(400);
        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }

    @Test
    void createComputesTotalsAndNumber() {
        String cookie = loginAsOwner();
        long clientId = createClient(cookie, "INV totals");

        long id = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {
                          "clientId":%d, "currency":"IDR",
                          "items":[
                            {"description":"Desain","quantity":2,"unitPrice":150000},
                            {"description":"Revisi","quantity":1,"unitPrice":50000}
                          ]
                        }
                        """.formatted(clientId))
                .when()
                .post("/api/invoices")
                .then()
                .statusCode(201)
                .body("number", startsWith("INV-"))
                .body("subtotal", is(350000.0f))
                .body("total", is(350000.0f))
                .body("status", is("draft"))
                .extract()
                .jsonPath()
                .getLong("id");

        // ubah status
        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("{\"status\":\"sent\"}")
                .when()
                .patch("/api/invoices/" + id + "/status")
                .then()
                .statusCode(200)
                .body("status", is("sent"));

        // status tidak valid
        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("{\"status\":\"ngawur\"}")
                .when()
                .patch("/api/invoices/" + id + "/status")
                .then()
                .statusCode(400);

        // delete
        given().cookie("fond_session", cookie)
                .when()
                .delete("/api/invoices/" + id)
                .then()
                .statusCode(204);

        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }

    @Test
    void voidIsFinal() {
        String cookie = loginAsOwner();
        long clientId = createClient(cookie, "INV void");

        long id = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"currency":"IDR","items":[{"description":"Kerja","quantity":1,"unitPrice":1000}]}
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
                .body("{\"status\":\"void\"}")
                .when()
                .patch("/api/invoices/" + id + "/status")
                .then()
                .statusCode(200)
                .body("status", is("void"));

        // Invoice yang sudah void tidak bisa dihidupkan kembali.
        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("{\"status\":\"sent\"}")
                .when()
                .patch("/api/invoices/" + id + "/status")
                .then()
                .statusCode(409);

        given().cookie("fond_session", cookie)
                .when()
                .delete("/api/invoices/" + id)
                .then()
                .statusCode(204);
        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }

    @Test
    void rejectsNumericOverflow() {
        String cookie = loginAsOwner();
        long clientId = createClient(cookie, "INV overflow");

        // unitPrice melebihi NUMERIC(14,2) (maks 12 digit integer) -> 400, bukan 500.
        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"currency":"IDR","items":[{"description":"Besar","quantity":1,"unitPrice":1000000000000}]}
                        """.formatted(clientId))
                .when()
                .post("/api/invoices")
                .then()
                .statusCode(400);

        // amount baris (qty*price) melebihi NUMERIC(14,2) -> 400, bukan 500.
        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"currency":"IDR","items":[{"description":"Besar","quantity":1000000,"unitPrice":100000000}]}
                        """.formatted(clientId))
                .when()
                .post("/api/invoices")
                .then()
                .statusCode(400);

        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }
}
