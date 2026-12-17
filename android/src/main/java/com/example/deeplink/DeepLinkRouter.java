//
//  DeepLinkRouter.java
//  
//
//  Created by Özgür çetintaş on 17.12.2026.
//

package com.example.deeplink;

import java.net.URI;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.Map;

interface AuthStateProvider {
    boolean isAuthenticated();
}

record RoutingResult(
        String action,
        Map<String, String> target,
        Map<String, String> pendingTarget,
        String error
) {
}

final class DeepLinkRouter {
    private final AuthStateProvider authState;
    private Map<String, String> pendingTarget;

    DeepLinkRouter(AuthStateProvider authState) {
        this.authState = authState;
    }

    RoutingResult handle(String url) {
        URI uri;
        try {
            uri = URI.create(url);
        } catch (IllegalArgumentException e) {
            return reject("untrusted_source");
        }

        if (!"https".equalsIgnoreCase(uri.getScheme())
                || !"bank.example".equalsIgnoreCase(uri.getHost())) {
            return reject("untrusted_source");
        }

        if (!"/transfer".equals(uri.getPath())) {
            return reject("unsupported_route");
        }

        String recipient = findRecipient(uri.getRawQuery());
        if (recipient == null || recipient.isEmpty()) {
            return reject("missing_parameter");
        }

        // Protected routes require an active session.
        Map<String, String> target = Map.of("route", "transfer", "recipient", recipient);

        if (authState.isAuthenticated()) {
            return new RoutingResult("navigate", target, null, null);
        }

        // Keep the validated transfer target until login succeeds.
        pendingTarget = target;
        return new RoutingResult("require_login", Map.of("route", "login"), target, null);
    }
    
    RoutingResult completeLogin() {
        if (pendingTarget == null || !authState.isAuthenticated()) {
            return null;
        }

        // Consume the target once so a repeated callback cannot reopen it.
        Map<String, String> target = pendingTarget;
        pendingTarget = null;
        return new RoutingResult("navigate", target, null, null);
    }

    private String findRecipient(String rawQuery) {
        if (rawQuery == null) {
            return null;
        }

        // Split the raw query before decoding its names and values.
        for (String item : rawQuery.split("&")) {
            String[] pair = item.split("=", 2);
            if ("recipient".equals(decodeQueryPart(pair[0]))) {
                return pair.length == 2 ? decodeQueryPart(pair[1]) : null;
            }
        }

        return null;
    }

    private String decodeQueryPart(String value) {
        // Preserve literal plus signs in URI query values.
        return URLDecoder.decode(value.replace("+", "%2B"), StandardCharsets.UTF_8);
    }

    private RoutingResult reject(String error) {
        return new RoutingResult("reject", null, null, error);
    }
}
