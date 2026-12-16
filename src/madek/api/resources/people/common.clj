(ns madek.api.resources.people.common
  (:require
   [clj-uuid :as uuid :refer [as-uuid]]
   [honey.sql :refer [format] :rename {format sql-format}]
   [honey.sql.helpers :as sql]
   [madek.api.utils.json :as json]
   [next.jdbc :as jdbc]))

;;; schema ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;;; sql ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(def people-select-keys
  [:people.created_at
   :people.description
   :people.external_uris
   :people.id
   :people.first_name
   :people.institution
   :people.institutional_id
   :people.last_name
   :people.admin_comment
   :people.pseudonym
   :people.subtype
   :people.updated_at
   :people.identification_info
   :people.institutional_directory_infos
   :people.institutional_directory_inactive_since])

(def internal-people-keys
  #{:people.admin_comment :people.identification_info
    :people.institutional_id :people.institutional_directory_infos
    :people.institutional_directory_inactive_since})

(def public-people-select-keys
  (vec (remove internal-people-keys people-select-keys)))

(def view-people-select-keys
  (conj public-people-select-keys :people.institutional_id))

(defn where-uid
  "Adds a where condition to the people people query against a unique id. The
  uid can be either the id, or the json encoded pair [insitution, institutional_id]."
  ([sql-map uid]
   (-> sql-map
       (sql/where
        (if (uuid/uuidable? uid)
          [:= :id (as-uuid uid)]
          (let [[institution institutional_id] (json/decode uid)]
            [:and
             [:= :people.institution institution]
             [:= :people.institutional_id institutional_id]]))))))

(def base-query
  (-> (apply sql/select people-select-keys)
      (sql/from :people)
      (sql/order-by [:institutional_id :asc] [:id :asc])))

(defn person-query [uid]
  (-> base-query
      (where-uid uid)))

(defn public-person-query
  "Lookup by uuid only; [institution, institutional_id] would reveal the
  internal institutional_id to anonymous callers. Non-uuids match nothing."
  [uid]
  (-> (apply sql/select public-people-select-keys)
      (sql/from :people)
      (sql/where (if (uuid/uuidable? uid)
                   [:= :people.id (as-uuid uid)]
                   [:= 1 0]))))

(defn view-person-query
  "Lookup by uuid only; same as public-person-query but includes
  :people.institutional_id; only for admin callers."
  [uid]
  (-> (apply sql/select view-people-select-keys)
      (sql/from :people)
      (sql/where (if (uuid/uuidable? uid)
                   [:= :people.id (as-uuid uid)]
                   [:= 1 0]))))

(defn find-person-by-uid [uid tx]
  (-> (person-query uid)
      sql-format
      (->> (jdbc/execute-one! tx))))
