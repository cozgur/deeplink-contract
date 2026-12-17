package com.example.deeplink.contract;

import java.util.Map;

import com.example.deeplink.AuthStateProvider;
import com.example.deeplink.DeepLinkRouter;
import com.example.deeplink.RoutingResult;

import com.google.gson.Gson;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.MethodSource;

import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.stream.Stream;

import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;

class ContractTest {
    private record Fixture(int schemaVersion, List<Scenario> scenarios) {
    }

    private record Scenario(
            String id,
            String url,
            boolean authenticated,
            RoutingResult expected,
            RoutingResult expectedAfterLogin
    ) {
        @Override
        public String toString() {
            return id;
        }
    }

    private static final class FakeAuthStateProvider implements AuthStateProvider {
        private boolean authenticated;
        
        @Override
        public boolean isAuthenticated(){
            return authenticated;
        }
    }

    static Stream<Scenario> scenarios() throws IOException {
        InputStream input = ContractTest.class.getResourceAsStream("/deeplink-scenarios.json");
        assertNotNull(input, "Shared contract fixture is missing");

        try (var reader = new InputStreamReader(input, StandardCharsets.UTF_8)) {
            Fixture fixture = new Gson().fromJson(reader, Fixture.class);

            assertNotNull(fixture, "Contract fixture is empty");
            assertEquals(1, fixture.schemaVersion(), "Unsupported contract schema version");
            assertNotNull(fixture.scenarios(), "Contract scenarios are missing");
            assertFalse(fixture.scenarios().isEmpty(), "Contract has no scenarios");

            return fixture.scenarios().stream();
    }
}

    @ParameterizedTest(name = "{0}")
    @MethodSource("scenarios")
    void matchesSharedContract(Scenario scenario) {
        FakeAuthStateProvider auth = new FakeAuthStateProvider();
        auth.authenticated = scenario.authenticated();
        DeepLinkRouter router = new DeepLinkRouter(auth);

        RoutingResult result = router.handle(scenario.url());
        assertEquals(scenario.expected(), result, scenario.id() + ": handle");

        if (scenario.expectedAfterLogin() != null) {
            // An early callback should leave the pending target in place.
            assertNull(router.completeLogin(), scenario.id() + ": before login");

            auth.authenticated = true;
            assertEquals(
                    scenario.expectedAfterLogin(),
                    router.completeLogin(),
                    scenario.id() + ": after login"
            );
        }

        assertNull(router.completeLogin(), scenario.id() + ": no pending target");
    }
    @Test
    void authenticatedLinkReplacesPendingTarget() {
        FakeAuthStateProvider auth = new FakeAuthStateProvider();
        DeepLinkRouter router = new DeepLinkRouter(auth);

        RoutingResult first = router.handle(
                "https://bank.example/transfer?recipient=AAA"
        );
        assertEquals("require_login", first.action());
        assertEquals(Map.of("route", "transfer", "recipient", "AAA"), first.pendingTarget());

        auth.authenticated = true;
        RoutingResult second = router.handle(
                "https://bank.example/transfer?recipient=BBB"
        );
        assertEquals("navigate", second.action());
        assertEquals(Map.of("route", "transfer", "recipient", "BBB"), second.target());

        assertNull(router.completeLogin(), "A late callback must not reopen the old target");
    }

}
