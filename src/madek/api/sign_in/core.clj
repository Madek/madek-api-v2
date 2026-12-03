(ns madek.api.sign-in.core
  (:require
   [clojure.string :as str]
   [clojure.tools.logging :as log]
   [honey.sql :refer [format] :rename {format sql-format}]
   [honey.sql.helpers :as sql]
   [logbug.debug :as debug]
   [madek.api.anti-csrf.back :refer [anti-csrf-token]]
   [madek.api.authentication.session :refer [token-hash]]
   [madek.api.json-protocol]
   [madek.api.resources]
   [next.jdbc :as jdbc]
   [reitit.coercion.schema]
   [reitit.coercion.spec]
   [ring.middleware.json]
   [ring.util.response :as response]
   [schema.core :as s]))

(defn convert-to-map [dict]
  (into {} (map (fn [[k v]] [(clojure.core/keyword k) v]) dict)))

;; Sign-in with a password happens only in the auth service (where a second
;; factor applies); the API has no password sign-in.
(defn get-csrf-token [request]
  (let [query (convert-to-map (:query-params request))]
    {:status 200
     :body (-> {:authFlow {:returnTo (or (:return-to query) "/api-v2/api-docs/")}
                :flashMessages []
                :csrfToken {:name "csrf-token" :value (anti-csrf-token request)}}
               (cond-> (:message query)
                 (assoc :flashMessages [{:level "error" :messageID (:message query)}])))}))

(defn parse-cookies [cookie-header]
  (->> (str/split cookie-header #";\s*")
       (map #(str/split % #"=" 2))
       (into {})))

(defn logout-handler [request]
  (let [user-id (-> request :authenticated-entity :id)
        cookies-map (parse-cookies (get-in request [:headers "cookie"] ""))
        session-id (get cookies-map "madek-session")]

    (if (nil? session-id)
      (response/status (response/response {:status "failure" :message "No active session found"}) 404)
      (let [hashed-token (token-hash session-id)
            delete-query (-> (sql/delete-from :user_sessions)
                             (sql/where [:= :token_hash hashed-token])
                             sql-format)
            delete-result (jdbc/execute! (:tx request) delete-query)]

        (try
          (if (> (:next.jdbc/update-count (first delete-result)) 0)
            (do
              (log/info "Successfully removed session for user_id:" user-id)
              (-> (response/response {:status "success" :message "User logged out successfully"})
                  (response/set-cookie "madek-session" "" {:max-age 0 :path "/"})))
            (do
              (log/warn "No session found for user_id:" user-id)
              (response/status (response/response {:status "failure" :message "No active session found"}) 404)))
          (catch Exception e
            (log/error "Error in logout-handler:" e)
            (response/status (response/response {:status "failure" :message (.getMessage e)}) 400)))))))

(def csrf-error-examples [{:summary "Has not been send"
                           :value {:msg "The x-csrf-token has not been send!"}}
                          {:summary "Session & x-csrf are not identical"
                           :value {:msg "The x-csrf-token is not equal to the anti-csrf cookie value."}}])

(def csrf-generic-responses {204 {:content
                                  {"application/json"
                                   {}}}
                             403 {:content
                                  {"application/json"
                                   {:schema {:msg s/Str}
                                    :examples csrf-error-examples}}}})

;### Debug ####################################################################
;(debug/debug-ns *ns*)
