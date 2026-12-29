# frozen_string_literal: true

require_relative 'admin_test_case'
require_relative '../sti_models'

module PermissionForge
  module Html
    # The boundaries of the lifted-rules list on the Remove and bulk revoke
    # confirmations: an ended assignment, a Muting Permission Set that stores a
    # rule, names and labels that hold markup, rule values, query cost, and the
    # list read only through the lock's relation.
    class LiftedRulesBoundariesTest < AdminTestCase
      LIFTED = '[data-pf-lifted-rules]'

      def remove_path(assignment = @assignment) = pf("/assignments/#{assignment.id}/remove")

      def revoke_path(set, people)
        pf("/permission_sets/#{set.id}/bulk_assignment/revoke?#{people.map { |person| "user_ids[]=#{person.id}" }.join('&')}")
      end

      def lifted_items = css_select("#{LIFTED} li").map { |item| item.text.squish }

      # Every statement the block runs (the schema's own and transaction control aside), cached ones included.
      def statements(&)
        all = []
        counter = lambda do |*, payload|
          all << payload[:sql] unless payload[:name] == 'SCHEMA' || payload[:sql] =~ /\A(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/i
        end
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
        all
      end

      def rule_statements(&)
        table = PermissionForge::PermissionSetRule.table_name
        statements(&).select { |sql| sql.include?(table) }
      end

      # --- an ended assignment ------------------------------------------------------------------------

      # The lock reads the removal of an ended assignment as no change, so it
      # lets Remove through even on a locked set that restricts its holders.
      # The confirmation it then shows names no lifted rule.
      test 'an ended assignment of a locked set with a rule reaches the confirmation, which names no lifted rule' do
        create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Own suppliers')
        @set.update!(is_editable: false)
        @assignment.update_columns(expires_at: 2.days.ago)

        assert_nil PermissionForge::Admin::EditableLock.widening_lock(@set, :revoke, ended: true), 'the lock: removing it lifts nothing'
        get remove_path
        assert_response :success, 'the lock lets the removal of an ended assignment through'
        assert_select LIFTED, 0, 'the lock says nothing is lifted, and so does the page'
      end

      test 'an ended assignment of an unlocked set with a rule names no lifted rule (it applies nothing now)' do
        create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Own suppliers')
        @assignment.update_columns(expires_at: 2.days.ago)

        get remove_path
        assert_response :success
        assert_select LIFTED, 0
      end

      # --- the states of the reading ------------------------------------------------------------------

      test 'a Muting Permission Set that stores an active rule on an active Resource names nothing' do
        muting = create_permission_set(name: 'Muted with a rule', is_muting: true)
        resource = create_resource(permission_set: muting, delete_access: true)
        create_permission_set_rule(permission_set: muting, resource: resource, name: 'Stored and never read')
        assignment = create_permission_set_user(user: @bo, permission_set: muting)

        get remove_path(assignment)
        assert_response :success
        assert_select LIFTED, 0
        assert_not_includes response.body, 'Stored and never read'
        get revoke_path(muting, [@bo])
        assert_select LIFTED, 0
        assert_empty PermissionForge::Admin::LiftedRules.for(PermissionForge::PermissionSet.find(muting.id))
      end

      test 'a Resource row label an admin gave is what the list shows' do
        @resource.update_columns(label: 'Clients')
        rule = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Own suppliers')

        get remove_path
        assert_equal [I18n.t('permission_forge.shared.lifted_rules.rule', rule: rule.name, resource: 'Clients')], lifted_items
      end

      test 'a rule of a single-table subclass Resource and of its base are each named once, with their own Resource' do
        set = create_permission_set(name: 'Tickets')
        base = create_resource(permission_set: set, name: 'PfStiTicket')
        sub = create_resource(permission_set: set, name: 'PfStiBugTicket')
        create_permission_set_rule(permission_set: set, resource: base, name: 'Base rule', field_name: 'status', field_value: 'open')
        create_permission_set_rule(permission_set: set, resource: sub, name: 'Sub rule', field_name: 'status', field_value: 'open')
        assignment = create_permission_set_user(user: @bo, permission_set: set)

        get remove_path(assignment)
        assert_response :success
        assert_equal 2, lifted_items.size
        assert_equal Admin::HolderRestriction.restricting_rules(set).count, lifted_items.size
      end

      test 'a Resource whose name is no model, and a rule with a blank stored name, still draw the page' do
        ghost = create_resource(permission_set: @set, name: 'Supplier')
        rule = create_permission_set_rule(permission_set: @set, resource: ghost, name: 'Ghost rule', field_name: 'name', field_value: 'x')
        ghost.update_columns(name: 'NoSuchModelAnywhere')
        blank = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'To blank')
        blank.update_columns(name: ' ')

        get remove_path
        assert_response :success
        assert_equal 2, lifted_items.size
        assert(lifted_items.any? { |item| item.include?(rule.name) && item.include?('NoSuchModelAnywhere') })
        assert(lifted_items.none? { |item| item.start_with?('“ ”', '“”') }, 'a blank name is named by the page, not shown empty')
        assert Admin::EditableLock.restricts_holders?(PermissionForge::PermissionSet.find(@set.id))
      end

      # --- disclosure ---------------------------------------------------------------------------------

      test 'names and labels are escaped, in the page, the fragment and every locale' do
        rule = create_permission_set_rule(permission_set: @set, resource: @resource)
        rule.update_columns(name: '<script>alert(1)</script>"\'>')
        @resource.update_columns(label: '<img src=x onerror=alert(2)>')
        @ana.update_columns(name: '<svg onload=alert(3)> Krasniqi')

        %w[en sq mk].each do |locale|
          [{}, { 'X-PF-Fragment' => '1' }].each do |headers|
            [remove_path, revoke_path(@set, [@ana])].each do |path|
              get path, params: { locale: locale }, headers: headers
              assert_response :success
              assert_select LIFTED, 1
              ['<script>alert', '<img src=x', '<svg onload'].each do |raw|
                assert_not_includes response.body, raw, "#{locale} #{path}: #{raw} is in the page unescaped"
              end
              assert_includes response.body, '&lt;script&gt;alert(1)&lt;/script&gt;'
            end
          end
        end
      end

      test 'the list shows a name and a Resource only, never a rule value, field, operator or blocked message' do
        create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Named', field_name: 'email',
                                   field_value: 'secret-value@example.com', failure_message: 'Blocked-message-text')

        [remove_path, revoke_path(@set, [@ana, @bo])].each do |path|
          get path
          assert_select LIFTED, 1
          assert_not_includes response.body, 'secret-value@example.com'
          assert_not_includes response.body, 'Blocked-message-text'
        end
      end

      # --- query cost ---------------------------------------------------------------------------------

      test 'one statement on the rules table and a constant number of statements, whatever the rules and people' do
        create_permission_set_rule(permission_set: @set, resource: @resource, name: 'One')
        carol = create_user(name: 'Carol Hoxha', email: 'carol@example.com')
        [@bo, carol].each { |person| create_permission_set_user(user: person, permission_set: @set) }
        get revoke_path(@set, [@ana]) # warm up

        few_rules = rule_statements { get revoke_path(@set, [@ana]) }
        few_all = statements { get revoke_path(@set, [@ana]) }
        single = statements { get remove_path }

        %w[Supplier Order Invoice Shipment].each_with_index do |name, index|
          resource = create_resource(permission_set: @set, name: name)
          3.times do |n|
            rule = create_permission_set_rule(permission_set: @set, resource: @resource, name: "R#{index}-#{n}", field_name: 'name', field_value: 'x')
            rule.update_columns(resource_id: resource.id)
          end
        end
        many_rules = rule_statements { get revoke_path(@set, [@ana, @bo, carol]) }
        many_all = statements { get revoke_path(@set, [@ana, @bo, carol]) }
        single_many = statements { get remove_path }
        assert_equal 13, lifted_items.size

        # Two more statements on the rules table come from the layout (the Home attention count).
        assert_equal 1, few_rules.count { |sql| sql.include?('LEFT OUTER JOIN') }, few_rules.join("\n")
        assert_equal 1, many_rules.count { |sql| sql.include?('LEFT OUTER JOIN') }, many_rules.join("\n")
        assert_equal few_rules.size, many_rules.size
        assert_equal few_all.size, many_all.size, "no statement per rule, Resource or person:\n#{(many_all - few_all).join("\n")}"
        assert_equal single.size, single_many.size, (single_many - single).join("\n")
      end

      test 'the bulk page with nobody selected reads no rules' do
        create_permission_set_rule(permission_set: @set, resource: @resource, name: 'One')
        selected = rule_statements { get revoke_path(@set, [@ana]) }
        nobody = rule_statements { get pf("/permission_sets/#{@set.id}/bulk_assignment/revoke") }
        assert_response :success
        assert_select LIFTED, 0
        assert_equal selected.size - 1, nobody.size, 'the list is read only when somebody is selected'
      end

      # The list is the lock's own relation: a second reading, however it is spelled, is caught.
      test 'the list is the lock\'s own relation (a second reading, however spelled, is caught)' do
        create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Stored')
        set = PermissionForge::PermissionSet.find(@set.id)
        original = Admin::HolderRestriction.method(:restricting_rules)
        asked = []
        replace_singleton_method(Admin::HolderRestriction, :restricting_rules) do |permission_set|
          asked << permission_set
          PermissionForge::PermissionSetRule.none
        end
        begin
          assert_empty Admin::LiftedRules.for(set), 'the list did not come from HolderRestriction.restricting_rules'
          assert_equal [set], asked
        ensure
          replace_singleton_method(Admin::HolderRestriction, :restricting_rules, original)
        end
      end

      # --- the lock and the list -----------------------------------------------------------------------

      test 'over generated states the list is empty exactly when the lock\'s rule EXISTS finds nothing' do
        flags = [true, false]
        flags.product(flags, flags, flags, flags).each_with_index do |(rule_on, resource_on, view_all, read, set_on), index|
          set = create_permission_set(name: "Gen #{index}")
          resource = create_resource(permission_set: set, is_active: resource_on, view_all: view_all, read_access: read,
                                     create_access: true, edit_access: read, delete_access: read)
          create_permission_set_rule(permission_set: set, resource: resource, is_active: rule_on)
          set.update_columns(is_active: set_on)
          set = PermissionForge::PermissionSet.find(set.id)
          label = { rule_on:, resource_on:, view_all:, read:, set_on: }.inspect

          lock_rules = set.resources.active.where(Admin::HolderRestriction.send(:rules_exist)).exists?
          assert_equal rule_on && resource_on, lock_rules, "#{label}: the lock's EXISTS"
          assert_equal lock_rules, Admin::HolderRestriction.restricting_rules(set).exists?, label
          assert_equal lock_rules && set_on, Admin::LiftedRules.for(set).any?, label
          assert Admin::EditableLock.restricts_holders?(set), label if lock_rules
        end
      end
    end
  end
end
