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
                  PermissionSetUser PermissionSetGroupUser].freeze

      SET = -> { "/permission_sets/#{id_of(@set)}" }
      RES = -> { "#{instance_exec(&SET)}/resources/#{id_of(@resource)}" }

      # site => [verb, path, params, action the hook is asked, the record it gets]
      CASES = {
        'permission_sets#create' => [:post, -> { '/permission_sets' }, -> { { permission_set: { name: 'API set' } } },
                                     :create, -> { PermissionForge::PermissionSet }],
        'permission_sets#update' => [:patch, SET, -> { { permission_set: { description: 'wider' } } }, :update, -> { @set }],
        'permission_sets#destroy' => [:delete, SET, -> { {} }, :destroy, -> { @set }],
        'permission_sets#clone' => [:post, -> { "#{instance_exec(&SET)}/clone" }, -> { {} }, :clone, -> { @set }],
        'resources#create' => [:post, -> { "#{instance_exec(&SET)}/resources" }, -> { { resource: { name: 'Supplier' } } },
                               :create, -> { PermissionForge::Resource }],
        'resources#update' => [:patch, RES, -> { { resource: { delete_access: true } } }, :update, -> { @resource }],
        'resources#destroy' => [:delete, RES, -> { {} }, :destroy, -> { @resource }],
        'resources#generate_fields' => [:post, -> { "#{instance_exec(&RES)}/generate_fields" }, -> { { grant_all: true } },
                                        :generate_fields, -> { @resource }],
        'resource_fields#create' => [:post, -> { "#{instance_exec(&RES)}/fields" }, -> { { resource_field: { name: 'phone' } } },
                                     :create, -> { PermissionForge::ResourceField }],
        'resource_fields#update' => [:patch, -> { "#{instance_exec(&RES)}/fields/#{id_of(@email)}" },
                                     -> { { resource_field: { label: 'Wider' } } }, :update, -> { @email }],
        'resource_fields#destroy' => [:delete, -> { "#{instance_exec(&RES)}/fields/#{id_of(@email)}" }, -> { {} },
                                      :destroy, -> { @email }],
        'resource_actions#create' => [:post, -> { "#{instance_exec(&RES)}/actions" }, -> { { resource_action: { name: 'archive' } } },
                                      :create, -> { PermissionForge::ResourceAction }],
        'resource_actions#update' => [:patch, -> { "#{instance_exec(&RES)}/actions/#{id_of(@action)}" },
                                      -> { { resource_action: { label: 'Wider' } } }, :update, -> { @action }],
        'resource_actions#destroy' => [:delete, -> { "#{instance_exec(&RES)}/actions/#{id_of(@action)}" }, -> { {} },
                                       :destroy, -> { @action }],
        'permission_set_rules#create' => [:post, -> { "#{instance_exec(&RES)}/rules" },
                                          -> { { permission_set_rule: { name: 'Mine', field_name: 'name', operator: 'equal', field_value: 'x' } } },
                                          :create, -> { PermissionForge::PermissionSetRule }],
        'permission_set_rules#update' => [:patch, -> { "#{instance_exec(&RES)}/rules/#{id_of(@rule)}" },
                                          -> { { permission_set_rule: { field_value: 'y' } } }, :update, -> { @rule }],
        'permission_set_rules#destroy' => [:delete, -> { "#{instance_exec(&RES)}/rules/#{id_of(@rule)}" }, -> { {} },
                                           :destroy, -> { @rule }],
        'permission_set_groups#create' => [:post, -> { '/permission_set_groups' }, -> { { permission_set_group: { name: 'G' } } },
                                           :create, -> { PermissionForge::PermissionSetGroup }],
        'permission_set_groups#update' => [:patch, -> { "/permission_set_groups/#{id_of(@group)}" },
                                           -> { { permission_set_group: { name: 'Renamed' } } }, :update, -> { @group }],
        'permission_set_groups#destroy' => [:delete, -> { "/permission_set_groups/#{id_of(@group)}" }, -> { {} },
                                            :destroy, -> { @group }],
        'permission_set_groups#clone' => [:post, -> { "/permission_set_groups/#{id_of(@group)}/clone" }, -> { {} },
                                          :clone, -> { @group }]
      }.freeze

      NOT_ASKED = {
        'permission_set_users#create' => 'api_assignment_authorization, then admin_assignment_authorization',
        'permission_set_users#destroy' => 'api_assignment_authorization, then admin_assignment_authorization',
        'permission_set_users#bulk' => 'api_assignment_authorization, then admin_assignment_authorization',
        'permission_set_group_users#create' => 'api_assignment_authorization, then admin_assignment_authorization',
        'permission_set_group_users#destroy' => 'api_assignment_authorization, then admin_assignment_authorization',
        'unmatched_routes#show' => 'the JSON 404 envelope; changes nothing'
      }.freeze

      setup do
        @set = create_permission_set(name: 'Sales rep')
        @resource = create_resource(permission_set: @set, read_access: true)
        @email = create_resource_field(resource: @resource, name: 'email', read_access: true)
        @action = create_resource_action(resource: @resource)
        @rule = create_permission_set_rule(permission_set: @set, resource: @resource, field_name: 'name', operator: 'equal',
                                           field_value: 'a')
        @group = create_permission_set_group(name: 'Ops')
        @calls = []
      end

      test 'every mutating API route either asks admin_change_authorization or says why not' do
        sites = PermissionForge::Engine.routes.routes.filter_map do |route|
          controller = route.defaults[:controller].to_s
          next if route.verb.blank? || route.verb == 'GET' || !controller.start_with?('permission_forge/api/')

          "#{controller.delete_prefix('permission_forge/api/')}##{route.defaults[:action]}"
        end.uniq

        assert_empty sites - CASES.keys - NOT_ASKED.keys, 'classify the route in CASES (and ask the hook) or NOT_ASKED'
        assert_empty (CASES.keys + NOT_ASKED.keys) - sites, 'a stale entry'
      end

      CASES.each do |site, (verb, path, params, action, record)|
        test "#{site} asks admin_change_authorization #{action.inspect} after api_action_authorization; a refusal is a 403" do
          order = []
          PermissionForge.configuration.api_action_authorization = ->(*) { order << :api_action_authorization }
          refuse_all(order)
          before = rows
          events = PermissionForge::AuditEvent.unscoped.count

          public_send(verb, "#{ROOT}#{instance_exec(&path)}", params: instance_exec(&params), as: :json)

          assert_response :forbidden
          assert_equal({ 'status' => 403, 'messages' => I18n.t('permission_forge.api.errors.change_not_authorized') },
                       response.parsed_body['error'])
          assert_equal %i[api_action_authorization admin_change_authorization], order
          assert_equal [action], @calls.map(&:first)
          expected = instance_exec(&record)
          expected.is_a?(Class) ? assert_instance_of(expected, @calls.first.last) : assert_equal(expected, @calls.first.last)
          assert_equal before, rows, 'no row changed'
          assert_equal events + 1, PermissionForge::AuditEvent.unscoped.count, 'one event: the refusal'
          event = PermissionForge::AuditEvent.unscoped.order(:id).last
          assert_equal ['api.auth_failed', 'change_not_authorized', 'admin_change_authorization', action.to_s],
                       [event.event, *event.data.values_at('reason', 'hook', 'action')]
        end
      end

      test 'an update that switches the mode also asks :switch_mode; a refusal changes nothing' do
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, _record|
          @calls << action
          action != :switch_mode
        }

        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { is_muting: true, name: 'Renamed' } }, as: :json

        assert_response :forbidden
        assert_equal %i[update switch_mode], @calls
        assert_equal [false, 'Sales rep'], [@set.reload.is_muting, @set.name]
        assert_audit_event('api.auth_failed', permission_set_id: @set.id, data: { 'action' => 'switch_mode' })
      end

      test 'an update that changes a condition also asks :change_conditions; an unchanged one does not' do
        PermissionForge.configuration.admin_change_authorization = ->(_c, action, _r) { @calls << action }

        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { allowed_hours_start: 9, allowed_hours_end: 17 } }, as: :json
        assert_response :ok
        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { allowed_hours_start: 9, is_muting: false } }, as: :json
        assert_response :ok

        assert_equal %i[update change_conditions update], @calls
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

      def refuse_all(order = [])
        calls = @calls
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, record|
          order << :admin_change_authorization
          calls << [action, record]
          false
        }
      end

      def rows
        MODELS.to_h do |name|
          [name, "PermissionForge::#{name}".constantize.unscoped.order(:id).map(&:attributes)]
        end
      end
    end
  end
end
