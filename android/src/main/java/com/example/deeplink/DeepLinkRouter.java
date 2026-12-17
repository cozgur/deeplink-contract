package com.example.deeplink;

import java.net.URI;
import java.util.Map;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.CharacterCodingException;

public final class DeepLinkRouter {
    private final AuthStateProvider authState;
    private Map<String, String> pendingTarget;

    public DeepLinkRouter(AuthStateProvider authState) {
        this.authState = authState;
    }

    public RoutingResult handle(String url) {
        // Keep the raw query so parameter errors can be classified separately.
        int fragmentStart = url.indexOf('#');
        String withoutFragment = fragmentStart < 0 ? url : url.substring(0, fragmentStart);
        int queryStart = withoutFragment.indexOf('?');

        String base = queryStart < 0
                ? withoutFragment
                : withoutFragment.substring(0, queryStart);
        String rawQuery = queryStart < 0 ? null : withoutFragment.substring(queryStart + 1);
        
        URI uri;
        try {
            uri = URI.create(base);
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

        String rawRecipient = findRawRecipient(rawQuery);
        if (rawRecipient == null || rawRecipient.isEmpty()) {
            return reject("missing_parameter");
        }

        String recipient = decodeQueryPart(rawRecipient);
        if (recipient == null) {
            return reject("invalid_parameter");
        }

        // Protected routes require an active session.
        Map<String, String> target = Map.of("route", "transfer", "recipient", recipient);

        if (authState.isAuthenticated()) {
            pendingTarget = null;
            return new RoutingResult("navigate", target, null, null);
        }

        // Keep the validated transfer target until login succeeds.
        pendingTarget = target;
        return new RoutingResult("require_login", Map.of("route", "login"), target, null);
    }
    
    public RoutingResult completeLogin() {
        if (pendingTarget == null || !authState.isAuthenticated()) {
            return null;
        }

        // Consume the target once so a repeated callback cannot reopen it.
        Map<String, String> target = pendingTarget;
        pendingTarget = null;
        return new RoutingResult("navigate", target, null, null);
    }

    private String findRawRecipient(String rawQuery) {
        if (rawQuery == null) {
            return null;
        }

        for (String item : rawQuery.split("&")) {
            String[] pair = item.split("=", 2);
            if ("recipient".equals(decodeQueryPart(pair[0]))) {
                return pair.length == 2 ? pair[1] : null;
            }
        }

        return null;
    }

    private String decodeQueryPart(String value) {
        byte[] input = value.getBytes(StandardCharsets.UTF_8);
        ByteBuffer decoded = ByteBuffer.allocate(input.length);

        for (int i = 0; i < input.length; i++) {
            if (input[i] != '%') {
                decoded.put(input[i]);
                continue;
            }

            if (i + 2 >= input.length) {
                return null;
            }

            int high = Character.digit(input[i + 1], 16);
            int low = Character.digit(input[i + 2], 16);
            if (high < 0 || low < 0) {
                return null;
            }

            decoded.put((byte) ((high << 4) | low));
            i += 2;
        }

        decoded.flip();
        try {
            return StandardCharsets.UTF_8.newDecoder()
                    .onMalformedInput(CodingErrorAction.REPORT)
                    .decode(decoded)
                    .toString();
        } catch (CharacterCodingException e) {
            return null;
        }
    }

    private RoutingResult reject(String error) {
        return new RoutingResult("reject", null, null, error);
    }
}
