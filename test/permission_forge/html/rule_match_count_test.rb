require_relative 'admin_test_case'
require_relative '../rule_count_join_models'
require 'nokogiri'

module PermissionForge
  module Html
    # The rule builder's count of the records a rule lets through
    # (config.admin_rule_match_count, Admin::RuleMatchCountOption): offered
    # only when the option is set, asked only when its button is pressed,
    # made under the acting admin's own access, recorded without the rule's
    # value.
    class RuleMatchCountTest < AdminTestCase
      setup do
        @other_account = Account.create!(name: 'Other tenant')
        tenant = ActsAsTenant.current_tenant
        [%w[a.example.com], %w[a.example.com], %w[b.example.com]].each do |(domain)|
          create_customer(domain: domain, account_id: tenant.id)
        end
        create_customer(domain: 'a.example.com', account_id: @other_account.id)
        ana = @ana
        PermissionForge.configuration.current_user_resolver = -> { ana }
        @ana.regenerate_permissions
      end

      def tenant_rows = ->(_controller, model) { model.where(account_id: ActsAsTenant.current_tenant.id) }

      def rules_path(suffix = '') = pf("/permission_sets/#{@set.id}/resources/Customer/rules#{suffix}")

      def domain_rule(value = 'a.example.com', **extra)
        { rule: { name: 'Probe', field_name: 'domain', operator: 'equal', value: value, **extra } }
      end

      def count(params = domain_rule, fragment: true)
        post rules_path('/count'), params: params, headers: fragment ? { 'X-PF-Fragment' => '1' } : {}
        assert_response :success
        Nokogiri::HTML(response.body)
      end

      def status_of(doc) = doc.at_css('[data-pf-rule-count-status]')&.[]('data-pf-rule-count-status')

      def reason_of(doc) = doc.at_css('[data-pf-rule-count-reason]')&.[]('data-pf-rule-count-reason')

      def counted_events = AuditEvent.unscoped.where(event: 'admin.rule_match_counted')

      test 'off by default: no control, and the route answers as a missing page' do
        assert_equal false, PermissionForge.configuration.admin_rule_match_count
        get rules_path('/new')
        assert_response :success
        assert_nil Nokogiri::HTML(response.body).at_css('[data-pf-rule-count-button]')

        assert_no_difference -> { AuditEvent.unscoped.count } do
          assert_raises(ActionController::RoutingError) { post rules_path('/count'), params: domain_rule }
        end
      end

      test 'off: the count route is a missing page on a locked Resource too, before the lock is asked' do
        @resource.update_columns(is_editable: false)
        assert_no_difference -> { AuditEvent.unscoped.count } do
          assert_raises(ActionController::RoutingError) { post rules_path('/count'), params: domain_rule }
        end
      end

      test 'on: the control is a button that posts the form to the count action, pressed and never fired by typing' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        get rules_path('/new')
        button = Nokogiri::HTML(response.body).at_css('button[data-pf-rule-count-button]')
        assert button, 'the count button'
        assert_equal rules_path('/count'), button['formaction']
        assert_equal 'post', button['formmethod']
        assert_equal 'Count records', button.text.strip
      end

      test 'the count panel carries what the page says while a count runs and when one fails, in the page language' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        texts = %i[en sq mk].index_with do |locale|
          get rules_path('/new'), params: { locale: locale }
          panel = Nokogiri::HTML(response.body).at_css('[data-pf-rule-count]')
          %w[pending failed].map { |state| panel["data-pf-rule-count-#{state}"] }
        end
        expected = %i[en sq mk].index_with do |locale|
          %w[pending failed].map { |state| I18n.t("permission_forge.permission_set_rules.builder.count.#{state}", locale: locale) }
        end
        assert_equal expected, texts
        assert_equal ['Counting…', 'Not counted: the count request failed. Press Count records to try again.'], texts[:en]
      end

      test 'a count says N of M records you can read, with the hints for none and for every record' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows

        some = count
        assert_equal 'counted', status_of(some)
        assert_includes some.text, '2 of 3 records you can read'
        assert_nil some.at_css('[data-pf-rule-count-hint]')

        none = count(domain_rule('nobody.example.com'))
        assert_includes none.text, '0 of 3 records you can read'
        assert_equal 'none', none.at_css('[data-pf-rule-count-hint]')['data-pf-rule-count-hint']

        every = count({ rule: { name: 'Probe', field_name: 'domain', operator: 'is_not_null' } })
        assert_includes every.text, '3 of 3 records you can read'
        assert_equal 'all', every.at_css('[data-pf-rule-count-hint]')['data-pf-rule-count-hint']
      end

      test 'a rule that compares the current user depends on the person' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        doc = count({ rule: { name: 'Mine', field_name: 'supplier_id', operator: 'equal', current_user: '1' } })
        assert_equal 'per_person', status_of(doc)
        assert_includes doc.text, 'Depends on the person'
      end

      test 'the reasons a count gives no number are said' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows

        masked = count(domain_rule.deep_merge(rule: { field_name: 'email', value: 'a@example.com' }))
        assert_equal 'field_not_readable', reason_of(masked)
        assert_includes masked.text, 'Not counted: you do not read the compared field as stored'

        assert_equal 'incomplete', reason_of(count({ rule: { name: 'Probe', operator: 'equal' } }))

        PermissionForge.configuration.current_user_resolver = -> {}
        assert_equal 'no_viewer', reason_of(count)
      end

      test 'works as a page without JavaScript and as a fragment' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows

        page = count(fragment: false)
        assert page.at_css('form [data-pf-rule-count] [data-pf-rule-count-status="counted"]'), 'the builder, with the count in its panel'
        assert_equal 'a.example.com', page.at_css('input[name="rule[value]"]')['value'], 'the builder keeps what was typed'

        fragment = count
        assert_nil fragment.at_css('form'), 'the fragment is the count alone'
        assert fragment.at_css('[data-pf-rule-count-status="counted"]')

        stored = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Stored', field_name: 'domain',
                                            field_value: 'b.example.com', include_nulls: false)
        page = count(domain_rule.merge(rule_id: stored.id), fragment: false)
        assert page.at_css("form[action='#{rules_path("/#{stored.id}")}']"), 'a stored rule comes back in its edit form'
      end

      test 'the count is recorded as one event without the rule value, and nothing else changes' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        tables = [PermissionSet, Resource, ResourceField, PermissionSetRule, PermissionSetUser]
        before = tables.map { |model| model.unscoped.count }
        events = AuditEvent.unscoped.count

        count(domain_rule('secret-guess.example.com'))

        assert_equal(before, tables.map { |model| model.unscoped.count })
        new_events = AuditEvent.unscoped.order(:id).offset(events).to_a
        assert_equal %w[admin.rule_match_counted], new_events.map(&:event)
        event = new_events.first
        assert_equal({ 'model' => 'Customer', 'status' => 'counted' }, event.data, 'the Resource and the outcome, nothing else')
        assert_equal [@resource.class.name, @resource.id], [event.record_type, event.record_id.to_i]
        assert_not_includes event.to_json, 'secret-guess', 'never the rule value'
        assert_nil event.reason

        count({ rule: { name: 'Probe', field_name: 'email', operator: 'equal', value: 'guess@example.com' } })
        refused = counted_events.order(:id).last
        assert_equal({ 'model' => 'Customer', 'status' => 'unavailable', 'reason' => 'field_not_readable' }, refused.data)
        stored = counted_events.flat_map { |each_event| each_event.data.values }
        assert_empty stored.grep_v(String), 'never a number'
        assert_empty stored.grep(/guess|domain|email|Probe/), 'never a part of the rule'
      end

      test 'the count event keeps no reason typed in the builder: the count saves nothing' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        count(domain_rule.merge(reason: 'a reason for a save'))
        count(domain_rule.merge(reason: 'a reason for a save'), fragment: false)

        assert_equal [nil, nil], counted_events.order(:id).last(2).map(&:reason)
        assert_no_match(/a reason for a save/, counted_events.map { |event| event.attributes.to_json }.join)
      end

      test 'a count asks no change hook, with three parameters or four: it saves nothing' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        asked = []
        hooks = [->(_controller, action, _record) { (asked << action) && false },
                 ->(_controller, action, _record, change) { (asked << [action, change.locked?]) && false }]

        statuses = hooks.flat_map do |hook|
          PermissionForge.configuration.admin_change_authorization = hook
          [status_of(count), status_of(count(fragment: false))]
        end

        assert_equal %w[counted] * 4, statuses
        assert_empty asked
      end

      test 'with a tenant model, true is not enough and a request without a tenant gets no count' do
        PermissionForge.configuration.admin_rule_match_count = true
        get rules_path('/new')
        assert_nil Nokogiri::HTML(response.body).at_css('[data-pf-rule-count-button]')
        assert_raises(ActionController::RoutingError) { post rules_path('/count'), params: domain_rule }

        PermissionForge.configuration.admin_rule_match_count = ->(_controller, model) { model.all }
        PermissionForge.configuration.admin_tenantless_access = :allow
        previous = ActsAsTenant.test_tenant
        ActsAsTenant.test_tenant = nil
        assert_equal 'tenant_missing', reason_of(count)
      ensure
        ActsAsTenant.test_tenant = previous
      end

      test 'the documented tenant lambda is not asked on a request without a tenant: no tenant, no count' do
        calls = 0
        PermissionForge.configuration.admin_rule_match_count = lambda { |_controller, model|
          calls += 1
          model.where(account_id: ActsAsTenant.current_tenant.id)
        }
        PermissionForge.configuration.admin_tenantless_access = :allow
        previous = ActsAsTenant.test_tenant
        ActsAsTenant.test_tenant = nil
        get rules_path('/new')
        assert Nokogiri::HTML(response.body).at_css('[data-pf-rule-count-button]'), 'the builder offers the count'

        doc = count
        assert_equal [200, 'unavailable', 'tenant_missing', 0], [response.status, status_of(doc), reason_of(doc), calls]
      ensure
        ActsAsTenant.test_tenant = previous
      end

      test 'the lambda is not asked for a count that is refused before any row is read' do
        calls = 0
        PermissionForge.configuration.admin_rule_match_count = lambda { |_controller, model|
          calls += 1
          model.where(account_id: ActsAsTenant.current_tenant.id)
        }
        PermissionForge.configuration.current_user_resolver = -> {}
        nobody = reason_of(count)
        bo = @bo # holds no set: reads no Customer
        PermissionForge.configuration.current_user_resolver = -> { bo }
        unreadable = reason_of(count)
        ana = @ana
        PermissionForge.configuration.current_user_resolver = -> { ana }
        secret = reason_of(count({ rule: { name: 'Probe', field_name: 'email', operator: 'equal', value: 'a@example.com' } }))

        assert_equal [%w[no_viewer not_readable field_not_readable], 0], [[nobody, unreadable, secret], calls]
        assert_equal 'counted', status_of(count)
        assert_equal 1, calls
      end

      # A scope bounds the counted model's rows, not those the join reads on
      # the models along the path: rows of another tenant among them.
      test "a join rule gives no number under the lambda: another tenant's rows on its path never tell" do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        %w[id supplier_id domain].each { |name| create_resource_field(resource: @resource, name: name, label: name, read_access: true) }
        supplier = create_resource(permission_set: @set, name: 'Supplier', read_access: true)
        %w[id name account_id].each { |name| create_resource_field(resource: supplier, name: name, label: name, read_access: true) }
        acme = create_supplier(name: 'Acme', account_id: ActsAsTenant.current_tenant.id)
        Customer.where(domain: 'b.example.com').update_all(supplier_id: acme.id)
        @ana.regenerate_permissions
        guess = { rule: { name: 'P', path: ['customers'], field_name: 'domain', operator: 'equal', value: 'rival.example.com' } }
        path = pf("/permission_sets/#{@set.id}/resources/Supplier/rules/count")
        answer = lambda do
          post path, params: guess, headers: { 'X-PF-Fragment' => '1' }
          doc = Nokogiri::HTML(response.body)
          [response.status, status_of(doc), reason_of(doc), doc.text.match?(/\d+ of \d+/)]
        end

        before = answer.call
        create_customer(domain: 'rival.example.com', account_id: @other_account.id, supplier: acme) # the other tenant's row
        assert_equal [200, 'unavailable', 'path_outside_scope', false], before
        assert_equal before, answer.call
      end

      test 'without a tenant model, true counts every row of the model' do
        PermissionForge.configuration.tenant_model = nil
        PermissionForge.configuration.admin_rule_match_count = true
        assert_includes count.text, '3 of 4 records you can read'
      end

      test 'the rows of another tenant are never counted' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        assert_equal 4, Customer.unscoped.where(domain: %w[a.example.com b.example.com]).count
        assert_includes count.text, '2 of 3 records you can read', 'the other tenant has an a.example.com customer too'
      end

      test "the lambda's relation is the outer bound; nil from the lambda means no count for that model" do
        seen = []
        PermissionForge.configuration.admin_rule_match_count = lambda { |controller, model|
          seen << [controller.class, model]
          model.where(account_id: ActsAsTenant.current_tenant.id, domain: 'a.example.com')
        }
        assert_includes count.text, '2 of 2 records you can read'
        assert_equal [[PermissionForge::PermissionSetRulesController, Customer]], seen

        PermissionForge.configuration.admin_rule_match_count = ->(_controller, _model) {}
        assert_equal 'not_counted_here', reason_of(count)

        PermissionForge.configuration.admin_rule_match_count = ->(_controller, _model) { Supplier.all }
        assert_raises(PermissionForge::ConfigurationError) { post rules_path('/count'), params: domain_rule }
      end

      # The builder a count draws again (without JavaScript) is the builder of
      # the other screens: it offers the operators config.admin_rule_operators
      # lists, and an operator outside them is refused as the save refuses it.
      test 'under admin_rule_operators a count offers the listed operators and gives no number for one outside them' do
        listed = %w[equal in not_in]
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        PermissionForge.configuration.admin_rule_operators = listed
        offered = ->(doc) { doc.css('#pf-rule-op option').map { |option| option['value'] } }

        get rules_path('/new')
        assert_equal listed, offered.call(Nokogiri::HTML(response.body))
        page = count(domain_rule, fragment: false)
        assert_equal 'counted', status_of(page)
        assert_equal listed, offered.call(page), 'the builder the count draws offers the listed operators only'

        outside = domain_rule('a', operator: 'starts_with')
        post rules_path, params: outside
        assert_response :unprocessable_content
        assert_equal %w[unavailable incomplete], [status_of(count(outside)), reason_of(count(outside))]
      end

      test 'a lambda that raises fails the request and counts nothing' do
        PermissionForge.configuration.admin_rule_match_count = ->(_controller, _model) { raise ArgumentError, 'host failure' }
        assert_no_difference -> { AuditEvent.unscoped.where(event: 'admin.rule_match_counted').count } do
          assert_raises(ArgumentError) { post rules_path('/count'), params: domain_rule }
        end
      end

      test 'the option takes true, false or a lambda, and nothing else' do
        config = PermissionForge.configuration
        config.admin_rule_match_count = nil
        assert_equal false, config.admin_rule_match_count
        assert_raises(PermissionForge::ConfigurationError) { config.admin_rule_match_count = 'true' }
        assert_raises(PermissionForge::ConfigurationError) { config.admin_rule_match_count = :on }
      end

      # A join rule is counted without a scope only: no tenancy here.
      test 'a join rule through a key the acting admin cannot read gives no number' do
        PermissionForge.configuration.tenant_model = nil
        PermissionForge.configuration.admin_rule_match_count = true
        create_resource_field(resource: @resource, name: 'supplier_id', label: 'Supplier', read_access: false)
        supplier = create_resource(permission_set: @set, name: 'Supplier', read_access: true)
        %w[id name].each { |name| create_resource_field(resource: supplier, name: name, label: name, read_access: true) }
        acme = create_supplier(name: 'Acme', account_id: ActsAsTenant.current_tenant.id)
        Customer.where(domain: 'b.example.com').update_all(supplier_id: acme.id)
        @ana.regenerate_permissions

        filter = count({ rule: { name: 'P', field_name: 'supplier_id', operator: 'equal', value: acme.id.to_s } })
        join = count({ rule: { name: 'P', path: ['supplier'], field_name: 'id', operator: 'equal', value: acme.id.to_s } })
        assert_equal 'field_not_readable', reason_of(filter)
        assert_equal 'path_not_readable', reason_of(join)
        assert_no_match(/\d+ of \d+/, join.text)
      end

      # PfCountArchivedItem has a table of its own and inherits :coded_owner
      # from PfCountItem: its own key decides, hidden here, read on the parent.
      test 'a join through a key hidden on a model with a table of its own gives no number, its parent reading it' do
        PermissionForge.configuration.tenant_model = nil
        PermissionForge.configuration.admin_rule_match_count = true
        fields = { 'PfCountItem' => %w[id title owner_code], 'PfCountArchivedItem' => %w[id title], 'PfCountOwner' => %w[id name code] }
        fields.each do |model, names|
          resource = create_resource(permission_set: @set, name: model, read_access: true)
          names.each { |name| create_resource_field(resource: resource, name: name, label: name, read_access: true) }
          create_resource_field(resource: resource, name: 'owner_code', label: 'Owner', read_access: false) if model == 'PfCountArchivedItem'
        end
        PfCountOwner.create!(name: 'Acme', code: 'AC')
        rows = %w[AC AC GL].map { |code| PfCountArchivedItem.create!(title: 't', owner_code: code) }
        @ana.regenerate_permissions
        path = pf("/permission_sets/#{@set.id}/resources/PfCountArchivedItem/rules/count")
        answer = lambda do |rule|
          post path, params: { rule: rule }, headers: { 'X-PF-Fragment' => '1' }
          doc = Nokogiri::HTML(response.body)
          [response.status, status_of(doc), reason_of(doc)]
        end

        assert_equal [200, 'unavailable', 'field_not_readable'], answer.call({ name: 'P', field_name: 'owner_code', operator: 'equal', value: 'AC' })
        join = { name: 'P', path: ['coded_owner'], field_name: 'code', operator: 'equal', value: 'AC' }
        before = answer.call(join)
        rows.last.update_columns(owner_code: 'AC') # a value the admin cannot read
        assert_equal [[200, 'unavailable', 'path_not_readable']] * 2, [before, answer.call(join)]
      end

      test 'with the option on, no hostile shape of a parameter is a 500' do
        PermissionForge.configuration.admin_rule_match_count = tenant_rows
        shapes = { 'hash' => { 'a' => '1' }, 'array' => ['x', { 'b' => '2' }], 'nul' => "a\u0000b", 'huge' => '9' * 40,
                   'blank' => '', 'mixed' => '1abc', 'overbig' => '9223372036854775808', 'negative' => '-1' }
        failures = [{}, { 'X-PF-Fragment' => '1' }].product(shapes.to_a).flat_map do |headers, (shape, value)|
          { 'rule_id' => domain_rule.merge(rule_id: value), 'rule' => { rule: value }, 'as' => domain_rule.merge(as: value),
            'rule[field_name]' => domain_rule(field_name: value), 'rule[operator]' => domain_rule(operator: value),
            'rule[value]' => domain_rule(value), 'rule[path]' => domain_rule(path: value), 'rule[join]' => domain_rule(join: value),
            'rule[values]' => domain_rule(operator: 'in', values: value), 'rule[current_user]' => domain_rule(current_user: value),
            'rule[include_nulls]' => domain_rule(include_nulls: value) }.filter_map do |param, params|
            post rules_path('/count'), params: params, headers: headers
            "#{param} #{shape}: #{response.status}" if response.status >= 500
          end
        end

        assert_empty failures
      end
    end
  end
end
