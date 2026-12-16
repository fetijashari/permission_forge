require 'test_helper'
require_relative '../tenancy/tenancy_test_helper'

module PermissionForge
  # What a custom permission row keeps past the validations: its key, its
  # set and its tenant are readonly, and a create past the validations
  # (`save(validate: false)`) still refuses an undeclared key or another
  # tenant's set. A bare `dup` is checked like a new row; only the copy
  # services keep a stored row's values unchecked. A row of another tenant
  # than its set, written past the model all the same, grants nothing and
  # the security audit reports it.
  class PermissionSetCustomPermissionFixedTest < ActiveSupport::TestCase
    include Tenancy::TenancyTestHelper

    KEY = 'reports.sales_dashboard.view'.freeze
    OTHER = 'reports.monthly.export'.freeze

    setup do
      PermissionForge.configure do |config|
        config.custom_permission KEY
        config.custom_permission OTHER
      end
      @set = create_permission_set(name: 'Dashboards')
      @row = @set.custom_permissions.create!(key: KEY)
    end

    def events = PermissionForge::AuditEvent.count

    test 'update_attribute cannot change the key' do
      before = events

      assert_raises(ActiveRecord::ActiveRecordError) { @row.update_attribute(:key, OTHER) }
      assert_equal KEY, @row.reload.key
      assert_equal before, events
    end

    test 'update_attribute cannot move a row into another set, a locked one included' do
      locked = create_permission_set(name: 'Locked', is_editable: false)

      assert_raises(ActiveRecord::ActiveRecordError) { @row.update_attribute(:permission_set_id, locked.id) }
      assert_equal @set.id, @row.reload.permission_set_id
      assert_empty locked.custom_permissions.to_a
    end

    test 'update_columns raises for the key, the set and the tenant column' do
      other_set = create_permission_set(name: 'Other')

      assert_raises(ActiveRecord::ActiveRecordError) { @row.update_columns(key: OTHER) }
      assert_raises(ActiveRecord::ActiveRecordError) { @row.update_columns(permission_set_id: other_set.id) }
      assert_raises(ActiveRecord::ActiveRecordError) { @row.update_columns(account_id: Account.create!(name: 'B').id) }
      assert_equal [KEY, @set.id, @set.account_id], @row.reload.values_at(:key, :permission_set_id, :account_id)
      assert_includes PermissionSetCustomPermission.readonly_attributes, 'account_id'
    end

    test 'an assignment of the key or the set to a stored row raises' do
      assert_raises(ActiveRecord::ReadonlyAttributeError) { @row.key = OTHER }
      assert_raises(ActiveRecord::ReadonlyAttributeError) { @row.permission_set = create_permission_set(name: 'Other') }
    end

    test 'switching a row off still saves' do
      assert @row.update(is_active: false)
      assert_not @row.reload.is_active
    end

    test 'save(validate: false) never creates a row with a key nobody declared' do
      before = events
      row = PermissionSetCustomPermission.new(permission_set: @set, key: 'admin.everything.do')

      assert_not row.save(validate: false)
      assert_not row.persisted?
      assert_raises(ActiveRecord::RecordNotSaved) { row.save!(validate: false) }
      assert_not row.save(validate: false), 'a malformed key neither'
      assert_equal before, events
    end

    test "save(validate: false) never creates a row for another tenant's set" do
      other = Account.create!(name: 'Other tenant')
      foreign = within(other) { create_permission_set(name: 'Theirs') }
      row = PermissionSetCustomPermission.new(permission_set_id: foreign.id, key: OTHER)

      assert_not row.save(validate: false)
      assert_not PermissionSetCustomPermission.unscoped.exists?(permission_set_id: foreign.id)
    end

    test "update_attribute cannot move a row to another tenant's set" do
      other = Account.create!(name: 'Other tenant')
      foreign = within(other) { create_permission_set(name: 'Theirs') }

      assert_raises(ActiveRecord::ActiveRecordError) { @row.update_attribute(:permission_set_id, foreign.id) }
      assert_equal @set.id, PermissionSetCustomPermission.unscoped.find(@row.id).permission_set_id
    end

    test 'a row of another tenant than its set, written past the model, grants nobody and the audit reports it' do
      other = Account.create!(name: 'Other tenant')
      foreign = within(other) { create_permission_set(name: 'Theirs') }
      holder = within(other) { create_user(name: 'Holder').tap { |user| create_permission_set_user(user: user, permission_set: foreign) } }
      now = Time.current
      PermissionSetCustomPermission.insert_all!([{ uuid: SecureRandom.uuid, permission_set_id: foreign.id, key: KEY, is_active: true,
                                                   account_id: @set.account_id, created_at: now, updated_at: now }])

      no_tenant!
      assert_not User.find(holder.id).custom_permission?(KEY), 'the hash leaves the row out'
      finding = Services::SecurityAudit.call(checks: [Services::SecurityAuditChecks::IntegrityCheck]).findings.find { |f| f.code == :custom_permission_tenant_mismatch }
      assert_equal :medium, finding&.severity
      assert_equal 1, finding.items.size
      assert_match(/#{Regexp.escape(KEY)} · set #{foreign.id}/o, finding.items.first)
    end

    test 'a mute of another tenant than its set, written past the model, still mutes; such a grant does not grant' do
      other = Account.create!(name: 'Other tenant')
      holder = within(other) { create_user(name: 'Holder') }
      granting, muting = within(other) do
        [create_permission_set(name: 'Grant'), create_permission_set(name: 'Lock', is_muting: true)].each do |set|
          create_permission_set_user(user: holder, permission_set: set)
        end
      end
      within(other) { granting.custom_permissions.create!(key: KEY) }
      now = Time.current
      PermissionSetCustomPermission.insert_all!([{ uuid: SecureRandom.uuid, permission_set_id: muting.id, key: KEY, is_active: true,
                                                   account_id: @set.account_id, created_at: now, updated_at: now },
                                                 { uuid: SecureRandom.uuid, permission_set_id: granting.id, key: OTHER, is_active: true,
                                                   account_id: @set.account_id, created_at: now, updated_at: now }])

      no_tenant!
      PermissionForge.cache.clear
      user = User.find(holder.id)
      assert_equal false, user.custom_permission?(KEY), 'the mute applies whatever its tenant column says'
      assert_equal false, user.custom_permission?(OTHER), 'the grant of the wrong tenant does not'
      within(other) do
        PermissionForge.cache.clear
        assert_equal false, User.find(holder.id).custom_permission?(KEY), 'nor under the set\'s own tenant'
      end
    end

    test 'save(validate: false) checks the set as stored, not a target whose tenant was changed in memory' do
      other = Account.create!(name: 'Other tenant')
      foreign = within(other) { create_permission_set(name: 'Theirs') }
      foreign[:account_id] = @set.account_id # in memory only
      row = PermissionSetCustomPermission.new(key: OTHER)
      row.permission_set = foreign
      row[:account_id] = @set.account_id

      assert_not row.save(validate: false)
      assert_not PermissionSetCustomPermission.unscoped.exists?(permission_set_id: foreign.id)
    end

    test 'only the copy services can mark a row as a copy: pf_copy_of is private' do
      orphan = @set.custom_permissions.create!(key: OTHER)
      copy = orphan.dup

      assert_raises(NoMethodError) { copy.pf_copy_of(orphan) }
      assert_not copy.respond_to?(:pf_copy_of)
      assert copy.respond_to?(:pf_copy_of, true)
    end

    test 'the audit reports no tenant mismatch on rows the model wrote' do
      findings = Services::SecurityAudit.call(checks: [Services::SecurityAuditChecks::IntegrityCheck]).findings.map(&:code)

      assert_not_includes findings, :custom_permission_tenant_mismatch
    end

    test 'a dup of an orphan is checked like a new row: it cannot carry the undeclared key into a set' do
      orphan = @set.custom_permissions.create!(key: OTHER)
      PermissionForge.reset_custom_permissions!
      PermissionForge.configure { |config| config.custom_permission KEY }
      copy = orphan.dup
      copy.assign_attributes(uuid: SecureRandom.uuid, permission_set: create_permission_set(name: 'Other'))

      assert_not copy.save
      assert copy.errors.of_kind?(:key, :undeclared)
      assert_not copy.save(validate: false), 'nor past the validations'
    end

    test 'a dup of a copy is a bare dup: it does not inherit the copy marker past the checks' do
      orphan = @set.custom_permissions.create!(key: OTHER)
      PermissionForge.reset_custom_permissions!
      PermissionForge.configure { |config| config.custom_permission KEY }
      other = create_permission_set(name: 'Other')
      copy = orphan.dup
      copy.send(:pf_copy_of, orphan)
      copy.assign_attributes(uuid: SecureRandom.uuid, permission_set: other)
      assert copy.valid?, 'the copy itself keeps its original\'s key'

      second = copy.dup
      second.assign_attributes(uuid: SecureRandom.uuid, permission_set: create_permission_set(name: 'Third'))

      assert_not second.save
      assert second.errors.of_kind?(:key, :undeclared)
    end

    test 'a dup of an unsaved row is checked: it cannot carry a malformed key' do
      unsaved = PermissionSetCustomPermission.new(permission_set: @set, key: 'Not A Key!')
      assert_not unsaved.valid?

      copy = unsaved.dup
      assert_not copy.save
      assert copy.errors.of_kind?(:key, :invalid)
    end

    test 'the copy services keep an orphan: a copied set holds what its original holds' do
      orphan = @set.custom_permissions.create!(key: OTHER)
      PermissionForge.reset_custom_permissions!
      PermissionForge.configure { |config| config.custom_permission KEY }

      copy = @set.deep_clone(name: 'Copy')
      assert_equal [KEY, OTHER].sort, copy.custom_permissions.pluck(:key).sort
      assert_not_equal orphan.id, copy.custom_permissions.find_by(key: OTHER).id
    end

    test 'undeclared_rows is one query, the declared keys excluded, and chains with includes' do
      orphan = @set.custom_permissions.create!(key: OTHER)
      PermissionForge.reset_custom_permissions!
      PermissionForge.configure { |config| config.custom_permission KEY }

      rows = nil
      queries = count_queries { rows = PermissionSetCustomPermission.undeclared_rows }
      assert_equal [orphan], rows
      assert_equal 1, queries

      PermissionForge.reset_custom_permissions!
      rows = PermissionSetCustomPermission.includes(:permission_set).undeclared_rows
      assert_equal [@row, orphan], rows, 'nothing declared: every row'
      assert(rows.all? { |row| row.association(:permission_set).loaded? })
    end

    test 'undeclared_rows matches a key exactly: a case variant of a declared key stored past the model is undeclared' do
      variant = KEY.sub('reports', 'Reports')
      set = create_permission_set(name: 'Variant') # a set without KEY: a case-insensitive unique index allows the row
      now = Time.current
      PermissionSetCustomPermission.insert_all!([{ uuid: SecureRandom.uuid, permission_set_id: set.id, key: variant, is_active: true,
                                                   account_id: set.account_id, created_at: now, updated_at: now }])

      assert_equal [variant], PermissionSetCustomPermission.undeclared_rows.map(&:key)
    end

    private

    def count_queries(&)
      count = 0
      callback = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &)
      count
    end
  end

  # PermissionSetRule's copied values follow the same rule: a bare dup is
  # checked like a new rule.
  class PermissionSetRuleCopiedValuesTest < ActiveSupport::TestCase
    setup do
      @set = create_permission_set(name: 'Rules')
      @resource = create_resource(permission_set: @set, name: 'Customer', read_access: true)
    end

    test 'a dup of an unsaved rule with an operator nobody knows is refused' do
      unsaved = PermissionSetRule.new(uuid: SecureRandom.uuid, name: 'R', field_name: 'supplier_id', field_value: '5',
                                      operator: 'no_such_operator', permission_set: @set, resource: @resource)
      assert_not unsaved.valid?

      copy = unsaved.dup
      copy.uuid = SecureRandom.uuid
      assert_not copy.valid?
      assert copy.errors.include?(:operator)
    end

    test 'a dup of a stored rule with an operator stored past the checks is refused; the copy services keep it' do
      rule = create_permission_set_rule(permission_set: @set, resource: @resource)
      rule.update_columns(operator: 'no_such_operator')

      copy = rule.reload.dup
      copy.uuid = SecureRandom.uuid
      assert_not copy.valid?
      assert copy.errors.include?(:operator)

      cloned = @set.deep_clone(name: 'Copy')
      assert_equal ['no_such_operator'], cloned.permission_set_rules.pluck(:operator)
    end
  end
end
