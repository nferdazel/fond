package com.qouver.fond.freelance;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;
import static org.hamcrest.CoreMatchers.notNullValue;

/**
 * Test CRUD klien + proteksi auth. Butuh DB (CI sediakan postgres).
 */
@QuarkusTest
class ClientResourceTest {

    static String sessionCookie;

    @BeforeAll
    static void login() {
        // Pastikan ada owner, lalu login untuk dapat cookie.
        given().contentType(ContentType.JSON)
                .body("""
                        {"username":"owner","displayName":"Owner","password":"rahasia-kuat-123"}
                        """)
                .when().post("/api/auth/bootstrap")
                .then().statusCode(anyOfOk());

        sessionCookie = given().contentType(ContentType.JSON)
                .body("""
                        {"username":"owner","password":"rahasia-kuat-123"}
                        """)
                .when().post("/api/auth/login")
                .then().statusCode(200)
                .extract().cookie("fond_session");
    }

    private static org.hamcrest.Matcher<Integer> anyOfOk() {
        return org.hamcrest.Matchers.anyOf(is(200), is(409));
    }

    @Test
    void listRequiresLogin() {
        given().when().get("/api/clients").then().statusCode(401);
    }

    @Test
    void createListUpdateDelete() {
        // create
        long id = given().cookie("fond_session", sessionCookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"name":"PT Uji","email":"uji@test.local","defaultCurrency":"IDR"}
                        """)
                .when().post("/api/clients")
                .then().statusCode(201)
                .body("name", is("PT Uji"))
                .extract().jsonPath().getLong("id");

        // list berisi
        given().cookie("fond_session", sessionCookie)
                .when().get("/api/clients")
                .then().statusCode(200)
                .body("find { it.id == " + id + " }.name", is("PT Uji"));

        // update
        given().cookie("fond_session", sessionCookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"name":"PT Uji Baru","email":"uji@test.local","defaultCurrency":"USD"}
                        """)
                .when().put("/api/clients/" + id)
                .then().statusCode(200)
                .body("name", is("PT Uji Baru"))
                .body("defaultCurrency", is("USD"));

        // delete
        given().cookie("fond_session", sessionCookie)
                .when().delete("/api/clients/" + id)
                .then().statusCode(204);

        // get sesudah delete -> 404
        given().cookie("fond_session", sessionCookie)
                .when().get("/api/clients/" + id)
                .then().statusCode(404);
    }

    @Test
    void createValidatesName() {
        given().cookie("fond_session", sessionCookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"name":"","defaultCurrency":"IDR"}
                        """)
                .when().post("/api/clients")
                .then().statusCode(400);
    }
}
