# frozen_string_literal: true

require 'test_helper'
require_relative '../../support/rake_tasks'
require_relative '../tenancy/tenancy_test_helper'

module PermissionForge
  module Tasks
    # `rake permission_forge:custom_permissions:purge_orphans`
    # (Services::OrphanCustomPermissionPurger): the rows whose key nobody
    # declares any more, listed by default and removed only with
    # DRY_RUN=false, through the model, never a declared key's row.
    class PurgeOrphanCustomPermissionsTaskTest < ActiveSupport::TestCase
      include RakeTasks::Case
      include PermissionForge::Tenancy::TenancyTestHelper

      TASK = 'permission_forge:custom_permissions:purge_orphans'
      KEPT = 'reports.sales_dashboard.view'
      RETIRED = 'reports.retired.view'
      TABLE = PermissionForge::PermissionSetCustomPermission

      setup do
        @set = create_permission_set(name: 'Sales rep')
        @lockdown = create_permission_set(name: 'Lockdown', is_muting: true)
      end

      # Rows of KEPT and RETIRED in each set, then RETIRED no longer declared.
      def retire!(*sets)
        declare(KEPT, RETIRED)
        rows = sets.flat_map { |set| [KEPT, RETIRED].map { |key| set.custom_permissions.create!(key: key) } }
        declare(KEPT)
        rows
      end

      def declare(*keys)
        PermissionForge.reset_custom_permissions!
        PermissionForge.configure { |config| keys.each { |key| config.custom_permission key } }
      end

      def events(name) = PermissionForge::AuditEvent.unscoped.where(event: name)

      test 'by default a dry run: lists each orphan row and the count, removes nothing, writes no event' do
        retire!(@set, @lockdown)

        out, _err, status = run_task(TASK)

        assert_nil status
        assert_match(/\ADry run — would remove 2 custom permission row\(s\):/, out)
        assert_includes out, 'Custom permission rows that would be removed: 2'
        assert_includes out, "Keys nobody declares: #{RETIRED}"
        assert_includes out, "- #{RETIRED} in Sales rep (on)"
        assert_includes out, "- #{RETIRED} in Lockdown (on)"
        assert_includes out, 'DRY_RUN=false'
        assert_equal 4, TABLE.count
        assert_empty events('cleanup.orphan_custom_permissions')
        assert_empty events('permission_set_custom_permission.destroyed')
      end

      test 'DRY_RUN=false removes the orphan rows only, each through the model with its event, then one summary' do
        rows = retire!(@set, @lockdown)
        ENV['DRY_RUN'] = 'false'
        ENV['ACTOR'] = 'ops'

        out, = run_task(TASK)

        assert_match(/\ARemoved 2 custom permission row\(s\):/, out)
        assert_equal [[KEPT, @lockdown.id], [KEPT, @set.id]].sort, TABLE.pluck(:key, :permission_set_id).sort
        retired_ids = rows.select { |row| row.key == RETIRED }.map { |row| row.id.to_s }
        assert_equal retired_ids.sort, events('permission_set_custom_permission.destroyed').pluck(:record_id).sort
        summary = events('cleanup.orphan_custom_permissions').sole
        assert_equal [2, [RETIRED]], summary.data.values_at('custom_permissions_removed', 'custom_permission_keys')
        assert_equal ['Lockdown', 'Sales rep'], summary.data['set_names'].sort
        assert_equal 'ops', summary.actor_label
      end

      test 'a second run finds nothing and writes nothing: the purge is idempotent' do
        retire!(@set)
        ENV['DRY_RUN'] = 'false'
        run_task(TASK)
        before = PermissionForge::AuditEvent.unscoped.count

        out, = run_task(TASK)

        assert_equal 'No custom permission rows with a key nobody declares.', out.strip
        assert_equal before, PermissionForge::AuditEvent.unscoped.count
      end

      test 'a declared key is never removed, also one declared again after the run listed its row' do
        retire!(@set)
        listed = TABLE.undeclared_rows
        declare(KEPT, RETIRED) # between the listing and the removal
        purger = Services::OrphanCustomPermissionPurger.new(dry_run: false)

        removed = listed.filter_map { |row| purger.send(:destroy_if_still_orphan, row.id) }

        assert_equal [RETIRED], listed.map(&:key)
        assert_empty removed
        assert_equal [RETIRED, KEPT], @set.custom_permissions.order(:key).pluck(:key)
      end

      test 'with a tenant current, only that tenant’s orphan rows; with none, every tenant’s' do
        tenant_a = Account.create!(name: 'Tenant A')
        tenant_b = Account.create!(name: 'Tenant B')
        declare(KEPT, RETIRED)
        within(tenant_a) { create_permission_set(name: 'A').custom_permissions.create!(key: RETIRED) }
        within(tenant_b) { create_permission_set(name: 'B').custom_permissions.create!(key: RETIRED) }
        declare(KEPT)

        within(tenant_a) { Services::OrphanCustomPermissionPurger.call(dry_run: false) }
        assert_equal [tenant_b.id], TABLE.unscoped.where(key: RETIRED).pluck(:account_id)

        no_tenant!
        result = Services::OrphanCustomPermissionPurger.call(dry_run: false)
        assert_equal 1, result[:custom_permissions_removed]
        assert_empty TABLE.unscoped.where(key: RETIRED)
      ensure
        ActsAsTenant.test_tenant = DEFAULT_TEST_ACCOUNT
      end

      test 'with nothing declared a real run is refused and removes nothing, unless FORCE=true' do
        declare(RETIRED)
        @set.custom_permissions.create!(key: RETIRED)
        PermissionForge.reset_custom_permissions!
        ENV['DRY_RUN'] = 'false'

        _out, err, status = run_task(TASK)

        assert_equal 1, status
        assert_match(/Refused: no custom permission is declared/, err)
        assert_equal 1, TABLE.count
        assert_empty events('permission_set_custom_permission.destroyed')
        assert_raises(PermissionForge::ConfigurationError) { Services::OrphanCustomPermissionPurger.call(dry_run: false) }

        ENV['FORCE'] = 'true'
        out, = run_task(TASK)

        assert_match(/\ARemoved 1 custom permission row\(s\):/, out)
        assert_equal 0, TABLE.count
      end

      test 'with nothing declared a dry run still lists the rows' do
        declare(RETIRED)
        @set.custom_permissions.create!(key: RETIRED)
        PermissionForge.reset_custom_permissions!

        out, _err, status = run_task(TASK)

        assert_nil status
        assert_match(/\ADry run — would remove 1 custom permission row\(s\):/, out)
      end

      test 'without the table it says so and changes nothing' do
        skip 'needs DDL that rolls back with the test (MySQL commits it)' unless TABLE.connection.supports_ddl_transactions?

        TABLE.connection.drop_table(TABLE.table_name)
        TABLE.reset_column_information
        ENV['DRY_RUN'] = 'false'

        out, _err, status = run_task(TASK)

        assert_nil status
        assert_includes out, 'table is missing'
      ensure
        TABLE.reset_column_information
      end
    end
  end
end
