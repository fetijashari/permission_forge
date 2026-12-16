# frozen_string_literal: true

module PermissionForge
  module CustomPermissions
    # Decides whether a request may run an action that requires a custom
    # permission (`require_custom_permission`). The guard
    # ({PermissionForge::Concerns::CustomPermissionGuard}) raises on a denied
    # decision; the view helper `custom_permission?` answers the same question
    # to hide a link.
    #
    # Decision order — the first row that applies wins:
    #   1. a key nobody declared → unknown_custom_permission_strategy (:raise raises, :deny denies)
    #   2. no user               → deny with :nil_user_denied (whatever nil_user_strategy says)
    #   3. config.custom_permission_guard_bypass returns true → allow
    #   4. the user holds the key (`user.custom_permission?`) → allow
    #   5. anything else         → deny
    #
    # `action_guard_bypass` is not asked: a custom permission has its own
    # opt-in. Only an exact `true` from the bypass or the check allows; a
    # bypass that raises counts as no bypass, and a user object without
    # `custom_permission?` is denied.
    #
    # @example
    #   Guard.call(key: 'reports.sales_dashboard.view', user: current_user).allowed? # => true
    #
    # @api public
    class Guard
      # Every outcome and whether it lets the request through.
      REASONS = {
        granted: true,
        guard_bypassed: true,
        nil_user_denied: false,
        custom_permission_denied: false
      }.freeze

      # The rule.bypassed reason of the one allowed outcome that skips the
      # Permission Sets.
      BYPASS_REASONS = { guard_bypassed: 'guard_bypass' }.freeze

      # What {.call} answers: `allowed?` / `denied?`, `reason` (a key of
      # REASONS), `key` (the key asked, as a String) and `bypass_reason`.
      # Read through these methods; `allowed` is the raw flag behind
      # `allowed?`.
      #
      # @api public
      Decision = Struct.new(:allowed, :reason, :key, keyword_init: true) do
        # @return [Boolean] whether the request may run the action
        def allowed? = allowed == true

        # @return [Boolean]
        def denied? = !allowed?

        # @return [String, nil] the rule.bypassed reason, when the bypass let it through
        def bypass_reason = BYPASS_REASONS[reason]
      end

      # @param key [String, Symbol] the custom permission key
      # @param user [Object, nil] defaults to PermissionForge.current_user
      # @param controller [Object, nil] the controller instance, handed to
      #   config.custom_permission_guard_bypass
      # @param configuration [PermissionForge::Configuration]
      # @return [Decision]
      # @raise [PermissionForge::UnknownCustomPermissionError] for a key nobody declared, under :raise
      def self.call(...) = new(...).call

      # Same arguments as {.call}.
      #
      # @return [Boolean] whether the request may run the action
      def self.allowed?(...) = call(...).allowed?

      # What to check, plus the injectable dependencies — all keywords.
      def initialize(key:, user: PermissionForge.current_user, controller: nil, configuration: PermissionForge.configuration)
        @key = key
        @user = user
        @controller = controller
        @configuration = configuration
      end

      # @return [Decision]
      def call
        @name = CustomPermissions.checked_key(@key)
        return decide(:custom_permission_denied) if @name.nil?
        return decide(:nil_user_denied) if @user.nil?
        return decide(:guard_bypassed) if bypassed?
        return decide(:custom_permission_denied) unless @user.respond_to?(:custom_permission?)

        decide(@user.custom_permission?(@name) == true ? :granted : :custom_permission_denied)
      end

      private

      def decide(reason)
        Decision.new(allowed: REASONS.fetch(reason), reason: reason, key: @name || CustomPermissions.as_key(@key))
      end

      # Only an explicit true skips the check. A raising (or non-callable)
      # bypass counts as "no bypass": the Permission Sets still decide.
      def bypassed?
        bypass = @configuration.custom_permission_guard_bypass
        return false if bypass.nil?

        bypass.call(@user, @controller, @name) == true
      rescue StandardError => e
        log_bypass_error(e)
        false
      end

      def log_bypass_error(error)
        return unless defined?(Rails) && Rails.respond_to?(:logger)

        Rails.logger&.error("[PermissionForge] custom_permission_guard_bypass error: #{error.class}: #{error.message}")
      end
    end
  end
end
