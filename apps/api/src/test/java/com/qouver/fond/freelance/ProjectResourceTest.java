package com.qouver.fond.freelance;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;

/**
 * Test CRUD project. Butuh DB (CI sediakan postgres).
 */
@QuarkusTest
class ProjectResourceTest {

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

    private long createClient(String cookie, String name) {
        return given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("{\"name\":\"" + name + "\",\"defaultCurrency\":\"IDR\"}")
                .when().post("/api/clients")
                .then().statusCode(201)
                .extract().jsonPath().getLong("id");
    }

    @Test
    void listRequiresLogin() {
        given().when().get("/api/projects").then().statusCode(401);
    }

    @Test
    void createRequiresExistingClient() {
        String cookie = loginAsOwner();
        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"clientId":999999,"name":"X","currency":"IDR"}
                        """)
                .when().post("/api/projects")
                .then().statusCode(400);
    }

    @Test
    void createListUpdateDelete() {
        String cookie = loginAsOwner();
        long clientId = createClient(cookie, "Klien Project Test");

        long id = given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"name":"Proyek A","currency":"USD","price":3000000,"hours":20}
                        """.formatted(clientId))
                .when().post("/api/projects")
                .then().statusCode(201)
                .body("name", is("Proyek A"))
                .body("clientName", is("Klien Project Test"))
                .extract().jsonPath().getLong("id");

        // filter by client
        given().cookie("fond_session", cookie)
                .when().get("/api/projects?clientId=" + clientId)
                .then().statusCode(200)
                .body("find { it.id == " + id + " }.name", is("Proyek A"));

        // update status
        given().cookie("fond_session", cookie)
                .contentType(ContentType.JSON)
                .body("""
                        {"clientId":%d,"name":"Proyek A","currency":"USD","status":"done"}
                        """.formatted(clientId))
                .when().put("/api/projects/" + id)
                .then().statusCode(200)
                .body("status", is("done"));

        // delete
        given().cookie("fond_session", cookie)
                .when().delete("/api/projects/" + id)
                .then().statusCode(204);

        // cleanup client
        given().cookie("fond_session", cookie)
                .when().delete("/api/clients/" + clientId)
                .then().statusCode(204);
    }
}
