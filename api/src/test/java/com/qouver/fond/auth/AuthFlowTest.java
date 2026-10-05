package com.qouver.fond.auth;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.MethodOrderer;
import org.junit.jupiter.api.Order;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestMethodOrder;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;

/**
 * Test alur auth end-to-end (butuh DB → Dev Services; jalan di CI).
 *
 * Terurut: bootstrap harus jalan sebelum login. DB Dev Services fresh per run,
 * tapi tabel mungkin persisten dalam satu kelas → urutan eksplisit.
 */
@QuarkusTest
@TestMethodOrder(MethodOrderer.OrderAnnotation.class)
class AuthFlowTest {

    @Test
    @Order(1)
    void pingIsPublic() {
        given().when().get("/api/ping")
                .then().statusCode(200).body("status", is("ok"));
    }

    @Test
    @Order(2)
    void meWithoutCookieIsUnauthorized() {
        given().when().get("/api/auth/me")
                .then().statusCode(401);
    }

    @Test
    @Order(3)
    void loginWrongPasswordFails() {
        given().contentType(ContentType.JSON)
                .body("""
                        {"username":"tidak-ada","password":"salah"}
                        """)
                .when().post("/api/auth/login")
                .then().statusCode(401);
    }

    @Test
    @Order(4)
    void bootstrapCreatesOwner() {
        // Toleran: kelas test lain bisa saja sudah bootstrap lebih dulu.
        given().contentType(ContentType.JSON)
                .body("""
                        {"username":"owner","displayName":"Owner","email":"owner@test.local","password":"rahasia-kuat-123"}
                        """)
                .when().post("/api/auth/bootstrap")
                .then().statusCode(org.hamcrest.Matchers.anyOf(is(200), is(409)));
    }

    @Test
    @Order(5)
    void bootstrapSecondTimeConflicts() {
        given().contentType(ContentType.JSON)
                .body("""
                        {"username":"owner2","displayName":"Owner 2","password":"rahasia-kuat-456"}
                        """)
                .when().post("/api/auth/bootstrap")
                .then().statusCode(409);
    }

    @Test
    @Order(6)
    void loginSucceedsAndSessionWorks() {
        String token =
                given().contentType(ContentType.JSON)
                        .body("""
                                {"username":"owner","password":"rahasia-kuat-123"}
                                """)
                        .when().post("/api/auth/login")
                        .then().statusCode(200)
                        .extract().cookie("fond_session");

        // /me dengan cookie → 200
        given().cookie("fond_session", token)
                .when().get("/api/auth/me")
                .then().statusCode(200).body("username", is("owner"));
    }
}
