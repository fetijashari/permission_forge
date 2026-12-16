# frozen_string_literal: true

require_relative 'admin_test_case'

module PermissionForge
  module Html
    # Review and save builds its change set once per request: the change
    # hook is asked about the very object the action saves. A row another
    # request adds or removes between the hook and the save therefore never
    # turns into a write nobody was asked about; the save is refused whole
    # (nothing saved, no change event) or stays consistent.
    class ChangeSetRaceTest < AdminTestCase
      KEY = 'reports.sales_dashboard.view'
      TABLE = PermissionForge::PermissionSetCustomPermission

      setup { PermissionForge.configure { |config| config.custom_permission KEY } }

      test 'a custom permission row removed after its :toggle was asked is not created again' do
        row = @set.custom_permissions.create!(key: KEY, is_active: false)
        asked = hook_asking { |action| TABLE.where(id: row.id).delete_all if action == :toggle }

        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { custom_permissions: { KEY => '1' } } }

        assert_equal %i[update toggle], asked, 'never :create: the row the hook saw is the row the save writes'
        assert_empty TABLE.all
        assert_equal I18n.t('permission_forge.validations.changed_meanwhile'), flash[:alert].split(': ', 2).last
      end

      test 'a custom permission row added after its :create was asked is not switched on' do
        asked = hook_asking { |action| TABLE.create!(permission_set_id: @set.id, key: KEY, is_active: false) if action == :create }

        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { custom_permissions: { KEY => '1' } } }

        assert_equal %i[update create], asked
        assert_equal [[KEY, false]], TABLE.pluck(:key, :is_active), 'the other request’s row, left as it was'
        assert flash[:alert].present?
      end

      test 'a field row removed after the Resource page was asked is not written back' do
        asked = hook_asking { |action| PermissionForge::ResourceField.where(id: @email.id).delete_all if action == :update }
        events = PermissionForge::AuditEvent.unscoped.count

        patch pf("/permission_sets/#{@set.id}/resources/Customer/apply"),
              params: { pf: { fields: { @email.id => { level: 'read' } } } }

        assert_equal %i[update], asked
        assert_not PermissionForge::ResourceField.exists?(@email.id)
        assert_equal events, PermissionForge::AuditEvent.unscoped.count, 'no change event for a row that is gone'
        assert_equal I18n.t('permission_forge.validations.changed_meanwhile'), flash[:alert].split(': ', 2).last
      end

      test 'a set switched to muting after the hook was asked is not saved: changed meanwhile' do
        hook_asking { |action| PermissionForge::PermissionSet.where(id: @set.id).update_all(is_muting: true) if action == :create }

        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { custom_permissions: { KEY => '1' } } }

        assert_empty TABLE.all, 'a grant the hook allowed is never saved as a mute it was not asked about'
        assert_equal I18n.t('permission_forge.validations.set_changed_meanwhile'), flash[:alert].split(': ', 2).last
      end

      test 'a set locked after the hook was asked is not saved: changed meanwhile' do
        row = @set.custom_permissions.create!(key: KEY, is_active: false)
        hook_asking { |action| PermissionForge::PermissionSet.where(id: @set.id).update_all(is_editable: false) if action == :toggle }

        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { custom_permissions: { KEY => '1' } } }

        assert_not row.reload.is_active
        assert_equal I18n.t('permission_forge.validations.set_changed_meanwhile'), flash[:alert].split(': ', 2).last
      end

      test 'a row added meanwhile, with a header change in the same save, says changed meanwhile' do
        hook_asking { |action| TABLE.create!(permission_set_id: @set.id, key: KEY, is_active: false) if action == :create }

        patch pf("/permission_sets/#{@set.id}/apply"),
              params: { pf: { set: { description: 'Changed' }, custom_permissions: { KEY => '1' } } }

        assert_equal [[KEY, false]], TABLE.pluck(:key, :is_active)
        assert_not_equal 'Changed', @set.reload.description
        assert_equal I18n.t('permission_forge.validations.changed_meanwhile'), flash[:alert].split(': ', 2).last
      end

      test 'the hook and the save share one change set: the save reads the request once' do
        hook_asking { nil }

        built = counting_change_sets do
          patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { custom_permissions: { KEY => '1' } } }
        end

        assert_equal 1, built
        assert TABLE.find_by(key: KEY).is_active
      end

      private

      # How many change sets the block builds.
      def counting_change_sets
        built = 0
        klass = PermissionForge::Admin::ChangeSet
        klass.define_singleton_method(:new) { |*args, **kwargs, &blk| (built += 1) && super(*args, **kwargs, &blk) }
        yield
        built
      ensure
        klass.singleton_class.send(:remove_method, :new)
      end

      # Allows every action and records which were asked, running `block`
      # with each action first (it stands for a concurrent request).
      def hook_asking(&block)
        asked = []
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, _record|
          asked << action
          block.call(action)
          true
        }
        asked
      end
    end
  end
end
