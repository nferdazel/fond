package com.qouver.fond.dashboard;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;
import static org.hamcrest.Matchers.hasKey;

@QuarkusTest
class SummaryResourceTest {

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
    void requiresLogin() {
        given().when().get("/api/summary").then().statusCode(401);
    }

    @Test
    void returnsSummaryShape() {
        String cookie = loginAsOwner();
        given().cookie("fond_session", cookie)
                .when().get("/api/summary")
                .then().statusCode(200)
                .body("$", hasKey("clients"))
                .body("$", hasKey("projects"))
                .body("$", hasKey("unbilledEntries"))
                .body("$", hasKey("invoicesPaid"))
                .body("$", hasKey("incomeIdr"))
                .body("$", hasKey("expenseIdr"));
    }
}
