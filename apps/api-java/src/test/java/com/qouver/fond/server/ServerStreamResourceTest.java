package com.qouver.fond.server;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.qouver.fond.server.ServerService.HostMetrics;
import jakarta.ws.rs.sse.OutboundSseEvent;
import jakarta.ws.rs.sse.Sse;
import jakarta.ws.rs.sse.SseEventSink;
import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import org.junit.jupiter.api.Test;

/**
 * Test logika siaran {@link ServerStreamResource} (publisher tunggal) secara
 * plain JUnit: objek dibangun langsung tanpa CDI, dependency diganti stub
 * (tanpa HTTP, tanpa DB, tanpa ticker).
 */
class ServerStreamResourceTest {

    // ── Fixture ──

    static ServerStreamResource resource(ServerService service) {
        ServerStreamResource res = new ServerStreamResource();
        res.service = service;
        res.services = List.of("dummy=http://localhost:1");
        return res;
    }

    static void addSubscriber(ServerStreamResource res, SinkStub sink, Sse sse) {
        res.subscribers.add(new ServerStreamResource.Subscriber(sink.proxy, sse));
    }

    /** ServerService palsu: hitung berapa kali metrics()/checkServices() dipanggil. */
    static final class CountingServerService extends ServerService {
        int metricsCalls;
        int checkCalls;

        @Override
        public HostMetrics metrics() {
            metricsCalls++;
            return new HostMetrics(1.0, 2.0, 3.0, 1000L, 500L, 2000L, 1000L);
        }

        @Override
        public List<ServiceHealth> checkServices(List<String> targets) {
            checkCalls++;
            return List.of();
        }
    }

    /** SseEventSink palsu: hitung kiriman, lacak closed, bisa dipaksa gagal saat send(). */
    static final class SinkStub implements InvocationHandler {
        final SseEventSink proxy;
        int sendCount;
        boolean closed;
        boolean closeCalled;
        boolean failOnSend;

        SinkStub() {
            this.proxy = (SseEventSink) Proxy.newProxyInstance(
                    ServerStreamResourceTest.class.getClassLoader(), new Class<?>[] {SseEventSink.class}, this);
        }

        SinkStub closed() {
            this.closed = true;
            return this;
        }

        SinkStub failOnSend() {
            this.failOnSend = true;
            return this;
        }

        @Override
        public Object invoke(Object p, Method m, Object[] a) {
            switch (m.getName()) {
                case "send":
                    if (failOnSend) {
                        throw new IllegalStateException("koneksi putus");
                    }
                    sendCount++;
                    return CompletableFuture.completedFuture(null);
                case "isClosed":
                    return closed;
                case "close":
                    closeCalled = true;
                    closed = true;
                    return null;
                case "equals":
                    return p == a[0];
                case "hashCode":
                    return System.identityHashCode(p);
                case "toString":
                    return "SinkStub";
                default:
                    return defaultValue(m.getReturnType());
            }
        }
    }

    /** Sse palsu: newEventBuilder() mengembalikan builder yang semua tahapnya mengembalikan dirinya. */
    static Sse sseStub() {
        ClassLoader cl = ServerStreamResourceTest.class.getClassLoader();
        OutboundSseEvent event = (OutboundSseEvent) Proxy.newProxyInstance(
                cl, new Class<?>[] {OutboundSseEvent.class}, ServerStreamResourceTest::defaultInvoke);
        OutboundSseEvent.Builder builder = (OutboundSseEvent.Builder) Proxy.newProxyInstance(
                cl, new Class<?>[] {OutboundSseEvent.Builder.class}, (p, m, a) -> {
                    switch (m.getName()) {
                        case "build":
                            return event;
                        case "equals":
                            return p == a[0];
                        case "hashCode":
                            return System.identityHashCode(p);
                        case "toString":
                            return "BuilderStub";
                        default:
                            return p; // name/mediaType/data -> rantai ke builder
                    }
                });
        return (Sse) Proxy.newProxyInstance(cl, new Class<?>[] {Sse.class}, (p, m, a) -> {
            switch (m.getName()) {
                case "newEventBuilder":
                    return builder;
                case "equals":
                    return p == a[0];
                case "hashCode":
                    return System.identityHashCode(p);
                case "toString":
                    return "SseStub";
                default:
                    return defaultValue(m.getReturnType());
            }
        });
    }

    static Object defaultInvoke(Object p, Method m, Object[] a) {
        switch (m.getName()) {
            case "equals":
                return p == a[0];
            case "hashCode":
                return System.identityHashCode(p);
            case "toString":
                return "Stub";
            default:
                return defaultValue(m.getReturnType());
        }
    }

    static Object defaultValue(Class<?> type) {
        if (!type.isPrimitive() || type == void.class) {
            return null;
        }
        if (type == boolean.class) {
            return false;
        }
        if (type == int.class) {
            return 0;
        }
        if (type == long.class) {
            return 0L;
        }
        if (type == double.class) {
            return 0d;
        }
        if (type == float.class) {
            return 0f;
        }
        if (type == short.class) {
            return (short) 0;
        }
        if (type == byte.class) {
            return (byte) 0;
        }
        if (type == char.class) {
            return (char) 0;
        }
        return null;
    }

    // ── Kasus uji ──

    /** 1. Tanpa subscriber: hitung metrik di-skip (early return). */
    @Test
    void noSubscribersSkipsComputation() {
        var service = new CountingServerService();
        var res = resource(service);

        res.broadcastOnce();

        assertEquals(0, service.metricsCalls);
        assertEquals(0, service.checkCalls);
    }

    /** 2. Dua subscriber: metrik dihitung sekali, tiap sink menerima tepat satu kiriman. */
    @Test
    void broadcastComputesOnceAndSendsToEverySink() {
        var service = new CountingServerService();
        var res = resource(service);
        var sse = sseStub();
        var sinkA = new SinkStub();
        var sinkB = new SinkStub();
        addSubscriber(res, sinkA, sse);
        addSubscriber(res, sinkB, sse);

        res.broadcastOnce();

        assertEquals(1, service.metricsCalls);
        assertEquals(1, service.checkCalls);
        assertEquals(1, sinkA.sendCount);
        assertEquals(1, sinkB.sendCount);
        assertEquals(2, res.subscribers.size());
    }

    /** 3. Sink sudah closed: dibuang dari subscribers dan tidak dikirimi. */
    @Test
    void closedSinkIsDroppedWithoutSending() {
        var service = new CountingServerService();
        var res = resource(service);
        var sse = sseStub();
        var open = new SinkStub();
        var dead = new SinkStub().closed();
        addSubscriber(res, open, sse);
        addSubscriber(res, dead, sse);

        res.broadcastOnce();

        assertEquals(1, open.sendCount);
        assertEquals(0, dead.sendCount);
        assertEquals(1, res.subscribers.size());
    }

    /** 4. Sink gagal saat send(): dibuang + close(), sink lain tetap menerima. */
    @Test
    void failingSinkIsDroppedAndClosedOthersStillReceive() {
        var service = new CountingServerService();
        var res = resource(service);
        var sse = sseStub();
        var broken = new SinkStub().failOnSend();
        var healthy = new SinkStub();
        addSubscriber(res, broken, sse);
        addSubscriber(res, healthy, sse);

        res.broadcastOnce();

        assertTrue(broken.closeCalled);
        assertEquals(0, broken.sendCount);
        assertEquals(1, healthy.sendCount);
        assertEquals(1, res.subscribers.size());
    }

    /** 5. stream(sink, sse) mendaftarkan subscriber baru. */
    @Test
    void streamRegistersSubscriber() {
        var res = resource(new CountingServerService());
        var sse = sseStub();

        assertEquals(0, res.subscribers.size());
        res.stream(new SinkStub().proxy, sse);
        assertEquals(1, res.subscribers.size());
        res.stream(new SinkStub().proxy, sse);
        assertEquals(2, res.subscribers.size());
    }
}
