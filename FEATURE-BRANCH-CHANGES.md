FEATURE-BRANCH CHANGES

1. fix urs findings
   1. tmp/api-v2-authorization-findings
   2. https://madek.slack.com/archives/C0CE9S99X27/p1793711697859499
   3. status: all 30 findings fixed, see tmp/api-v2-authorization-findings/_OVERVIEW-DONE.md
      - root causes fixed: admin check on whole /api-v2/admin group, indexes always
        filtered by view permission, path ids scoped to the authorized resource
      - default-deny route guard (madek.api.route-authorization): app refuses to start
        if a route has no authorization middleware and is not on the allow-list
      - specs: spec/authentication/* (no pending), route-guard unit test
   4. follow-up commits
      - 3d572b4 #23: no session request / sign-in args in debug logs (debug-ns in web.clj kept)
      - e449b00 #18: removed dead sessions_force_uniqueness branch (setting does not exist)
      - c57ba7e GET /collections/:parent_id/collection-arcs/:child_id also needs view on child
        (soft-deleted children included)
   5. notes
      - custom_urls GET stay public (decided, on allow-list)
      - BEHAVIOR CHANGE: admins are no longer unrestricted on user routes, only within /api-v2/admin
      - DEPLOYMENT: CORS closed by default, set madek_api_cors_allowed_origins for browser clients
2. fix my findings, comparission api vs api-v2 ( spec/api/doc/OTHER-FINDINGS-DONE.md )
   - policy: v2 grants what v1 grants, denies what v1 denies; where v1 leaks, v2 is stricter
   - specs: spec/api/ (all pass); legacy specs now run each scenario as user and as admin
     (responsible / user permission / no permission), see spec/shared/resource_access.rb
   1. DONE missing admin_permission / admin bypass on media resources
      - admin privilege only on admin routes (wrap-authorize-admin! sets :admin-route-authorized)
      - media-entries, collections, meta-data, previews, data-streams, arcs, full_texts and
        indexes no longer bypass on :is_admin
      - admin routes (/admin/media-entries/, /admin/collections/, PUT /admin/collections/:id) keep it
      - admins can no longer change responsibility on user routes (permissions/put.clj)
   2. DONE /media-entries/:id/media-files/data-stream/ gave 401 for anonymous on public full-size
      - now uses wrap-auth-media-file-full_size like /media-files/:id/data-stream/
   3. DONE (deliberate divergence) /groups/ and /groups/:id were public
      - v1: admin only; v2: authenticated users 200, anonymous 401
   4. DONE /people/:id exposed institutional_id, institutional_directory_infos,
      institutional_directory_inactive_since (now internal, admin routes keep all fields)
   5. WONTFIX (deliberate divergence) no public /delegations/:id, stays admin-only
   6. DONE related bug: meta-datum-person GET answered 500, /person and /role were not scoped
      to the authorized media-resource (find-meta-datum-person in meta_data/get.clj, 404 if missing)
3. verify that access-control-list is completly implemented ( spec/api/doc/_3_ACCESS-CONTROL-LIST.md )
   - mostly: core ACL complete (media resources, permission management, vocabulary view/use, contexts)
   - open: vocabulary check on /meta-data/:id, collection me_* filters, delete 500 for delegation-owned entries
   - see TODO table in the doc