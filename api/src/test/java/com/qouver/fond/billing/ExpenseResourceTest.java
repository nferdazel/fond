package com.qouver.fond.billing;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;

/**
 * Test CRUD pengeluaran. Butuh DB (CI sediakan postgres).
 */
@QuarkusTest
class ExpenseResourceTest {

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
    void listRequiresLogin() {
        given().when().get("/api/expenses").then().statusCode(401);
    }

    @Test
    void createComputesIdrAndCrud() {
        String cookie = loginAsOwner();

        // tanpa project (opsional), USD dengan kurs -> amountIdr
        long id = given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"incurredAt":"2026-10-05","description":"Langganan VPS","amount":20,"currency":"USD","exchangeRate":16000}
                        """)
                .when().post("/api/expenses")
                .then().statusCode(201)
                .body("amountIdr", is(320000.0f))
                .body("currency", is("USD"))
                .extract().jsonPath().getLong("id");

        // update
        given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"incurredAt":"2026-10-06","description":"Langganan VPS (revisi)","amount":25,"currency":"USD","exchangeRate":16000}
                        """)
                .when().put("/api/expenses/" + id)
                .then().statusCode(200)
                .body("amountIdr", is(400000.0f));

        // delete
        given().cookie("fond_session", cookie)
                .when().delete("/api/expenses/" + id).then().statusCode(204);

        given().cookie("fond_session", cookie)
                .when().get("/api/expenses/" + id).then().statusCode(404);
    }

    @Test
    void rejectsUnknownProject() {
        String cookie = loginAsOwner();
        given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"projectId":999999,"incurredAt":"2026-10-05","description":"X","amount":1,"currency":"IDR"}
                        """)
                .when().post("/api/expenses")
                .then().statusCode(400);
    }
}
