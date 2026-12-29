require 'test_helper'
require_relative 'sti_models'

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
#   condition written in SQL, the model of :sql_notes. PfCountGuardedNote:
#   a default scope that raises while a test asks it to (:guarded_notes);
# - PfCountDoc's :featured_tags, a :through whose source has a scope of its
#   own (the tags whose `featured` is true); :labels, a
#   has_and_belongs_to_many; :bug_tickets, a single-table subclass;
# - PfCountItem inherits :pf_count_owner from PfCountRecord, an abstract
#   parent, and declares :coded_owner (a custom key); PfCountArchivedItem
#   inherits both from PfCountItem but has a table of its own, so its keys
#   are its own columns, not its parent's. PfCountOwner's :subject_items
#   is a has_many ... as: (a type column on the joined side);
# - default scopes of joined models in other shapes: a join
#   (PfCountJoinedLink, :joined_links), `or` (PfCountOrNote), `not`
#   (PfCountNotNote) and a list of values (PfCountListNote);
# - PfCountDoc's :tickets, the PfStiTicket family (loaded subclasses on the
#   joined side), and PfCountVersion's :pages, joined on two columns;
# - default scopes of joined models with a clause an association join
#   leaves out: a limit (PfCountLimitNote, :limit_notes), an offset, a group,
#   a having (also alone), a FROM or a WITH of their own; and two it may keep, `distinct` and
#   `select` (PfCountDistinctNote, PfCountSelectNote); and selects written
#   in SQL that fold rows (PF_COUNT_SQL_SELECT_NOTES: `DISTINCT ...`, an
#   aggregate, on PostgreSQL `DISTINCT ON`), joined and counted on their own;
# - counted on their own: PfCountLockedNote, whose default scope locks;
#   PfCountLegacyNote, which ignores its `status` column; on PostgreSQL,
#   PfCountPublicNote, whose table is named with its schema (`public`);
#   PfCountOnlyNote, which reads only some columns (`only_columns`, Rails
#   8.1 and later);
#   PfCountLeanNote, whose default scope selects some columns;
# - PfCountRack's :shadow_slots and :shadow_type_slots, a key and a type
#   column named as an alias of another real column; :distinct_slots, a
#   default scope with `distinct_on` (later Rails versions); and, where
#   associations can limit per record, :top_slot (a has_one that does, to a
#   model whose default scope orders), :top_slot_pins and :slot_top_pins
#   (a :through with such a link as its through or its source), and
#   PfCountWideRack, which limits every association it declares.
ActiveRecord::Schema.define do
  create_table :pf_count_docs, force: true do |t|
    t.string :title
  end
  create_table :pf_count_tags, force: true do |t|
    t.string  :label
    t.boolean :featured, default: false
  end
  create_table :pf_count_docs_tags, id: false, force: true do |t|
    t.bigint :pf_count_doc_id
    t.bigint :pf_count_tag_id
  end
  create_table :pf_count_owners, force: true do |t|
    t.string :name
    t.string :code
  end
  %i[pf_count_items pf_count_archived_items].each do |table|
    create_table table, force: true do |t|
      t.string :title
      t.bigint :pf_count_owner_id
      t.string :owner_code
      t.string :subject_type
      t.bigint :subject_id
    end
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
  create_table :pf_count_versions, force: true do |t|
    t.bigint  :pf_count_doc_id
    t.integer :number
    t.string  :title
  end
  create_table :pf_count_pages, force: true do |t|
    t.bigint  :doc_ref
    t.integer :version_number
    t.string  :heading
  end
  create_table :pf_count_racks, force: true do |t|
    t.string :name
  end
  create_table :pf_count_slots, force: true do |t|
    t.bigint  :pf_count_rack_id
    t.integer :rank
    t.string  :label
    t.string  :holder_type
    t.bigint  :holder_id
  end
  create_table :pf_count_pins, force: true do |t|
    t.bigint :pf_count_slot_id
    t.string :serial
  end
end

class PfCountTag < ApplicationRecord; end

class PfCountLink < ApplicationRecord
  belongs_to :pf_count_doc, optional: true
  belongs_to :pf_count_tag, optional: true
  belongs_to :featured_tag, -> { where(featured: true) }, class_name: 'PfCountTag', foreign_key: :pf_count_tag_id, optional: true
end

class PfCountOpenNote < ApplicationRecord
  self.table_name = 'pf_count_notes'

  default_scope { where(status: 'open') }
end

class PfCountSqlNote < ApplicationRecord
  self.table_name = 'pf_count_notes'

  default_scope { where("status = 'open'") }
end

class PfCountGuardedNote < ApplicationRecord
  self.table_name = 'pf_count_notes'

  default_scope do
    raise ArgumentError, 'no account is current' if Thread.current[:pf_count_guarded_notes]

    where(nil)
  end
end

class PfCountJoinedLink < ApplicationRecord
  self.table_name = 'pf_count_links'

  belongs_to :pf_count_tag, optional: true
  default_scope { joins(:pf_count_tag) }
end

class PfCountOrNote < ApplicationRecord
  self.table_name = 'pf_count_notes'

  default_scope { where(status: 'open').or(where(status: 'new')) }
end

class PfCountNotNote < ApplicationRecord
  self.table_name = 'pf_count_notes'

  default_scope { where.not(status: 'closed') }
end

class PfCountListNote < ApplicationRecord
  self.table_name = 'pf_count_notes'

  default_scope { where(status: %w[open new]) }
end

class PfCountLockedNote < ApplicationRecord
  self.table_name = 'pf_count_notes'

  default_scope { lock }
end

class PfCountLegacyNote < ApplicationRecord
  self.table_name = 'pf_count_notes'
  self.ignored_columns += %w[status]
end

# Rails 8.1 and later: a model that reads only the columns it lists.
class PfCountOnlyNote < ApplicationRecord
  self.table_name = 'pf_count_notes'
  self.only_columns = %w[id pf_count_doc_id] if respond_to?(:only_columns=)
end

class PfCountLeanNote < ApplicationRecord
  self.table_name = 'pf_count_notes'

  default_scope { select(:id, :status) }
end

# Default scopes an association join does not carry whole, and two it does.
PF_COUNT_SHAPED_NOTES = {
  'limit' => -> { limit(1) },
  'offset' => -> { offset(1) },
  'group' => -> { group(:id) },
  'having' => -> { group(:id).having('COUNT(*) > 5') },
  'having_alone' => -> { having('1 = 1') },
  'from' => -> { from("(SELECT * FROM pf_count_notes WHERE status = 'closed') pf_count_notes") },
  'distinct' => -> { distinct },
  'select' => -> { select(:id, :pf_count_doc_id) }
}.merge(
  ActiveRecord::Relation.method_defined?(:with) ? { 'with' => -> { with(pf_open_notes: PfCountListNote.unscoped.where(status: 'open')) } } : {}
).freeze
PF_COUNT_SHAPED_NOTES.each do |shape, body|
  Object.const_set("PfCount#{shape.camelize}Note", Class.new(ApplicationRecord) do
    self.table_name = 'pf_count_notes'
    default_scope(&body)
  end)
end

# Selects written in SQL that fold the rows the conditions let through.
PF_COUNT_SQL_SELECT_NOTES = {
  'sql_distinct' => -> { select('DISTINCT pf_count_notes.pf_count_doc_id') },
  'aggregate' => lambda {
    select('MAX(pf_count_notes.id) AS id, MAX(pf_count_notes.pf_count_doc_id) AS pf_count_doc_id, MAX(pf_count_notes.status) AS status')
  }
}.merge(
  if ActiveRecord::Base.connection_pool.with_connection(&:adapter_name) == 'PostgreSQL'
    { 'distinct_on' => -> { select('DISTINCT ON (pf_count_notes.pf_count_doc_id) pf_count_notes.*').order(:pf_count_doc_id, :id) } }
  else
    {}
  end
).freeze
PF_COUNT_SQL_SELECT_NOTES.each do |shape, body|
  Object.const_set("PfCount#{shape.camelize}Note", Class.new(ApplicationRecord) do
    self.table_name = 'pf_count_notes'
    default_scope(&body)
  end)
end

# PostgreSQL only: elsewhere `public` names no schema.
if ActiveRecord::Base.connection_pool.with_connection(&:adapter_name) == 'PostgreSQL'
  class PfCountPublicNote < ApplicationRecord
    self.table_name = 'public.pf_count_notes'
  end
end

class PfCountPage < ApplicationRecord; end

# A link on two columns: Rails 7.2 takes the key lists as foreign_key and
# primary_key, Rails 7.1 only as query_constraints on both sides.
class PfCountVersion < ApplicationRecord
  if ActiveRecord.gem_version >= Gem::Version.new('7.2')
    has_many :pages, class_name: 'PfCountPage', foreign_key: %i[doc_ref version_number], primary_key: %i[pf_count_doc_id number],
                     inverse_of: false
  else
    query_constraints :pf_count_doc_id, :number
    has_many :pages, class_name: 'PfCountPage', query_constraints: %i[doc_ref version_number], inverse_of: false
  end
end

class PfCountDoc < ApplicationRecord
  has_many :pf_count_links
  has_many :pf_count_tags, through: :pf_count_links
  has_many :pinned_links, -> { where(pinned: true) }, class_name: 'PfCountLink'
  has_many :open_notes, class_name: 'PfCountOpenNote', foreign_key: :pf_count_doc_id, inverse_of: false
  has_many :sql_notes, class_name: 'PfCountSqlNote', foreign_key: :pf_count_doc_id, inverse_of: false
  has_many :guarded_notes, class_name: 'PfCountGuardedNote', foreign_key: :pf_count_doc_id, inverse_of: false
  has_many :featured_tags, through: :pf_count_links, source: :featured_tag
  has_and_belongs_to_many :labels, class_name: 'PfCountTag', join_table: 'pf_count_docs_tags',
                                   foreign_key: :pf_count_doc_id, association_foreign_key: :pf_count_tag_id
  has_many :bug_tickets, class_name: 'PfStiBugTicket', foreign_key: :owner_id, inverse_of: false
  has_many :tickets, class_name: 'PfStiTicket', foreign_key: :owner_id, inverse_of: false
  has_many :joined_links, class_name: 'PfCountJoinedLink', foreign_key: :pf_count_doc_id, inverse_of: false
  has_many :or_notes, class_name: 'PfCountOrNote', foreign_key: :pf_count_doc_id, inverse_of: false
  has_many :not_notes, class_name: 'PfCountNotNote', foreign_key: :pf_count_doc_id, inverse_of: false
  has_many :list_notes, class_name: 'PfCountListNote', foreign_key: :pf_count_doc_id, inverse_of: false
  (PF_COUNT_SHAPED_NOTES.keys + PF_COUNT_SQL_SELECT_NOTES.keys).each do |shape|
    has_many :"#{shape}_notes", class_name: "PfCount#{shape.camelize}Note", foreign_key: :pf_count_doc_id, inverse_of: false
  end
end

class PfCountRecord < ApplicationRecord
  self.abstract_class = true

  belongs_to :pf_count_owner, optional: true
end

class PfCountOwner < ApplicationRecord
  has_many :subject_items, class_name: 'PfCountItem', as: :subject, inverse_of: false
end

class PfCountItem < PfCountRecord
  belongs_to :coded_owner, class_name: 'PfCountOwner', primary_key: :code, foreign_key: :owner_code, optional: true
end

class PfCountArchivedItem < PfCountItem
  self.table_name = 'pf_count_archived_items'
end

# Associations that limit per record (later Rails versions) join the one row
# the joined model's default scope orders first, so its order column is
# compared too.
PF_COUNT_PER_RECORD = ActiveRecord::Base.respond_to?(:limits_per_record_by_default)

class PfCountPin < ApplicationRecord
  belongs_to :pf_count_slot, optional: true
end

class PfCountRankedPin < ApplicationRecord
  self.table_name = 'pf_count_pins'

  default_scope { order(:serial) }
end

class PfCountSlot < ApplicationRecord
  has_many :pf_count_pins
  if PF_COUNT_PER_RECORD
    has_one :top_pin, class_name: 'PfCountRankedPin', foreign_key: :pf_count_slot_id, inverse_of: false,
                      limits_per_record: true
  end
end

class PfCountRankedSlot < ApplicationRecord
  self.table_name = 'pf_count_slots'

  default_scope { order(:rank) }
  has_many :pins, class_name: 'PfCountPin', foreign_key: :pf_count_slot_id, inverse_of: false
end

# A key named like another real column of the table, as an alias of it.
class PfCountShadowSlot < ApplicationRecord
  self.table_name = 'pf_count_slots'

  alias_attribute :holder_id, :pf_count_rack_id
end

# A type column named like another real column of the table, as an alias of it.
class PfCountShadowTypeSlot < ApplicationRecord
  self.table_name = 'pf_count_slots'

  alias_attribute :holder_type, :label
end

if ActiveRecord::Relation.method_defined?(:distinct_on)
  class PfCountDistinctSlot < ApplicationRecord
    self.table_name = 'pf_count_slots'

    default_scope { distinct_on(:pf_count_rack_id) }
  end
end

class PfCountRack < ApplicationRecord
  has_many :slots, class_name: 'PfCountSlot', foreign_key: :pf_count_rack_id, inverse_of: false
  has_many :shadow_slots, class_name: 'PfCountShadowSlot', foreign_key: :holder_id, inverse_of: false
  has_many :shadow_type_slots, class_name: 'PfCountShadowTypeSlot', as: :holder, inverse_of: false
  has_many :distinct_slots, class_name: 'PfCountDistinctSlot', foreign_key: :pf_count_rack_id, inverse_of: false if defined?(PfCountDistinctSlot)
  if PF_COUNT_PER_RECORD
    has_one :top_slot, class_name: 'PfCountRankedSlot', foreign_key: :pf_count_rack_id, inverse_of: false,
                       limits_per_record: true
    has_many :top_slot_pins, through: :top_slot, source: :pins
    has_many :slot_top_pins, through: :slots, source: :top_pin
  end
end

# A model that limits every association it declares per record.
class PfCountWideRack < ApplicationRecord
  self.table_name = 'pf_count_racks'

  if PF_COUNT_PER_RECORD
    self.limits_per_record_by_default = true
    has_one :ranked_slot, class_name: 'PfCountRankedSlot', foreign_key: :pf_count_rack_id, inverse_of: false
  end
end
