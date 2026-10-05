package com.qouver.fond.freelance;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.Test;

import static io.restassured.RestAssured.given;
import static org.hamcrest.CoreMatchers.is;

/**
 * Test CRUD time entry. Butuh DB (CI sediakan postgres).
 */
@QuarkusTest
class TimeEntryResourceTest {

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
        return given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("{\"name\":\"" + name + "\"}")
                .when().post("/api/clients").then().statusCode(201)
                .extract().jsonPath().getLong("id");
    }

    private long createProject(String cookie, long clientId, String name) {
        return given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("{\"clientId\":" + clientId + ",\"name\":\"" + name + "\"}")
                .when().post("/api/projects").then().statusCode(201)
                .extract().jsonPath().getLong("id");
    }

    @Test
    void listRequiresLogin() {
        given().when().get("/api/time-entries").then().statusCode(401);
    }

    @Test
    void rejectsNonPositiveMinutes() {
        String cookie = loginAsOwner();
        long clientId = createClient(cookie, "TEC");
        long projectId = createProject(cookie, clientId, "TEP");
        given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("{\"projectId\":" + projectId + ",\"workDate\":\"2026-10-01\",\"minutes\":0}")
                .when().post("/api/time-entries")
                .then().statusCode(400);
        given().cookie("fond_session", cookie).when().delete("/api/projects/" + projectId);
        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }

    @Test
    void createListUpdateDelete() {
        String cookie = loginAsOwner();
        long clientId = createClient(cookie, "Klien TE");
        long projectId = createProject(cookie, clientId, "Proyek TE");

        long id = given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"projectId":%d,"workDate":"2026-10-01","minutes":90,"description":"Desain"}
                        """.formatted(projectId))
                .when().post("/api/time-entries")
                .then().statusCode(201)
                .body("minutes", is(90))
                .body("billable", is(true))
                .body("projectName", is("Proyek TE"))
                .extract().jsonPath().getLong("id");

        // filter per project
        given().cookie("fond_session", cookie)
                .when().get("/api/time-entries?projectId=" + projectId)
                .then().statusCode(200)
                .body("find { it.id == " + id + " }.minutes", is(90));

        // update
        given().cookie("fond_session", cookie).contentType(ContentType.JSON)
                .body("""
                        {"projectId":%d,"workDate":"2026-10-02","minutes":120,"description":"Revisi","billable":false}
                        """.formatted(projectId))
                .when().put("/api/time-entries/" + id)
                .then().statusCode(200)
                .body("minutes", is(120))
                .body("billable", is(false));

        // delete
        given().cookie("fond_session", cookie)
                .when().delete("/api/time-entries/" + id)
                .then().statusCode(204);

        // cleanup
        given().cookie("fond_session", cookie).when().delete("/api/projects/" + projectId);
        given().cookie("fond_session", cookie).when().delete("/api/clients/" + clientId);
    }
}
