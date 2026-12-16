# frozen_string_literal: true

require_relative 'admin_test_case'
require_relative '../tenancy/tenancy_test_helper'

module PermissionForge
  module Html
    # A custom permission row whose tenant is not its set's: the model
    # refuses it, so only a write past the model makes one. Home still
    # draws, and destroying the set removes the row too.
    class CustomPermissionsOtherTenantTest < AdminTestCase
      include PermissionForge::Tenancy::TenancyTestHelper

      TABLE = PermissionForge::PermissionSetCustomPermission
      KEY = 'reports.retired.view'

      setup do
        @other = Account.create!(name: 'Other tenant')
        PermissionForge.configure { |config| config.custom_permission KEY }
      end

      # A row stamped `row_tenant` for `set`, past the model (the tenant column is read-only).
      def mismatched_row(set, row_tenant)
        row = within(tenant_of(set)) { set.custom_permissions.create!(key: KEY) }
        TABLE.unscoped.where(id: row.id).update_all(account_id: row_tenant.id) # test setup: a write past the model
        row
      end

      def tenant_of(set) = Account.find(set.account_id)

      test 'Home draws a row nobody declares whose set this tenant cannot see, without a link to it' do
        foreign_set = within(@other) { create_permission_set(name: 'Foreign') }
        mismatched_row(foreign_set, Account.find(@set.account_id))
        PermissionForge.reset_custom_permissions!

        get pf('/')

        assert_response :success
        assert_includes CGI.unescapeHTML(response.body), I18n.t('permission_forge.home.custom_permissions_card.set_not_visible')
        item = PermissionForge::Admin::AttentionItems.new.undeclared_custom_permissions.sole
        assert_nil item.permission_set
        assert_equal false, item.grants_again?
      end

      test 'destroying a set removes the rows of another tenant that name it, each with its destroy event' do
        row = mismatched_row(@set, @other)

        delete pf("/permission_sets/#{@set.id}")

        assert_response :redirect
        assert_not PermissionForge::PermissionSet.unscoped.exists?(@set.id)
        assert_not TABLE.unscoped.exists?(row.id)
        assert PermissionForge::AuditEvent.unscoped.exists?(event: 'permission_set_custom_permission.destroyed', record_id: row.id.to_s)
      end
    end
  end
end
