# 3. Is the access-control list (ACL) completely implemented?

Checked on branch `mr/pr/minor-opt` on 2026-11-11, statically against the
code and the `madek_test` DB schema. Compared with `../webapp` and the legacy
API `../api`. Admins are intentionally not privileged on user routes (see
`MASTER-PERMISSION-LOGIC.md`), so that is not listed here.

**Result: mostly.** The core ACL is complete. Four small gaps are open, see
the [TODO table](#todo).

## ACL sources (DB)

| Table / column | Used by api-v2 |
|---|---|
| `get_metadata_and_previews`, `get_full_size` (public flags) | yes |
| `responsible_user_id` | yes |
| `responsible_delegation_id` + `delegations_users`, `delegations_groups` | yes (direct and via group) |
| `media_entry_user_permissions`, `collection_user_permissions` | yes |
| `media_entry_group_permissions`, `collection_group_permissions` | yes (no `edit_permissions` column) |
| `vocabulary_user_permissions`, `vocabulary_group_permissions` (`view`, `use`) | yes |
| `vocabularies.enabled_for_public_view` / `enabled_for_public_use` | yes |
| `context_user_permissions`, `context_group_permissions` | yes (read only) |
| `*_api_client_permissions` | no, api-v2 has no API-client authentication |
| `delegations_supervisors` | no, grants no rights in the webapp either |

## Complete

| Area | Evidence |
|---|---|
| Single-resource check (media entries, collections): public, responsible user, delegation (direct / via group), user and group permission | `media_resources/permissions.clj:181` (`permission-by-auth-entity?`), `:199` (`edit-permissions-by-auth-entity?`), `:210` (`responsible-by-auth-entity?`) |
| Default list filter matches the single-resource check | `media_entries/advanced_filter/permissions.clj` `filter-by-view-permission`, `collections/advanced_filter/permissions.clj:59` `user-view-condition` |
| Permission management: public flags, responsibility, user and group permissions | `resources/permissions/{get,post,put,delete}.clj` |
| Exactly one of `responsible_user_id` / `responsible_delegation_id` | DB check constraint on `media_entries` and `collections` |
| Changing responsibility needs real responsibility (not just `edit_permissions`) | `permissions/put.clj` `wrap-authorize-responsibility-change` |
| Vocabulary read: view permission or public view (vocabularies, meta-keys, meta-data lists) | `vocabularies/permissions.clj`, `meta_keys/index.clj`, `meta_data/index.clj` |
| Meta-data by meta-key: read needs vocabulary `view`, write needs `use` | `meta_data.clj:26` `vocabulary-accessible?`, `:34` `wrap-check-vocabulary-access`, used at `:69`, `:120` |
| Meta-data filter on `GET /media-entries/` only searches public vocabularies (stricter than needed) | `media_entries/advanced_filter/meta_data.clj:83` |
| Vocabulary permission management is admin-only | `vocabularies.clj` admin routes, `/api-v2/admin` group wrapped by `wrap-authorize-admin!` (`resources.clj`) |
| Context list / detail respect context permissions | `contexts.clj`, `contexts/permissions.clj` |

## Not applicable / by design

| Item | Reason |
|---|---|
| Group permission granting `edit_permissions` | The group permission tables have no `edit_permissions` column |
| API-client permissions | api-v2 authenticates users only (`authentication/token.clj`); v1 does use them. Branches are commented out in `media_resources/permissions.clj:193` and both list filters |
| Delegation supervisors | No rights in the webapp either |
| Context permission management | No endpoints; managed in the admin-webapp |

## TODO

| # | Prio | Status | Gap | Where | Fix idea |
|---|---|---|---|---|---|
| 1 | M | open | `GET /meta-data/:meta_datum_id` and `/meta-data/:meta_datum_id/data-stream/` check view on the media resource only, not view on the meta-datum's vocabulary. Same leak as v1 | `meta_data.clj:51-54`; documented in `spec/api/vocabularies_access_spec.rb:160` | Add a vocabulary-view middleware that looks up the vocabulary via the meta-datum's `meta_key_id` (404 if not viewable); add deny examples to `vocabularies_access_spec.rb` |
| 2 | L | open | Collection `me_*` filters omit collections of the user's responsible delegations | `collections/advanced_filter/permissions.clj:42` `user-authorized-condition` | Add `[:in :collections.responsible_delegation_id (delegation-ids-subquery id)]` like `user-view-condition` |
| 3 | L | open | `me_edit_permission=true` on `GET /collections/` passes `"edit_permission"` (no "s"), so only the responsible user matches; user `edit_permissions` and delegations are ignored | `collections/advanced_filter/permissions.clj:106` | Pass `"edit_permissions"`; add a spec for user permission and delegation |
| 4 | L | open | `DELETE /media-entries/:id` on a delegation-owned entry returns 500: response coercion requires `responsible_user_id` | `media_entries.clj:380` (`schema_media_entry_deleted`), route at `:495` | `(s/maybe s/Uuid)`; add a spec deleting a delegation-owned entry as delegation member |
| 5 | – | decision | API-client permissions unsupported in api-v2 | see [TODO-5 in detail](#todo-5-in-detail-api-client-permissions) | Decide A (drop), B (read-only visibility) or C (full support) |

## TODO-5 in detail: API-client permissions

### What an API client is

A row in `api_clients` (`id`, `user_id`, `login`, `password_digest`,
`description`, `permission_descriptions`). It is a technical account, not a
user, and has its own permission rows:

| Table | Flags |
|---|---|
| `media_entry_api_client_permissions` | `get_metadata_and_previews`, `get_full_size` (read only) |
| `collection_api_client_permissions` | `get_metadata_and_previews`, `edit_metadata_and_relations` |
| `vocabulary_api_client_permissions` | `view`, `use` |
| `context_api_client_permissions` | `view`, `use` |

### Where it is used

| Component | Support |
|---|---|
| webapp | Users grant API-client permissions on media entries / collections (`ResourcePermissionsForm.jsx`, `permissions_update.rb`, batch permissions); API-client filter in the side filter |
| admin-webapp | Manages API clients, vocabulary and context API-client permissions (`api_clients_controller.rb`, `vocabulary_api_client_permissions_controller.rb`, `context_api_client_permissions_controller.rb`) |
| legacy API v1 | HTTP basic auth with `login` + password (`api/src/madek/api/authentication/basic.clj:28`), entity type `"ApiClient"`; honored in the single check (`media_resources/permissions.clj:96`) and both list filters. v1 ignores vocabulary / context API-client permissions |
| api-v2 | **Not supported.** Only user tokens and sessions (`authentication/token.clj`, `session.clj`). API-client basic auth is rejected on purpose: `spec/authentication/access_by_entity_spec.rb:178` expects 401 |

### Leftovers in api-v2 (commented out)

- `media_resources/permissions.clj:193` (single-resource check)
- `media_entries/advanced_filter/permissions.clj:20`, `:97` (list filter)
- `collections/advanced_filter/permissions.clj:8`, `:83` (list filter)
- `permissions/get.clj:62`, `:66` (`:api-clients` missing in the permission list)

### Consequences today

- No security issue: API-client rows grant nothing in api-v2.
- Clients migrating from v1 that use an API-client login lose access; they
  need a user plus an API token instead.
- `GET .../perms/` in api-v2 does not show API-client permissions, so a
  resource's full ACL is not visible (and not revocable) through api-v2.
  Grants made in the webapp stay effective for v1.

### Options

| Option | Work | Notes |
|---|---|---|
| A. Drop (recommended unless v1 API clients must move to v2) | Remove the commented-out code; document "API clients: use v1 or a user token" in the API docs; keep the 401 spec | Smallest change; consistent with the token-only auth of api-v2 |
| B. Read-only visibility | A + list API-client permissions in `GET .../perms/` (and allow DELETE for `edit-perm`) | Full ACL visible / revocable via api-v2 without supporting API-client login |
| C. Full support | Basic auth for `api_clients` (type `"ApiClient"`, read-only, no admin); single check + both list filters; optional vocabulary / context API-client permissions; management endpoints; specs | Parity with v1 (v1 itself ignores vocabulary / context API-client permissions); adds a second credential type to secure |

Decision needed: A, B or C.
