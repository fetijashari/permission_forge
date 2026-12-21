require_relative 'admin_test_case'
require 'nokogiri'

module PermissionForge
  module Html
    # The rule builder under config.admin_rule_operators (#49): the select
    # offers the listed operators on every page that draws it; a posted
    # operator outside them is refused on create, on update and in the
    # preview with the builder's operator error; a stored rule keeps its
    # own operator; a field the list offers nothing for says so. The option
    # shapes the builder only: the JSON API and the on/off switch of a stored
    # rule take any operator, as Ruby calls do.
    class RuleBuilderOperatorsTest < AdminTestCase
      LISTED = %w[equal in not_in].freeze
      SAVED = %w[permission_set_rule.created permission_set_rule.updated].freeze

      setup do
        PermissionForge.configuration.admin_rule_operators = LISTED
        @stored = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Example domain', field_name: 'domain',
                                             operator: 'equal', field_value: 'example.com', include_nulls: false)
      end

      def rules_path(suffix = '') = pf("/permission_sets/#{@set.id}/resources/Customer/rules#{suffix}")
      def page = Nokogiri::HTML(response.body)
      def offered = page.css('#pf-rule-op option').map { |option| option['value'] }
      def selected = page.at_css('#pf-rule-op option[selected]')&.[]('value')
      def footer_errors = page.css('.pf-sheet__footer-note .pf-error').map { |node| node.text.strip }
      def preview_error = page.at_css('[data-pf-rule-preview-error]')&.text&.squish
      def operator_error = I18n.t('permission_forge.permission_set_rules.builder.errors.operator')
      def refused = I18n.t('permission_forge.permission_set_rules.builder.preview_refused')
      def saved_events = PermissionForge::AuditEvent.where(event: SAVED).count
      def api_id(record) = record.public_send(PermissionForge.configuration.api_record_identifier)

      def preview(rule, rule_id: nil)
        get rules_path('/preview'), params: { rule: rule, rule_id: rule_id }.compact, headers: { 'X-PF-Fragment' => '1' }
        assert_response :success
      end

      test 'the select offers the listed operators on new, edit and refresh' do
        get rules_path('/new')
        assert_equal LISTED, offered

        get rules_path("/#{@stored.id}/edit")
        assert_equal LISTED, offered
        assert_equal 'equal', selected

        post rules_path('/refresh'), params: { rule: { name: 'Refreshed', field_name: 'name', operator: 'in' } }
        assert_equal LISTED, offered
        assert_equal 'in', selected
      end

      test 'a posted operator outside the list answers 422, stores no row and writes no change event, on create and on update' do
        assert_no_difference [-> { PermissionSetRule.count }, -> { saved_events }] do
          post rules_path, params: { rule: { name: 'Contains', field_name: 'name', operator: 'contains', value: 'a' } }
        end
        assert_response :unprocessable_entity
        assert_equal [operator_error], footer_errors
        assert_equal LISTED, offered, 'the refused form offers the list again'

        assert_no_difference -> { saved_events } do
          patch rules_path("/#{@stored.id}"), params: { rule: { name: 'Example domain', field_name: 'domain', operator: 'ends_with',
                                                                value: '.example' } }
        end
        assert_response :unprocessable_entity
        assert_equal [operator_error], footer_errors
        assert_equal %w[equal example.com], [@stored.reload.operator, @stored.field_value]

        # A listed operator saves, and the save is recorded: the counts above could move.
        assert_difference [-> { PermissionSetRule.count }, -> { saved_events }], 1 do
          post rules_path, params: { rule: { name: 'In', field_name: 'name', operator: 'in', values_text: 'a, b' } }
        end
        assert_response :redirect
      end

      test 'the preview fragment shows the operator error the save gives' do
        preview({ name: 'Contains', field_name: 'name', operator: 'contains', value: 'a' })
        assert_equal "⚠ #{I18n.t('permission_forge.permission_set_rules.builder.preview_refused')} #{operator_error}", preview_error

        preview({ name: 'In', field_name: 'name', operator: 'in', values_text: 'a' })
        assert_nil preview_error
      end

      test 'a stored rule whose operator the list leaves out keeps it: offered, previewed and saved again' do
        rule = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Starts with A', field_name: 'name',
                                          operator: 'starts_with', field_value: 'A', include_nulls: false)
        kept = { name: 'Starts with B', field_name: 'name', operator: 'starts_with', value: 'B' }

        get rules_path("/#{rule.id}/edit")
        assert_equal %w[equal in not_in starts_with], offered
        assert_equal 'starts_with', selected
        post rules_path('/refresh'), params: { rule_id: rule.id, rule: kept }
        assert_equal %w[equal in not_in starts_with], offered, 'a refresh of the stored rule offers it too'
        preview(kept, rule_id: rule.id)
        assert_nil preview_error

        patch rules_path("/#{rule.id}"), params: { rule: kept }
        assert_response :redirect
        assert_equal ['Starts with B', 'starts_with', 'B'], [rule.reload.name, rule.operator, rule.field_value]

        patch rules_path("/#{rule.id}"), params: { rule: kept.merge(operator: 'ends_with') }
        assert_response :unprocessable_entity
        assert_equal [operator_error], footer_errors
        assert_equal 'starts_with', rule.reload.operator
      end

      test 'a request without an operator is refused when equal is not offered' do
        PermissionForge.configuration.admin_rule_operators = %w[in not_in]
        # An operator posted as an Array or a Hash is no text: the params drop it, as if none was posted.
        [{}, { operator: ['in'] }, { operator: { 'in' => 'in' } }].each do |operator|
          assert_no_difference -> { PermissionSetRule.count } do
            post rules_path, params: { rule: { name: 'No operator', field_name: 'name', value: 'a', **operator } }
          end
          assert_response :unprocessable_entity, operator.inspect
          assert_equal [operator_error], footer_errors, operator.inspect
        end

        PermissionForge.configuration.admin_rule_operators = %w[equal]
        post rules_path, params: { rule: { name: 'No operator', field_name: 'name', value: 'a' } }
        assert_response :redirect
        assert_equal 'equal', PermissionSetRule.find_by!(name: 'No operator').operator, 'read as "equal", as before'
      end

      test 'an operator is taken only as it is written: another case or padding is refused' do
        ['IN', ' in', 'in '].each do |operator|
          assert_no_difference -> { PermissionSetRule.count } do
            post rules_path, params: { rule: { name: 'Padded', field_name: 'name', operator: operator, values_text: 'a' } }
          end
          assert_response :unprocessable_entity, operator.inspect
          assert_includes footer_errors, operator_error, operator.inspect
        end
      end

      test 'a new rule starts on the first offered operator' do
        PermissionForge.configuration.admin_rule_operators = %w[not_in in]
        get rules_path('/new')
        assert_equal %w[in not_in], offered, "the builder's own order"
        assert_equal 'in', selected
        assert page.at_css('#pf-rule-values'), 'with the value input of a list'

        # What the browser posts when the field is picked: the operator the page started on.
        post rules_path('/refresh'), params: { rule: { name: '', field_name: 'name', operator: selected } }
        assert_equal 'in', selected
        assert_equal "⚠ #{refused} #{I18n.t('permission_forge.permission_set_rules.builder.errors.list')}", preview_error,
                     'the preview names the missing values, not the condition'

        PermissionForge.configuration.admin_rule_operators = %w[is_not_null equal]
        get rules_path('/new')
        assert_equal 'equal', selected, '"equal" while it is offered'
      end

      test 'a refresh moves an operator the field does not offer to the first one it offers; a save and the preview refuse it' do
        PermissionForge.configuration.admin_rule_operators = %w[less_than greater_than in not_in]
        get rules_path('/new')
        assert_equal 'less_than', selected
        owner = { name: 'Owners', path: ['supplier'], field_name: 'owner_id', operator: 'less_than' }

        # A column that refers to the user model takes neither comparison.
        post rules_path('/refresh'), params: { rule: owner }
        assert_equal %w[in not_in], offered
        assert_equal 'in', selected, 'the first operator the field offers'
        assert page.at_css('#pf-rule-values'), 'with the value input of a list'
        assert_equal "⚠ #{refused} #{I18n.t('permission_forge.permission_set_rules.builder.errors.list')}", preview_error

        preview(owner.merge(value: '5'))
        assert_equal "⚠ #{refused} #{operator_error}", preview_error, 'the preview takes the operator as posted'
        assert_no_difference -> { PermissionSetRule.count } do
          post rules_path, params: { rule: owner.merge(value: '5') }
        end
        assert_response :unprocessable_entity
        assert_equal [operator_error], footer_errors, 'a save takes it as posted too'

        # After a field nothing is offered for, the empty select posts no operator ("equal", not listed).
        PermissionForge.configuration.admin_rule_operators = %w[contains between]
        post rules_path('/refresh'), params: { rule: owner.merge(operator: 'contains') }
        assert_empty offered
        post rules_path('/refresh'), params: { rule: { name: 'Names', field_name: 'name' } }
        assert_equal 'contains', selected
        assert_equal "⚠ #{refused} #{I18n.t('permission_forge.permission_set_rules.builder.errors.value')}", preview_error

        # A stored rule's own operator stays.
        rule = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Starts with A', field_name: 'name',
                                          operator: 'starts_with', field_value: 'A', include_nulls: false)
        post rules_path('/refresh'), params: { rule_id: rule.id, rule: { name: 'Starts with A', field_name: 'name', operator: 'starts_with' } }
        assert_equal 'starts_with', selected
      end

      test 'without the option a refresh keeps the posted operator, as before' do
        PermissionForge.configuration.admin_rule_operators = nil
        post rules_path('/refresh'), params: { rule: { name: 'Owners', path: ['supplier'], field_name: 'owner_id', operator: 'contains' } }
        assert_not_includes offered, 'contains'
        assert_nil selected
      end

      test 'when nothing is offered for the field, the builder says so and the save is refused' do
        hint = I18n.t('permission_forge.permission_set_rules.builder.no_operators')
        PermissionForge.configuration.admin_rule_operators = []
        get rules_path('/new')
        operator = page.at_css('#pf-rule-op')
        assert_empty operator.css('option')
        assert_equal 'pf-rule-op-hint', operator['aria-describedby']
        assert_includes page.at_css('#pf-rule-op-hint').text.squish, hint
        assert_no_missing_translations

        # The empty select posts no operator.
        assert_no_difference -> { PermissionSetRule.count } do
          post rules_path, params: { rule: { name: 'Nothing offered', field_name: 'name', value: 'a' } }
        end
        assert_response :unprocessable_entity
        assert_equal [operator_error], footer_errors

        # A column that refers to the user model takes none of these.
        PermissionForge.configuration.admin_rule_operators = %w[contains starts_with]
        post rules_path('/refresh'), params: { rule: { name: 'Owner', path: ['supplier'], field_name: 'owner_id', operator: 'contains' } }
        assert_empty offered
        assert_includes page.at_css('#pf-rule-op-hint').text.squish, hint

        PermissionForge.configuration.admin_rule_operators = LISTED
        get rules_path('/new')
        assert_nil page.at_css('#pf-rule-op-hint'), 'no hint while something is offered'
        assert_nil page.at_css('#pf-rule-op')['aria-describedby']
      end

      test "the API and the on/off switch take any operator: the option is the form's" do
        PermissionForge.configuration.admin_rule_operators = []
        api = "/permission_forge/api/permission_sets/#{api_id(@set)}/resources/#{api_id(@resource)}/rules"

        post api, params: { permission_set_rule: { name: 'From the API', field_name: 'name', operator: 'starts_with', field_value: 'A',
                                                   include_nulls: false } }, as: :json
        assert_response :created
        rule = PermissionSetRule.find_by!(name: 'From the API')
        patch "#{api}/#{api_id(rule)}", params: { permission_set_rule: { operator: 'ends_with' } }, as: :json
        assert_response :ok
        assert_equal 'ends_with', rule.reload.operator

        patch rules_path("/#{rule.id}/toggle")
        assert_response :redirect
        assert_equal [false, 'ends_with'], [rule.reload.is_active, rule.operator]
        patch rules_path("/#{rule.id}/toggle")
        assert_equal true, rule.reload.is_active

        from_ruby = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'From Ruby', field_name: 'name',
                                               operator: 'between', field_value: 'a,m', include_nulls: false)
        assert_predicate from_ruby, :persisted?, 'no model validation reads the option'
      end
    end
  end
end
