# frozen_string_literal: true

require 'test_helper'
require_relative '../audit/runtime_support'

module PermissionForge
  module ControllerActions
    # require_custom_permission: the controller macro, the decision
    # (CustomPermissions::Guard), the runtime events and the view helper.
    class CustomPermissionGuardTest < ActiveSupport::TestCase
      include PermissionForge::Audit::RuntimeSupport

      GUARD = PermissionForge::Concerns::CustomPermissionGuard
      KEY = 'reports.sales_dashboard.view'
      EXPORT = 'reports.monthly.export'

      setup do
        PermissionForge.configure do |config|
          config.custom_permission KEY
          config.custom_permission EXPORT
        end
        @user = create_user(name: 'Grace Hopper')
        @set = create_permission_set(name: 'Reporting')
        create_permission_set_user(user: @user, permission_set: @set)
        Current.user = @user
      end

      def guarded(&)
        Class.new(::ApplicationController) do
          include GUARD

          def self.name = 'SalesDashboardsController'

          %i[index show export download].each { |action| define_method(action) { head(:ok) } }

          class_eval(&) if block_given?
        end
      end

      def run_guard(klass, action, user: @user)
        Current.user = user
        controller = klass.new
        controller.action_name = action
        controller.send(:pf_require_custom_permissions!)
        :ran
      end

      def grant(key = KEY, set: @set)
        set.custom_permissions.create!(key: key)
      end

      # --- allowed and refused ------------------------------------------------------------

      test 'a holder of the key runs the action' do
        grant
        controller = guarded { require_custom_permission KEY }

        assert_equal :ran, run_guard(controller, 'index')
      end

      test 'a person without the key is refused with :custom_permission_denied and the key' do
        controller = guarded { require_custom_permission KEY }

        error = assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index') }

        assert_equal :custom_permission_denied, error.reason
        assert_equal KEY, error.custom_permission
        assert_same @user, error.user
        assert_equal 'sales_dashboards', error.controller_path
        assert_nil error.resource
        assert_nil error.action
        assert_equal "Not authorized: the custom permission '#{KEY}' is required (sales_dashboards)", error.message
      end

      test 'a muting set holding the key refuses the action' do
        grant
        muting = create_permission_set(name: 'No dashboards', is_muting: true)
        grant(set: muting)
        create_permission_set_user(user: @user, permission_set: muting)
        controller = guarded { require_custom_permission KEY }

        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index', user: User.find(@user.id)) }
      end

      test 'nobody signed in is refused, whatever nil_user_strategy and action_guard_nil_user_strategy say' do
        controller = guarded { require_custom_permission KEY }
        PermissionForge.configuration.nil_user_strategy = :bypass
        PermissionForge.configuration.action_guard_nil_user_strategy = :bypass

        error = assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index', user: nil) }

        assert_equal [:nil_user_denied, KEY], [error.reason, error.custom_permission]
        assert_nil error.user
        event = assert_audit_event('action.denied')
        assert_equal %w[nil_user_denied custom_permission_guard], [event.data['reason'], event.data['via']]
        decision = PermissionForge::CustomPermissions::Guard.call(key: KEY, user: nil)
        assert_equal [false, :nil_user_denied], [decision.allowed?, decision.reason]
      end

      test 'every declaration that covers the action must be held' do
        grant
        controller = guarded do
          require_custom_permission KEY
          require_custom_permission EXPORT
        end

        error = assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index') }
        assert_equal EXPORT, error.custom_permission

        grant(EXPORT)
        assert_equal :ran, run_guard(controller, 'index', user: User.find(@user.id))
      end

      test 'a user object without custom_permission? is refused' do
        controller = guarded { require_custom_permission KEY }

        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index', user: Object.new) }
      end

      # --- keys checked at class load -------------------------------------------------------

      test 'a key nobody declared raises when the controller loads, under :raise' do
        error = assert_raises(PermissionForge::UnknownCustomPermissionError) { guarded { require_custom_permission 'reports.typo.view' } }

        assert_equal 'reports.typo.view', error.key
      end

      test 'under :deny a key nobody declared loads, and every request is refused with a warning' do
        PermissionForge.configuration.unknown_custom_permission_strategy = :deny
        controller = guarded { require_custom_permission 'reports.typo.view' }

        log = capture_log do
          assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index') }
        end

        assert_match(/custom permission "reports.typo.view", which no config.custom_permission declares: denied/, log)
      end

      test 'a malformed key raises ArgumentError when the controller loads, under either strategy' do
        ['Reports.view', 'reports', '', nil, 42, 'reports.view.label'].each do |key|
          error = assert_raises(ArgumentError, key.inspect) { guarded { require_custom_permission key } }
          assert_includes error.message, 'is not a custom permission key'
        end

        PermissionForge.configuration.unknown_custom_permission_strategy = :deny
        assert_raises(ArgumentError) { guarded { require_custom_permission 'Reports.view' } }
      end

      test 'a Symbol key is the same key' do
        grant
        controller = guarded { require_custom_permission KEY.to_sym }

        assert_equal [KEY], controller.pf_custom_permission_requirements.map(&:key)
        assert_equal :ran, run_guard(controller, 'index')
      end

      # --- only / except --------------------------------------------------------------------

      test 'only: covers the named actions alone' do
        controller = guarded { require_custom_permission EXPORT, only: %i[export download] }

        assert_equal :ran, run_guard(controller, 'index')
        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'export') }
        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'download') }
      end

      test 'an only: naming an action the controller lacks raises under raise_on_missing_callback_actions' do
        controller = guarded { require_custom_permission EXPORT, only: :exprot }
        was = ActionController::Base.raise_on_missing_callback_actions
        ActionController::Base.raise_on_missing_callback_actions = true

        error = assert_raises(AbstractController::ActionNotFound) { run_guard(controller, 'export') }
        assert_includes error.message, 'exprot'
        assert_raises(AbstractController::ActionNotFound) { run_guard(guarded { require_custom_permission EXPORT, except: :indx }, 'index') }
      ensure
        ActionController::Base.raise_on_missing_callback_actions = was
      end

      test 'without that setting, an only: naming an action the controller lacks covers every action: refused, never open' do
        controller = guarded { require_custom_permission EXPORT, only: :exprot }

        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'export') }
        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index') }
        grant(EXPORT)
        assert_equal :ran, run_guard(controller, 'export')
      end

      test 'except: covers every action but the named ones' do
        controller = guarded { require_custom_permission KEY, except: 'index' }

        assert_equal :ran, run_guard(controller, 'index')
        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'show') }
      end

      test 'only: and except: together, an empty list or a blank name are refused when the controller loads' do
        [{ only: :index, except: :show }, { only: [] }, { except: [] }, { only: [''] }, { only: [:index, 1] }].each do |options|
          error = assert_raises(ArgumentError, options.inspect) { guarded { require_custom_permission KEY, **options } }
          assert_match(/require_custom_permission: /, error.message)
        end
      end

      # --- inheritance ----------------------------------------------------------------------

      test 'a subclass inherits the declarations and adds its own, for itself only' do
        grant
        parent = guarded { require_custom_permission KEY }
        child = Class.new(parent) { require_custom_permission EXPORT, only: :export }
        sibling = Class.new(parent)

        assert_equal [KEY, EXPORT], child.pf_custom_permission_requirements.map(&:key)
        assert_equal [KEY], parent.pf_custom_permission_requirements.map(&:key)
        assert_same parent.pf_custom_permission_requirements, sibling.pf_custom_permission_requirements
        assert_predicate child.pf_custom_permission_requirements, :frozen?

        assert_equal :ran, run_guard(child, 'index')
        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(child, 'export') }
        assert_equal :ran, run_guard(sibling, 'export')
      end

      test 'a controller without a declaration runs every action, and the macro installs one callback' do
        controller = guarded
        callbacks = controller._process_action_callbacks.select { |callback| callback.filter == GUARD::CALLBACK }

        assert_equal 1, callbacks.size
        assert_equal :ran, run_guard(controller, 'index')
      end

      # --- the audit event ------------------------------------------------------------------

      test 'a refusal is stored as action.denied (custom_permission_denied) naming the key' do
        controller = guarded { require_custom_permission KEY }

        assert_difference -> { AuditEvent.where(event: 'action.denied').count }, 1 do
          assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index') }
        end

        event = assert_audit_event('action.denied', subject_user_id: @user.id.to_s, actor_label: 'Grace Hopper',
                                                    source: 'runtime')
        assert_nil event.record_type
        assert_equal({ 'reason' => 'custom_permission_denied', 'via' => 'custom_permission_guard',
                       'custom_permission' => KEY, 'controller' => 'sales_dashboards', 'action_name' => 'index' }, event.data)
      end

      test 'the refusal reads as a sentence naming the key in every locale' do
        controller = guarded { require_custom_permission KEY }
        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index') }
        event = assert_audit_event('action.denied')
        view = PermissionForge::AuditEventsController.new.view_context
        lookups = PermissionForge::Admin::AuditLookups.new([event])

        PermissionForge::BUNDLED_LOCALES.each do |locale|
          I18n.with_locale(locale) do
            sentence = view.pf_audit_sentence(event, lookups)
            assert_includes sentence, KEY, locale
            assert_includes sentence, 'Grace Hopper', locale
          end
        end
      end

      test 'a granted request publishes nothing' do
        grant
        controller = guarded { require_custom_permission KEY }

        payloads = published('action.denied') { run_guard(controller, 'index') }
        payloads += published('rule.bypassed') { run_guard(controller, 'index') }

        assert_empty payloads
      end

      # --- the bypass -----------------------------------------------------------------------

      test 'action_guard_bypass does not reach the custom permission guard' do
        PermissionForge.configuration.action_guard_bypass = ->(_user, _controller) { true }
        controller = guarded { require_custom_permission KEY }

        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index') }
      end

      test 'custom_permission_guard_bypass is off by default and lets the chosen people through when set' do
        assert_nil PermissionForge::Configuration.new.custom_permission_guard_bypass
        controller = guarded { require_custom_permission KEY }
        seen = []
        PermissionForge.configuration.custom_permission_guard_bypass = lambda do |user, guarded_controller, key|
          seen << [user, guarded_controller.class, key]
          user.name == 'Grace Hopper'
        end

        payloads = published('rule.bypassed') { assert_equal :ran, run_guard(controller, 'index') }

        assert_equal [[@user, controller, KEY]], seen
        assert_equal([%w[guard_bypass custom_permission_guard]], payloads.map { |p| p[:data].values_at('reason', 'via') })
        assert_equal KEY, payloads.first[:data]['custom_permission']
        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index', user: create_user(name: 'Bo')) }
      end

      test 'the bypass is not asked for nobody, and only an exact true lets through' do
        controller = guarded { require_custom_permission KEY }
        asked = 0
        PermissionForge.configuration.custom_permission_guard_bypass = lambda { |*|
          asked += 1
          'yes'
        }

        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index', user: nil) }
        assert_equal 0, asked
        assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index') }
        assert_equal 1, asked
      end

      test 'a bypass that raises counts as no bypass and is logged' do
        PermissionForge.configuration.custom_permission_guard_bypass = ->(*) { raise ArgumentError, 'boom' }
        controller = guarded { require_custom_permission KEY }

        log = capture_log do
          assert_raises(PermissionForge::ActionNotAuthorizedError) { run_guard(controller, 'index') }
        end

        assert_includes log, '[PermissionForge] custom_permission_guard_bypass error: ArgumentError: boom'
      end

      # --- the decision and the view helper -------------------------------------------------

      test 'Guard.call answers the decision the guard acts on' do
        grant
        decision = PermissionForge::CustomPermissions::Guard.call(key: KEY, user: @user)
        assert_equal [true, :granted, KEY], [decision.allowed?, decision.reason, decision.key]

        decision = PermissionForge::CustomPermissions::Guard.call(key: EXPORT, user: @user)
        assert_equal [false, :custom_permission_denied], [decision.allowed?, decision.reason]
        assert PermissionForge::CustomPermissions::Guard.call(key: EXPORT, user: nil).denied?
        assert_raises(PermissionForge::UnknownCustomPermissionError) do
          PermissionForge::CustomPermissions::Guard.call(key: 'reports.typo.view', user: @user)
        end
      end

      test 'the view helper answers what the guard would, the bypass included' do
        grant
        controller = guarded
        view = controller.new.view_context

        assert view.custom_permission?(KEY)
        assert_not view.custom_permission?(EXPORT)
        assert_not view.custom_permission?(KEY, user: nil)
        assert_raises(PermissionForge::UnknownCustomPermissionError) { view.custom_permission?('reports.typo.view') }

        PermissionForge.configuration.custom_permission_guard_bypass = ->(_user, view_controller, _key) { view_controller.is_a?(controller) }
        assert view.custom_permission?(EXPORT)
      end

      private

      def capture_log
        output = StringIO.new
        previous = Rails.logger
        Rails.logger = ActiveSupport::Logger.new(output)
        yield
        output.string
      ensure
        Rails.logger = previous
      end
    end

    # The guard end to end: real requests through the router.
    class CustomPermissionGuardIntegrationTest < ActionDispatch::IntegrationTest
      KEY = 'reports.sales_dashboard.view'

      setup do
        PermissionForge.configure { |config| config.custom_permission KEY }
        @old_resolver = PermissionForge.configuration.current_user_resolver
        @user = create_user
        @set = create_permission_set(name: 'Reporting')
        create_permission_set_user(user: @user, permission_set: @set)
        user = @user
        PermissionForge.configuration.current_user_resolver = -> { user }
        Object.const_set(:PfSalesDashboardsController, Class.new(::ApplicationController) do
          include PermissionForge::Concerns::CustomPermissionGuard

          require_custom_permission KEY
          skip_before_action :pf_require_custom_permissions!, only: :health

          def index = render(inline: "<%= custom_permission?('#{KEY}') ? 'yes' : 'no' %>")
          def health = head(:ok)
        end)
      end

      teardown do
        Object.send(:remove_const, :PfSalesDashboardsController)
        PermissionForge.configuration.current_user_resolver = @old_resolver
      end

      PROBE_ROUTES = lambda do
        get 'pf_sales_dashboard', to: 'pf_sales_dashboards#index'
        get 'pf_sales_dashboard/health', to: 'pf_sales_dashboards#health'
      end

      # `with_routing` reaches an integration test's requests from Rails 7.2
      # on. On 7.1 the probe routes are appended to the app's own routes and
      # the app's routes are drawn again afterwards.
      def with_probe_routes(&)
        return with_appended_routes(&) if Rails.gem_version < Gem::Version.new('7.2')

        with_routing do |routes|
          routes.draw(&PROBE_ROUTES)
          yield
        end
      end

      def with_appended_routes
        routes = Rails.application.routes
        routes.disable_clear_and_finalize = true
        routes.draw(&PROBE_ROUTES)
        yield
      ensure
        routes.disable_clear_and_finalize = false
        Rails.application.reload_routes!
      end

      test 'a request is refused (403) without the key and answered with it; a skipped action runs' do
        with_probe_routes do
          get '/pf_sales_dashboard'
          assert_response :forbidden

          get '/pf_sales_dashboard/health'
          assert_response :ok

          @set.custom_permissions.create!(key: KEY)

          get '/pf_sales_dashboard'
          assert_response :ok
          assert_equal 'yes', response.body
        end
      end
    end
  end
end
