require_relative 'admin_test_case'
require 'nokogiri'

module PermissionForge
  module Html
    # The Rules tab's count of the records a stored rule lets through: offered
    # exactly where the rule builder offers its count
    # (config.admin_rule_match_count, Admin::RuleMatchCountOption), one
    # control per stored rule of a granting set, asked only when pressed,
    # made under the acting admin's own access. A rule that compares the
    # current user is counted for a person who holds the set, chosen from the
    # people list; anybody else is not found.
    class RulesTabMatchCountTest < AdminTestCase
      setup do
        @other_account = Account.create!(name: 'Other tenant')
        tenant = ActsAsTenant.current_tenant
        @rows = [%w[a.example.com], %w[a.example.com], %w[b.example.com]].map do |(domain)|
          create_customer(domain: domain, account_id: tenant.id)
        end
        create_customer(domain: 'a.example.com', account_id: @other_account.id)
        # The acting admin: reads every Customer of the tenant through a set of their own.
        @cy = create_user(name: 'Cy Admin', email: 'cy@example.com')
        @viewer_set = create_permission_set(name: 'Viewer')
        @viewer_resource = create_resource(permission_set: @viewer_set, read_access: true)
        create_permission_set_user(user: @cy, permission_set: @viewer_set)
        @cy.regenerate_permissions
        act_as(@cy)
        @stored = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Domain A', field_name: 'domain',
                                             field_value: 'a.example.com', include_nulls: false)
        @mine = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Mine', include_nulls: false)
        create_permission_set_user(user: @bo, permission_set: @set)
        @rows[0].update_columns(supplier_id: @ana.id)
        @rows[1].update_columns(supplier_id: @bo.id)
        @rows[2].update_columns(supplier_id: @bo.id)
      end

      def act_as(user) = PermissionForge.configuration.current_user_resolver = -> { user }

      def tenant_rows = ->(_controller, model) { model.where(account_id: ActsAsTenant.current_tenant.id) }

      def tab_path(set = @set) = pf("/permission_sets/#{set.id}/resources/Customer?tab=rules")

      def count_path(rule, set: @set, model: 'Customer') = pf("/permission_sets/#{set.id}/resources/#{model}/rules/#{rule.id}/count")

      def count(rule = @stored, params = {}, fragment: true, **more)
        post count_path(rule), params: params.merge(more), headers: fragment ? { 'X-PF-Fragment' => '1' } : {}
        assert_response :success
        Nokogiri::HTML(response.body)
      end

      def tab(set = @set)
        get tab_path(set)
        assert_response :success
        Nokogiri::HTML(response.body)
      end

      def status_of(doc) = doc.at_css('[data-pf-rule-count-status]')&.[]('data-pf-rule-count-status')

      def reason_of(doc) = doc.at_css('[data-pf-rule-count-reason]')&.[]('data-pf-rule-count-reason')

      def offered(doc) = doc.css('button[data-pf-rule-count-button]').map { |button| button['formaction'] }

      def picked(doc) = doc.css('input[name="as_user_id"]').map { |input| input['value'].to_i }

      def counted_events = AuditEvent.unscoped.where(event: 'admin.rule_match_counted')

      # What a not-found answer is made of: the error raised, its message, and the events and rows it left.
      def refusal(rule, params)
        before = [AuditEvent.unscoped.count, PermissionSetUser.unscoped.count]
        error = assert_raises(ActionController::RoutingError) do
          post count_path(rule), params: params, headers: { 'X-PF-Fragment' => '1' }
        end
        [error.class, error.message, [AuditEvent.unscoped.count, PermissionSetUser.unscoped.count] == before]
      end

      test 'off by default: no control on the tab, and the route answers as a missing page' do
        assert_equal false, PermissionForge.configuration.admin_rule_match_count
        assert_empty offered(tab)

        assert_no_difference -> { AuditEvent.unscoped.count } do
          assert_raises(ActionController::RoutingError) { post count_path(@stored) }
        end
      end

      test 'on: one control per stored rule of a granting set, none on a Muting Permission Set' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        assert_equal [count_path(@stored), count_path(@mine)].sort, offered(tab).sort
        button = tab.at_css('button[data-pf-rule-count-button]')
        assert_equal ['post', 'Count records'], [button['formmethod'], button.text.strip]

        muting = create_permission_set(name: 'Contractors')
        muted_resource = create_resource(permission_set: muting)
        muted = create_permission_set_rule(permission_set: muting, resource: muted_resource, field_name: 'domain', field_value: 'x')
        muting.update_columns(is_muting: true)
        doc = tab(muting)
        assert_empty offered(doc), 'a Muting Permission Set adds no record rule: nothing to count'
        assert_raises(ActionController::RoutingError) { post count_path(muted, set: muting) }
      end

      test 'the tab renders with no count query' do
        calls = 0
        PermissionForge.configuration.admin_rule_match_count = lambda { |_controller, model|
          calls += 1
          model.all
        }
        queries = []
        counter = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }
        doc = ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { tab }

        assert_equal 2, offered(doc).size
        assert_equal 0, calls, 'the lambda is not asked'
        assert_empty queries.grep(/\bcustomers\b/i), 'no row of the counted model is read'
        assert_nil doc.at_css('[data-pf-rule-count-status]'), 'no result before a press'
      end

      test 'a pressed control shows the result, as a page and as a fragment' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows

        fragment = count
        assert_nil fragment.at_css('html body form'), 'the fragment is the panel alone'
        assert_equal 'counted', status_of(fragment)
        assert_includes fragment.text, '2 of 3 records you can read'

        page = count(fragment: false)
        assert page.at_css("form[action='#{count_path(@stored)}'] [data-pf-rule-count] [data-pf-rule-count-status='counted']"),
               'the page: the rule, its control and the result in its panel'
        assert_includes page.text, 'Domain A'
        assert page.at_css("a[href='#{tab_path}']"), 'a way back to the Rules tab'
      end

      test 'a rule that is switched off is counted and says it applies to nobody now' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        @stored.update_columns(is_active: false)
        doc = count
        assert_equal 'counted', status_of(doc)
        assert_includes doc.text, '2 of 3 records you can read'
        assert_equal 'off', doc.at_css('[data-pf-rule-count-hint="off"]')&.[]('data-pf-rule-count-hint')
        assert_includes doc.text, 'turned off'
      end

      test "a rule that compares the current user offers the set's holders and counts for the chosen one" do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        dee = create_user(name: 'Dee Ended', email: 'dee@example.com')
        create_permission_set_user(user: dee, permission_set: @set, expires_at: 1.day.from_now).update_columns(expires_at: 1.day.ago)

        first = count(@mine)
        assert_equal 'per_person', status_of(first)
        assert_includes first.text, 'Depends on the person'
        assert_equal [@ana.id, @bo.id].sort, picked(first).sort, 'the holders of the set: not the admin, not an ended holder'

        bo = count(@mine, as_user_id: @bo.id)
        assert_equal 'counted', status_of(bo)
        assert_includes bo.text, '2 of 3 records you can read'
        assert_includes bo.at_css('[data-pf-rule-count-person]').text, 'Bo Berisha'
        assert_equal([@bo.id.to_s], bo.css('input[name="as_user_id"][checked]').map { |input| input['value'] })

        ana = count(@mine, as_user_id: @ana.id)
        assert_includes ana.text, '1 of 3 records you can read'

        searched = count(@mine, q: 'bo', search: '1', as_user_id: @ana.id)
        assert_equal ['per_person', [@bo.id]], [status_of(searched), picked(searched)], 'a search lists, and counts nobody'
        ['Cy', 'cy@example.com', @cy.id.to_s, '%', '_'].each do |query|
          assert_empty picked(count(@mine, q: query, search: '1')), "a search for #{query} finds the people list's admin, who holds no set here"
        end

        page = count(@mine, { as_user_id: @bo.id }, fragment: false)
        assert_includes page.text, '2 of 3 records you can read'
      end

      test 'with true and no tenant model, a rule that compares the current user is counted for the chosen holder' do
        PermissionForge.configuration.tenant_model = nil
        PermissionForge.configuration.admin_rule_match_count = true

        assert_equal 'per_person', status_of(count(@mine))
        assert_includes count(@mine, as_user_id: @bo.id).text, '2 of 4 records you can read'
        assert_includes count(@mine, as_user_id: @ana.id).text, '1 of 4 records you can read'
      end

      test 'somebody who does not hold the set, or whom the people list leaves out, is not found, exactly as an id that names nobody' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        ended = create_user(name: 'Dee Ended', email: 'dee@example.com')
        create_permission_set_user(user: ended, permission_set: @set, expires_at: 1.day.from_now).update_columns(expires_at: 1.day.ago)
        outside = create_user(name: 'Eve Elsewhere', email: 'eve@example.com', account_id: @other_account.id)
        create_permission_set_user(user: outside, permission_set: @set)
        PermissionForge.configuration.user_list_resolver = -> { User.where(account_id: [nil, ActsAsTenant.current_tenant.id]) }

        nobody = refusal(@mine, as_user_id: User.maximum(:id) + 1_000)
        assert_equal ActionController::RoutingError, nobody.first
        assert nobody.last, 'no event, no row'
        probes = { 'the acting admin, who holds another set' => @cy.id, 'an ended holder' => ended.id,
                   'a holder the people list leaves out' => outside.id, 'not an id' => 'abc', 'a list' => [@bo.id] }
        probes.each do |label, id|
          assert_equal nobody, refusal(@mine, as_user_id: id), label
          assert_equal nobody, refusal(@stored, as_user_id: id), "#{label}, on a rule that compares no person"
        end
        assert_not_includes picked(count(@mine)), outside.id, 'the picker leaves out whom the people list leaves out'
        assert_equal 'counted', status_of(count(@mine, as_user_id: @bo.id)), 'a holder in the list is counted'
      end

      test 'with a people list that is an Array, the picker and the lookup hold the same holders' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        ana = @ana
        cy = @cy
        PermissionForge.configuration.user_list_resolver = -> { [ana, cy] }

        assert_equal [@ana.id], picked(count(@mine))
        assert_equal 'counted', status_of(count(@mine, as_user_id: @ana.id))
        assert_equal refusal(@mine, as_user_id: User.maximum(:id) + 1_000), refusal(@mine, as_user_id: @bo.id)
      end

      # The pattern of Services::RuleMatchCount's own access test, through
      # this route and with a chosen holder: the admin reads only the rows of
      # domain a (a rule of their own); rows they cannot read, and the values
      # of a field they do not read as stored, never change the answer.
      test 'rows and values the viewer cannot read never change the answer, with a chosen holder too' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        create_permission_set_rule(permission_set: @viewer_set, resource: @viewer_resource, name: 'Own', field_name: 'domain',
                                   field_value: 'a.example.com', include_nulls: false)
        @cy.regenerate_permissions
        panel = ->(doc) { [status_of(doc), reason_of(doc), doc.at_css('[data-pf-rule-count-status]')&.text&.squish] }
        answers = lambda do
          [nil, @ana.id, @bo.id].map do |person|
            params = person ? { as_user_id: person } : {}
            [panel.call(count(@mine, params)), panel.call(count(@stored, params))]
          end
        end

        before = answers.call
        assert_equal ['counted', nil, '# 1 of 2 records you can read'], before[1][0], 'for Ana: her row among the two the admin reads'
        assert_equal ['counted', nil, '# 1 of 2 records you can read'], before[2][0], 'for Bo: never the rows only Bo would read'
        assert_equal 'per_person', before[0][0][0]

        @rows[2].update_columns(supplier_id: @ana.id) # a domain b row: not the admin's
        create_customer(domain: 'b.example.com', account_id: ActsAsTenant.current_tenant.id, supplier_id: @bo.id)
        create_customer(domain: 'a.example.com', account_id: @other_account.id, supplier_id: @ana.id)
        assert_equal before, answers.call

        create_resource_field(resource: @viewer_resource, name: 'supplier_id', label: 'Supplier', read_access: false)
        @cy.regenerate_permissions
        hidden = answers.call
        assert_equal %w[unavailable field_not_readable], hidden[2][0].first(2), 'a hidden compared field: no number for a person either'
        assert_nil count(@mine, as_user_id: @bo.id).at_css('[data-pf-rule-count-person]'), 'no "counted for" above no number'
        @rows[0].update_columns(supplier_id: @bo.id) # a value the admin no longer reads
        assert_equal hidden, answers.call
      end

      test 'a rule of another set or Resource is not found through this path' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        foreign = create_permission_set_rule(permission_set: @viewer_set, resource: @viewer_resource, field_name: 'domain', field_value: 'x')
        supplier = create_resource(permission_set: @set, name: 'Supplier')
        sibling = create_permission_set_rule(permission_set: @set, resource: supplier, field_name: 'name', field_value: 'x')

        assert_no_difference -> { counted_events.count } do
          assert_raises(ActiveRecord::RecordNotFound) { post count_path(foreign) }
          assert_raises(ActiveRecord::RecordNotFound) { post count_path(sibling) }
          assert_raises(ActiveRecord::RecordNotFound) { post count_path(@stored, model: 'Supplier') }
        end
      end

      test 'a locked set offers the count' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        @set.update_columns(is_editable: false)
        @stored.update_columns(is_editable: false)

        assert_includes offered(tab), count_path(@stored)
        assert_no_difference -> { AuditEvent.unscoped.where(event: 'admin.lock_refused').count } do
          assert_equal 'counted', status_of(count)
          assert_equal 'counted', status_of(count(@mine, as_user_id: @bo.id))
        end
      end

      test 'with a tenant model only a lambda turns it on, and a request without a tenant gets none' do
        PermissionForge.configuration.admin_rule_match_count = true
        assert_empty offered(tab)
        assert_raises(ActionController::RoutingError) { post count_path(@stored) }

        calls = 0
        PermissionForge.configuration.admin_rule_match_count = lambda { |_controller, model|
          calls += 1
          model.where(account_id: ActsAsTenant.current_tenant.id)
        }
        assert_equal 2, offered(tab).size
        PermissionForge.configuration.admin_tenantless_access = :allow
        previous = ActsAsTenant.test_tenant
        ActsAsTenant.test_tenant = nil
        doc = count
        assert_equal ['unavailable', 'tenant_missing', 0], [status_of(doc), reason_of(doc), calls]
      ensure
        ActsAsTenant.test_tenant = previous
      end

      test 'the lambda is handed this controller and the model, and is asked only when a count follows' do
        seen = []
        PermissionForge.configuration.admin_rule_match_count = lambda { |controller, model|
          seen << [controller.class, model]
          model.where(account_id: ActsAsTenant.current_tenant.id)
        }
        count(@mine)
        assert_empty seen, 'no count for a rule that depends on the person'
        count
        assert_equal [[PermissionForge::PermissionSetRuleCountsController, Customer]], seen
      end

      test 'a count is recorded as one event naming the chosen person, without the rule value, and nothing else changes' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        tables = [PermissionSet, Resource, ResourceField, PermissionSetRule, PermissionSetUser]
        before = tables.map { |model| model.unscoped.count }
        events = AuditEvent.unscoped.count

        count(@mine, as_user_id: @bo.id, reason: 'a reason for a save')
        count

        assert_equal(before, tables.map { |model| model.unscoped.count })
        new_events = AuditEvent.unscoped.order(:id).offset(events).to_a
        assert_equal %w[admin.rule_match_counted admin.rule_match_counted], new_events.map(&:event)
        person, plain = new_events
        assert_equal [@bo.id.to_s, nil], [person.subject_user_id&.to_s, plain.subject_user_id]
        assert_equal({ 'model' => 'Customer', 'status' => 'counted' }, person.data)
        assert_equal [@resource.class.name, @resource.id], [person.record_type, person.record_id.to_i]
        assert_equal [nil, nil], new_events.map(&:reason)
        assert_no_match(/a\.example\.com|current_user|Domain A|Mine|a reason/, new_events.map { |event| event.attributes.to_json }.join)
      end

      test 'a count asks no change hook, with three parameters or four: it saves nothing' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        asked = []
        hooks = [->(_controller, action, _record) { (asked << action) && false },
                 ->(_controller, action, _record, change) { (asked << [action, change.locked?]) && false }]

        statuses = hooks.flat_map do |hook|
          PermissionForge.configuration.admin_change_authorization = hook
          [status_of(count), status_of(count(@mine, { as_user_id: @bo.id }, fragment: false))]
        end

        assert_equal %w[counted] * 4, statuses
        assert_empty asked
      end

      test 'with the option on, no hostile shape of a parameter is a 500' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        shapes = { 'hash' => { 'a' => '1' }, 'array' => ['x', { 'b' => '2' }], 'nul' => "a\u0000b", 'huge' => '9' * 40,
                   'blank' => '', 'mixed' => '1abc', 'overbig' => '9223372036854775808', 'negative' => '-1' }
        failures = [{}, { 'X-PF-Fragment' => '1' }].product(shapes.to_a, [@stored, @mine]).flat_map do |headers, (shape, value), rule|
          %w[as_user_id q search].filter_map do |param|
            begin
              post count_path(rule), params: { param => value }, headers: headers
            rescue ActionController::RoutingError
              next
            end
            "#{param} #{shape}: #{response.status}" if response.status >= 500
          end
        end

        assert_empty failures
      end
    end
  end
end
