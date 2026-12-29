# frozen_string_literal: true

require 'test_helper'
require_relative 'definitions_fixture'
require_relative '../tenancy/tenancy_test_helper'

module PermissionForge
  module Definitions
    # The suite runs without a table prefix; an install has one. The same
    # rows under prefixed tables export to the same file and plan as
    # unchanged. Tenancy is off here: acts_as_tenant builds its scope with
    # the table name the model had when it loaded, and an install never
    # changes its prefix after that (the tenancy tests cover the scope).
    class TablePrefixTest < ActiveSupport::TestCase
      include DefinitionsFixture
      include PermissionForge::Tenancy::TenancyTestHelper

      PREFIX = 'pf_defs_'
      # The tables an import reads or writes besides the seven: who holds a
      # set, who is in a group, and the audit events.
      HOLDERS_AND_AUDIT = [PermissionSetUser, PermissionSetGroupUser, AuditEvent].freeze

      test 'with a table prefix, export and plan read the prefixed tables' do
        connection = ActiveRecord::Base.connection
        skip 'needs DDL that rolls back with the test (MySQL commits it)' unless connection.supports_ddl_transactions?

        build_definitions
        PermissionForge.configuration.tenant_model = nil
        no_tenant!
        unprefixed = Definitions.export.to_json
        tables = Format::KINDS.map { |kind| kind.model.call.table_name }
        tables.each { |table| copy_table(connection, table, "#{PREFIX}#{table}") }

        with_prefix(PREFIX) do
          assert_equal(tables.map { |table| "#{PREFIX}#{table}" }, Format::KINDS.map { |kind| kind.model.call.table_name })
          statements = []
          subscriber = ->(*, payload) { statements << payload[:sql] unless payload[:name] == 'SCHEMA' }
          ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') do
            assert_equal unprefixed, Definitions.export.to_json
            assert_not Definitions.plan(Definitions.parse(unprefixed)).changes?
          end
          assert(statements.all? { |sql| sql.include?(PREFIX) }, statements.join("\n"))
        end
      end

      test 'with a table prefix, an import writes the prefixed tables' do
        connection = ActiveRecord::Base.connection
        skip 'needs DDL that rolls back with the test (MySQL commits it)' unless connection.supports_ddl_transactions?

        build_definitions
        PermissionForge.configuration.tenant_model = nil
        no_tenant!
        document = changed_document(Definitions.export) do |definitions|
          set_in(definitions, UUIDS[:sales])['description'] = 'Changed'
          resource_in(definitions, UUIDS[:customer])['actions'].clear
        end
        tables = (Format::KINDS.map { |kind| kind.model.call } + HOLDERS_AND_AUDIT).map(&:table_name)
        tables.each { |table| copy_table(connection, table, "#{PREFIX}#{table}") }

        with_prefix(PREFIX) do
          statements = []
          subscriber = ->(*, payload) { statements << payload[:sql] if payload[:sql].match?(/\A\s*(INSERT|UPDATE|DELETE)\b/i) }
          ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') { Definitions.import(document) }

          assert_not Definitions.plan(document).changes?
          assert_equal 2, statements.size - statements.grep(/audit_events/).size, statements.join("\n")
          assert(statements.all? { |sql| sql.include?(PREFIX) }, statements.join("\n"))
        end
      end

      private

      # The table's columns, types and rows under another name (inside the
      # test's transaction: rolled back with it).
      def copy_table(connection, from, to)
        columns = connection.columns(from).reject { |column| column.name == 'id' }
        connection.create_table(to) { |t| columns.each { |column| t.column(column.name, column.sql_type, null: column.null) } }
        copy_rows(connection, from, to, ['id', *columns.map(&:name)])
        # the copied ids are taken: a new row's id comes after them
        connection.reset_pk_sequence!(to) if connection.respond_to?(:reset_pk_sequence!)
      end

      def copy_rows(connection, from, to, names)
        list = names.map { |name| connection.quote_column_name(name) }.join(', ')
        connection.execute("INSERT INTO #{connection.quote_table_name(to)} (#{list}) SELECT #{list} FROM #{connection.quote_table_name(from)}")
      end

      def with_prefix(prefix)
        config = PermissionForge.configuration
        original = config.table_name_prefix
        config.table_name_prefix = prefix
        forget_tables
        yield
      ensure
        config.table_name_prefix = original
        forget_tables
      end

      # What Rails remembers of a model's table: its columns, and the table
      # its `where` conditions name (memoized with the model; an install
      # sets its prefix before the models load, so only a test changes it).
      def forget_tables
        ActiveRecord::Base.connection.schema_cache.clear!
        (Format::KINDS.map { |kind| kind.model.call } + HOLDERS_AND_AUDIT).each do |model|
          model.reset_column_information
          model.instance_variable_set(:@predicate_builder, nil)
        end
      end
    end
  end
end
