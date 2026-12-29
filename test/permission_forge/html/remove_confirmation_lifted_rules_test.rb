# frozen_string_literal: true

require_relative 'admin_test_case'
require_relative '../sti_models'

module PermissionForge
  module Html
    # The rules of every granting set a person holds apply together, so
    # removing a set that carries a record rule lifts that rule for them. The
    # Remove confirmation and the bulk revoke confirmation name those rules:
    # the ones the editable lock reads when it decides that the set restricts
    # its holders (Admin::HolderRestriction.restricting_rules), judged on the
    # set, with one conditional sentence.
    class RemoveConfirmationLiftedRulesTest < AdminTestCase
      LIFTED = '[data-pf-lifted-rules]'

      def remove_path(assignment = @assignment) = pf("/assignments/#{assignment.id}/remove")

      def revoke_path(set, people, locale: nil)
        query = people.map { |person| "user_ids[]=#{person.id}" }
        query << "locale=#{locale}" if locale
        pf("/permission_sets/#{set.id}/bulk_assignment/revoke?#{query.join('&')}")
      end

      def lifted_items
        css_select("#{LIFTED} li").map { |item| item.text.squish }
      end

      def rule_item(rule, resource_label)
        I18n.t('permission_forge.shared.lifted_rules.rule', rule: rule.name, resource: resource_label)
      end

      # The statements the block runs that read the rules table (the schema's own aside). Cached ones count:
      # a second request of the test can be answered from the query cache.
      def rule_statements(&)
        table = PermissionForge::PermissionSetRule.table_name
        count = 0
        counter = lambda do |*, payload|
          count += 1 if payload[:name] != 'SCHEMA' && payload[:sql].include?(table)
        end
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
        count
      end

      # Every statement the block runs (the schema's own aside), cached ones included.
      def all_statements(&)
        count = 0
        counter = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' }
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
        count
      end

      test 'removing a granting set with a rule in effect names the rule and its records' do
        rule = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Own suppliers')

        [{}, { 'X-PF-Fragment' => '1' }].each do |headers|
          get remove_path, headers: headers
          assert_response :success

          assert_select LIFTED, 1, "one list of lifted rules (#{headers.empty? ? 'page' : 'dialog fragment'})"
          assert_equal [rule_item(rule, 'Customer')], lifted_items
          assert_includes response.body, I18n.t('permission_forge.assignments.confirm_destroy.lifted_lead', name: 'Ana')
          assert_includes response.body, I18n.t('permission_forge.assignments.confirm_destroy.lifted_effect', name: 'Ana')
          assert_includes response.body, I18n.t('permission_forge.assignments.confirm_destroy.body', name: 'Ana', resources: 'Customer records'),
                          'what the person stops seeing is still said'
          assert_no_missing_translations
        end
      end

      # The five states of the holder lock without a rule, and a set that is
      # not active (it applies nothing now: the page says so already).
      test 'nothing extra without such a rule: no rule, an inactive rule, a rule on an inactive Resource, a Muting Permission Set, an inactive set' do
        states = {
          'no rule' => -> { create_permission_set(name: 'Plain') },
          'an inactive rule' => lambda {
            set = create_permission_set(name: 'Inactive rule')
            create_permission_set_rule(permission_set: set, resource: create_resource(permission_set: set), is_active: false)
            set
          },
          'a rule on an inactive Resource' => lambda {
            set = create_permission_set(name: 'Inactive resource')
            create_permission_set_rule(permission_set: set, resource: create_resource(permission_set: set, is_active: false))
            set
          },
          'a Muting Permission Set' => lambda {
            set = create_permission_set(name: 'Muted', is_muting: true)
            # The model accepts an active rule on a Muting set's Resource; it is never read.
            create_permission_set_rule(permission_set: set, resource: create_resource(permission_set: set, delete_access: true))
            set
          },
          'an inactive set' => lambda {
            set = create_permission_set(name: 'Switched off')
            create_permission_set_rule(permission_set: set, resource: create_resource(permission_set: set))
            set.update!(is_active: false)
            set
          }
        }
        states.each do |label, build|
          set = build.call
          assignment = create_permission_set_user(user: @bo, permission_set: set)

          get remove_path(assignment)
          assert_response :success, label
          assert_select LIFTED, 0, "#{label}: no rule is named"
          assert_not_includes response.body, I18n.t('permission_forge.assignments.confirm_destroy.lifted_effect', name: 'Bo'), label

          get revoke_path(set, [@bo])
          assert_response :success, label
          assert_select LIFTED, 0, "#{label}: no rule is named on the bulk revoke confirmation"
        end
      end

      # The lock reads a rule whatever its Resource's View All (a Muting
      # Permission Set can take View All away), and so does the confirmation.
      test 'a rule under its Resource row\'s View All is named, as the lock reads it' do
        @resource.update!(view_all: true)
        rule = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Own suppliers')

        get remove_path
        assert_equal [rule_item(rule, 'Customer')], lifted_items
      end

      test 'the bulk revoke confirmation names the same rules once, whatever the number of people' do
        first = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Own suppliers')
        second = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Open accounts',
                                            field_name: 'name', field_value: 'x')
        carol = create_user(name: 'Carol Hoxha', email: 'carol@example.com')
        [@bo, carol].each { |person| create_permission_set_user(user: person, permission_set: @set) }
        expected = [first, second].map { |rule| rule_item(rule, 'Customer') }

        one = rule_statements { get revoke_path(@set, [@ana]) }
        assert_equal expected, lifted_items
        assert_includes response.body, I18n.t('permission_forge.bulk_assignments.confirm_revoke.lifted_effect')

        three = rule_statements { get revoke_path(@set, [@ana, @bo, carol]) }
        assert_equal expected, lifted_items, 'each rule once, not once per person'
        assert_equal one, three, 'the rules are read once per page, not per person'
      end

      test 'the read model asks one statement for the rules and their Resources' do
        create_permission_set_rule(permission_set: @set, resource: @resource)
        other = create_resource(permission_set: @set, name: 'Supplier')
        create_permission_set_rule(permission_set: @set, resource: other, field_name: 'name', field_value: 'x')
        set = PermissionForge::PermissionSet.find(@set.id)

        names = nil
        count = all_statements { names = Admin::LiftedRules.for(set).map { |rule| rule.resource.name } }
        assert_equal 1, count, 'one statement in all: the Resources come with the rules'
        assert_equal %w[Customer Supplier], names, 'ordered by Resource, the Resource loaded'
      end

      # A rule on the base Resource row of a single-table family is the
      # set's own rule: named with the base's label, once.
      test 'a rule on a single-table base is named with its own Resource' do
        set = create_permission_set(name: 'Tickets')
        base = create_resource(permission_set: set, name: 'PfStiTicket')
        create_resource(permission_set: set, name: 'PfStiBugTicket')
        rule = create_permission_set_rule(permission_set: set, resource: base, name: 'Open tickets', field_name: 'status',
                                          field_value: 'open')
        assignment = create_permission_set_user(user: @bo, permission_set: set)

        get remove_path(assignment)
        label = Admin::ModelLabel.for(base).text
        assert_equal [rule_item(rule, label)], lifted_items
      end

      # The name of a rule goes through the record-name helper: a stored
      # install default is shown in the page's language, never as stored.
      test 'a rule with a generated name is named in the page\'s language' do
        rule = create_permission_set_rule(permission_set: @set, resource: @resource)
        rule.update_columns(name: 'Untitled Rule')

        get remove_path, params: { locale: 'sq' }
        assert_response :success
        assert_select LIFTED, 1
        assert_not_includes lifted_items.join, 'Untitled Rule'
        assert_no_missing_translations
      end

      # A locked set with such a rule reaches the confirmation only for an
      # ended assignment (no change: no rule is named, lifted_rules_boundaries_test);
      # for a running one the lock refuses the removal with its own message.
      test 'a locked set with a rule refuses the confirmation with the lock\'s message' do
        create_permission_set_rule(permission_set: @set, resource: @resource)
        @set.update!(is_editable: false)

        get remove_path
        assert_response :redirect
        assert_equal I18n.t('permission_forge.flash.locked_widening_rules'), flash[:alert]

        get revoke_path(@set, [@ana])
        assert_response :redirect
        assert_equal I18n.t('permission_forge.flash.locked_widening_rules'), flash[:alert]
      end

      # "Remove all access" removes every granting assignment together, so no
      # rule is lifted while a grant stays: it says nothing about rules.
      test 'Remove all access says nothing about rules' do
        create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Own suppliers')

        get pf("/people/#{@ana.id}/remove_all")
        assert_response :success
        assert_select LIFTED, 0
        assert_not_includes response.body, 'Own suppliers'
      end

      test 'the sentences exist in en, sq and mk' do
        create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Own suppliers')

        %w[en sq mk].each do |locale|
          get remove_path, params: { locale: locale }
          assert_select LIFTED, 1, locale
          assert_no_missing_translations

          get revoke_path(@set, [@ana], locale: locale)
          assert_select LIFTED, 1, locale
          assert_no_missing_translations
        end
      end
    end
  end
end
