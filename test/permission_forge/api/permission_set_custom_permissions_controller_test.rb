# frozen_string_literal: true

require 'test_helper'

module PermissionForge
  module Api
    # The custom permissions of a set over the JSON API, and the keys the
    # application declares.
    class PermissionSetCustomPermissionsControllerTest < ActionDispatch::IntegrationTest
      KEY = 'reports.sales_dashboard.view'
      EXPORT = 'reports.monthly.export'
      TABLE = PermissionForge::PermissionSetCustomPermission

      setup do
        PermissionForge.configure do |config|
          config.custom_permission KEY, label: 'Sales dashboard', description: 'Open the dashboard', category: 'Reports'
          config.custom_permission EXPORT
        end
        @set = create_permission_set(name: 'Reporting')
        @user = create_user
        create_permission_set_user(user: @user, permission_set: @set)
      end

      def base = "/permission_forge/api/permission_sets/#{@set.uuid}/custom_permissions"
      def json = JSON.parse(response.body)

      test 'GET index lists the set\'s rows by key, orphans included, and no other set\'s' do
        @set.custom_permissions.create!(key: KEY)
        @set.custom_permissions.create!(key: EXPORT, is_active: false)
        create_permission_set(name: 'Other').custom_permissions.create!(key: KEY)

        get base

        assert_response :ok
        assert_equal([[EXPORT, false], [KEY, true]], json['data'].map { |row| row.values_at('key', 'is_active') })
        assert_equal [@set.uuid], json['data'].map { |row| row['permission_set_uuid'] }.uniq
      end

      test 'POST create adds a declared key and the holder holds it at once' do
        assert_not User.find(@user.id).custom_permission?(KEY)

        post base, params: { permission_set_custom_permission: { key: KEY } }, as: :json

        assert_response :created
        assert_equal [KEY, true], json['data'].values_at('key', 'is_active')
        assert User.find(@user.id).custom_permission?(KEY)
      end

      test 'POST create reads the body section permission_set_custom_permission only' do
        assert_no_difference -> { TABLE.count } do
          post base, params: { custom_permission: { key: KEY } }, as: :json
        end

        assert_response :unprocessable_entity
        assert json.dig('error', 'messages', 'permission_set_custom_permission').present?
      end

      test 'POST create refuses a key nobody declares, a malformed one and a second row of a key, each a 422' do
        @set.custom_permissions.create!(key: KEY)

        assert_no_difference -> { TABLE.count } do
          post base, params: { permission_set_custom_permission: { key: 'reports.nobody.view' } }, as: :json
          assert_response :unprocessable_entity
          assert json.dig('error', 'messages', 'key').present?

          post base, params: { permission_set_custom_permission: { key: 'Not A Key' } }, as: :json
          assert_response :unprocessable_entity

          post base, params: { permission_set_custom_permission: { key: KEY } }, as: :json
          assert_response :unprocessable_entity
        end
      end

      test 'POST create reads each attribute in its shape: a list, an object or a number is a 422 keyed by it' do
        [{ key: [KEY] }, { key: { a: KEY } }, { key: 5 }, { key: KEY, is_active: 'maybe' }].each do |attrs|
          assert_no_difference -> { TABLE.count } do
            post base, params: { permission_set_custom_permission: attrs }, as: :json
          end
          assert_response :unprocessable_entity, attrs.inspect
          assert_equal [attrs.keys.last.to_s], json.dig('error', 'messages').keys, attrs.inspect
        end
        post base, params: { permission_set_custom_permission: 'x' }, as: :json
        assert_response :unprocessable_entity
      end

      test 'DELETE destroy removes the row and the holder no longer holds the key' do
        row = @set.custom_permissions.create!(key: KEY)
        assert User.find(@user.id).custom_permission?(KEY)

        delete "#{base}/#{row.uuid}"

        assert_response :no_content
        assert_not TABLE.exists?(row.id)
        assert_not User.find(@user.id).custom_permission?(KEY)
      end

      test 'PATCH update switches is_active, audited, and the holder follows at once' do
        row = @set.custom_permissions.create!(key: KEY)

        patch "#{base}/#{row.uuid}", params: { permission_set_custom_permission: { is_active: false } }, as: :json

        assert_response :ok
        assert_equal [KEY, false], json['data'].values_at('key', 'is_active')
        assert_not row.reload.is_active
        assert_not User.find(@user.id).custom_permission?(KEY)
        event = PermissionForge::AuditEvent.unscoped.where(event: 'permission_set_custom_permission.updated').sole
        assert_equal row.id.to_s, event.record_id
      end

      test 'PATCH update never changes the key: another key is a 422, the row\'s own is accepted' do
        row = @set.custom_permissions.create!(key: KEY, is_active: false)

        patch "#{base}/#{row.uuid}", params: { permission_set_custom_permission: { key: EXPORT, is_active: true } }, as: :json

        assert_response :unprocessable_entity
        assert json.dig('error', 'messages', 'key').present?
        assert_equal [KEY, false], row.reload.slice(:key, :is_active).values

        patch "#{base}/#{row.uuid}", params: { permission_set_custom_permission: { key: KEY, is_active: true } }, as: :json

        assert_response :ok
        assert row.reload.is_active
      end

      test 'PATCH update reads is_active in its shape: a list or an object is a 422 keyed by it' do
        row = @set.custom_permissions.create!(key: KEY)

        [[1], { 'on' => true }].each do |value|
          patch "#{base}/#{row.uuid}", params: { permission_set_custom_permission: { is_active: value } }, as: :json

          assert_response :unprocessable_entity
          assert json.dig('error', 'messages', 'is_active').present?, value.inspect
        end
        assert row.reload.is_active
      end

      test 'a locked set refuses a create, an update and a destroy with the 403 envelope' do
        row = @set.custom_permissions.create!(key: KEY)
        @set.update!(is_editable: false)

        post base, params: { permission_set_custom_permission: { key: EXPORT } }, as: :json
        assert_response :forbidden
        patch "#{base}/#{row.uuid}", params: { permission_set_custom_permission: { is_active: false } }, as: :json
        assert_response :forbidden
        delete "#{base}/#{row.uuid}"
        assert_response :forbidden
        assert_equal [[KEY, true]], @set.custom_permissions.pluck(:key, :is_active)
      end

      test 'without the table every endpoint of a set answers 503; the declared keys still answer' do
        skip 'needs DDL that rolls back with the test (MySQL commits it)' unless TABLE.connection.supports_ddl_transactions?

        TABLE.connection.drop_table(TABLE.table_name)
        TABLE.reset_column_information

        get base
        assert_response :service_unavailable
        assert_equal I18n.t('permission_forge.api.errors.custom_permissions_unavailable'), json.dig('error', 'messages')
        post base, params: { permission_set_custom_permission: { key: KEY } }, as: :json
        assert_response :service_unavailable

        get '/permission_forge/api/custom_permission_keys'
        assert_response :ok
      ensure
        TABLE.reset_column_information
      end

      test 'GET /custom_permission_keys lists the declared keys in declaration order, with label, description and category' do
        get '/permission_forge/api/custom_permission_keys'

        assert_response :ok
        assert_equal [
          { 'key' => KEY, 'label' => 'Sales dashboard', 'description' => 'Open the dashboard', 'category' => 'Reports' },
          { 'key' => EXPORT, 'label' => EXPORT, 'description' => nil, 'category' => nil }
        ], json['data']
      end

      test 'GET /custom_permission_keys with nothing declared is an empty list' do
        PermissionForge.reset_custom_permissions!

        get '/permission_forge/api/custom_permission_keys'

        assert_response :ok
        assert_equal [], json['data']
      end

      test 'GET /custom_permission_keys pages the keys like every list; the old path is no endpoint' do
        get '/permission_forge/api/custom_permission_keys', params: { page: 2, per_page: 1 }

        assert_response :ok
        assert_equal([EXPORT], json['data'].map { |entry| entry['key'] })
        assert_equal({ 'page' => 2, 'per_page' => 1, 'total_count' => 2 }, json.dig('meta', 'pagination'))

        get '/permission_forge/api/custom_permissions'
        assert_response :not_found
      end
    end
  end
end
