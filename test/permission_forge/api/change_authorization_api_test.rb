# frozen_string_literal: true

require 'test_helper'

module PermissionForge
  module Api
    # config.admin_change_authorization in the JSON API: asked after
    # api_action_authorization and the editable lock by every endpoint that
    # changes what a Permission Set or group contains (CASES); every other
    # mutating endpoint says why not (NOT_ASKED). A refusal is the API's 403
    # envelope, changes nothing and records one api.auth_failed.
    class ChangeAuthorizationApiTest < ActionDispatch::IntegrationTest
      ROOT = '/permission_forge/api'
      MODELS = %w[PermissionSet PermissionSetGroup Resource ResourceField ResourceAction PermissionSetRule
                  PermissionSetUser PermissionSetGroupUser PermissionSetCustomPermission].freeze

      SET = -> { "/permission_sets/#{id_of(@set)}" }
      RES = -> { "#{instance_exec(&SET)}/resources/#{id_of(@resource)}" }

      NONE = -> { {} }

      # site => [verb, path, params, [[action, record], ...] asked in order]
      # (a Class stands for a create's new record of that class).
      CASES = {
        'permission_sets#create' => [:post, -> { '/permission_sets' }, -> { { permission_set: { name: 'API set' } } },
                                     -> { [[:create, PermissionForge::PermissionSet]] }],
        'permission_sets#update' => [:patch, SET, -> { { permission_set: { description: 'wider' } } }, -> { [[:update, @set]] }],
        'permission_sets#destroy' => [:delete, SET, NONE, -> { [[:destroy, @set]] }],
        'permission_sets#clone' => [:post, -> { "#{instance_exec(&SET)}/clone" }, NONE, -> { [[:clone, @set]] }],
        'resources#create' => [:post, -> { "#{instance_exec(&SET)}/resources" }, -> { { resource: { name: 'Supplier' } } },
                               -> { [[:create, PermissionForge::Resource]] }],
        'resources#update' => [:patch, RES, -> { { resource: { delete_access: true } } }, -> { [[:update, @resource]] }],
        'resources#destroy' => [:delete, RES, NONE, -> { [[:destroy, @resource]] }],
        'resources#generate_fields' => [:post, -> { "#{instance_exec(&RES)}/generate_fields" }, -> { { grant_all: true } },
                                        -> { [[:generate_fields, @resource]] }],
        'resource_fields#create' => [:post, -> { "#{instance_exec(&RES)}/fields" }, -> { { resource_field: { name: 'phone' } } },
                                     -> { [[:create, PermissionForge::ResourceField]] }],
        'resource_fields#update' => [:patch, -> { "#{instance_exec(&RES)}/fields/#{id_of(@email)}" },
                                     -> { { resource_field: { label: 'Wider' } } }, -> { [[:update, @email]] }],
        'resource_fields#destroy' => [:delete, -> { "#{instance_exec(&RES)}/fields/#{id_of(@email)}" }, NONE,
                                      -> { [[:destroy, @email]] }],
        'resource_actions#create' => [:post, -> { "#{instance_exec(&RES)}/actions" }, -> { { resource_action: { name: 'archive' } } },
                                      -> { [[:create, PermissionForge::ResourceAction]] }],
        'resource_actions#update' => [:patch, -> { "#{instance_exec(&RES)}/actions/#{id_of(@action)}" },
                                      -> { { resource_action: { label: 'Wider' } } }, -> { [[:update, @action]] }],
        'resource_actions#destroy' => [:delete, -> { "#{instance_exec(&RES)}/actions/#{id_of(@action)}" }, NONE,
                                       -> { [[:destroy, @action]] }],
        'permission_set_rules#create' => [:post, -> { "#{instance_exec(&RES)}/rules" },
                                          -> { { permission_set_rule: { name: 'Mine', field_name: 'name', operator: 'equal', field_value: 'x' } } },
                                          -> { [[:create, PermissionForge::PermissionSetRule]] }],
        'permission_set_rules#update' => [:patch, -> { "#{instance_exec(&RES)}/rules/#{id_of(@rule)}" },
                                          -> { { permission_set_rule: { field_value: 'y' } } }, -> { [[:update, @rule]] }],
        'permission_set_rules#destroy' => [:delete, -> { "#{instance_exec(&RES)}/rules/#{id_of(@rule)}" }, NONE,
                                           -> { [[:destroy, @rule]] }],
        'permission_set_custom_permissions#create' => [:post, -> { "#{instance_exec(&SET)}/custom_permissions" },
                                                       -> { { permission_set_custom_permission: { key: 'reports.monthly.export' } } },
                                                       -> { [[:create, PermissionForge::PermissionSetCustomPermission]] }],
        'permission_set_custom_permissions#update' => [:patch, -> { "#{instance_exec(&SET)}/custom_permissions/#{id_of(@custom_permission)}" },
                                                       -> { { permission_set_custom_permission: { is_active: false } } },
                                                       -> { [[:update, @custom_permission], [:toggle, @custom_permission]] }],
        'permission_set_custom_permissions#destroy' => [:delete, -> { "#{instance_exec(&SET)}/custom_permissions/#{id_of(@custom_permission)}" },
                                                        NONE, -> { [[:destroy, @custom_permission]] }],
        'permission_set_groups#create' => [:post, -> { '/permission_set_groups' }, -> { { permission_set_group: { name: 'G' } } },
                                           -> { [[:create, PermissionForge::PermissionSetGroup]] }],
        'permission_set_groups#update' => [:patch, -> { "/permission_set_groups/#{id_of(@group)}" },
                                           -> { { permission_set_group: { name: 'Renamed' } } }, -> { [[:update, @group]] }],
        'permission_set_groups#destroy' => [:delete, -> { "/permission_set_groups/#{id_of(@group)}" }, NONE,
                                            -> { [[:destroy, @group]] }],
        'permission_set_groups#clone' => [:post, -> { "/permission_set_groups/#{id_of(@group)}/clone" }, NONE,
                                          -> { [[:clone, @group], [:clone, @grouped]] }]
      }.freeze

      # Why a mutating endpoint does not ask the hook — one of these, nothing else.
      REASONS = {
        assignment: 'who holds a set or belongs to a group: api_assignment_authorization, then admin_assignment_authorization',
        no_write: 'answers without writing a row'
      }.freeze

      # site => [reason, verb, path, params] — each is called with every
      # change refused, and must still succeed without asking.
      NOT_ASKED = {
        'permission_set_users#create' => [:assignment, :post, -> { "#{instance_exec(&SET)}/users" }, -> { { user_id: create_user.id } }],
        'permission_set_users#destroy' => [:assignment, :delete, -> { "#{instance_exec(&SET)}/users/#{id_of(@holding)}" }, NONE],
        'permission_set_users#bulk' => [:assignment, :post, -> { "#{instance_exec(&SET)}/users/bulk" },
                                        -> { { user_ids: [create_user.id], bulk_action: 'assign' } }],
        'permission_set_group_users#create' => [:assignment, :post, -> { "/permission_set_groups/#{id_of(@group)}/users" },
                                                -> { { user_id: create_user.id } }],
        'permission_set_group_users#destroy' => [:assignment, :delete,
                                                 -> { "/permission_set_groups/#{id_of(@group)}/users/#{id_of(@membership)}" }, NONE],
        'unmatched_routes#show' => [:no_write, :post, -> { '/nothing_here' }, NONE]
      }.freeze

      setup do
        @set = create_permission_set(name: 'Sales rep')
        @resource = create_resource(permission_set: @set, read_access: true)
        @email = create_resource_field(resource: @resource, name: 'email', read_access: true)
        @action = create_resource_action(resource: @resource)
        @rule = create_permission_set_rule(permission_set: @set, resource: @resource, field_name: 'name', operator: 'equal',
                                           field_value: 'a')
        @group = create_permission_set_group(name: 'Ops')
        @grouped = create_permission_set(name: 'Grouped', permission_set_group: @group)
        @holder = create_user
        @holding = PermissionForge::PermissionSetUser.create!(user_id: @holder.id, permission_set: @set)
        @member = create_user
        @membership = PermissionForge::PermissionSetGroupUser.create!(user_id: @member.id, permission_set_group: @group)
        PermissionForge.configure do |config|
          config.custom_permission 'reports.sales_dashboard.view'
          config.custom_permission 'reports.monthly.export'
        end
        @custom_permission = @set.custom_permissions.create!(key: 'reports.sales_dashboard.view')
        @calls = []
      end

      test 'every mutating API route either asks admin_change_authorization or names a reason it does not' do
        sites = PermissionForge::Engine.routes.routes.filter_map do |route|
          controller = route.defaults[:controller].to_s
          next if route.verb.blank? || route.verb == 'GET' || !controller.start_with?('permission_forge/api/')

          "#{controller.delete_prefix('permission_forge/api/')}##{route.defaults[:action]}"
        end.uniq

        assert_empty sites - CASES.keys - NOT_ASKED.keys, 'classify the route in CASES (and ask the hook) or NOT_ASKED'
        assert_empty (CASES.keys + NOT_ASKED.keys) - sites, 'a stale entry'
        assert_empty NOT_ASKED.values.map(&:first) - REASONS.keys, 'a reason outside REASONS'
      end

      CASES.each do |site, (verb, path, params, requests)|
        test "#{site} asks admin_change_authorization its base action after api_action_authorization; a refusal is a 403" do
          order = []
          PermissionForge.configuration.api_action_authorization = ->(*) { order << :api_action_authorization }
          refuse_all(order)
          before = rows
          events = PermissionForge::AuditEvent.unscoped.count
          action, = instance_exec(&requests).first

          public_send(verb, "#{ROOT}#{instance_exec(&path)}", params: instance_exec(&params), as: :json)

          assert_response :forbidden
          assert_equal({ 'status' => 403, 'messages' => I18n.t('permission_forge.api.errors.change_not_authorized') },
                       response.parsed_body['error'])
          assert_equal %i[api_action_authorization admin_change_authorization], order
          assert_equal [action], @calls.map(&:first)
          assert_equal before, rows, 'no row changed'
          assert_equal events + 1, PermissionForge::AuditEvent.unscoped.count, 'one event: the refusal'
          event = PermissionForge::AuditEvent.unscoped.order(:id).last
          assert_equal ['api.auth_failed', 'change_not_authorized', 'admin_change_authorization', action.to_s],
                       [event.event, *event.data.values_at('reason', 'hook', 'action')]
        end

        test "#{site} asks every action of the change, in order, when each is allowed" do
          allow_all

          public_send(verb, "#{ROOT}#{instance_exec(&path)}", params: instance_exec(&params), as: :json)

          assert_includes [200, 201, 204], response.status, response.body
          assert_requests instance_exec(&requests)
        end
      end

      NOT_ASKED.each do |site, (reason, verb, path, params)|
        test "#{site} never asks admin_change_authorization (#{reason})" do
          refuse_all

          public_send(verb, "#{ROOT}#{instance_exec(&path)}", params: instance_exec(&params), as: :json)

          assert_equal (reason == :no_write ? 404 : 2), (reason == :no_write ? response.status : response.status / 100),
                       response.body
          assert_empty @calls
        end
      end

      # --- parameters inside an endpoint ------------------------------------

      test 'a set created in a group asks :add_set of it; a set moved between groups :add_set and :remove_set' do
        other = create_permission_set_group(name: 'Sales')
        allow_all

        post "#{ROOT}/permission_sets", params: { permission_set: { name: 'Grouped too', permission_set_group_id: @group.id } },
                                        as: :json
        assert_response :created
        assert_requests [[:create, PermissionForge::PermissionSet], [:add_set, @group]]

        @calls.clear
        patch "#{ROOT}/permission_sets/#{id_of(@grouped)}", params: { permission_set: { permission_set_group_id: other.id } },
                                                            as: :json
        assert_response :ok
        assert_requests [[:update, @grouped], [:add_set, other], [:remove_set, @group]]
      end

      test 'a refused :remove_set keeps the set in its group' do
        refuse(:remove_set)

        patch "#{ROOT}/permission_sets/#{id_of(@grouped)}", params: { permission_set: { permission_set_group_id: nil } },
                                                            as: :json

        assert_response :forbidden
        assert_equal @group.id, @grouped.reload.permission_set_group_id
      end

      test 'switching is_active on any record asks :toggle after :update' do
        allow_all
        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { is_active: false } }, as: :json
        patch "/permission_forge/api/permission_set_groups/#{id_of(@group)}", params: { permission_set_group: { is_active: false } },
                                                                              as: :json
        patch "#{ROOT}#{instance_exec(&RES)}", params: { resource: { is_active: false } }, as: :json
        patch "#{ROOT}#{instance_exec(&RES)}/fields/#{id_of(@email)}", params: { resource_field: { is_active: false } }, as: :json
        patch "#{ROOT}#{instance_exec(&RES)}/actions/#{id_of(@action)}", params: { resource_action: { is_active: false } }, as: :json
        patch "#{ROOT}#{instance_exec(&RES)}/rules/#{id_of(@rule)}", params: { permission_set_rule: { is_active: false } }, as: :json
        patch "#{ROOT}#{instance_exec(&SET)}/custom_permissions/#{id_of(@custom_permission)}",
              params: { permission_set_custom_permission: { is_active: false } }, as: :json

        toggled = @calls.filter_map { |action, record| record if action == :toggle }
        expected = [@set, @group, @resource, @email, @action, @rule, @custom_permission]
        assert_equal(expected.map { |r| [r.class, r.id] }, toggled.map { |r| [r.class, r.id] })
      end

      test 'is_active in every spelling the API reads asks :toggle exactly when it switches' do
        allow_all
        values = %w[false False FALSE 0 f off oFf OFF].map { |v| [v, false] } + %w[true TRUE 1 t on On].map { |v| [v, true] }

        values.each do |value, saved|
          @group.update_columns(is_active: !saved)
          @calls.clear
          patch "#{ROOT}/permission_set_groups/#{id_of(@group)}", params: { permission_set_group: { is_active: value } }, as: :json

          assert_response :ok
          assert_equal saved, @group.reload.is_active, value
          assert_equal %i[update toggle], @calls.map(&:first), value
        end
      end

      test 'an unchanged is_active asks no :toggle' do
        allow_all
        patch "#{ROOT}#{instance_exec(&RES)}/fields/#{id_of(@email)}", params: { resource_field: { is_active: true } }, as: :json

        assert_equal [:update], @calls.map(&:first)
      end

      test 'a refused :toggle leaves the record switched on' do
        refuse(:toggle)

        patch "#{ROOT}#{instance_exec(&RES)}/rules/#{id_of(@rule)}", params: { permission_set_rule: { is_active: false } }, as: :json

        assert_response :forbidden
        assert @rule.reload.is_active
      end

      test 'a custom permission row switched over the API hands the hook its stored row, read-only; a refused :toggle keeps it on' do
        refuse(:toggle)

        patch "#{ROOT}#{instance_exec(&SET)}/custom_permissions/#{id_of(@custom_permission)}",
              params: { permission_set_custom_permission: { is_active: false } }, as: :json

        assert_response :forbidden
        assert @custom_permission.reload.is_active
        assert_equal %i[update toggle], @calls.map(&:first)
        assert(@calls.all? { |_, record| record.readonly? && record.frozen? && record.is_active }, 'the stored row, never the assigned one')
      end

      test 'a create hands the hook a frozen copy: a hook that writes to it cannot change the stored row' do
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, _action, record|
          begin
            record.is_permitted = true
          rescue FrozenError
            nil
          end
          @calls << record
          true
        }

        post "#{ROOT}#{instance_exec(&RES)}/actions", params: { resource_action: { name: 'archive', is_permitted: false } }, as: :json

        assert_response :created
        assert @calls.first.frozen? && @calls.first.readonly?
        assert_not PermissionForge::ResourceAction.find_by!(resource: @resource, name: 'archive').is_permitted
      end

      {
        'a set clone' => -> { post "#{ROOT}/permission_sets/#{id_of(@grouped)}/clone", as: :json },
        'a group clone' => -> { post "#{ROOT}/permission_set_groups/#{id_of(@group)}/clone", as: :json }
      }.each do |name, request|
        test "#{name}: a hook that changes the source it receives changes nothing in the copy" do
          resource = create_resource(permission_set: @grouped, name: 'Customer', read_access: true)
          create_resource_field(resource: resource, name: 'email', read_access: true, mask_access: true, mask_strategy: 'email')
          PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, record|
            @calls << action
            sets = record.is_a?(PermissionForge::PermissionSetGroup) ? record.permission_sets.to_a : [record]
            sets.each { |set| set.resources.each { |r| r.resource_fields.each { |f| f.assign_attributes(edit_access: true, mask_access: false) } } }
            true
          }
          before = PermissionForge::PermissionSet.pluck(:id)

          instance_exec(&request)

          assert_response :created
          assert_includes @calls, :clone
          copy = PermissionForge::PermissionSet.where.not(id: before).sole
          assert_equal([['email', false, true, 'email']],
                       copy.resources.sole.resource_fields.map { |f| [f.name, f.edit_access, f.mask_access, f.mask_strategy] })
        end
      end

      test 'generate_fields: a raising hook raises' do
        PermissionForge.configuration.admin_change_authorization = ->(*) { raise ArgumentError, 'policy down' }

        assert_raises(ArgumentError) { post "#{ROOT}#{instance_exec(&RES)}/generate_fields", as: :json }
      end

      test 'an update that switches the mode also asks :switch_mode; a refusal changes nothing' do
        refuse(:switch_mode)

        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { is_muting: true, name: 'Renamed' } }, as: :json

        assert_response :forbidden
        assert_equal %i[update switch_mode], @calls.map(&:first)
        assert_equal [false, 'Sales rep'], [@set.reload.is_muting, @set.name]
        assert_audit_event('api.auth_failed', permission_set_id: @set.id, data: { 'action' => 'switch_mode' })
      end

      test 'an update that changes a condition also asks :change_conditions; an unchanged one does not' do
        allow_all

        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { allowed_hours_start: 9, allowed_hours_end: 17 } }, as: :json
        assert_response :ok
        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { allowed_hours_start: 9, is_muting: false } }, as: :json
        assert_response :ok

        assert_equal %i[update change_conditions update], @calls.map(&:first)
      end

      test 'a refusal by api_action_authorization never reaches the hook' do
        PermissionForge.configuration.api_action_authorization = ->(*) { false }
        refuse_all

        delete "#{ROOT}#{instance_exec(&SET)}", as: :json

        assert_response :forbidden
        assert_empty @calls
      end

      test 'a lock refuses before the hook is asked' do
        refuse_all
        @set.update!(is_editable: false)

        delete "#{ROOT}#{instance_exec(&SET)}", as: :json

        assert_response :forbidden
        assert_empty @calls
        assert_audit_event('admin.lock_refused', permission_set_id: @set.id)
      end

      test 'a raising hook raises and nothing changes' do
        PermissionForge.configuration.admin_change_authorization = ->(*) { raise ArgumentError, 'policy down' }
        before = rows

        assert_raises(ArgumentError) { delete "#{ROOT}#{instance_exec(&SET)}", as: :json }
        assert_equal before, rows
      end

      test 'without the hook the endpoints change as before; an assignment never asks it' do
        assert_nil PermissionForge.configuration.admin_change_authorization

        delete "#{ROOT}#{instance_exec(&RES)}/fields/#{id_of(@email)}", as: :json
        assert_response :no_content

        refuse_all
        post "#{ROOT}#{instance_exec(&SET)}/users", params: { user_id: create_user.id }, as: :json
        assert_response :created
        assert_empty @calls
      end

      private

      def id_of(record)
        record.public_send(PermissionForge.configuration.api_record_identifier)
      end

      def refuse_all(order = []) = refuse(*PermissionForge::ChangeAuthorization::ACTIONS, order:)

      def allow_all = refuse

      # Records every question; answers no to the actions listed.
      def refuse(*refused, order: [])
        calls = @calls
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, record|
          order << :admin_change_authorization
          calls << [action, record]
          !refused.include?(action)
        }
      end

      # Each asked [action, record] matches: a Class stands for a new
      # (unsaved, read-only) record of that class.
      def assert_requests(expected)
        assert_equal expected.map(&:first), @calls.map(&:first)
        expected.zip(@calls).each do |(_, want), (_, got)|
          if want.is_a?(Class)
            assert_instance_of want, got
            assert got.new_record? && got.readonly?, 'a create hands over a read-only copy of the new record'
          else
            assert_equal [want.class, want.id], [got.class, got.id]
          end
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
