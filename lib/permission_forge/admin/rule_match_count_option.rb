# frozen_string_literal: true

module PermissionForge
  module Admin
    # What config.admin_rule_match_count lets the rule builder do: whether
    # the count is offered at all (#offered?), and the count of the rule the
    # builder holds (#count) or of a stored rule (#count_rule, the Rules
    # tab), under the acting admin's own access (Services::RuleMatchCount).
    # The service applies its access conditions whatever the option says;
    # the option decides only what the screens offer and in which rows they
    # count.
    #
    # Offered for `true` without tenancy, and for a lambda. A lambda returns
    # the relation to count in, or nil ("not this model", reason
    # :not_counted_here); anything else raises ConfigurationError, and a
    # lambda that raises fails the request: nothing is counted. The lambda
    # is the service's callable `scope:`: it runs only when a count will
    # follow, after every refusal the service can tell without it (no
    # viewer, no tenant, no Read, a join rule: path_outside_scope, …).
    #
    # @api private
    class RuleMatchCountOption
      # The reason the admin adds to the service's: the builder holds no
      # rule the save would accept.
      REASONS = %i[incomplete].freeze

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

        count_rule(controller: controller, rule: preview.rule, viewer: viewer)
      end

      # The count of a rule as it is (a stored rule, from the Rules tab), in
      # the rows the option counts in. `as` is the person a rule that
      # compares the current user is counted for: it changes the compared
      # value, never the rows counted (Services::RuleMatchCount).
      #
      # @param controller [ActionController::Base] what the lambda is handed
      # @param rule [PermissionSetRule]
      # @param viewer [Object, nil] the acting admin (PermissionForge.current_user)
      # @param as [Object, nil] a person who holds the rule's Permission Set
      # @return [Services::RuleMatchCount::Result]
      def count_rule(controller:, rule:, viewer:, as: nil)
        model = PermissionForge::Operators::RuleColumn.rule_model(rule)
        return Services::RuleMatchCount.call(rule: rule, viewer: viewer, as: as) unless model && lambda?

        Services::RuleMatchCount.call(rule: rule, viewer: viewer, as: as, scope: -> { scope_for(controller, model) })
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
