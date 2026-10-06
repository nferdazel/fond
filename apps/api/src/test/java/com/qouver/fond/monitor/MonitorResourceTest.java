package com.qouver.fond.monitor;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;
import static org.hamcrest.Matchers.hasKey;

/** Test monitor: CRUD, status, push heartbeat. Butuh DB (CI sediakan postgres). */
@QuarkusTest
class MonitorResourceTest {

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
        given().when().get("/api/monitors").then().statusCode(401);
    }

    @Test
    void createMonitorAndList() {
        String cookie = loginAsOwner();
        long id = given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"name":"Uji Monitor","url":"https://example.com","kind":"http","intervalSec":60}
                        """)
                .when().post("/api/monitors")
                .then().statusCode(201).extract().jsonPath().getLong("id");

        given().cookie("fond_session", cookie)
                .when().get("/api/monitors/raw")
                .then().statusCode(200)
                .body("find { it.id == " + id + " }.name", is("Uji Monitor"));

        given().cookie("fond_session", cookie)
                .when().delete("/api/monitors/" + id).then().statusCode(204);
    }

    @Test
    void pushHeartbeat() {
        String cookie = loginAsOwner();
        long id = given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"name":"Uji Push","url":"backup","kind":"push","intervalSec":60}
                        """)
                .when().post("/api/monitors")
                .then().statusCode(201).extract().jsonPath().getLong("id");

        String token = given().cookie("fond_session", cookie)
                .when().get("/api/monitors")
                .then().statusCode(200)
                .body("find { it.id == " + id + " }.kind", is("push"))
                .extract().jsonPath().getString("find { it.id == " + id + " }.pushToken");

        // heartbeat publik (tanpa cookie)
        given().contentType(ContentType.JSON)
                .when().post("/api/monitor-heartbeat/" + token)
                .then().statusCode(200);

        given().cookie("fond_session", cookie)
                .when().delete("/api/monitors/" + id).then().statusCode(204);
    }
}
