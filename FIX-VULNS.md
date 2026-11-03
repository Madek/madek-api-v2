# Urs authorization findings: fix status

As of 2026-12-07. Branch `mr/pr/minor-opt-cl` at `af9dab0`.

Compared Urs’s findings (`tmp/api-v2-authorization-findings/FINDINGS.md`), the
feature-branch notes (`FEATURE-BRANCH-CHANGES.md`), and the annotated overview
(`tmp/api-v2-authorization-findings-my/_1_OVERVIEW-DONE.md`) against the current
`src/madek/api/` and `spec/authentication/`. Specs were not re-run; status is
from code review.

## Verdict

**29 of 30 findings are fixed. #23 is only partly fixed.**

FEATURE-BRANCH-CHANGES and `_1_OVERVIEW-DONE.md` claim “all 30 fixed”. That is
true for the locations Urs named in each finding. For #23 the named spots are
fixed, but the same class of leak still exists elsewhere (whole-request debug
logging, and a few error logs that include `:request`).

All four root causes are fixed. No `pending` / `xit` / `skip` remain in
`spec/authentication/`. Default-deny route guard is in place
(`madek.api.route-authorization`).

## Specs path (Urs)

Urs: specs belong under `api-v2/spec/authentication`. **Done.**

| Original (`tmp/api-v2-authorization-findings/`) | In tree |
|---|---|
| `access_by_entity_spec.rb` | `spec/authentication/access_by_entity_spec.rb` |
| `unprotected_admin_routes_spec.rb` | `spec/authentication/unprotected_admin_routes_spec.rb` |
| `media_resource_authorization_spec.rb` | `spec/authentication/media_resource_authorization_spec.rb` |
| `anonymous_access_spec.rb` | `spec/authentication/anonymous_access_spec.rb` |

Current copies differ from the tmp originals (pendings removed, coverage
extended, e.g. collection variants). Related follow-up specs in the same
directory include `cors_and_session_cookie_spec.rb` and
`collection_collection_arcs_visibility_spec.rb`.

## Root causes

| # | Root cause | Status | Evidence |
|---|---|---|---|
| 1 | Admin enforcement opt-in per route | ✅ fixed | `resources.clj`: `wrap-authorize-admin!` on whole `/api-v2/admin` group |
| 2 | Indexes not filtered by view by default | ✅ fixed | `filter-by-view-permission` always applied (media-entries, collections, full-texts, arcs) |
| 3 | Path ids not scoped to authorized resource | ✅ fixed | conf-links, meta-data-people, col-col arcs |
| 4 | No re-check of deactivated users | ✅ fixed | `now() < users.active_until` in session + token queries |

## Findings #1–#16 (covered by original specs)

| # | Sev | Finding | Status | Fix |
|---|---|---|---|---|
| 1 | C | `PUT /admin/groups/:id/users/` no admin check | ✅ | admin group middleware |
| 2 | C | `DELETE /admin/meta-keys/:id` no admin check | ✅ | admin group middleware |
| 3 | C | `DELETE /admin/roles/:id` no admin check | ✅ | admin group middleware |
| 4 | H | `GET`/`PUT`/`DELETE /admin/delegations/:id` no admin check | ✅ | admin group middleware |
| 5 | C | Collection-collection arcs without authorization | ✅ | edit on parent for writes; view on parent+child for GET (incl. soft-deleted children); index filtered |
| 6 | C | Meta-data delete only needs view | ✅ | `ring-wrap-authorization-edit-metadata` |
| 7 | H | Meta-data-people delete by id only | ✅ | `meta_datum_id = md.id` in WHERE, 404 if none |
| 8 | H | Conf-links looked up by id only | ✅ | `where-conf-link-of-resource` (id + resource_id + resource_type) |
| 9 | H | Indexes list private resources | ✅ | always `filter-by-view-permission` |
| 10 | H | Full texts public | ✅ | index filtered; single GET authorized |
| 11 | M | Deactivated users keep sessions/tokens | ✅ | `active_until` in session + token |
| 12 | M | Media-entry meta-datum GET ignores vocabulary | ✅ | `wrap-check-vocab` + `wrap-check-vocabulary-access` |
| 13 | L | `/admin/people/:id` unprotected; internal fields public | ✅ | admin middleware; `public-people-select-keys` |
| 14 | L | Permission lists only need view | ✅ | list routes require edit-permissions |
| 15 | L | Previews index without authorization | ✅ | add-media-resource + view |
| 16 | L | Col-me-arcs index lists private collections | ✅ | filter by view on collection and media-entry |

## Findings #17–#25 (not in original specs)

| # | Sev | Finding | Status | Notes |
|---|---|---|---|---|
| 17 | M | CORS any origin + credentials | ✅ | allow-list `madek_api_cors_allowed_origins` (default empty) |
| 18 | M | Cookie never `Secure`; `sessions_force_uniqueness` ignored | ✅ / n/a | Dead uniqueness branch removed. Password sign-in (and cookie flags) left api-v2 on master — auth service owns session cookies now |
| 19 | M | `edit_permissions` can take over responsibility | ✅ | `wrap-authorize-responsibility-change` |
| 20 | M | Meta-data writes skip vocabulary use check | ✅ | `wrap-check-vocabulary-access` (use for writes) |
| 21 | H | #6/#8 also on collections | ✅ | same code paths; specs cover collections |
| 22 | L | Arcs/favorites skip view on target | ✅ | view check on arc POST and favorite POST |
| 23 | L | Secrets in debug logs | ⚠️ partial | Named spots fixed (`session.clj` request log gone; `sign_in/core.clj` debug-ns commented). `web.clj` debug-ns kept on purpose. Residual: `utils/ring_audits.clj` `(debug request)` on every request; several `debug-ns` still on (users/groups/pagination); some error logs include `:request` |
| 24 | L | Logout via GET (cross-site) | ✅ | `/api-v2/sign-out/` POST only |
| 25 | L | `madek_api_session_enabled` without effect | ✅ | defaults to true only if unset |

## Bugs #26–#30

| # | Bug | Status | Fix |
|---|---|---|---|
| 26 | `DELETE /admin/delegations/:id` wrong table | ✅ | `:delegations` |
| 27 | Admin collection PUT → 500 | ✅ | add-media-resource before edit-permissions |
| 28 | `filter_by.responsible_user_id` → 500 | ✅ | `filter-uuid` (422 on invalid) |
| 29 | `:statuc` typo / error map as resource | ✅ | invalid uuid → nil → 404 |
| 30 | `authorized-view?!` always truthy | ✅ | removed (was unused) |

## Policy / deployment notes (from FEATURE-BRANCH-CHANGES)

- `GET /custom_urls/` and `/custom_urls/:id` stay public (route-guard allow-list).
- **Behavior change:** admins are no longer unrestricted on user routes; only
  within `/api-v2/admin`.
- **Deployment:** CORS closed by default — set `madek_api_cors_allowed_origins`
  for browser clients on other origins.

## Doc discrepancies

| Item | Note |
|---|---|
| FEATURE-BRANCH path | Points to `tmp/api-v2-authorization-findings/_OVERVIEW-DONE.md` — file is actually `tmp/api-v2-authorization-findings-my/_1_OVERVIEW-DONE.md` |
| Commit hashes | Cited `3d572b4` / `e449b00` / `c57ba7e` are gone after rebase; equivalents on branch are different SHAs |
| Spec header comments | `anonymous_access_spec.rb` / `media_resource_authorization_spec.rb` still say examples are pending; markers are gone |
| Older plan docs | `tmp/FIX-VULN-APIV2.md` / `tmp/TODO-APIV2.md` are historical; this file is the current status |

## Residual follow-up

1. **#23 residual logging** — decide whether to strip `(debug request)` from
   `ring_audits.clj`, disable remaining `debug-ns` on request-handling namespaces,
   and stop logging `:request` on error paths in users/groups create.
2. Optional: refresh outdated “pending” comments in the two auth specs; fix the
   overview path in FEATURE-BRANCH-CHANGES.
