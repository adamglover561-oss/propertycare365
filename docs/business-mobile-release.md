# Property Care 360 Business — mobile release plan

## Product decision
A separate customer-facing iOS and Android application with its own app identity, branding and business-specific navigation. Retain the existing domestic app and private management console. Share backend services only with tested server-side business membership and administrator permissions.

## Implemented preview
The business-preview route has a distinct web app manifest, SVG business icon, mobile navigation and safe-area layout. It uses fictional in-memory data. This is not a native binary or a published app. No offline cache, push registration, payment or live auth integration has been added.

## Release gates
1. Test the business backend in an isolated environment, including cross-business access and private document downloads.
2. Select final production origin and unique bundle/package IDs; check availability and developer-account requirements. Prefer a distinct business origin or explicitly isolate service-worker scopes: the current root Home service worker caches same-origin GETs and falls back to the Home page. Do not rely on manifest scope alone for cache isolation.
3. Add production native packaging, raster app icons and device-specific assets, authenticated business login, secure session handling, document capture/upload, notifications and deep links. Keep management functionality separately authorised.
4. Test iPhone and Android devices, keyboard, safe areas, logout, session expiry, notification permissions, account deletion and network failures. Do not cache private data in service workers.
5. Review privacy disclosures, subscription/payment rules, app store requirements and listing materials against current official Apple/Google guidance before submitting. Pricing and service terms are not approved yet.
6. Use internal testing first; do not submit, deploy, or enable payment until acceptance and approval.

No new developer accounts, subscriptions, hosting services or costs have been authorised by this work.
