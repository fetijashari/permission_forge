require 'test_helper'

# Join paths a rule count must read whole before it answers
# (Services::RuleMatchCount#path_open?): a `has_many :through` whose join
# model the viewer may not read, an association with a scope of its own, and
# a joined model with a default scope. Their tables are made here, once per
# test process and outside any test transaction (MySQL commits on DDL), so
# the dummy app's schema stays as it is.
#
# - PfCountDoc has_many :links (PfCountLink), :tags through :links, and
#   :pinned_links, the links whose `pinned` is true;
# - PfCountOpenNote: the notes table with a default scope on `status`, the
#   model of PfCountDoc's :open_notes; also counted on its own, with no
#   `scope:`, to show its default scope is kept. PfCountSqlNote: the same
#   condition written in SQL, the model of :sql_notes.
ActiveRecord::Schema.define do
  create_table :pf_count_docs, force: true do |t|
    t.string :title
  end
  create_table :pf_count_tags, force: true do |t|
    t.string :label
  end
  create_table :pf_count_links, force: true do |t|
    t.bigint  :pf_count_doc_id
    t.bigint  :pf_count_tag_id
    t.boolean :pinned, default: false
  end
  create_table :pf_count_notes, force: true do |t|
    t.bigint :pf_count_doc_id
    t.string :status
  end
end

class PfCountTag < ApplicationRecord; end

class PfCountLink < ApplicationRecord
  belongs_to :pf_count_doc, optional: true
  belongs_to :pf_count_tag, optional: true
end

class PfCountOpenNote < ApplicationRecord
  self.table_name = 'pf_count_notes'

  default_scope { where(status: 'open') }
end

class PfCountSqlNote < ApplicationRecord
  self.table_name = 'pf_count_notes'

  default_scope { where("status = 'open'") }
end

class PfCountDoc < ApplicationRecord
  has_many :pf_count_links
  has_many :pf_count_tags, through: :pf_count_links
  has_many :pinned_links, -> { where(pinned: true) }, class_name: 'PfCountLink'
  has_many :open_notes, class_name: 'PfCountOpenNote', foreign_key: :pf_count_doc_id, inverse_of: false
  has_many :sql_notes, class_name: 'PfCountSqlNote', foreign_key: :pf_count_doc_id, inverse_of: false
end
