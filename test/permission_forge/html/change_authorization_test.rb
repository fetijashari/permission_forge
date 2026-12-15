require_relative 'admin_test_case'

module PermissionForge
  module Html
    # config.admin_change_authorization in the admin screens: every route that
    # changes what a Permission Set or group contains asks it (CASES, one
    # request each), every other mutating route says why it does not
    # (NOT_ASKED), so a new route fails here until it is classified. A
    # refusal changes no row, writes no change event, records one
    # admin.auth_failed and goes back with the alert.
    class ChangeAuthorizationTest < AdminTestCase
      # The rows a refused request must leave as they were.
      MODELS = %w[PermissionSet PermissionSetGroup Resource ResourceField ResourceAction PermissionSetRule
                  PermissionSetUser PermissionSetGroupUser].freeze

      SET = -> { "/permission_sets/#{@set.id}" }
      RES = -> { "/permission_sets/#{@set.id}/resources/Customer" }

      # site => [verb, path, params, action the hook is asked, the record it gets]
      CASES = {
        'permission_sets#create' => [:post, -> { '/permission_sets' }, -> { { name: 'New set', type: 'muting' } },
                                     :create, -> { PermissionForge::PermissionSet }],
        'permission_sets#review' => [:post, -> { "#{instance_exec(&SET)}/review" }, -> { { pf: { set: { name: 'Wider' } } } },
                                     :update, -> { @set }],
        'permission_sets#apply' => [:patch, -> { "#{instance_exec(&SET)}/apply" }, -> { { pf: { set: { name: 'Wider' } } } },
                                    :update, -> { @set }],
        'permission_sets#duplicate' => [:post, -> { "#{instance_exec(&SET)}/duplicate" }, -> { {} }, :clone, -> { @set }],
        'permission_sets#destroy' => [:delete, SET, -> { {} }, :destroy, -> { @set }],
        'permission_sets#switch_mode' => [:patch, -> { "#{instance_exec(&SET)}/switch_mode" }, -> { {} }, :switch_mode, -> { @set }],
        'permission_sets#conditions' => [:patch, -> { "#{instance_exec(&SET)}/conditions" }, -> { { allowed_ips: '10.0.0.1' } },
                                         :change_conditions, -> { @set }],
        'resources#create' => [:post, -> { "#{instance_exec(&SET)}/resources" }, -> { { model_name: 'Supplier', preset: 'full' } },
                               :create, -> { PermissionForge::Resource }],
        'resources#review' => [:post, -> { "#{instance_exec(&RES)}/review" },
                               -> { { pf: { resources: { @resource.id => { delete_access: '1', read_access: '1' } } } } },
                               :update, -> { @resource }],
        'resources#apply' => [:patch, -> { "#{instance_exec(&RES)}/apply" },
                              -> { { pf: { resources: { @resource.id => { delete_access: '1', read_access: '1' } } } } },
                              :update, -> { @resource }],
        'resources#sync' => [:post, -> { "#{instance_exec(&RES)}/sync" }, -> { { level: 'edit' } }, :sync, -> { @resource }],
        'resources#destroy' => [:delete, RES, -> { {} }, :destroy, -> { @resource }],
        'resource_fields#update' => [:patch, -> { "#{instance_exec(&RES)}/fields/email" }, -> { { field: { level: 'edit' } } },
                                     :update, -> { @email }],
        'resource_fields#acknowledge' => [:post, -> { "#{instance_exec(&RES)}/fields/email/acknowledge" }, -> { {} },
                                          :acknowledge, -> { @email }],
        'resource_fields#apply_recommendation' => [:post, -> { "#{instance_exec(&RES)}/fields/email/apply_recommendation" },
                                                   -> { {} }, :apply_recommendation, -> { @email }],
        'resource_actions#create' => [:post, -> { "#{instance_exec(&RES)}/actions" },
                                      -> { { resource_action: { name: 'archive', is_permitted: '1', is_active: '1' } } },
                                      :create, -> { PermissionForge::ResourceAction }],
        'resource_actions#update' => [:patch, -> { "#{instance_exec(&RES)}/actions/#{@action.id}" },
                                      -> { { resource_action: { label: 'Wider' } } }, :update, -> { @action }],
        'resource_actions#destroy' => [:delete, -> { "#{instance_exec(&RES)}/actions/#{@action.id}" }, -> { {} },
                                       :destroy, -> { @action }],
        'permission_set_rules#create' => [:post, -> { "#{instance_exec(&RES)}/rules" },
                                          -> { { rule: { name: 'Mine', field_name: 'name', operator: 'equal', value: 'x' } } },
                                          :create, -> { PermissionForge::PermissionSetRule }],
        'permission_set_rules#update' => [:patch, -> { "#{instance_exec(&RES)}/rules/#{@rule.id}" },
                                          -> { { rule: { name: 'Wider', field_name: 'name', operator: 'equal', value: 'y' } } },
                                          :update, -> { @rule }],
        'permission_set_rules#toggle' => [:patch, -> { "#{instance_exec(&RES)}/rules/#{@rule.id}/toggle" }, -> { {} },
                                          :toggle, -> { @rule }],
        'permission_set_rules#destroy' => [:delete, -> { "#{instance_exec(&RES)}/rules/#{@rule.id}" }, -> { {} },
                                           :destroy, -> { @rule }],
        'permission_set_groups#create' => [:post, -> { '/groups' }, -> { { name: 'New group' } },
                                           :create, -> { PermissionForge::PermissionSetGroup }],
        'permission_set_groups#update' => [:patch, -> { "/groups/#{@group.id}" }, -> { { group: { name: 'Renamed' } } },
                                           :update, -> { @group }],
        'permission_set_groups#duplicate' => [:post, -> { "/groups/#{@group.id}/duplicate" }, -> { {} }, :clone, -> { @group }],
        'permission_set_groups#destroy' => [:delete, -> { "/groups/#{@group.id}" }, -> { {} }, :destroy, -> { @group }],
        'permission_set_groups#add_set' => [:post, -> { "/groups/#{@group.id}/add_set" }, -> { { permission_set_id: @set.id } },
                                            :add_set, -> { @group }],
        'permission_set_groups#remove_set' => [:delete, -> { "/groups/#{@group.id}/remove_set" },
                                               -> { { permission_set_id: @grouped.id } }, :remove_set, -> { @group }]
      }.freeze

      # Mutating routes that change no Permission Set or group contents.
      NOT_ASKED = {
        'preferences#update' => 'the browser’s own theme and banners',
        'maintenance#cleanup' => 'removes ended assignments: who holds a set, not what it holds',
        'people#remove_all' => 'who holds a set: admin_assignment_authorization',
        'people#refresh_cache' => 'rebuilds a cached hash; changes no row',
        'people#withdraw_consent' => 'a data-subject duty on assignments',
        'people#erase' => 'a data-subject duty on assignments',
        'assignments#create' => 'admin_assignment_authorization', 'assignments#update' => 'admin_assignment_authorization',
        'assignments#destroy' => 'admin_assignment_authorization', 'assignments#keep' => 'admin_assignment_authorization',
        'assignments#restore' => 'admin_assignment_authorization', 'assignments#undo' => 'admin_assignment_authorization',
        'bulk_assignments#create' => 'admin_assignment_authorization', 'bulk_assignments#revoke' => 'admin_assignment_authorization',
        'bulk_assignments#preview' => 'lists who a bulk assignment would reach; changes nothing',
        'permission_set_group_users#create' => 'admin_assignment_authorization',
        'permission_set_group_users#destroy' => 'admin_assignment_authorization',
        'permission_set_rules#refresh' => 'redraws the rule builder; saves nothing'
      }.freeze

      setup do
        @action = create_resource_action(resource: @resource)
        @rule = create_permission_set_rule(permission_set: @set, resource: @resource, field_name: 'name', operator: 'equal',
                                           field_value: 'a')
        @group = create_permission_set_group(name: 'Ops')
        @grouped = create_permission_set(name: 'Grouped', permission_set_group: @group)
        @calls = []
      end

      def self.mutating_sites
        PermissionForge::Engine.routes.routes.filter_map do |route|
          controller = route.defaults[:controller].to_s
          next if route.verb.blank? || route.verb == 'GET' || controller.start_with?('permission_forge/api/')

          "#{controller.delete_prefix('permission_forge/')}##{route.defaults[:action]}"
        end.uniq
      end

      test 'every mutating admin route either asks admin_change_authorization or says why not' do
        sites = self.class.mutating_sites

        assert_empty sites - CASES.keys - NOT_ASKED.keys, 'classify the route in CASES (and ask the hook) or NOT_ASKED'
        assert_empty CASES.keys & NOT_ASKED.keys
        assert_empty (CASES.keys + NOT_ASKED.keys) - sites, 'a stale entry'
      end

      test 'the controllers ask the hook for exactly the routes CASES lists, with its action' do
        controllers = self.class.mutating_sites.map { |site| site.split('#').first }.uniq
        registered = controllers.flat_map do |name|
          "PermissionForge::#{name.camelize}Controller".constantize.pf_change_actions.map { |action_name, action| ["#{name}##{action_name}", action] }
        end

        assert_equal CASES.transform_values { |entry| entry[3] }.sort, registered.sort
      end

      CASES.each do |site, (verb, path, params, action, record)|
        test "#{site} asks admin_change_authorization #{action.inspect}; a refusal changes nothing" do
          refuse_all
          before = rows
          events = PermissionForge::AuditEvent.unscoped.count

          public_send(verb, pf(instance_exec(&path)), params: instance_exec(&params))

          assert_response :redirect
          assert_equal I18n.t('permission_forge.flash.change_not_authorized'), flash[:alert]
          assert_equal [action], @calls.map(&:first)
          assert_record instance_exec(&record), @calls.first.last
          assert_equal before, rows, 'no row changed'
          assert_equal events + 1, PermissionForge::AuditEvent.unscoped.count, 'one event: the refusal'
          event = PermissionForge::AuditEvent.unscoped.order(:id).last
          assert_equal 'admin.auth_failed', event.event
          assert_equal({ 'reason' => 'change_not_authorized', 'hook' => 'admin_change_authorization', 'action' => action.to_s },
                       event.data.slice('reason', 'hook', 'action'))
        end
      end

      test 'a field without a row is a :create of the new ResourceField' do
        refuse_all

        assert_no_difference -> { PermissionForge::ResourceField.count } do
          patch pf("#{instance_exec(&RES)}/fields/name"), params: { field: { level: 'edit' } }
        end

        action, record = @calls.sole
        assert_equal :create, action
        assert record.new_record?
        assert_equal ['name', @resource.id], [record.name, record.resource_id]
        assert_audit_event('admin.auth_failed', record_type: 'PermissionForge::ResourceField', record_id: nil,
                                                data: { 'action' => 'create' })
      end

      test 'a create hands the hook the new record, unsaved, with its container' do
        refuse_all
        post pf("#{instance_exec(&SET)}/resources"), params: { model_name: 'Supplier', preset: 'full' }

        record = @calls.sole.last
        assert record.new_record?
        assert_equal ['Supplier', @set], [record.name, record.permission_set]
        assert_nil PermissionForge::Resource.find_by(name: 'Supplier'), 'never saved'
      end

      test 'switching a set between granting and muting is refused by the hook' do
        refuse_all

        patch pf("#{instance_exec(&SET)}/switch_mode")

        assert_redirected_to pf(instance_exec(&SET))
        assert_not @set.reload.is_muting
        assert_audit_event('admin.auth_failed', permission_set_id: @set.id,
                                                data: { 'reason' => 'change_not_authorized', 'action' => 'switch_mode' })
        assert_empty audit_events_for('permission_set.updated').where(record_id: @set.id.to_s)
      end

      test 'a truthy answer lets the change through, and the controller is passed' do
        seen = nil
        PermissionForge.configuration.admin_change_authorization = lambda { |controller, action, _record|
          seen = [controller.class, action]
          :yes
        }

        patch pf("#{instance_exec(&SET)}/switch_mode")

        assert @set.reload.is_muting
        assert_equal [PermissionForge::PermissionSetsController, :switch_mode], seen
      end

      test 'without the hook every change goes through as before' do
        assert_nil PermissionForge.configuration.admin_change_authorization

        patch pf("#{instance_exec(&SET)}/switch_mode")
        delete pf("/groups/#{@group.id}/remove_set"), params: { permission_set_id: @grouped.id }

        assert @set.reload.is_muting
        assert_nil @grouped.reload.permission_set_group_id
      end

      test 'a raising hook raises and nothing changes' do
        PermissionForge.configuration.admin_change_authorization = ->(*) { raise ArgumentError, 'policy down' }
        before = rows

        assert_raises(ArgumentError) { patch pf("#{instance_exec(&SET)}/switch_mode") }
        assert_equal before, rows
      end

      test 'a lock refuses first; the hook is not asked for a locked set' do
        refuse_all
        @set.update!(is_editable: false)

        patch pf("#{instance_exec(&SET)}/switch_mode")

        assert_empty @calls
        assert_audit_event('admin.lock_refused', permission_set_id: @set.id)
      end

      test 'an assignment never asks the change hook' do
        refuse_all
        post pf('/assignments'), params: { user_id: @bo.id, set_ids: [@set.id], expiry: 'never' }

        assert_empty @calls
        assert PermissionForge::PermissionSetUser.exists?(user_id: @bo.id, permission_set_id: @set.id)
      end

      test 'pf_authorize_changes refuses an action outside ACTIONS' do
        error = assert_raises(ArgumentError) do
          Class.new(PermissionForge::ApplicationController) { pf_authorize_changes update: :widen }
        end
        assert_match(/widen/, error.message)
      end

      private

      def refuse_all
        calls = @calls
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, record|
          calls << [action, record]
          false
        }
      end

      # A saved record is the one the hook got; for a create, a new record of that class.
      def assert_record(expected, actual)
        if expected.is_a?(Class)
          assert_instance_of expected, actual
          assert actual.new_record?, 'a create hands over the new record, unsaved'
        else
          assert_equal expected, actual
        end
      end

      def rows
        MODELS.to_h do |name|
          [name, "PermissionForge::#{name}".constantize.unscoped.order(:id).map(&:attributes)]
        end
      end
    end
  end
end
