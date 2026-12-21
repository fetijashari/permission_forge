# frozen_string_literal: true

require 'test_helper'

# A class whose table has its inheritance column and Rails timestamps, with
# no subclass defined anywhere in the tests: what the lock knows of a base
# class of a single table from the model alone. Then a family with Rails
# timestamps: a base and one subclass. The tables are made here, once per
# test process and outside any test transaction, like the other
# single-table family (sti_models.rb).
ActiveRecord::Schema.define do
  create_table :pf_sti_folders, force: true do |t|
    t.string :type
    t.string :title
    t.timestamps
  end

  create_table :pf_sti_notes, force: true do |t|
    t.string :type
    t.string :title
    t.timestamps
  end
end

class PfStiFolder < ApplicationRecord
  self.table_name = 'pf_sti_folders'

  include PermissionForge::Concerns::MaskedAttributes
end

class PfStiNote < ApplicationRecord
  self.table_name = 'pf_sti_notes'

  include PermissionForge::Concerns::MaskedAttributes
end

class PfStiStickyNote < PfStiNote
end
