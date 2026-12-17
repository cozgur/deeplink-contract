package com.example.deeplink;

import java.util.Map;

public record RoutingResult(
        String action,
        Map<String, String> target,
        Map<String, String> pendingTarget,
        String error
) {
}
