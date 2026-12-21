# frozen_string_literal: true

module PermissionForge
  module Admin
    # What config.admin_rule_match_count lets the rule builder do: whether
    # the count is offered at all (#offered?), and the count of the rule the
    # builder holds, under the acting admin's own access (#count,
    # Services::RuleMatchCount). The service applies its access conditions
    # whatever the option says; the option decides only what the screens
    # offer and in which rows they count.
    #
    # Offered for `true` without tenancy, and for a lambda. A lambda returns
    # the relation to count in, or nil ("not this model", reason
    # :not_counted_here); anything else raises ConfigurationError, and a
    # lambda that raises fails the request: nothing is counted.
    #
    # @api private
    class RuleMatchCountOption
      # Reasons the admin adds to the service's: the lambda left the model
      # out, or the builder holds no rule the save would accept.
      REASONS = %i[not_counted_here incomplete].freeze

      def initialize(configuration: PermissionForge.configuration)
        @configuration = configuration
      end

      # @return [Boolean]
      def offered?
        value = @configuration.admin_rule_match_count
        return true if value.respond_to?(:call)

        value == true && !@configuration.tenant_enabled?
      end

      # @param controller [ActionController::Base] what the lambda is handed
      # @param preview [RulePreview] the builder's rule, as the save would write it
      # @param viewer [Object, nil] the acting admin (PermissionForge.current_user)
      # @return [Services::RuleMatchCount::Result]
      def count(controller:, preview:, viewer:)
        return unavailable(:incomplete) if preview.empty? || preview.refusal

        rule = preview.rule
        model = PermissionForge::Operators::RuleColumn.rule_model(rule)
        return Services::RuleMatchCount.call(rule: rule, viewer: viewer) unless model && lambda?

        scope = scope_for(controller, model)
        scope ? Services::RuleMatchCount.call(rule: rule, viewer: viewer, scope: scope) : unavailable(:not_counted_here)
      end

      private

      def lambda?
        @configuration.admin_rule_match_count.respond_to?(:call)
      end

      def scope_for(controller, model)
        scope = @configuration.admin_rule_match_count.call(controller, model)
        return if scope.nil?
        return scope if scope.is_a?(ActiveRecord::Relation) && scope.model == model

        raise PermissionForge::ConfigurationError,
              "admin_rule_match_count must return a relation of #{model.name} or nil (got #{scope.class})"
      end

      def unavailable(reason)
        Services::RuleMatchCount.result(:unavailable, reason: reason)
      end
    end
  end
end
