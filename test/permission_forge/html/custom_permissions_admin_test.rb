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
      TABLE = PermissionForge::PermissionSetCustomPermission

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
        assert_select "a[href='#{pf("/permission_sets/#{@set.id}")}?tab=custom_permissions']",
                      text: I18n.t('permission_forge.home.custom_permissions_card.open')
        assert_includes body, 'purge_orphans', 'the card names both ways to remove them'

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
        text = Nokogiri::HTML(response.body).text.squish
        assert_includes text, 'Granted by Sales rep.'
        assert_includes text, 'Granted by Sales rep, but Lockdown takes it away.'
        assert_select "section[aria-labelledby='pf-eff-custom'] [data-pf-host-data]", text: 'Lockdown'
        assert_no_missing_translations
      end

      test 'Effective access names the muting sets of a key no set grants' do
        lockdown = create_permission_set(name: 'Lockdown', is_muting: true)
        create_permission_set_user(user: @bo, permission_set: lockdown)
        lockdown.custom_permissions.create!(key: EXPORT)

        get pf("/people/#{@bo.id}"), params: { tab: 'effective' }

        assert_response :success
        text = Nokogiri::HTML(response.body).css("section[aria-labelledby='pf-eff-custom']").text.squish
        assert_includes text, 'No Permission Set grants it; Lockdown would take it away.'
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

      # --- the set's Custom permissions tab ---------------------------------

      test 'the tab lists every declared key as a switch of the set form, on where the set holds an active row' do
        @set.custom_permissions.create!(key: KEY)

        get pf("/permission_sets/#{@set.id}"), params: { tab: 'custom_permissions' }

        assert_response :success
        assert_select "input[type=checkbox][name='pf[custom_permissions][#{KEY}]'][form='pf-set-form'][checked]"
        assert_select "input[type=checkbox][name='pf[custom_permissions][#{EXPORT}]']:not([checked])"
        assert_select "input[type=hidden][name='pf[custom_permissions][#{EXPORT}]'][value='0']"
        assert_includes CGI.unescapeHTML(response.body), I18n.t('permission_forge.permission_sets.custom_permissions_tab.intro')
        assert_no_missing_translations
      end

      test 'each switch is named by its visible label alone (WCAG 2.5.3)' do
        get pf("/permission_sets/#{@set.id}"), params: { tab: 'custom_permissions' }

        assert_select 'input[role=switch][aria-label]', count: 0
        id = "pf-cp-#{KEY.tr('.', '-')}"
        assert_select "input[role=switch][id='#{id}'][name='pf[custom_permissions][#{KEY}]']"
        assert_select "label[for='#{id}']", text: /View the sales dashboard/
      end

      test 'Review and save lists the switches, and saving creates or switches the rows' do
        row = @set.custom_permissions.create!(key: KEY)
        params = { pf: { custom_permissions: { KEY => '0', EXPORT => '1', 'reports.nobody.view' => '1' } } }

        post pf("/permission_sets/#{@set.id}/review"), params: params
        assert_response :success
        body = CGI.unescapeHTML(response.body)
        assert_includes body, 'Custom permission View the sales dashboard no longer granted'
        assert_includes body, "Custom permission #{EXPORT} granted"

        patch pf("/permission_sets/#{@set.id}/apply"), params: params
        assert_response :redirect
        assert_not row.reload.is_active
        assert_equal [EXPORT, KEY], @set.custom_permissions.order(:key).pluck(:key)
        assert_equal %w[permission_set_custom_permission.created permission_set_custom_permission.updated].sort,
                     PermissionForge::AuditEvent.where(event: %w[permission_set_custom_permission.created permission_set_custom_permission.updated])
                                                .pluck(:event).last(2).sort
      end

      test 'a muting set words the switches as taking away' do
        lockdown = create_permission_set(name: 'Lockdown', is_muting: true)

        get pf("/permission_sets/#{lockdown.id}"), params: { tab: 'custom_permissions' }
        assert_includes CGI.unescapeHTML(response.body), I18n.t('permission_forge.permission_sets.custom_permissions_tab.intro_muting')

        post pf("/permission_sets/#{lockdown.id}/review"), params: { pf: { custom_permissions: { KEY => '1' } } }
        assert_includes CGI.unescapeHTML(response.body), 'Custom permission View the sales dashboard taken away'
      end

      test 'the switch-mode page lists the custom permissions whose meaning flips' do
        @set.custom_permissions.create!(key: KEY)
        @set.custom_permissions.create!(key: EXPORT, is_active: false)

        get pf("/permission_sets/#{@set.id}/switch_mode")

        assert_response :success
        body = CGI.unescapeHTML(response.body)
        assert_includes body, I18n.t('permission_forge.permission_sets.confirm_switch_mode.to_muting.custom_permissions')
        assert_select '#pf-switch-custom + ul li', count: 1
        assert_select '#pf-switch-custom + ul li [data-pf-host-data]', text: 'View the sales dashboard'

        lockdown = create_permission_set(name: 'Lockdown', is_muting: true)
        lockdown.custom_permissions.create!(key: EXPORT)
        get pf("/permission_sets/#{lockdown.id}/switch_mode")
        assert_includes CGI.unescapeHTML(response.body),
                        I18n.t('permission_forge.permission_sets.confirm_switch_mode.to_granting.custom_permissions')
        assert_select '#pf-switch-custom + ul li code', text: EXPORT
      end

      test 'the switch-mode page lists no custom permission when none flips, nobody declares it, or the table is missing' do
        get pf("/permission_sets/#{@set.id}/switch_mode")
        assert_select '#pf-switch-custom', count: 0

        orphans_on(@set)
        get pf("/permission_sets/#{@set.id}/switch_mode")
        assert_select '#pf-switch-custom', count: 0
        next unless ActiveRecord::Base.connection.supports_ddl_transactions?

        begin
          TABLE.connection.drop_table(TABLE.table_name)
          TABLE.reset_column_information
          get pf("/permission_sets/#{@set.id}/switch_mode")
          assert_response :success
          assert_select '#pf-switch-custom', count: 0
        ensure
          TABLE.reset_column_information
        end
      end

      test 'a locked set shows the switches disabled and changes nothing' do
        @set.update!(is_editable: false)

        get pf("/permission_sets/#{@set.id}"), params: { tab: 'custom_permissions' }
        assert_select "input[type=checkbox][name='pf[custom_permissions][#{KEY}]'][disabled]"

        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { custom_permissions: { KEY => '1' } } }
        assert_empty @set.custom_permissions.reload
      end

      test 'rows nobody declares are listed apart and never changed by the switches' do
        orphans_on(@set)

        get pf("/permission_sets/#{@set.id}"), params: { tab: 'custom_permissions' }
        assert_select '#pf-cp-orphans'
        assert_includes response.body, %(<code class="pf-mono-key">#{EXPORT}</code>)
        assert_select "input[type=checkbox][name='pf[remove_custom_permissions][#{EXPORT}]'][form='pf-set-form']"
        assert_select "label[for='pf-cp-remove-0']", text: I18n.t('permission_forge.permission_sets.custom_permissions_tab.orphan_remove')

        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { custom_permissions: { EXPORT => '0' } } }
        assert TABLE.find_by(key: EXPORT).is_active
      end

      test 'Review and save lists a removed orphan row, and saving removes it with its destroy event' do
        orphans_on(@set)
        row = TABLE.find_by!(key: EXPORT)
        params = { pf: { remove_custom_permissions: { EXPORT => '1' } } }

        post pf("/permission_sets/#{@set.id}/review"), params: params
        assert_response :success
        assert_includes CGI.unescapeHTML(response.body), "Custom permission #{EXPORT} removed (nobody declares it)"
        assert TABLE.exists?(row.id), 'the review changes nothing'

        patch pf("/permission_sets/#{@set.id}/apply"), params: params

        assert_response :redirect
        assert_not TABLE.exists?(row.id)
        event = PermissionForge::AuditEvent.where(event: 'permission_set_custom_permission.destroyed').sole
        assert_equal [row.id.to_s, @set.id.to_s], [event.record_id, event.permission_set_id.to_s]
      end

      test 'a declared key’s row is never removed, nor a row of a locked set' do
        row = @set.custom_permissions.create!(key: KEY)

        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { remove_custom_permissions: { KEY => '1' } } }
        assert TABLE.exists?(row.id), 'a declared key is switched off, never removed'

        orphans_on(@set)
        @set.update!(is_editable: false)
        get pf("/permission_sets/#{@set.id}"), params: { tab: 'custom_permissions' }
        assert_select "input[name='pf[remove_custom_permissions][#{EXPORT}]'][disabled]"
        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { remove_custom_permissions: { EXPORT => '1' } } }
        assert TABLE.exists?(key: EXPORT)
      end

      test 'with nothing declared the tab says so' do
        PermissionForge.reset_custom_permissions!

        get pf("/permission_sets/#{@set.id}"), params: { tab: 'custom_permissions' }

        assert_response :success
        assert_includes response.body, I18n.t('permission_forge.permission_sets.custom_permissions_tab.none_declared')
      end

      test 'without the table the tab shows a notice and the switches change nothing' do
        skip 'needs DDL that rolls back with the test (MySQL commits it)' unless ActiveRecord::Base.connection.supports_ddl_transactions?

        TABLE.connection.drop_table(TABLE.table_name)
        TABLE.reset_column_information

        get pf("/permission_sets/#{@set.id}"), params: { tab: 'custom_permissions' }
        assert_response :success
        assert_includes CGI.unescapeHTML(response.body), I18n.t('permission_forge.permission_sets.custom_permissions_tab.missing_table')
        assert_select '#pf-set-savebar.pf-savebar--quiet', 1, 'no switch to save: the bar serves the header alone'

        post pf("/permission_sets/#{@set.id}/review"), params: { pf: { custom_permissions: { KEY => '1' } } }
        assert_response :redirect
      ensure
        TABLE.reset_column_information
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
