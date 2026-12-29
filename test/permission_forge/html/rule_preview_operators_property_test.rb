require_relative 'rule_preview_property_test'

module PermissionForge
  module Html
    # RulePreviewPropertyTest's property with config.admin_rule_operators set
    # (#49): every generated input gets a generated list of operators, set as
    # a list or as a callable's answer, and the preview still says the first
    # error the save would show, or none when the save goes through.
    class RulePreviewOperatorsPropertyTest < RulePreviewPropertyTest
      # Only this class's own tests: the inherited ones run in their own class.
      def self.runnable_methods = super - RulePreviewPropertyTest.runnable_methods

      # One option value per generated input: each operator listed at random,
      # as a list or as a callable that answers it.
      def self.option_values
        random = Random.new(SEED + 1)
        Array.new(COUNT) do
          listed = OPERATORS.select { random.rand(3).positive? }
          random.rand(2).zero? ? listed : ->(_controller, _resource) { listed }
        end
      end

      test 'with a list configured, the preview says the first error the save would show, or none when the save goes through' do
        operator_error = I18n.t('permission_forge.permission_set_rules.builder.errors.operator')
        refused_operators = 0
        mismatches = self.class.inputs.zip(self.class.option_values).filter_map do |input, option|
          PermissionForge.configuration.admin_rule_operators = option
          saved_error = save_first_error(input)
          refused_operators += 1 if saved_error == operator_error
          shown = preview_error(input)
          expected = saved_error && "⚠ #{I18n.t('permission_forge.permission_set_rules.builder.preview_refused')} #{saved_error}".squish
          "#{input.inspect} with #{option.inspect}: save #{saved_error.inspect}, preview #{shown.inspect}" unless shown == expected
        end

        assert_empty mismatches, mismatches.join("\n")
        assert_predicate refused_operators, :positive?, 'some generated lists leave out the operator of their input'
      end
    end
  end
end
