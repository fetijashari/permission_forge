require 'test_helper'

module PermissionForge
  module Services
    # What the services do with the stored custom permissions of a
    # Permission Set: a copy holds what the original holds, every change is
    # an audit event in the change's transaction, an erasure keeps the ids
    # on the rows, the security audit lists the rows whose key nobody
    # declares — and none of it fails while the table is not there yet.
    class CustomPermissionStorageTest < ActiveSupport::TestCase
      KEY = 'reports.sales_dashboard.view'.freeze
      EXPORT = 'reports.monthly.export'.freeze
      TABLE = PermissionForge::PermissionSetCustomPermission

      setup do
        PermissionForge.configure do |config|
          config.custom_permission KEY
          config.custom_permission EXPORT
        end
        @set = create_permission_set(name: 'Dashboards')
      end

      # --- cloning ---------------------------------------------------------------

      test 'a copy of a Permission Set holds its custom permissions, inactive ones and orphans included' do
        @set.custom_permissions.create!(key: KEY)
        @set.custom_permissions.create!(key: EXPORT, is_active: false)
        orphan_key = 'reports.retired.view'
        PermissionForge.configure { |config| config.custom_permission orphan_key }
        orphan = @set.custom_permissions.create!(key: orphan_key)
        PermissionForge.reset_custom_permissions!
        PermissionForge.configure { |config| config.custom_permission KEY }

        copy = PermissionSetCloner.call(permission_set: @set, attrs: { name: 'Copy' })

        rows = copy.custom_permissions.order(:id).map { |row| [row.key, row.is_active] }
        assert_equal [[KEY, true], [EXPORT, false], [orphan_key, true]], rows
        assert_not_includes copy.custom_permissions.map(&:uuid), orphan.uuid, 'a copy has uuids of its own'
        assert_equal [copy.id], copy.custom_permissions.map(&:permission_set_id).uniq
        assert_equal 3, @set.custom_permissions.count, 'the original keeps its rows'
      end

      test 'a copy reads the custom permissions of the source as stored, like its Resources' do
        create_resource(permission_set: @set, read_access: true)
        other = create_permission_set(name: 'Other')
        other.custom_permissions.create!(key: KEY)
        handed = PermissionForge::PermissionSet.find(@set.id)
        handed.id = other.id # changed in memory only: the copy is of the stored set

        copy = PermissionSetCloner.call(permission_set: handed, attrs: { name: 'Copy' })

        assert_equal ['Customer'], copy.resources.reload.map(&:name)
        assert_empty copy.custom_permissions.reload, 'the stored source holds none'
      end

      test 'a copy is credited to whoever copies, with an event per copied row in the correlation of the copy' do
        @set.custom_permissions.create!(key: KEY)
        admin = create_user(name: 'Ada Admin')

        copy = PermissionForge.with_audit_actor(user: admin) { PermissionSetCloner.call(permission_set: @set, attrs: { name: 'Copy' }) }

        row = copy.custom_permissions.sole
        created = assert_audit_event('permission_set_custom_permission.created', record_id: row.id.to_s, permission_set_id: copy.id)
        cloned = assert_audit_event('permission_set.cloned', record_id: copy.id.to_s)
        assert_equal cloned.correlation_id, created.correlation_id
        assert_equal admin.id.to_s, created.actor_id
      end

      test 'a group copy copies the custom permissions of each of its sets' do
        group = create_permission_set_group(name: 'Team')
        @set.update!(permission_set_group: group)
        @set.custom_permissions.create!(key: KEY)

        copy = PermissionSetGroupCloner.call(permission_set_group: group, attrs: { name: 'Team copy' })

        copied_set = PermissionForge::PermissionSet.where(permission_set_group: copy).sole
        assert_equal [KEY], copied_set.custom_permissions.map(&:key)
      end

      test 'unlock: the copied rows are copied as they are (the rows carry no lock of their own)' do
        @set.custom_permissions.create!(key: KEY)
        @set.update!(is_editable: false)

        copy = PermissionSetCloner.call(permission_set: @set, attrs: { name: 'Copy', is_editable: true }, unlock: true)

        assert_not Admin::EditableLock.locked?(copy.custom_permissions.sole)
      end

      # --- audit events ------------------------------------------------------------

      test 'create, update and destroy each record a change event naming the set and the key' do
        row = nil
        assert_difference -> { PermissionForge::AuditEvent.count }, 3 do
          row = @set.custom_permissions.create!(key: KEY)
          row.update!(is_active: false)
          row.destroy!
        end

        created = assert_audit_event('permission_set_custom_permission.created', record_id: row.id.to_s, record_label: KEY,
                                                                                 permission_set_id: @set.id, permission_set_uuid: @set.uuid)
        assert_equal KEY, created.data.dig('snapshot', 'key')
        updated = assert_audit_event('permission_set_custom_permission.updated', record_id: row.id.to_s, record_label: KEY)
        assert_equal({ 'is_active' => [true, false] }, updated.data['changes'])
        destroyed = assert_audit_event('permission_set_custom_permission.destroyed', record_id: row.id.to_s, record_label: KEY,
                                                                                     permission_set_id: @set.id)
        assert_equal KEY, destroyed.data.dig('snapshot', 'key')
        assert_equal 'PermissionForge::PermissionSetCustomPermission', destroyed.record_type
      end

      test 'a change whose event cannot be written is rolled back' do
        store = PermissionForge::AuditEvent.method(:store!)
        replace_singleton_method(PermissionForge::AuditEvent, :store!) { |*| raise ActiveRecord::StatementInvalid, 'audit store down' }

        assert_no_difference -> { TABLE.count } do
          assert_raises(PermissionForge::Audit::EventNotRecordedError) { @set.custom_permissions.create!(key: KEY) }
        end
      ensure
        replace_singleton_method(PermissionForge::AuditEvent, :store!, store)
      end

      test 'the events read as sentences in every locale, naming the key and the set' do
        row = @set.custom_permissions.create!(key: KEY)
        row.update!(is_active: false)
        row.destroy!

        %w[created updated destroyed].each do |verb|
          name = "permission_set_custom_permission.#{verb}"
          assert PermissionForge::Audit::EventCatalog.registered?(name), name
          %i[en sq mk].each do |locale|
            sentence = I18n.t("permission_forge.audit_log.sentences.#{name}", locale: locale, actor: 'A', record: KEY, set: 'Dashboards',
                                                                              default: nil)
            assert sentence, "#{name} has no sentence in #{locale}"
            assert_includes sentence, KEY
            assert_includes sentence, 'Dashboards'
          end
        end
      end

      # --- erasure ---------------------------------------------------------------------

      test 'an erasure keeps the rows a person created and their ids on them' do
        person = create_user(name: 'Eve Editor')
        create_permission_set_user(user: person, permission_set: @set)
        PermissionForge.configuration.audit_trail_enabled = true
        row = PermissionForge.with_audit_actor(user: person) { @set.custom_permissions.create!(key: KEY) }
        assert_equal person.id, row.created_by_id

        DataSubjectErasure.call(user: person)

        assert_equal [person.id, person.id], row.reload.values_at(:created_by_id, :updated_by_id)
        assert row.is_active, 'the grant belongs to the set, not to the person'
      end

      # --- security audit ------------------------------------------------------------------

      test 'the audit lists the rows whose key nobody declares; Low while one grants, Info otherwise' do
        @set.custom_permissions.create!(key: KEY)
        muting = create_permission_set(name: 'Lockdown', is_muting: true)
        muting.custom_permissions.create!(key: EXPORT)
        assert_nil undeclared_finding, 'every key declared'

        PermissionForge.reset_custom_permissions!
        PermissionForge.configure { |config| config.custom_permission EXPORT }
        finding = undeclared_finding
        assert_equal :low, finding.severity
        assert_equal ["Dashboards › #{KEY} · 0 people"], finding.items

        @set.custom_permissions.sole.update!(is_active: false)
        PermissionForge.reset_custom_permissions!
        finding = undeclared_finding
        assert_equal :info, finding.severity
        assert_equal ["Dashboards › #{KEY} (inactive) · 0 people", "Lockdown (muting) › #{EXPORT} · 0 people"], finding.items
      end

      # --- the table is not there yet ------------------------------------------------------

      test 'without the table, destroying, copying, erasing and auditing still work' do
        skip 'needs DDL that rolls back with the test (MySQL commits it)' unless TABLE.connection.supports_ddl_transactions?

        person = create_user
        create_permission_set_user(user: person, permission_set: @set)
        group = create_permission_set_group(name: 'Team')
        @set.update!(permission_set_group: group)

        without_table do
          assert_not TABLE.table?
          # a read that does not ask first fails (in a savepoint, so PostgreSQL keeps the test's transaction)
          assert_raises(ActiveRecord::StatementInvalid) { TABLE.transaction(requires_new: true) { TABLE.count } }
          copy = PermissionSetCloner.call(permission_set: @set, attrs: { name: 'Copy' })
          assert_equal 'Copy', copy.name
          PermissionSetGroupCloner.call(permission_set_group: group, attrs: { name: 'Team copy' })
          DataSubjectErasure.call(user: person)
          report = SecurityAudit.call(checks: [SecurityAuditChecks::IntegrityCheck])
          assert_not_includes report.findings.map(&:code), :undeclared_custom_permissions
          PermissionForge::Services::HostKeyGuard.verify!
          copy.destroy!
          @set.destroy!
        end
      end

      private

      def undeclared_finding
        SecurityAudit.call(checks: [SecurityAuditChecks::IntegrityCheck]).findings.find { |finding| finding.code == :undeclared_custom_permissions }
      end

      # Drops the table inside the test's transaction (rolled back with it),
      # and makes Active Record forget it had seen it.
      def without_table
        connection = TABLE.connection
        connection.drop_table(TABLE.table_name)
        TABLE.reset_column_information
        PermissionForge::Services::HostKeyGuard.reset! if PermissionForge::Services::HostKeyGuard.respond_to?(:reset!)
        yield
      ensure
        TABLE.reset_column_information
      end
    end
  end
end
