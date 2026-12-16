require 'test_helper'
require 'erb'

module PermissionForge
  module Generators
    # The install migration and the upgrade migration
    # (add_custom_permissions.rb.tt) must build the same
    # permission_set_custom_permissions table, on a scratch database, for
    # every prefix and tenancy mode; the upgrade copies the key types the
    # install already uses, completes what an earlier run left out, changes
    # nothing on an install that has the table, and refuses to roll back.
    class CustomPermissionsMigrationTest < ActiveSupport::TestCase
      self.use_transactional_tests = false

      INSTALL = File.expand_path('../../../lib/generators/permission_forge/install/templates/migration.rb.tt', __dir__)
      UPGRADE = File.expand_path('../../../lib/generators/permission_forge/upgrade/templates/add_custom_permissions.rb.tt', __dir__)
      TABLE = 'permission_set_custom_permissions'.freeze

      COLUMNS = %w[id uuid permission_set_id key is_active created_by_id updated_by_id created_at updated_at].freeze
      NOT_NULL = %w[id uuid permission_set_id key is_active created_at updated_at].freeze
      INDEXES = {
        'idx_pf_pset_custom_perms_uuid' => [%w[uuid], true],
        'idx_pf_pset_custom_perms_unique' => [%w[permission_set_id key], true]
      }.freeze

      class Scratch < ActiveRecord::Base
        self.abstract_class = true
      end

      setup do
        @rendered_classes = []
        @adapter = ActiveRecord::Base.connection.adapter_name.downcase
        @conn = connect_scratch
      end

      teardown do
        Scratch.remove_connection
        drop_scratch
        @rendered_classes.each { |name| Object.send(:remove_const, name) if Object.const_defined?(name) }
      end

      [['permission_forge_', nil], ['', nil], ['', 'account_id']].each do |prefix, tenant|
        test "install migration builds the table (prefix #{prefix.inspect}, tenant #{tenant.inspect})" do
          run_install(prefix: prefix, tenant: tenant)
          assert_contract(prefix, tenant: tenant)
        end

        test "upgrade migration builds the table the install builds (prefix #{prefix.inspect}, tenant #{tenant.inspect})" do
          run_install(prefix: prefix, tenant: tenant)
          installed = table_signature(prefix)

          drop_all
          create_legacy_tables(prefix, tenant: tenant)
          run_upgrade(prefix: prefix, tenant: tenant)

          assert_contract(prefix, tenant: tenant)
          assert_equal installed, table_signature(prefix)
        end
      end

      test 'upgrade migration twice is a no-op' do
        create_legacy_tables('')
        run_upgrade(prefix: '')
        before = snapshot
        run_upgrade(prefix: '')
        assert_equal before, snapshot
      end

      test 'upgrade migration against a fresh install is a no-op' do
        run_install(prefix: '', tenant: 'account_id')
        before = snapshot
        run_upgrade(prefix: '', tenant: 'account_id')
        assert_equal before, snapshot
      end

      test 'upgrade migration copies the key types the install uses' do
        create_legacy_tables('', tenant: 'account_id', key_type: :string)
        run_upgrade(prefix: '', tenant: 'account_id')

        columns = @conn.columns(TABLE).index_by(&:name)
        %w[created_by_id updated_by_id account_id].each { |name| assert_equal :string, columns[name].type, name }
      end

      test 'upgrade migration completes a table that exists without its indexes, tenant column or foreign key' do
        create_legacy_tables('')
        @conn.create_table(TABLE) do |t|
          t.string :uuid, null: false
          t.bigint :permission_set_id, null: false
          t.string :key, limit: 100, null: false
          t.boolean :is_active, null: false, default: true
          t.bigint :created_by_id
          t.bigint :updated_by_id
          t.timestamps
        end

        run_upgrade(prefix: '', tenant: 'account_id')

        assert_contract('', tenant: 'account_id')
      end

      test 'upgrade down refuses to drop the table' do
        run_install(prefix: '')
        error = assert_raises(ActiveRecord::IrreversibleMigration) { run_upgrade(prefix: '', direction: :down) }
        assert_match(/its rows are grants/, error.message)
        assert @conn.table_exists?(TABLE)
      end

      test 'a long prefix keeps the table and every index name within the PostgreSQL limit' do
        prefix = 'a_rather_long_company_prefix_'
        run_install(prefix: prefix, tenant: 'account_id')
        assert_short_names("#{prefix}#{TABLE}")

        drop_all
        create_legacy_tables(prefix, tenant: 'account_id')
        run_upgrade(prefix: prefix, tenant: 'account_id')
        assert_short_names("#{prefix}#{TABLE}")
      end

      private

      def render(path, prefix:, tenant:, user_id_type: 'bigint', tenant_id_type: 'bigint')
        context = Struct.new(:migration_version, :table_prefix, :tenant_column, :user_id_type, :tenant_id_type)
        owner = context.new("[#{ActiveRecord::Migration.current_version}]", prefix, tenant, user_id_type, tenant_id_type)
        ERB.new(File.read(path), trim_mode: '-').result(owner.instance_eval { binding })
      end

      def run_migration(source, direction)
        name = source[/^class (\w+)/, 1]
        @rendered_classes << name
        Object.send(:remove_const, name) if Object.const_defined?(name)
        TOPLEVEL_BINDING.eval(source)
        migration = Object.const_get(name).new
        migration.suppress_messages { migration.exec_migration(@conn, direction) }
      end

      def run_install(prefix:, tenant: nil)
        run_migration(render(INSTALL, prefix: prefix, tenant: tenant), :up)
      end

      def run_upgrade(prefix:, tenant: nil, direction: :up)
        run_migration(render(UPGRADE, prefix: prefix, tenant: tenant), direction)
      end

      # The two tables of an earlier install the upgrade reads its key types
      # from: the Permission Sets (referenced, created_by_id, the tenant) and
      # the Resources (their permission_set_id).
      def create_legacy_tables(prefix, tenant: nil, key_type: :bigint)
        @conn.create_table("#{prefix}permission_sets") do |t|
          t.string :name
          t.column :created_by_id, key_type
          t.column tenant, key_type if tenant
        end
        # As the install creates it (on SQLite a reference is an INTEGER).
        @conn.create_table("#{prefix}resources") { |t| t.references :permission_set, null: false, index: false }
      end

      # Foreign keys first: MySQL ignores `force: :cascade` and refuses to
      # drop a table another one references.
      def drop_all
        remove_foreign_keys
        @conn.tables.each { |t| @conn.drop_table(t, force: :cascade) }
      end

      def remove_foreign_keys
        # SQLite drops a referenced table with force: :cascade (and Rails < 8.1
        # cannot remove its unnamed foreign keys one by one).
        return if @conn.adapter_name.casecmp?('SQLite')

        @conn.tables.each { |t| @conn.foreign_keys(t).each { |fk| @conn.remove_foreign_key(t, name: fk.name) } }
      end

      def assert_contract(prefix, tenant:)
        table = "#{prefix}#{TABLE}"
        assert_columns(@conn.columns(table).index_by(&:name), tenant)
        assert_indexes(table, tenant)
        assert_foreign_key(table, "#{prefix}permission_sets")
      end

      def assert_columns(columns, tenant)
        assert_equal [*COLUMNS, *tenant].sort, columns.keys.sort
        columns.each { |name, column| assert_equal !NOT_NULL.include?(name), column.null, "#{name} nullable?" }
        assert_equal [100, true], [columns['key'].limit, active_by_default?(columns['is_active'])]
      end

      def active_by_default?(column) = [true, 'true', '1', 1, 't'].include?(column.default)

      def assert_indexes(table, tenant)
        indexes = @conn.indexes(table).index_by(&:name)
        expected = INDEXES.merge(tenant ? { 'idx_pf_pset_custom_perms_tenant' => [[tenant], false] } : {})
        expected.each { |name, (columns, unique)| assert_index(indexes[name], name, columns, unique) }
        assert_empty indexes.keys - expected.keys - foreign_key_indexes(indexes.values)
      end

      # MySQL may add an index of its own for the foreign key; none other.
      def foreign_key_indexes(indexes)
        indexes.select { |index| index.columns == %w[permission_set_id] }.map(&:name)
      end

      def assert_index(index, name, columns, unique)
        assert index, "missing index #{name}"
        assert_equal [columns, unique], [index.columns, index.unique], name
      end

      def assert_foreign_key(table, to_table)
        keys = @conn.foreign_keys(table)
        assert_equal([[to_table, 'permission_set_id']], keys.map { |fk| [fk.to_table, fk.column] })
      end

      def assert_short_names(table)
        assert_operator table.length, :<=, 63
        names = @conn.indexes(table).map(&:name)
        assert_equal 3, names.size
        assert(names.all? { |n| n.length <= 63 }, "index names too long: #{names.inspect}")
      end

      def table_signature(prefix)
        table = "#{prefix}#{TABLE}"
        [column_signature(table), index_signature(table), @conn.foreign_keys(table).map { |fk| [fk.to_table, fk.column] }]
      end

      def snapshot
        @conn.tables.sort.to_h { |table| [table, [column_signature(table), index_signature(table)]] }
      end

      def column_signature(table)
        @conn.columns(table).map { |c| [c.name, c.sql_type, c.null, c.default] }.sort
      end

      def index_signature(table)
        @conn.indexes(table).map { |i| [i.name, i.columns, i.unique] }.sort
      end

      # A separate connection so the dummy app's schema is never touched.
      def connect_scratch
        config = ActiveRecord::Base.connection_db_config.configuration_hash.dup
        main = ActiveRecord::Base.connection
        case @adapter
        when /postg/
          main.execute('DROP SCHEMA IF EXISTS pf_gen_cp_scratch CASCADE')
          main.execute('CREATE SCHEMA pf_gen_cp_scratch')
          config[:schema_search_path] = 'pf_gen_cp_scratch'
        when /mysql|trilogy/
          main.execute('DROP DATABASE IF EXISTS permission_forge_gen_cp_scratch')
          main.execute('CREATE DATABASE permission_forge_gen_cp_scratch')
          config[:database] = 'permission_forge_gen_cp_scratch'
        end
        Scratch.establish_connection(config)
        Scratch.connection
      end

      def drop_scratch
        main = ActiveRecord::Base.connection
        case @adapter
        when /postg/ then main.execute('DROP SCHEMA IF EXISTS pf_gen_cp_scratch CASCADE')
        when /mysql|trilogy/ then main.execute('DROP DATABASE IF EXISTS permission_forge_gen_cp_scratch')
        end
      end
    end
  end
end
