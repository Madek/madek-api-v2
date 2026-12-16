(ns madek.api.resources.keywords.keyword
  (:require
   [honey.sql.helpers :as sql]
   [madek.api.constants :as mc]
   [madek.api.resources.shared.db_helper :as dbh]
   [madek.api.resources.vocabularies.permissions :as permissions]))

(defn db-keywords-get-one [id tx]
  (dbh/query-eq-find-one :keywords :id id tx))

(defn- vocabulary-view-clause
  "Public vocabularies, plus those the signed-in user may view."
  [user-id tx]
  (let [vocabulary-ids (permissions/accessible-vocabulary-ids user-id "view" tx)]
    (if (empty? vocabulary-ids)
      [:= :vocabularies.enabled_for_public_view true]
      [:or
       [:= :vocabularies.enabled_for_public_view true]
       [:in :vocabularies.id vocabulary-ids]])))

(defn- where-eq-if-present [query query-params param db-param]
  (let [pval (-> query-params param mc/presence)]
    (if (nil? pval)
      query
      (sql/where query [:= db-param pval]))))

(defn db-keywords-query
  "Unfiltered keyword query for admin routes."
  [query tx]
  (-> (sql/select :*)
      (sql/from :keywords)
      (sql/order-by [:term :asc] [:id :asc])
      (dbh/build-query-param query :id)
      (dbh/build-query-param query :rdf_class)
      (dbh/build-query-param-like query :meta_key_id)
      (dbh/build-query-param-like query :term)
      (dbh/build-query-param-like query :description)))

(defn db-user-keywords-query
  "User/public keyword query, restricted to keywords whose vocabulary the
  caller may view."
  [query request]
  (let [tx (:tx request)
        user-id (-> request :authenticated-entity :id)]
    (-> (sql/select :keywords.*)
        (sql/from :keywords)
        (sql/join :meta_keys [:= :keywords.meta_key_id :meta_keys.id])
        (sql/join :vocabularies [:= :meta_keys.vocabulary_id :vocabularies.id])
        (sql/order-by [:keywords.term :asc] [:keywords.id :asc])
        (sql/where (vocabulary-view-clause user-id tx))
        (where-eq-if-present query :id :keywords.id)
        (where-eq-if-present query :rdf_class :keywords.rdf_class)
        (dbh/build-query-param-like query :meta_key_id :keywords.meta_key_id)
        (dbh/build-query-param-like query :term :keywords.term)
        (dbh/build-query-param-like query :description :keywords.description))))

;### Debug ####################################################################
;(debug/debug-ns *ns*)
