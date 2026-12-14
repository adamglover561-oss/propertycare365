# Commercial search visibility draft — current sources

**Draft only. These patch files are saved for review; neither website has been changed.** Prepared from the exact repository versions below; no full files from the older SEO draft were reused.

## Is this necessary?

Neither change is required to fix indexing. The read-only Search Console audit on 14 December 2026 confirmed that the Commercial homepage and pricing page are both submitted and indexed, with successful fetches and the correct branded canonicals. The proposed changes improve public navigation and the site-name preference signal. They cannot guarantee ranking for a particular query, a selected site name or inclusion in an AI Overview.

## Separate target branches

| Draft | Target branch | Exact base commit | Affected source |
| --- | --- | --- | --- |
| `commercial-homepage-website-schema.patch` | `feature/pc360-commercial-website` | `9f09f06ea8b7d4f4910088d9cf1de1c491060ff7` | `public/commercial-website/index.html` |
| `domestic-commercial-footer-link.patch` | `release/pc360-marketing-only-20261208` | `ebc72a755d3e4104027053098371b0854b32f92d` | `public/index.html` |

The branch tips were read from GitHub at preparation time. These are source baselines, not a claim that the Domestic release branch tip is the deployed Domestic version. Keep the patches separate: they target different branches and are stored here for review only.

## Proposed changes

**Commercial homepage:** add one `WebSite` JSON-LD block in the document head. Its name is `Property Care 360 Commercial`, alternative name `PC360 Commercial`, and URL `https://commercial.propertycare360.co.uk/`. Both names already appear in the current manifest; the alternative name also appears in the homepage's Apple web-app metadata. The current page has no JSON-LD. Google describes homepage `WebSite` data as its strongest site-name preference signal and supports separate names for subdomains. Selection remains automated. [Google site-name guidance](https://developers.google.com/search/docs/appearance/site-names).

**Domestic homepage:** add a normal public anchor labelled `Property Care 360 Commercial` before the existing Delete account footer link. It uses the existing footer link colour. The current source has no Commercial link. This gives visitors a direct route to the Commercial website and supplies descriptive anchor text in crawlable HTML. [Google link guidance](https://developers.google.com/search/docs/crawling-indexing/links-crawlable).

The draft changes no prices, calculator logic, membership wording, checkout, portal routes, private pages, stylesheets, robots rules, sitemaps or canonical URLs. Commercial page content after the head is byte-for-byte unchanged. In Domestic, removing the single new anchor and separator restores the original file exactly.

## Validation performed

- Verified each downloaded source against its Git blob SHA, including the manifest used for names.
- Applied each patch separately to its exact baseline in a temporary directory; both `git apply --check` and actual local application passed.
- Compared the applied files with the intended outputs exactly.
- Parsed the new JSON-LD as JSON, checked that only one `WebSite` block exists, and verified the URL and names.
- Parsed the Domestic footer and confirmed exactly one new public Commercial anchor.

No browser layout check, Google rich-result test, Search Console submission or production deployment was performed for this draft. The change is limited to metadata and an existing footer's inline navigation; a mobile/desktop visual check remains appropriate in the eventual website review.

## Before any later publication

Re-read the relevant branch head and deployed version, then refresh or rebase the matching patch if either source has changed. Review these additions through each website's own release path; do not apply both to the engineer application branch. Preserve the current pricing and canonical updates. Approval for publication is not part of this draft task.

The existing indexing findings do not imply guaranteed search placement. [Google URL Inspection guidance](https://support.google.com/webmasters/answer/9012289?hl=en) and [Google guidance for AI features](https://developers.google.com/search/docs/fundamentals/ai-optimization-guide) explain the distinction between eligibility and serving.

`provenance.json` records source identifiers and patch checksums for later review.
