# Commercial engineer staging pilot

Source release: `1cdfe2ab585f0c58b65401d395c571a6292035a2` on `fix/commercial-engineer-setup-20261214` ([PR #23](https://github.com/adamglover561-oss/propertycare365/pull/23)).

The isolated `/business-preview/engineer-pilot/` artifact is generated from the production portal by `scripts/prepare-commercial-engineer-staging.py`. Engineer business logic is shared. The generator substitutes the staging project, local navigation and production-only owner approval/notification summary panels.

Apply both Commercial engineer migrations and verify their rollback suites before deploying this page. It is not a billing or marketing release. The existing staging paths remain unchanged.
