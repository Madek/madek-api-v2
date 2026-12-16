(ns madek.api.resources.meta-keys.meta-key
  (:require
   [honey.sql :refer [format] :rename {format sql-format}]
   [honey.sql.helpers :as sql]
   [next.jdbc :as jdbc]))

;; TODO: not in use
;(defn add-fields-for-default-locale
;  [result tx]
;  (add-field-for-default-locale
;   "label" (add-field-for-default-locale
;            "description" (add-field-for-default-locale
;                           "hint" result tx) tx)tx))

(defn- io-mappings-order-by
  [query]
  (sql/order-by query
                [:io_interface_id :asc]
                [:position :asc]
                [:id :asc]))

(defn- get-io-mappings
  [id tx]
  (let [query (-> (sql/select :key_map :io_interface_id)
                  (sql/from :io_mappings)
                  (sql/where [:= :io_mappings.meta_key_id id])
                  io-mappings-order-by
                  (sql-format))]
    (jdbc/execute! tx query)))

(defn get-io-mappings-for-ids
  [ids tx]
  (when (seq ids)
    (let [query (-> (sql/select :meta_key_id :key_map :io_interface_id)
                    (sql/from :io_mappings)
                    (sql/where [:in :io_mappings.meta_key_id ids])
                    (sql/order-by [:meta_key_id :asc]
                                  [:io_interface_id :asc]
                                  [:position :asc]
                                  [:id :asc])
                    (sql-format))]
      (jdbc/execute! tx query))))

(defn- prepare-io-mappings-from
  [io-mappings]
  (let [groupped (group-by :io_interface_id io-mappings)]
    (let [io-interfaces (keys groupped)]
      (map (fn [io-interface-id] {:id io-interface-id
                                  :keys (reduce (fn [m key-map]
                                                  (conj m {:key (:key_map key-map)}))
                                                []
                                                (get groupped io-interface-id))}) io-interfaces))))

(defn batch-include-io-mappings
  [results tx]
  (if (empty? results)
    results
    (let [ids (map :id results)
          all-mappings (or (get-io-mappings-for-ids ids tx) [])
          by-meta-key-id (group-by :meta_key_id all-mappings)]
      (map (fn [result]
             (assoc result :io_mappings
                    (prepare-io-mappings-from
                     (get by-meta-key-id (:id result) []))))
           results))))

(defn include-io-mappings
  [result id tx]
  (let [io-mappings (prepare-io-mappings-from (get-io-mappings id tx))]
    (assoc result :io_mappings io-mappings)))

(defn build-meta-key-query [id]
  (-> (sql/select :*)
      (sql/from :meta_keys)
      (sql/order-by [:vocabulary_id :asc] [:id :asc])
      (sql/where [:= :meta_keys.id id])
      (sql-format)))

;(defn get-meta-key [request]
;  (let [id (-> request :parameters :path :id)
;        query (build-meta-key-query id)]
;    (if-let [meta-key (first (jdbc/query (:tx request) query))]
;      (let [result (include-io-mappings
;                    (sd/remove-internal-keys
;                     (add-fields-for-default-locale meta-key)) id)]
;        (sd/response_ok result))
;      (sd/response_failed "Meta-Key could not be found!" 404))))

;### Debug ####################################################################
;(debug/debug-ns *ns*)
