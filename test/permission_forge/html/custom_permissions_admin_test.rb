# frozen_string_literal: true

require_relative 'admin_test_case'

module PermissionForge
  module Html
    # What the admin shows of custom permissions without editing them: Home
    # lists the rows whose key nobody declares any more, a person's
    # Effective access lists the keys they hold or are blocked from, a set's
    # Audit trail filters on them, and a key is labelled as declared (an
    # orphan by its key). Nothing fails while the table is missing.
    class CustomPermissionsAdminTest < AdminTestCase
      KEY = 'reports.sales_dashboard.view'
      EXPORT = 'reports.monthly.export'

      setup do
        PermissionForge.configure do |config|
          config.custom_permission KEY, label: 'View the sales dashboard'
          config.custom_permission EXPORT
        end
      end

      # Rows on the sets with EXPORT, then EXPORT no longer declared.
      def orphans_on(*sets)
        sets.each { |set| set.custom_permissions.create!(key: EXPORT) }
        PermissionForge.reset_custom_permissions!
        PermissionForge.configure { |config| config.custom_permission KEY, label: 'View the sales dashboard' }
      end

      test 'Home lists each row nobody declares, says whether it would grant again, and links to its set' do
        orphans_on(@set, create_permission_set(name: 'Lockdown', is_muting: true))

        get pf('/')

        assert_response :success
        assert_select '#pf-card-custom-permissions', text: I18n.t('permission_forge.home.custom_permissions_card.title')
        assert_select '#pf-card-custom-permissions ~ .pf-count-pill', text: '2'
        body = CGI.unescapeHTML(response.body)
        assert_includes body, I18n.t('permission_forge.home.custom_permissions_card.grants_again')
        assert_includes body, I18n.t('permission_forge.home.custom_permissions_card.inert')
        assert_includes body, '1 person has this set.'
        assert_select "a[href='#{pf("/permission_sets/#{@set.id}")}']", text: I18n.t('permission_forge.home.custom_permissions_card.open')
        assert_equal 2, PermissionForge::Admin::AttentionItems.new.undeclared_custom_permissions.size
        assert_no_missing_translations
      end

      test 'Home draws no custom permissions card when every row is declared, or there is none' do
        @set.custom_permissions.create!(key: KEY)

        get pf('/')

        assert_response :success
        assert_select '#pf-card-custom-permissions', count: 0
      end

      test 'Home and the attention count work without the table' do
        skip 'needs DDL that rolls back with the test (MySQL commits it)' unless ActiveRecord::Base.connection.supports_ddl_transactions?

        orphans_on(@set)
        table = PermissionForge::PermissionSetCustomPermission
        table.connection.drop_table(table.table_name)
        table.reset_column_information

        get pf('/')

        assert_response :success
        assert_select '#pf-card-custom-permissions', count: 0
        assert_empty PermissionForge::Admin::AttentionItems.new.undeclared_custom_permissions
      ensure
        table&.reset_column_information
      end

      test 'Effective access lists the keys a person holds or is blocked from, with the sets that decide' do
        @set.custom_permissions.create!(key: KEY)
        @set.custom_permissions.create!(key: EXPORT)
        lockdown = create_permission_set(name: 'Lockdown', is_muting: true)
        create_permission_set_user(user: @ana, permission_set: lockdown)
        lockdown.custom_permissions.create!(key: EXPORT)

        get pf("/people/#{@ana.id}"), params: { tab: 'effective' }

        assert_response :success
        assert_select '#pf-eff-custom', text: I18n.t('permission_forge.people.effective_tab.custom_permissions')
        body = CGI.unescapeHTML(response.body)
        assert_includes body, 'View the sales dashboard'
        assert_includes body, %(<code class="pf-mono-key">#{KEY}</code>)
        assert_includes body, 'Granted by Sales rep.'
        assert_includes body, 'Granted by Sales rep, but Lockdown takes it away.'
        assert_no_missing_translations
      end

      test 'a person with only custom permissions is not told they have no access' do
        set = create_permission_set(name: 'Dashboards only')
        create_permission_set_user(user: @bo, permission_set: set)
        set.custom_permissions.create!(key: KEY)

        get pf("/people/#{@bo.id}"), params: { tab: 'effective' }

        assert_response :success
        assert_select '#pf-eff-custom'
        assert_not_includes CGI.unescapeHTML(response.body), I18n.t('permission_forge.people.access_tab.empty', name: 'Bo')
      end

      test "a set's audit trail filters on custom permissions" do
        PermissionForge.configuration.audit_trail_enabled = true
        @set.custom_permissions.create!(key: KEY)

        get pf("/permission_sets/#{@set.id}"), params: { tab: 'audit', type: 'custom_permission' }

        assert_response :success
        assert_select "#pf-audit-type option[value='custom_permission'][selected]", text: 'Custom permission'
        assert_includes CGI.unescapeHTML(response.body), 'View the sales dashboard'
        entries = PermissionForge::Admin::AuditTrail.new.for_permission_set(@set, type: 'custom_permission')
        assert_equal ['custom_permission'], entries.map(&:type).uniq

        get pf("/permission_sets/#{@set.id}.csv"), params: { tab: 'audit', type: 'custom_permission' }
        assert_response :success
        assert_includes response.body, "Custom permission,#{KEY},Sales rep"
      end

      test 'a key is labelled as declared, as host data; a key without a label or nobody declares by itself' do
        view = PermissionForge::PermissionSetsController.new.view_context

        assert_equal '<span data-pf-host-data="true">View the sales dashboard</span>', view.pf_custom_permission_label(KEY)
        assert_equal %(<code class="pf-mono-key">#{EXPORT}</code>), view.pf_custom_permission_label(EXPORT)
        assert_equal '<code class="pf-mono-key">reports.gone.view</code>', view.pf_custom_permission_label('reports.gone.view')
      end
    end
  end
end
