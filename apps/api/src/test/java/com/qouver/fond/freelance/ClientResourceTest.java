package com.qouver.fond.freelance;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;

/**
 * Test CRUD klien + proteksi auth. Butuh DB (CI sediakan postgres).
 *
 * Login dilakukan per-test lewat helper (bukan @BeforeAll) supaya tidak
 * bergantung pada waktu inisialisasi Quarkus.
 */
@QuarkusTest
class ClientResourceTest {

    private static final String BODY_OWNER = """
            {"username":"owner","displayName":"Owner","password":"rahasia-kuat-123"}
            """;

    /** Pastikan owner ada, lalu login; kembalikan cookie sesi. */
    private String loginAsOwner() {
        given().contentType(ContentType.JSON).body(BODY_OWNER)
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
        given().when().get("/api/clients").then().statusCode(401);
    }

    @Test
    void createListUpdateDelete() {
        String cookie = loginAsOwner();

        long id = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"name":"PT Uji","email":"uji@test.local","defaultCurrency":"IDR"}
                        """)
                .when().post("/api/clients")
                .then().statusCode(201)
                .body("name", is("PT Uji"))
                .extract().jsonPath().getLong("id");

        given().cookie("fond_session", cookie)
                .when().get("/api/clients")
                .then().statusCode(200)
                .body("find { it.id == " + id + " }.name", is("PT Uji"));

        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"name":"PT Uji Baru","email":"uji@test.local","defaultCurrency":"USD"}
                        """)
                .when().put("/api/clients/" + id)
                .then().statusCode(200)
                .body("name", is("PT Uji Baru"))
                .body("defaultCurrency", is("USD"));

        given().cookie("fond_session", cookie)
                .when().delete("/api/clients/" + id)
                .then().statusCode(204);

        given().cookie("fond_session", cookie)
                .when().get("/api/clients/" + id)
                .then().statusCode(404);
    }

    @Test
    void createValidatesName() {
        String cookie = loginAsOwner();

        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"name":"","defaultCurrency":"IDR"}
                        """)
                .when().post("/api/clients")
                .then().statusCode(400);
    }
}
