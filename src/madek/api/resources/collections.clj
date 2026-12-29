(ns madek.api.resources.collections
  (:require
   [clojure.java.io :as io]
   [clojure.spec.alpha :as sa]
   [honey.sql :refer [format] :rename {format sql-format}]
   [honey.sql.helpers :as sql]
   [logbug.catcher :as catcher]
   [madek.api.authorization :as authorization]
   [madek.api.resources.collections.index :refer [get-index]]
   [madek.api.resources.shared.core :as sd]
   [madek.api.resources.shared.json_query_param_helper :as jqh]
   [madek.api.utils.auth :refer [ADMIN_AUTH_METHODS wrap-authorize-admin!]]
   [madek.api.utils.coercion.spec-alpha-definition :as sp]
   [madek.api.utils.coercion.spec-alpha-definition-map :as sp-map]
   [madek.api.utils.coercion.spec-alpha-definition-nil :as sp-nil]
   [madek.api.utils.coercion.spec-utils :refer [string->vec]]
   [madek.api.utils.helper :refer [convert-map-if-exist mslurp]]
   [next.jdbc :as jdbc]
   [reitit.coercion.schema]
   [reitit.coercion.spec :as spec]
   [schema.core :as s]
   [spec-tools.core :as st]
   [taoensso.timbre :refer [debug]]))

(defn handle_get-collection [request]
  (let [collection (:media-resource request)
        cleanedcol (dissoc collection :table-name :type
                     ;:responsible_delegation_id
                     ; TODO Frage clipboard_user
                     ;:clipboard_user_id
                           )]
    (sd/response_ok cleanedcol)))

(defn handle_get-index [req]
  (let [query-params (-> req :parameters :query)
        qreq (assoc-in req [:query-params] query-params)]
    (debug "handle_get-index" "\nquery-params\n" query-params)
    (get-index qreq)))

(defn handle_create-collection [req]
  (try
    (catcher/with-logging {}
      (if-let [auth-id (-> req :authenticated-entity :id)]
        (let [req-data (-> req :parameters :body)
              ins-data (assoc req-data :creator_id auth-id :responsible_user_id auth-id)
              ins-data (convert-map-if-exist ins-data)
              tx (:tx req)
              query (-> (sql/insert-into :collections)
                        (sql/values [ins-data])
                        (sql/returning :*)
                        sql-format)
              ins-result (jdbc/execute-one! tx query)]
          (sd/logwrite req (str "handle_create-collection: " ins-result))
          (if-let [result ins-result]
            (sd/response_ok result)
            (sd/response_failed "Could not create collection" 406)))
        (sd/response_failed "Could not create collection. Not logged in." 406)))
    (catch Exception ex (sd/parsed_response_exception ex))))

(defn handle_update-collection [req]
  (try
    (catcher/with-logging {}
      (let [collection (:media-resource req)
            col-id (:id collection)
            data (-> req :parameters :body)
            tx (:tx req)
            query (-> (sql/update :collections)
                      (sql/set (convert-map-if-exist data))
                      (sql/where [:= :id col-id])
                      (sql/returning :*)
                      sql-format)
            result (jdbc/execute! tx query)]

        (sd/logwrite req (str "handle_update-collection: " col-id result))

        (if result
          (sd/response_ok result)
          (sd/response_failed "Could not update collection." 422))))
    (catch Exception ex
      (sd/response_exception ex))))

(defn handle_delete-collection [req]
  (try
    (catcher/with-logging {}
      (let [collection (:media-resource req)
            tx (:tx req)
            col-id (:id collection)
            query (-> (sql/delete-from :collections)
                      (sql/where [:= :id col-id])
                      (sql/returning :*)
                      sql-format)
            delresult (jdbc/execute-one! tx query)]

        (sd/logwrite req (str "handle_delete-collection: " col-id delresult))
        (if delresult
          (sd/response_ok delresult)
          (sd/response_failed (str "Could not delete collection: " col-id) 422))))
    (catch Exception ex
      (sd/response_failed (str "Could not delete collection: " (ex-message ex)) 500))))

; TODO :layout and :sorting are special types
(def layout-types ["grid" "list" "miniature" "tiles"])

(def sorting-types ["created_at ASC"
                    "created_at DESC"
                    "title ASC"
                    "title DESC"
                    "last_change ASC"
                    "last_change DESC"
                    "manual ASC"
                    "manual DESC"])

(def default-resource-types ["collections" "entries" "all"])

(def schema_layout_types
  (apply s/enum layout-types))

(def schema_sorting_types
  (apply s/enum sorting-types))

(def schema_default_resource_type
  (apply s/enum default-resource-types))

(def schema_collection-import
  {;(s/optional-key :id) s/Uuid
   (s/optional-key :get_metadata_and_previews) s/Bool

   (s/optional-key :layout) schema_layout_types
   (s/optional-key :sorting) schema_sorting_types
   (s/optional-key :default_context_id) (s/maybe s/Str) ;;caution
   ;(s/optional-key :clipboard_user_id) (s/maybe s/Uuid)

   ;; TODO: only one (:responsible_user_id OR :responsible_delegation_id) should be set (uuid & null check)
   (s/optional-key :responsible_user_id) (s/maybe s/Uuid)
   (s/optional-key :responsible_delegation_id) (s/maybe s/Uuid)

   (s/optional-key :default_resource_type) schema_default_resource_type})

;; An update takes for these three fields a value of their lists and nothing
;; else, like the creation does (schema_collection-import).
(sa/def :collections-update/layout
  (st/spec {:spec (set layout-types)
            :json-schema {:type "string" :enum layout-types}}))

(sa/def :collections-update/sorting
  (st/spec {:spec (set sorting-types)
            :json-schema {:type "string" :enum sorting-types}}))

(sa/def :collections-update/default_resource_type
  (st/spec {:spec (set default-resource-types)
            :json-schema {:type "string" :enum default-resource-types}}))

(sa/def :usr/collections-update (sa/keys :opt-un [:collections-update/layout
                                                  :collections-update/sorting
                                                  ::sp-nil/default_context_id
                                                  :collections-update/default_resource_type]))

(sa/def :adm/collections-update (sa/keys :opt-un [:collections-update/layout
                                                  :collections-update/sorting
                                                  ::sp-nil/default_context_id
                                                  :collections-update/default_resource_type
                                                  ::sp-nil/deleted_at]))

(sa/def :collection/fields
  (sa/and
   (sa/conformer string->vec)
   (sa/coll-of #{"get_metadata_and_previews" "id" "created_at" "deleted_at" "layout"
                 "sorting" "responsible_user_id" "creator_id" "default_context_id" "updated_at"
                 "meta_data_updated_at" "edit_session_updated_at" "clipboard_user_id" "responsible_delegation_id"
                 "default_resource_type"}
               :kind vector?)))

(sa/def :collection-query/query-def (sa/keys :opt-un [:collection/fields
                                                      ::sp/collection_id ::sp/order ::sp/creator_id
                                                      ::sp/responsible_user_id ::sp/clipboard_user_id
                                                      ::sp/responsible_delegation_id ::sp/public_get_metadata_and_previews
                                                      ::sp/me_get_metadata_and_previews ::sp/me_edit_permission
                                                      ::sp/me_edit_metadata_and_relations
                                                      ::sp/page ::sp/size]))

(sa/def :collection-query/query-admin-def (sa/keys :opt-un [:collection/fields
                                                            ::sp/collection_id ::sp/order ::sp/creator_id
                                                            ::sp/responsible_user_id ::sp/clipboard_user_id
                                                            ::sp/responsible_delegation_id ::sp/public_get_metadata_and_previews
                                                            ::sp/me_get_metadata_and_previews ::sp/me_edit_permission
                                                            ::sp/me_edit_metadata_and_relations
                                                            ::sp/page ::sp/size
                                                            ::sp-map/filter_softdelete]))

(def schema-collection-response
  {:id s/Uuid
   (s/optional-key :get_metadata_and_previews) s/Bool

   (s/optional-key :layout) schema_layout_types
   (s/optional-key :sorting) schema_sorting_types

   (s/optional-key :responsible_user_id) (s/maybe s/Uuid)
   (s/optional-key :creator_id) s/Uuid

   (s/optional-key :default_context_id) (s/maybe s/Str)

   (s/optional-key :deleted_at) s/Any
   (s/optional-key :created_at) s/Any
   (s/optional-key :updated_at) s/Any
   (s/optional-key :meta_data_updated_at) s/Any
   (s/optional-key :edit_session_updated_at) s/Any

   (s/optional-key :clipboard_user_id) (s/maybe s/Str)
   (s/optional-key :responsible_delegation_id) (s/maybe s/Uuid)

   (s/optional-key :default_resource_type) schema_default_resource_type})

(sa/def :usr/collections-put-response (sa/keys :req-un [::sp/id ::sp/created_at ::sp-nil/deleted_at] :opt-un [::sp/get_metadata_and_previews ::sp/layout ::sp/sorting
                                                                                                              ::sp-nil/responsible_user_id ::sp/creator_id ::sp-nil/default_context_id
                                                                                                              ::sp/updated_at ::sp/meta_data_updated_at
                                                                                                              ::sp/edit_session_updated_at ::sp-nil/clipboard_user_id
                                                                                                              ::sp-nil/responsible_delegation_id ::sp/default_resource_type]))

(sa/def :usr/collections
  (sa/keys :opt-un [::sp/get_metadata_and_previews
                    ::sp/id
                    ::sp/created_at
                    ::sp-nil/deleted_at
                    ::sp/layout
                    ::sp/sorting
                    ::sp-nil/responsible_user_id
                    ::sp/creator_id
                    ::sp-nil/default_context_id
                    ::sp/updated_at
                    ::sp/meta_data_updated_at
                    ::sp/edit_session_updated_at
                    ::sp-nil/clipboard_user_id
                    ::sp-nil/responsible_delegation_id
                    ::sp/default_resource_type
                    ::sp-nil/position
                    ::sp-nil/order]))

(sa/def :usr-collection-list/collections (st/spec {:spec (sa/coll-of :usr/collections)
                                                   :description "A list of persons"}))

(sa/def ::response-collections-body (sa/keys :req-un [:usr-collection-list/collections]))

(def ring-admin-routes
  ["/"
   {:openapi {:tags ["admin/collections"] :security ADMIN_AUTH_METHODS}}
   ["collections/"
    {:get
     {:summary (sd/sum_usr "Query/List collections.")
      :middleware [wrap-authorize-admin!]
      :handler handle_get-index
      :coercion spec/coercion
      :parameters {:query :collection-query/query-admin-def}
      :responses {200 {:description "Returns the list of collections."
                       :body ::response-collections-body}}}}]

   ["collections/:collection_id"
    {:put {:summary (sd/sum_usr "Update collection for id.")
           :handler handle_update-collection
           :description (mslurp (io/resource "md/collections-put.md"))
           :middleware [wrap-authorize-admin!
                        jqh/ring-wrap-add-media-resource
                        jqh/ring-wrap-authorization-edit-permissions
                        jqh/ring-wrap-authorization-edit-metadata]
           :swagger {:produces "application/json"
                     :consumes "application/json"}
           :coercion reitit.coercion.spec/coercion
           :parameters {:path {:collection_id uuid?}
                        :body :adm/collections-update}
           :responses {200 {:description "Returns the updated collection."
                            :body (st/spec {:spec (sa/coll-of :usr/collections-put-response)
                                            :description "A list of persons"})}
                       404 {:description "Collection not found."
                            :body any?}
                       422 {:description "Could not update collection."
                            :body any?}}}}]])

(def ring-routes
  ["/"
   {:openapi {:tags ["api/collections"]}}
   ["collections/"
    {:get
     {:summary (sd/?no-auth? (sd/sum_usr "Query/List collections."))
      :handler handle_get-index
      :coercion spec/coercion
      :parameters {:query :collection-query/query-def}
      :responses {200 {:description "Returns the list of collections."
                       :body ::response-collections-body}}}

     :post
     {:summary (sd/?no-auth? (sd/sum_usr "Create collection"))

      ;:description "CAUTION: Either :responsible_user_id OR :responsible_user_id has to be set - not both (db-constraint)"
      :description (mslurp (io/resource "md/collections-post.md"))

      :handler handle_create-collection
      :swagger {:produces "application/json"
                :consumes "application/json"}
      :parameters {:body schema_collection-import}
      :middleware [authorization/wrap-authorized-user]
      :coercion reitit.coercion.schema/coercion
      :responses {200 {:description "Returns the created collection."
                       :body schema-collection-response}
                  406 {:description "Could not create collection."
                       :body s/Any}}}}]

   ["collections/:collection_id"
    {:get {:summary (sd/?no-auth? (sd/sum_usr_pub "Get collection for id."))
           :handler handle_get-collection
           :middleware [jqh/ring-wrap-add-media-resource
                        jqh/ring-wrap-authorization-view]

           :swagger {:produces "application/json"}
           :coercion reitit.coercion.schema/coercion
           :parameters {:path {:collection_id s/Uuid}}
           :responses {200 {:description "Returns the collection."
                            :body schema-collection-response}
                       404 {:description "Collection not found."
                            :body s/Any}
                       422 {:description "Could not get collection."
                            :body s/Any}}}

     :put {:summary (sd/?token? (sd/sum_usr "Update collection for id."))
           :handler handle_update-collection
           :middleware [jqh/ring-wrap-add-media-resource
                        jqh/ring-wrap-authorization-edit-metadata]
           :swagger {:produces "application/json"
                     :consumes "application/json"}
           :coercion reitit.coercion.spec/coercion
           :parameters {:path {:collection_id uuid?}
                        :body :usr/collections-update}
           :responses {200 {:description "Returns the updated collection."
                            :body :usr-collection-list/collections}
                       404 {:description "Collection not found."
                            :body any?}
                       422 {:description "Could not update collection."
                            :body any?}}}

; TODO Frage: wer darf eine col löschen: nur der benutzer und der responsible
     ; TODO check owner or responsible
     :delete {:summary (sd/?token? (sd/sum_usr "Delete collection for id."))
              :handler handle_delete-collection
              :middleware [jqh/ring-wrap-add-media-resource
                           jqh/ring-wrap-authorization-edit-permissions]
              :swagger {:produces "application/json"
                        :consumes "application/json"}
              :coercion reitit.coercion.schema/coercion
              :parameters {:path {:collection_id s/Uuid}}
              :responses {200 {:description "Returns the deleted collection."
                               :body schema-collection-response}
                          404 {:description "Collection not found."
                               :body s/Any}
                          422 {:description "Could not delete collection."
                               :body s/Any}}}}]])

;### Debug ####################################################################
;(debug/debug-ns *ns*)
