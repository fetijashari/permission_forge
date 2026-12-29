# frozen_string_literal: true

require 'test_helper'
require_relative 'tenancy_test_helper'

module PermissionForge
  module Tenancy
    # The lifted-rules list on the Remove and bulk revoke confirmations across
    # tenants: a tenant's pages name that tenant's rules only.
    class TenantLiftedRulesIsolationTest < ActionDispatch::IntegrationTest
      include TenancyTestHelper

      ROOT = '/permission_forge'
      LIFTED = '[data-pf-lifted-rules]'

      setup do
        @old_forgery = ActionController::Base.allow_forgery_protection
        ActionController::Base.allow_forgery_protection = false
        @tenant_a = Account.create!(name: 'Tenant A')
        @tenant_b = Account.create!(name: 'Tenant B')
        @user = create_user(name: 'Ana Krasniqi', email: 'ana@acme.test')
        within(@tenant_a) do
          @set_a = create_permission_set(name: 'Alphaset')
          @resource_a = create_resource(permission_set: @set_a, name: 'Customer')
          @rule_a = create_permission_set_rule(permission_set: @set_a, resource: @resource_a, name: 'Alpha rule')
          @assignment_a = create_permission_set_user(user: @user, permission_set: @set_a)
        end
        within(@tenant_b) do
          @set_b = create_permission_set(name: 'Bravoset')
          @resource_b = create_resource(permission_set: @set_b, name: 'Customer')
          @rule_b = create_permission_set_rule(permission_set: @set_b, resource: @resource_b, name: 'Bravo secret rule')
          @assignment_b = create_permission_set_user(user: @user, permission_set: @set_b)
        end
        ActsAsTenant.test_tenant = @tenant_a
      end

      teardown do
        ActionController::Base.allow_forgery_protection = @old_forgery
        ActsAsTenant.test_tenant = nil
      end

      def pf(path) = "#{ROOT}#{path}"
      def items = css_select("#{LIFTED} li").map { |item| item.text.squish }

      test 'the confirmations of tenant A name tenant A rules only' do
        get pf("/assignments/#{@assignment_a.id}/remove")
        assert_response :success
        assert_equal 1, items.size
        assert_includes items.first, 'Alpha rule'
        assert_not_includes response.body, 'Bravo secret rule'

        get pf("/permission_sets/#{@set_a.id}/bulk_assignment/revoke?user_ids[]=#{@user.id}")
        assert_equal 1, items.size
        assert_not_includes response.body, 'Bravo secret rule'
      end

      test 'another tenant assignment or set is not found through either confirmation' do
        assert_raises(ActiveRecord::RecordNotFound) { get pf("/assignments/#{@assignment_b.id}/remove") }
        assert_raises(ActiveRecord::RecordNotFound) { get pf("/permission_sets/#{@set_b.id}/bulk_assignment/revoke?user_ids[]=#{@user.id}") }
      end

      # A rule row of tenant B pointed at tenant A's Resource (written past the
      # model): what the engine builds for tenant A and what the confirmation
      # lists agree, and tenant B's name stays out of tenant A's page.
      test 'a rule row of another tenant hung on this tenant\'s Resource is neither applied nor named' do
        @rule_b.update_columns(resource_id: @resource_a.id)

        get pf("/assignments/#{@assignment_a.id}/remove")
        assert_response :success
        assert_not_includes response.body, 'Bravo secret rule'
        within(@tenant_a) do
          listed = PermissionForge::Admin::LiftedRules.for(PermissionForge::PermissionSet.find(@set_a.id)).map(&:name)
          sets = PermissionForge::PermissionSet.where(id: @set_a.id)
          data = PermissionForge::Services::PermissionHashBuilder.call(user: @user, permission_sets: sets)
          applied = data[:resources].values.flat_map { |entry| entry[:permission_set_rules].map { |rule| rule[:name] } }
          assert_equal applied.sort, listed.sort, 'the confirmation lists the rules the engine applies'
        end
      end
    end
  end
end
