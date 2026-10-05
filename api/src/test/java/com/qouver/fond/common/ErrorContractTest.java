package com.qouver.fond.common;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;

/**
 * Test bentuk error seragam. Butuh DB (CI sediakan postgres).
 */
@QuarkusTest
class ErrorContractTest {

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
    void validationErrorIsJsonWithErrorField() {
        String cookie = loginAsOwner();
        given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("{\"name\":\"\"}")
                .when().post("/api/clients")
                .then().statusCode(400)
                .body("$", org.hamcrest.Matchers.hasKey("error"));
    }

    @Test
    void notFoundIsJsonWithErrorField() {
        String cookie = loginAsOwner();
        given().cookie("fond_session", cookie)
                .when().get("/api/clients/999999")
                .then().statusCode(404)
                .body("$", org.hamcrest.Matchers.hasKey("error"));
    }
}
