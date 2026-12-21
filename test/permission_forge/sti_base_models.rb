# frozen_string_literal: true

require 'test_helper'

# A class whose table has its inheritance column and Rails timestamps, with
# no subclass defined anywhere in the tests: what the lock knows of a base
# class of a single table from the model alone. The table is made here,
# once per test process and outside any test transaction, like the other
# single-table family (sti_models.rb).
ActiveRecord::Schema.define do
  create_table :pf_sti_folders, force: true do |t|
    t.string :type
    t.string :title
    t.timestamps
  end
end

class PfStiFolder < ApplicationRecord
  self.table_name = 'pf_sti_folders'

  include PermissionForge::Concerns::MaskedAttributes
end
