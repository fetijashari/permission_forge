# frozen_string_literal: true

require 'test_helper'
require_relative 'change_authorization_api_test'

module PermissionForge
  module Api
    # config.admin_change_authorization declaring a fourth parameter, in the
    # JSON API: still after api_action_authorization and the editable lock,
    # then inside the save's own transaction after the save locked its rows,
    # with the same PendingChange the screens show for the same operation.
    class ChangeAuthorizationPendingApiTest < ActionDispatch::IntegrationTest
      ROOT = ChangeAuthorizationApiTest::ROOT
      CASES = ChangeAuthorizationApiTest::CASES
      SET = ChangeAuthorizationApiTest::SET
      RES = ChangeAuthorizationApiTest::RES
      SAVE_ASSIGNED = %w[id uuid created_at updated_at created_by_id updated_by_id].freeze

      setup do
        @set = create_permission_set(name: 'Sales rep')
        @resource = create_resource(permission_set: @set, read_access: true)
        @email = create_resource_field(resource: @resource, name: 'email', read_access: true)
        @action = create_resource_action(resource: @resource)
        @rule = create_permission_set_rule(permission_set: @set, resource: @resource, field_name: 'name', operator: 'equal',
                                           field_value: 'a')
        @group = create_permission_set_group(name: 'Ops')
        @grouped = create_permission_set(name: 'Grouped', permission_set_group: @group)
        PermissionForge.configure do |config|
          config.custom_permission 'reports.sales_dashboard.view'
          config.custom_permission 'reports.monthly.export'
        end
        @custom_permission = @set.custom_permissions.create!(key: 'reports.sales_dashboard.view')
        @order = []
        PermissionForge.configuration.api_action_authorization = ->(*) { @order << :api_action_authorization }
      end

      CASES.each do |site, (verb, path, params, requests)|
        test "#{site}: a hook with four parameters is asked inside the save, after the API's own checks" do
          asked = ask_pending

          public_send(verb, "#{ROOT}#{instance_exec(&path)}", params: instance_exec(&params), as: :json)

          assert_includes [200, 201, 204], response.status, response.body
          assert_equal instance_exec(&requests).map(&:first), asked.map(&:first)
          assert_equal %i[api_action_authorization admin_change_authorization], @order.uniq
          assert(asked.all? { |(_, change, in_transaction)| change.locked? && in_transaction })
        end

        test "#{site}: a three-parameter hook's refusal is recorded from the request's records, as before" do
          sql = []
          answered = nil
          PermissionForge.configuration.admin_change_authorization = lambda { |_controller, _action, _record|
            answered = sql.size
            false
          }
          watch = ->(*, payload) { sql << payload[:sql] unless payload[:name] == 'SCHEMA' || payload[:cached] }
          ActiveSupport::Notifications.subscribed(watch, 'sql.active_record') do
            public_send(verb, "#{ROOT}#{instance_exec(&path)}", params: instance_exec(&params), as: :json)
          end
          # MySQL quotes table names with backticks, PostgreSQL and SQLite with double quotes.
          written = sql.index { |statement| statement.match?(/\AINSERT INTO [`"]?#{PermissionForge::AuditEvent.table_name}\b/) }

          assert_response :forbidden
          assert answered, 'the hook was asked'
          assert written, 'the refusal was recorded'
          reads = sql[answered...written].grep(/\ASELECT/i).map { |statement| statement[/\ASELECT .*? FROM [`"]?(\w+)/, 1] }
          # The event of a stored rule names its set, which the request has not loaded.
          stored_rule = %w[permission_set_rules#update permission_set_rules#destroy].include?(site)
          assert_equal stored_rule ? [PermissionForge::PermissionSet.table_name] : [], reads
        end
      end

      test 'one operation shows the hook the same pending change in the screens and in the API' do
        api = ask_pending
        patch "#{ROOT}/permission_set_groups/#{id_of(@group)}", params: { permission_set_group: { name: 'Renamed' } }, as: :json
        assert_response :success
        @group.reload.update!(name: 'Ops')
        html = ask_pending
        with_forgery_protection_off { patch "/permission_forge/groups/#{@group.id}", params: { group: { name: 'Renamed' } } }

        assert_equal api.map(&:first), html.map(&:first)
        assert_equal said(api), said(html)
        assert_equal [%w[name Ops Renamed]], said(api).first.last
      end

      {
        'a group' => [-> { "/permission_set_groups/#{id_of(@group)}" }, -> { { permission_set_group: { name: 'Never stored' } } },
                      -> { @group }],
        'a set' => [SET, -> { { permission_set: { name: 'Never stored' } } }, -> { @set }]
      }.each do |what, (path, params, record)|
        test "a refused rename of #{what} is recorded under its stored name, with three parameters and with four" do
          stored = instance_exec(&record).name
          labels = [->(_c, action, _r) { action != :update }, ->(_c, action, _r, _change) { action != :update }].map do |hook|
            PermissionForge.configuration.admin_change_authorization = hook
            patch "#{ROOT}#{instance_exec(&path)}", params: instance_exec(&params), as: :json

            assert_response :forbidden
            assert_equal stored, instance_exec(&record).reload.name
            PermissionForge::AuditEvent.unscoped.where(event: 'api.auth_failed').order(:id).last.record_label
          end

          assert_equal [stored, stored], labels
        end
      end

      test 'a refusal with a reason from a hook asked inside the save: the 403 carries it and the event its code' do
        asked_in = []
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, _action, _record, change|
          asked_in << change.locked?
          PermissionForge.refusal(:frozen_week, message: 'No changes this week.')
        }

        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { name: 'Never stored' } }, as: :json

        assert_response :forbidden
        assert_equal 'No changes this week.', response.parsed_body.dig('error', 'messages')
        assert_equal [true], asked_in
        assert_equal 'Sales rep', @set.reload.name
        refusal = PermissionForge::AuditEvent.unscoped.where(event: 'api.auth_failed').sole
        assert_equal 'frozen_week', refusal.data['refusal_code']
      end

      test 'a row the hook wrote stays when the save answers 422' do
        create_permission_set(name: 'Taken')
        written = []
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, _action, _record, _change|
          written << Supplier.create!(name: 'Written by the hook')
          true
        }

        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { name: 'Taken' } }, as: :json

        assert_response :unprocessable_entity
        assert_equal 'Sales rep', @set.reload.name
        assert_equal 1, written.size, 'the hook was asked'
        assert Supplier.exists?(written.first.id)
      end

      test 'a lock refuses before a hook with four parameters is asked' do
        asked = ask_pending
        @set.update!(is_editable: false)

        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { description: 'wider' } }, as: :json

        assert_response :forbidden
        assert_empty asked
        assert_equal 'A test permission set', @set.reload.description
      end

      test 'a refusal by api_action_authorization never reaches a hook with four parameters' do
        asked = ask_pending
        PermissionForge.configuration.api_action_authorization = ->(*) { false }

        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { description: 'wider' } }, as: :json

        assert_response :forbidden
        assert_empty asked
        assert_equal 'A test permission set', @set.reload.description
      end

      test 'a set locked after the first look is refused under the lock, and the hook is not asked' do
        asked = ask_pending
        set_id = @set.id
        original = PermissionForge::Admin::ChangeSave.instance_method(:lock)
        replace_method(PermissionForge::Admin::ChangeSave, :lock) do |requests|
          PermissionForge::PermissionSet.where(id: set_id).update_all(is_editable: false)
          original.bind_call(self, requests)
        end

        patch "#{ROOT}#{instance_exec(&SET)}", params: { permission_set: { description: 'wider' } }, as: :json

        assert_response :forbidden
        assert_empty asked
        assert_equal 'A test permission set', @set.reload.description
      ensure
        replace_method(PermissionForge::Admin::ChangeSave, :lock, original) if original
      end

      private

      def id_of(record)
        record.public_send(PermissionForge.configuration.api_record_identifier)
      end

      # A four-parameter hook that answers yes and records [action, change,
      # whether a transaction was open].
      def ask_pending
        asked = []
        order = @order
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, _record, change|
          order << :admin_change_authorization
          asked << [action, change, !PermissionForge::OpenTransaction.current.nil?]
          true
        }
        asked
      end

      # What each question said: the action, the pending copy's values and
      # the listed changes.
      def said(asked)
        asked.map do |(action, change)|
          [action, change.pending.attributes.except(*SAVE_ASSIGNED),
           change.changes.map { |entry| [entry.attribute, entry.from, entry.to] }]
        end
      end

      def with_forgery_protection_off
        old = ActionController::Base.allow_forgery_protection
        ActionController::Base.allow_forgery_protection = false
        yield
      ensure
        ActionController::Base.allow_forgery_protection = old
      end
    end

    # Every test of ChangeAuthorizationApiTest again, with a hook that
    # declares a fourth parameter: the same questions, in the same order,
    # after the same checks, with the same answers.
    class ChangeAuthorizationApiFourParametersTest < ChangeAuthorizationApiTest
      private

      def refuse(*refused, order: [])
        calls = @calls
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, record, change|
          raise ArgumentError, 'no pending change' unless change.is_a?(PermissionForge::PendingChange)

          order << :admin_change_authorization
          calls << [action, record]
          !refused.include?(action)
        }
      end
    end
  end
end
