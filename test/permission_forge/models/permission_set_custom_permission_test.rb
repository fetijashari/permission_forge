require 'test_helper'

module PermissionForge
  # The stored custom permissions of a Permission Set: what a new row needs
  # (a well-formed, declared key; an existing set of its tenant; one row per
  # set and key), what a stored row keeps (its key, set and tenant), and
  # what an orphan (a key no longer declared) may still do.
  class PermissionSetCustomPermissionTest < ActiveSupport::TestCase
    KEY = 'reports.sales_dashboard.view'.freeze
    MESSAGES = 'permission_forge.validations.permission_set_custom_permission'.freeze

    setup do
      PermissionForge.configure do |config|
        config.custom_permission KEY, label: 'View sales dashboard'
        config.custom_permission 'reports.monthly.export'
      end
      @set = create_permission_set(name: 'Dashboards')
    end

    def row(**attrs)
      PermissionSetCustomPermission.new({ permission_set: @set, key: KEY }.merge(attrs))
    end

    def error_text(key) = I18n.t("#{MESSAGES}.#{key}")

    # What an assignment does on a host with raise_on_assign_to_attr_readonly off.
    def write_past_readonly(record, name, value)
      record.instance_variable_get(:@attributes).write_from_user(name, value)
    end

    test 'the table is named by a method, with the configured prefix' do
      PermissionForge.configuration.table_name_prefix = 'acl_'
      assert_equal 'acl_permission_set_custom_permissions', PermissionSetCustomPermission.table_name
    ensure
      PermissionForge.configuration.table_name_prefix = ''
    end

    test 'a declared key is stored, active, with a uuid and the tenant of its set' do
      stored = @set.custom_permissions.create!(key: KEY)

      assert stored.is_active
      assert_predicate stored.uuid, :present?
      assert_equal @set.account_id, stored.account_id
      assert_equal [stored], @set.custom_permissions.to_a
      assert stored.declared?
    end

    test 'a malformed key is refused on key' do
      ['reports', 'Reports.view', 'reports..view', 'reports.view.label', "#{'a' * 50}.#{'b' * 50}"].each do |key|
        candidate = row(key: key)

        assert_not candidate.valid?, key
        assert_equal 1, candidate.errors[:key].size, key
      end
      assert_equal [error_text(:invalid_key)], row(key: 'Reports.view').tap(&:validate).errors[:key]
      assert_equal [I18n.t('permission_forge.validations.too_long', count: 100)],
                   row(key: "#{'a' * 50}.#{'b' * 50}").tap(&:validate).errors[:key]
    end

    test 'a blank key is refused as blank, with no second error' do
      candidate = row(key: nil)

      assert_not candidate.valid?
      assert_equal [I18n.t('permission_forge.validations.blank')], candidate.errors[:key]
    end

    test 'a well-formed key nobody declared is refused on create' do
      candidate = row(key: 'reports.sales_dashboard.edit')

      assert_not candidate.valid?
      assert_equal [error_text(:undeclared_key)], candidate.errors[:key]
      assert_no_difference -> { PermissionSetCustomPermission.count } do
        assert_raises(ActiveRecord::RecordInvalid) { candidate.save! }
      end
    end

    test 'an orphan (its key no longer declared) stays loadable, can be switched off and removed' do
      stored = @set.custom_permissions.create!(key: KEY)
      PermissionForge.reset_custom_permissions!

      orphan = PermissionSetCustomPermission.find(stored.id)
      assert_not orphan.declared?
      assert_equal [orphan], PermissionSetCustomPermission.undeclared_rows

      orphan.update!(is_active: false)
      assert_not orphan.reload.is_active
      assert_difference -> { PermissionSetCustomPermission.count }, -1 do
        orphan.destroy!
      end
    end

    # The key, the set and the tenant are readonly (attr_readonly): an
    # assignment raises. A host with raise_on_assign_to_attr_readonly off
    # can assign them; the validation then refuses the save.
    test 'the key cannot change once stored' do
      stored = @set.custom_permissions.create!(key: KEY)

      assert_raises(ActiveRecord::ReadonlyAttributeError) { stored.key = 'reports.monthly.export' }
      write_past_readonly(stored, 'key', 'reports.monthly.export')
      assert_not stored.valid?
      assert_equal [error_text(:immutable)], stored.errors[:key]
      assert_raises(ActiveRecord::RecordInvalid) { stored.save! }
      assert_equal KEY, stored.reload.key
    end

    test 'the Permission Set cannot change once stored' do
      stored = @set.custom_permissions.create!(key: KEY)
      other = create_permission_set(name: 'Other')

      assert_raises(ActiveRecord::ReadonlyAttributeError) { stored.permission_set = other }
      write_past_readonly(stored, 'permission_set_id', other.id)
      assert_not stored.valid?
      assert_equal [error_text(:immutable)], stored.errors[:permission_set]
    end

    test 'the tenant column is fixed with the row' do
      stored = @set.custom_permissions.create!(key: KEY)
      other = Account.create!(name: 'Other tenant')

      assert_raises(ActiveRecord::ReadonlyAttributeError, ActsAsTenant::Errors::TenantIsImmutable) { stored.account_id = other.id }
      write_past_readonly(stored, 'account_id', other.id)
      assert_not stored.valid?
      assert_includes stored.errors[:account_id], error_text(:immutable)
    end

    test 'a row needs an existing Permission Set' do
      missing = row(permission_set: nil, permission_set_id: PermissionSet.unscoped.maximum(:id).to_i + 100)

      assert_not missing.valid?
      assert_equal [error_text(:set_missing)], missing.errors[:permission_set]
      assert_not row(permission_set: nil).valid?
    end

    test 'a row of another tenant than its set is refused' do
      other = Account.create!(name: 'Other tenant')
      candidate = row
      candidate.send(:write_attribute, :account_id, other.id)

      assert_not candidate.valid?
      assert_includes candidate.errors[:permission_set], error_text(:tenant_mismatch)
    end

    test 'one row per Permission Set and key; the same key in another set is a row of its own' do
      @set.custom_permissions.create!(key: KEY)

      duplicate = row
      assert_not duplicate.valid?
      assert_equal [error_text(:taken)], duplicate.errors[:key]
      assert row(permission_set: create_permission_set(name: 'Other')).valid?
    end

    test 'a duplicate written past the validation hits the unique index, answered as the validation' do
      @set.custom_permissions.create!(key: KEY)
      duplicate = row

      error = assert_raises(ActiveRecord::RecordNotUnique) { duplicate.save!(validate: false) }
      assert_equal({ key: [error_text(:taken)] }, UniqueConflict.messages(error))
    end

    test 'a key of 100 characters fits the column' do
      key = "reports.#{'a' * 92}"
      PermissionForge.configure { |config| config.custom_permission key }

      assert_equal 100, @set.custom_permissions.create!(key: key).reload.key.length
    end

    test 'destroying a Permission Set destroys its custom permissions, an event each' do
      stored = @set.custom_permissions.create!(key: KEY)

      @set.destroy!

      assert_not PermissionSetCustomPermission.exists?(stored.id)
      assert_audit_event('permission_set_custom_permission.destroyed', record_id: stored.id.to_s, permission_set_id: @set.id)
    end

    test 'removing a row through the collection runs its callbacks' do
      stored = @set.custom_permissions.create!(key: KEY)

      @set.custom_permissions.delete(stored)

      assert_not PermissionSetCustomPermission.exists?(stored.id)
      assert_audit_event('permission_set_custom_permission.destroyed', record_id: stored.id.to_s)
    end

    # --- the lock ------------------------------------------------------------

    test 'a row of a locked Permission Set is locked: no add, edit or delete is offered' do
      stored = @set.custom_permissions.create!(key: KEY)
      @set.update!(is_editable: false)
      stored.reload

      assert Admin::EditableLock.locked?(stored)
      assert_equal @set, Admin::EditableLock.locked_record(stored)
      %i[add edit toggle delete].each { |action| assert_not Admin::EditableLock.permits?(stored, action), action }
      assert_not Admin::EditableLock.permits?(row, :add), 'a new row of a locked set'
      assert Admin::EditableLock.permits?(stored, :duplicate)
    end

    test 'a row of an editable Permission Set may be added, edited and deleted' do
      stored = @set.custom_permissions.create!(key: KEY)

      assert_equal [stored, @set], Admin::EditableLock.chain(stored)
      %i[add edit toggle delete].each { |action| assert Admin::EditableLock.permits?(stored, action), action }
    end

    # --- cache -----------------------------------------------------------------

    test 'a change invalidates the cached permissions of the holders after the commit' do
      user = create_user
      create_permission_set_user(user: user, permission_set: @set)
      user.regenerate_permissions
      assert_not_nil PermissionForge.cache.read(user.permission_cache_key), 'the hash was cached'

      @set.custom_permissions.create!(key: KEY)

      assert_nil PermissionForge.cache.read(user.permission_cache_key), 'the holder was invalidated'
    end
  end
end
