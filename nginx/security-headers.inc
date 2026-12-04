# Security headers for the HTTPS servers. Included at server level; a
# location that declares its own add_header would drop these, so locations
# must not use add_header (or must include this file again).
#
# CSP here only covers what can't break AdSense/GA (framing, base, plugins,
# forms). A script-src policy needs per-request nonces from the Nuxt app.
# Permissions-Policy leaves the ad-related features (browsing-topics,
# attribution-reporting, run-ad-auction, join-ad-interest-group) alone, and
# COOP allows popups so ad clicks keep working.
add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
add_header Content-Security-Policy "frame-ancestors 'self'; base-uri 'self'; object-src 'none'; form-action 'self'; upgrade-insecure-requests" always;
add_header X-Frame-Options "SAMEORIGIN" always;
add_header X-Content-Type-Options "nosniff" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;
add_header Permissions-Policy "camera=(), microphone=(), geolocation=(), payment=(), usb=(), magnetometer=(), gyroscope=(), accelerometer=()" always;
add_header Cross-Origin-Opener-Policy "same-origin-allow-popups" always;
add_header X-Permitted-Cross-Domain-Policies "none" always;
