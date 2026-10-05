package com.qouver.fond.server;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;
import static org.hamcrest.Matchers.hasKey;

/**
 * Test endpoint server dashboard. Butuh DB (CI sediakan postgres).
 * Health target tidak terjangkau di test (up=false) — yang diuji bentuk respons.
 */
@QuarkusTest
class ServerResourceTest {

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
        given().when().get("/api/server/status").then().statusCode(401);
    }

    @Test
    void statusReturnsServicesAndHost() {
        String cookie = loginAsOwner();
        given().cookie("fond_session", cookie)
                .when().get("/api/server/status")
                .then().statusCode(200)
                .body("$", hasKey("services"))
                .body("$", hasKey("host"))
                .body("host", hasKey("load1"))
                .body("host", hasKey("diskTotalBytes"));
    }

    @Test
    void unknownProjectLogIsNotFoundOrBadRequest() {
        String cookie = loginAsOwner();
        // nama valid tapi tidak ada
        given().cookie("fond_session", cookie)
                .when().get("/api/server/logs/tidakada")
                .then().statusCode(404);
        // nama tidak valid (path traversal dsb)
        given().cookie("fond_session", cookie)
                .when().get("/api/server/logs/bad..name")
                .then().statusCode(400);
    }
}
