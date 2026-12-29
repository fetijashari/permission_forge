# frozen_string_literal: true

require_relative '../html/admin_test_case'
require 'nokogiri'

module PermissionForge
  module Admin
    # config.admin_rule_operators (#49): the operators the rule builder offers
    # and accepts. nil, the default, offers what the builder always offered;
    # a list, or a callable's answer, keeps it to the listed operators the
    # column takes, and a stored rule keeps its own operator while it is
    # unchanged. The form takes the list as an argument (`operators:`, nil
    # for every operator); the controller reads the option once per request.
    # The screens are in html/rule_builder_operators_test.rb.
    class RuleFormOperatorsTest < Html::AdminTestCase
      # What the builder offered before the option, written out: the default stays exactly this.
      EVERY = %w[equal not_equal less_than greater_than less_than_or_equal greater_than_or_equal in not_in contains
                 not_contains starts_with ends_with between is_null is_not_null].freeze
      USER_COLUMN = %w[equal not_equal in not_in is_null is_not_null].freeze
      # Supplier#owner_id refers to the user model (belongs_to :owner, class_name: 'User').
      OWNER = { path: ['supplier'], field_name: 'owner_id' }.freeze

      def rules_path(suffix = '') = pf("/permission_sets/#{@set.id}/resources/Customer/rules#{suffix}")

      # A form as the controller builds it: the posted inputs (none for a page
      # that shows a rule), the stored rule, the operators the host allows.
      def form(operators: nil, rule: nil, **inputs)
        RuleForm.new(resource: @resource, params: inputs.presence, rule: rule, operators: operators)
      end

      def offered_on_page = Nokogiri::HTML(response.body).css('#pf-rule-op option').map { |option| option['value'] }

      test 'without the option the form offers every operator, and a user column its six' do
        assert_nil PermissionForge.configuration.admin_rule_operators
        assert_equal EVERY, form(field_name: 'name').operators
        assert_equal USER_COLUMN, form(**OWNER).operators
        assert_equal EVERY, RuleForm.new(resource: @resource).operators, 'a form built without the argument'
        assert_equal 'equal', RuleForm.new(resource: @resource).operator, 'a new rule starts on "equal"'

        get rules_path('/new')
        assert_equal EVERY, offered_on_page
      end

      test 'a list limits what is offered and what a save accepts' do
        listed = %w[in equal is_null]
        assert_equal %w[equal in is_null], form(operators: listed, field_name: 'name').operators, "in the builder's own order"
        assert_predicate form(operators: listed, name: 'Listed', field_name: 'name', operator: 'in', values_text: 'a, b'), :valid?
        refused = form(operators: listed, name: 'Unlisted', field_name: 'name', operator: 'contains', value: 'a')
        assert_not refused.valid?
        assert_equal({ operator: :operator }, refused.errors)

        PermissionForge.configuration.admin_rule_operators = listed
        assert_no_difference -> { PermissionSetRule.count } do
          post rules_path, params: { rule: { name: 'Unlisted', field_name: 'name', operator: 'contains', value: 'a' } }
        end
        assert_response :unprocessable_entity
        post rules_path, params: { rule: { name: 'Listed', field_name: 'name', operator: 'in', values_text: 'a, b' } }
        assert_response :redirect
        assert_equal 'in', PermissionSetRule.find_by!(name: 'Listed').operator
      end

      test 'a callable is asked once per request, with the controller and the Resource' do
        calls = []
        # The change hook reads the posted form before the save does: still one question.
        PermissionForge.configuration.admin_change_authorization = ->(*) { true }
        PermissionForge.configuration.admin_rule_operators = lambda do |controller, resource|
          calls << [controller, resource]
          controller.request.headers['X-Example-Operators'] == 'lists' ? %w[in not_in] : %w[equal]
        end

        post rules_path, params: { rule: { name: 'Listed', field_name: 'name', operator: 'in', values_text: 'a' } },
                         headers: { 'X-Example-Operators' => 'lists' }
        assert_response :redirect
        assert_equal 1, calls.size
        controller, resource = calls.first
        assert_instance_of PermissionForge::PermissionSetRulesController, controller
        assert_equal [PermissionForge::Resource, @resource.id], [resource.class, resource.id]
        assert_predicate resource, :readonly?, 'a read-only copy: the request saves through its own Resource'
        assert_predicate resource, :frozen?

        get rules_path('/new')
        assert_equal 2, calls.size, 'the next request asks again: an answer is never kept for another request'
        assert_equal %w[equal], offered_on_page
      end

      test 'a stored rule keeps its operator while it is unchanged' do
        rule = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Starts with A', field_name: 'name',
                                          operator: 'starts_with', field_value: 'A', include_nulls: false)
        listed = %w[equal in]

        edit = form(rule: rule, operators: listed)
        assert_equal %w[equal in starts_with], edit.operators
        assert_equal 'starts_with', edit.operator
        renamed = form(rule: rule, operators: listed, name: 'Starts with B', field_name: 'name', operator: 'starts_with', value: 'B')
        assert_predicate renamed, :valid?, 'saved again with its own operator'
        changed = form(rule: rule, operators: listed, name: 'Ends with A', field_name: 'name', operator: 'ends_with', value: 'A')
        assert_not changed.valid?, 'another operator outside the list is refused'
        assert_equal :operator, changed.errors[:operator]
        assert_not_includes form(operators: listed, field_name: 'name').operators, 'starts_with', 'a new rule is not offered it'

        rule.operator = 'ends_with'
        assert_equal %w[equal in starts_with], form(rule: rule, operators: listed).operators, 'the operator as stored, not as assigned'
        rule.reload.update!(operator: 'in', field_value: 'A,B')
        assert_equal listed, form(rule: rule, operators: listed).operators, 'a rule changed to a listed operator keeps none other'
      end

      test 'a user column offers the listed operators it takes, and none when the lists do not meet' do
        assert_equal %w[equal in], form(operators: %w[contains in equal between], **OWNER).operators
        none = form(operators: %w[contains between], name: 'Owner', **OWNER, operator: 'contains', value: 'x')
        assert_empty none.operators
        assert_not none.valid?
        assert_equal :operator, none.errors[:operator]
        assert_empty form(operators: [], field_name: 'name').operators, 'an empty list offers nothing'
      end

      test "a static list with an unknown name raises when set; a callable's answer that is no list of known names raises on the request" do
        config = PermissionForge.configuration
        error = assert_raises(ConfigurationError) { config.admin_rule_operators = %w[equal equals] }
        assert_includes error.message, '"equals"'
        ['equal', :equal, { 'equal' => true }, ['equal', 1], 42].each do |value|
          assert_raises(ConfigurationError, value.inspect) { config.admin_rule_operators = value }
        end
        assert_nil config.admin_rule_operators, 'a refused value changes nothing'

        config.admin_rule_operators = %i[in equal in]
        assert_equal %w[in equal], config.admin_rule_operators, 'Symbols are taken as their names, each once'
        assert_predicate config.admin_rule_operators, :frozen?

        [%w[equals], 'equal', [nil], {}].each do |answer|
          config.admin_rule_operators = ->(_controller, _resource) { answer }
          error = assert_raises(ConfigurationError, answer.inspect) { get rules_path('/new') }
          assert_includes error.message, 'admin_rule_operators', answer.inspect
        end
        config.admin_rule_operators = ->(_controller, _resource) {}
        get rules_path('/new')
        assert_equal EVERY, offered_on_page, 'an answer of nil offers every operator'
      end

      test 'the list keeps frozen copies of the names: a String the host changes later changes nothing' do
        config = PermissionForge.configuration
        names = [+'equal', +'in']
        config.admin_rule_operators = names
        assert config.admin_rule_operators.all?(&:frozen?), 'each name is frozen'
        assert_not names.any?(&:frozen?), "the host's own Strings are left as they were"

        names.first << '_nothing'
        names << 'contains'
        assert_equal %w[equal in], config.admin_rule_operators
      end

      test 'the Settings page shows the option as default or custom and never asks the callable' do
        shown = lambda do
          get pf('/settings')
          assert_response :success
          Nokogiri::HTML(response.body).at_css('#set-admin_rule_operators .pf-setting__value').text.squish
        end
        assert_includes shown.call, I18n.t('permission_forge.settings.values.hook_default')

        PermissionForge.configuration.admin_rule_operators = %w[equal in]
        assert_includes shown.call, I18n.t('permission_forge.settings.values.hook_custom')
        PermissionForge.configuration.admin_rule_operators = ->(*) { raise 'the Settings page asked the callable' }
        assert_includes shown.call, I18n.t('permission_forge.settings.values.hook_custom')
      end

      test 'the install template names the option and leaves it unset' do
        assert_match(/^  # config\.admin_rule_operators = %w\[[a-z_ ]+\]  # .*not an access check$/,
                     render_install_template('initializer.rb.tt'))
        assert_nil install_template_configuration.admin_rule_operators
      end
    end
  end
end
