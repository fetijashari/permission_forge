# frozen_string_literal: true

require_relative '../html/admin_test_case'

module PermissionForge
  module Security
    # A refusal reason from config.admin_change_authorization and
    # config.admin_assignment_authorization: a hook that returns
    # PermissionForge.refusal(code, message:) in place of false refuses as
    # false does, the screens show the message (marked as the host's) and the
    # API returns it in its 403, the refusal event records the code and never
    # the message. Plain false and nil keep the generic sentence, the same 403
    # body and the same event. Every other option that answers yes or no
    # reads a refusal as no (YES_OR_NO, walked below); every hook option is
    # classified, so a new one has to say which it is.
    class AuthorizationRefusalReasonTest < Html::AdminTestCase
      API = '/permission_forge/api'
      CODE = 'security_officer_only'
      REASON = 'Only the security officer changes this set.'
      MARKUP = '<img src=x onerror="alert(1)"> <b>Ask</b> & wait'
      KEY = 'reports.sales_dashboard.view'

      # The rows a refused request must leave as they were.
      MODELS = %w[PermissionSet PermissionSetGroup Resource ResourceField ResourceAction PermissionSetRule
                  PermissionSetUser PermissionSetGroupUser PermissionSetCustomPermission].freeze

      # surface => [hook, verb, path, params]
      SCREENS = {
        "the set editor's save" => [:change, :patch, -> { "/permission_sets/#{@set.id}/apply" }, -> { { pf: { set: { name: 'Wider' } } } }],
        'the Delete confirmation page' => [:change, :get, -> { "/permission_sets/#{@set.id}/delete" }, -> { {} }],
        'the review step' => [:change, :post, -> { "/permission_sets/#{@set.id}/review" }, -> { { pf: { set: { name: 'Wider' } } } }],
        "an assignment's removal" => [:assignment, :delete, -> { "/assignments/#{@assignment.id}" }, -> { {} }],
        'a bulk assignment' => [:assignment, :post, -> { "/permission_sets/#{@set.id}/bulk_assignment" },
                                -> { { identifiers: @bo.email, expiry: 'never' } }]
      }.freeze

      ENDPOINTS = {
        'an API update of a Permission Set' => [:change, :patch, -> { "/permission_sets/#{id_of(@set)}" },
                                                -> { { permission_set: { description: 'Wider' } } }],
        'an API assignment' => [:assignment, :post, -> { "/permission_sets/#{id_of(@set)}/users" }, -> { { user_id: @bo.id } }]
      }.freeze

      # Every option that answers yes or no => the probe that tells whether
      # it let a request through, given what the option returns.
      YES_OR_NO = {
        'admin_assignment_authorization' => :assigns?,
        'admin_change_authorization' => :changes?,
        'api_auth' => :api_authenticates?,
        'api_action_authorization' => :api_changes?,
        'api_assignment_authorization' => :api_assigns?,
        'api_stats_authorization' => :api_shows_stats?,
        'audit_log_authorization' => :shows_audit_log?,
        'user_active_check' => :counts_as_active?,
        'action_guard_bypass' => :bypasses_action_guard?,
        'custom_permission_guard_bypass' => :bypasses_custom_permission_guard?
      }.freeze

      # Every other hook option, and what it answers instead of yes or no.
      OTHER_HOOKS = {
        'current_user_resolver' => 'the signed-in user',
        'user_list_resolver' => 'the people the screens list',
        'user_label_formatter' => "a person's label",
        'profile_builder' => 'the profile cached with the permissions',
        'on_field_filtered' => 'nothing: it is told about a filtered field, its answer is ignored',
        'on_rule_bypass' => 'nothing: it is told about a bypassed rule, its answer is ignored',
        'controller_action_resolver' => 'the Resource and action of a controller action',
        'request_context_resolver' => 'the request context the activation conditions read',
        'on_cache_failure' => 'nothing: it is told about a cache failure, its answer is ignored',
        'audit_actor_resolver' => 'who acts',
        'audit_request_context' => 'the request id and IP of an event',
        'api_pagination_handler' => 'a page of records',
        'admin_model_resolver' => 'the models the admin offers',
        'admin_back_url' => 'a URL',
        'admin_rule_operators' => 'the operators the rule builder offers (an Array or nil; anything else raises)',
        'uuid_generator' => 'a UUID'
      }.freeze

      def answer(hook, value)
        option = hook == :change ? :admin_change_authorization= : :admin_assignment_authorization=
        PermissionForge.configuration.public_send(option, ->(*) { value })
      end

      def id_of(record) = record.public_send(PermissionForge.configuration.api_record_identifier)

      def rows
        MODELS.to_h { |name| [name, "PermissionForge::#{name}".constantize.unscoped.order(:id).map(&:attributes)] }
      end

      def events_count = PermissionForge::AuditEvent.unscoped.count
      def last_event = PermissionForge::AuditEvent.unscoped.order(:id).last

      def generic(hook, api: false)
        reason = hook == :change ? 'change_not_authorized' : 'assignment_not_authorized'
        I18n.t(api ? "permission_forge.api.errors.#{reason}" : "permission_forge.flash.#{reason}")
      end

      # The last event is the refusal of `hook`: it holds the code under a key
      # of its own and nothing of the message.
      def assert_refusal_event(name, hook, code:, message: REASON)
        event = last_event
        reason = hook == :change ? 'change_not_authorized' : 'assignment_not_authorized'
        assert_equal [name, reason], [event.event, event.data['reason']]
        assert_equal({ 'refusal_code' => code }.compact, event.data.slice('refusal_code'), 'the code, only when there is one')
        assert_not_includes event.attributes.to_json, message, 'the message is never stored' if message
      end

      # ---- a refusal with a message --------------------------------------------------

      SCREENS.each do |surface, (hook, verb, path, params)|
        test 'a refusal with a message: the screen shows it, nothing changes, one refusal event holds the code and not ' \
             "the message (#{surface})" do
          answer(hook, PermissionForge.refusal(CODE, message: REASON))
          before = rows
          events = events_count

          public_send(verb, pf(instance_exec(&path)), params: instance_exec(&params))

          assert_response :redirect
          assert_equal [REASON, nil], [flash[:pf_host_alert], flash[:alert]]
          assert_equal before, rows, 'no row changed'
          assert_equal events + 1, events_count, 'one event: the refusal'
          assert_refusal_event('admin.auth_failed', hook, code: CODE)
          follow_redirect!
          assert_select '.pf-toast--alert[role=alert] .pf-toast__text > span[data-pf-host-data]', text: REASON
        end
      end

      ENDPOINTS.each do |surface, (hook, verb, path, params)|
        test 'a refusal with a message: the API returns it in the 403, nothing changes, one refusal event holds the code ' \
             "and not the message (#{surface})" do
          answer(hook, PermissionForge.refusal(CODE, message: REASON))
          before = rows
          events = events_count

          public_send(verb, "#{API}#{instance_exec(&path)}", params: instance_exec(&params), as: :json)

          assert_response :forbidden
          assert_equal({ 'error' => { 'status' => 403, 'messages' => REASON } }, response.parsed_body)
          assert_equal before, rows, 'no row changed'
          assert_equal events + 1, events_count, 'one event: the refusal'
          assert_refusal_event('api.auth_failed', hook, code: CODE)
        end
      end

      test 'a refusal of several sets shows the reason of the first set refused, and assigns none' do
        support = create_permission_set(name: 'Support')
        finance = create_permission_set(name: 'Finance')
        asked = []
        PermissionForge.configuration.admin_assignment_authorization = lambda { |_controller, target, _user_ids, _action|
          asked << target
          target.id == @set.id || PermissionForge.refusal(:"not_#{target.id}", message: "Not #{target.name}.")
        }

        post pf('/assignments'), params: { user_id: @bo.id, set_ids: [@set.id, support.id, finance.id], expiry: 'never' }

        refused = asked.last
        assert_includes [support.id, finance.id], refused.id
        assert_equal 1, asked.count { |target| target.id != @set.id }, 'nobody is asked after the first refusal'
        assert_equal "Not #{refused.name}.", flash[:pf_host_alert]
        assert_not PermissionForge::PermissionSetUser.exists?(user_id: @bo.id)
        assert_audit_event('admin.auth_failed', permission_set_id: refused.id, data: { 'refusal_code' => "not_#{refused.id}" })
      end

      # ---- what stays as it was ---------------------------------------------------------

      test 'plain false and nil: the flash, the 403 body and the event data are what they were' do
        [false, nil].each do |no|
          answer(:change, no)
          answer(:assignment, no)

          patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { set: { name: 'Wider' } } }
          assert_equal [generic(:change), nil], [flash[:alert], flash[:pf_host_alert]], no.inspect
          assert_equal({ 'method' => 'PATCH', 'path' => pf("/permission_sets/#{@set.id}/apply"),
                         'endpoint' => 'permission_forge/permission_sets#apply', 'reason' => 'change_not_authorized',
                         'hook' => 'admin_change_authorization', 'action' => 'update' }, last_event.data)
          follow_redirect!
          assert_select '.pf-toast--alert .pf-toast__text', text: generic(:change)
          assert_select '.pf-toast [data-pf-host-data]', count: 0

          delete pf("/assignments/#{@assignment.id}")
          assert_equal [generic(:assignment), nil], [flash[:alert], flash[:pf_host_alert]], no.inspect
          assert_equal({ 'method' => 'DELETE', 'path' => pf("/assignments/#{@assignment.id}"),
                         'endpoint' => 'permission_forge/assignments#destroy', 'reason' => 'assignment_not_authorized',
                         'hook' => 'admin_assignment_authorization', 'user_ids' => [@ana.id.to_s], 'user_count' => 1,
                         'action' => 'revoke' }, last_event.data)

          patch "#{API}/permission_sets/#{id_of(@set)}", params: { permission_set: { description: 'Wider' } }, as: :json
          assert_equal({ 'error' => { 'status' => 403, 'messages' => generic(:change, api: true) } }, response.parsed_body)
          assert_equal({ 'method' => 'PATCH', 'path' => "#{API}/permission_sets/#{id_of(@set)}",
                         'endpoint' => 'permission_forge/api/permission_sets#update', 'reason' => 'change_not_authorized',
                         'hook' => 'admin_change_authorization', 'action' => 'update' }, last_event.data)

          post "#{API}/permission_sets/#{id_of(@set)}/users", params: { user_id: @bo.id }, as: :json
          assert_equal({ 'error' => { 'status' => 403, 'messages' => generic(:assignment, api: true) } }, response.parsed_body)
          assert_equal({ 'method' => 'POST', 'path' => "#{API}/permission_sets/#{id_of(@set)}/users",
                         'endpoint' => 'permission_forge/api/permission_set_users#create',
                         'reason' => 'assignment_not_authorized', 'hook' => 'admin_assignment_authorization',
                         'user_ids' => [@bo.id.to_s], 'user_count' => 1, 'action' => 'grant' }, last_event.data)
        end
      end

      test 'a truthy answer that is no refusal still allows: true, 1, a String, a Symbol, a Hash' do
        [true, 1, 'no', :no, { allowed: false }].each_with_index do |yes, index|
          answer(:change, yes)
          answer(:assignment, yes)
          person = create_user(name: "Person #{index}")

          patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { set: { name: "Renamed #{index}" } } }
          post pf('/assignments'), params: { user_id: person.id, set_ids: [@set.id], expiry: 'never' }
          patch "#{API}/permission_sets/#{id_of(@set)}", params: { permission_set: { description: "Wider #{index}" } }, as: :json

          assert_response :ok
          assert_equal ["Renamed #{index}", "Wider #{index}"], [@set.reload.name, @set.description], yes.inspect
          assert PermissionForge::PermissionSetUser.exists?(user_id: person.id, permission_set_id: @set.id), yes.inspect
        end
      end

      test 'only a refusal refuses: an object that looks like one allows, a subclass refuses with its values read again' do
        answer(:change, Struct.new(:code, :message).new(CODE, REASON))
        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { set: { name: 'Renamed' } } }
        assert_equal ['Renamed', nil], [@set.reload.name, flash[:pf_host_alert]]

        own = Class.new(PermissionForge::AuthorizationRefusal) do
          def code = 'Not A Code'
          def message = "<b>Ask\nfirst</b>".html_safe
        end
        answer(:change, own.new(CODE, message: REASON))
        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { set: { name: 'Again' } } }

        assert_equal ['Renamed', '<b>Ask first</b>'], [@set.reload.name, flash[:pf_host_alert]]
        assert_refusal_event('admin.auth_failed', :change, code: nil, message: nil)
        follow_redirect!
        assert_select '.pf-toast--alert [data-pf-host-data]', text: '<b>Ask first</b>'
        assert_select '.pf-toast--alert b', count: 0
      end

      test 'a refusal without a usable code or message refuses with the generic sentence' do
        [PermissionForge.refusal, PermissionForge.refusal('Not a code!', message: " \n\t "), PermissionForge.refusal(:code_only)].each do |refusal|
          answer(:change, refusal)
          answer(:assignment, refusal)

          patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { set: { name: 'Wider' } } }
          assert_equal [generic(:change), nil], [flash[:alert], flash[:pf_host_alert]], refusal.inspect
          assert_refusal_event('admin.auth_failed', :change, code: refusal.code, message: nil)

          delete pf("/assignments/#{@assignment.id}")
          assert_equal [generic(:assignment), nil], [flash[:alert], flash[:pf_host_alert]], refusal.inspect
          assert_refusal_event('admin.auth_failed', :assignment, code: refusal.code, message: nil)

          patch "#{API}/permission_sets/#{id_of(@set)}", params: { permission_set: { description: 'Wider' } }, as: :json
          assert_equal generic(:change, api: true), response.parsed_body.dig('error', 'messages')
          assert_refusal_event('api.auth_failed', :change, code: refusal.code, message: nil)

          post "#{API}/permission_sets/#{id_of(@set)}/users", params: { user_id: @bo.id }, as: :json
          assert_equal generic(:assignment, api: true), response.parsed_body.dig('error', 'messages')
          assert_refusal_event('api.auth_failed', :assignment, code: refusal.code, message: nil)
        end
        assert PermissionForge::PermissionSetUser.exists?(@assignment.id)
        assert_equal 'Sales rep', @set.reload.name
      end

      # ---- where the message is printed ----------------------------------------------------

      test 'a message with markup is printed as text in the toast, in a dialog fragment and in the JSON body' do
        answer(:change, PermissionForge.refusal(:markup, message: MARKUP.html_safe))

        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { set: { name: 'Wider' } } }
        follow_redirect!
        assert_select '.pf-toast--alert [data-pf-host-data]', text: MARKUP
        assert_select '.pf-toast img, .pf-toast b', count: 0
        assert_includes response.body, ERB::Util.html_escape(MARKUP)

        # pf_admin.js asks for a confirmation page as a fragment and follows
        # the redirect with the same header: the fragment carries no alert,
        # which waits for the next page.
        get pf("/permission_sets/#{@set.id}/delete"), headers: { 'X-PF-Fragment' => '1' }
        assert_response :redirect
        follow_redirect!(headers: { 'X-PF-Fragment' => '1' })
        assert_no_match(/<html[\s>]/, response.body)
        assert_not_includes response.body, 'onerror'
        get pf('/')
        assert_select '.pf-toast--alert [data-pf-host-data]', text: MARKUP

        patch "#{API}/permission_sets/#{id_of(@set)}", params: { permission_set: { description: 'Wider' } }, as: :json
        assert_equal ['application/json', MARKUP], [response.media_type, response.parsed_body.dig('error', 'messages')]
      end

      test 'the longest message survives the redirect' do
        answer(:assignment, true)
        delete pf("/assignments/#{@assignment.id}")
        assert flash[:pf_undo].present?, 'the request before left an Undo in the flash'

        # The session cookie's JSON escapes every < of it as six characters.
        answer(:change, PermissionForge.refusal(:long, message: '<' * 1000))
        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { set: { name: 'Wider' } } }
        longest = "#{'<' * 299}…"

        assert_response :redirect
        assert_equal longest, flash[:pf_host_alert]
        follow_redirect!
        assert_select '.pf-toast--alert [data-pf-host-data]', text: longest
      end

      # ---- every option that answers yes or no ----------------------------------------------

      test 'every hook option is classified: it answers yes or no, or it returns something else' do
        hooks = PermissionForge::Admin::SettingsCatalog::DEFINITIONS.select { |definition| definition.type == :hook }.map(&:key)

        assert_equal hooks.sort, (YES_OR_NO.keys + OTHER_HOOKS.keys).sort,
                     'classify the hook option: YES_OR_NO (with a probe) or OTHER_HOOKS (with what it returns)'
        assert_empty YES_OR_NO.keys & OTHER_HOOKS.keys
        assert(OTHER_HOOKS.values.all?(&:present?))
      end

      test 'a refusal object refuses in every option that answers yes or no' do
        refusal = PermissionForge.refusal(:not_now, message: 'Not now.')

        problems = YES_OR_NO.flat_map do |option, probe|
          [("#{option}: true does not let the probe through, so it proves nothing" unless probe_with(probe, true)),
           ("#{option}: a refusal is read as yes" if probe_with(probe, refusal))].compact
        end

        assert_empty problems, problems.join("\n")
      end

      private

      # Runs a probe, then puts the suite's configuration back for the next.
      def probe_with(probe, value)
        send(probe, value)
      ensure
        ::ConfigurationSnapshot.restore!
      end

      def assigns?(value)
        PermissionForge.configuration.admin_assignment_authorization = ->(*) { value }
        person = create_user
        post pf('/assignments'), params: { user_id: person.id, set_ids: [@set.id], expiry: 'never' }
        PermissionForge::PermissionSetUser.exists?(user_id: person.id, permission_set_id: @set.id)
      end

      def changes?(value)
        PermissionForge.configuration.admin_change_authorization = ->(*) { value }
        name = "Renamed #{SecureRandom.hex(4)}"
        patch pf("/permission_sets/#{@set.id}/apply"), params: { pf: { set: { name: name } } }
        @set.reload.name == name
      end

      def api_authenticates?(value)
        PermissionForge.configuration.api_auth = ->(_controller) { value }
        get "#{API}/permission_sets", as: :json
        response.successful?
      end

      def api_changes?(value)
        PermissionForge.configuration.api_action_authorization = ->(*) { value }
        post "#{API}/permission_sets", params: { permission_set: { name: "API #{SecureRandom.hex(4)}" } }, as: :json
        response.created?
      end

      def api_assigns?(value)
        PermissionForge.configuration.api_assignment_authorization = ->(*) { value }
        post "#{API}/permission_sets/#{id_of(@set)}/users", params: { user_id: create_user.id }, as: :json
        response.created?
      end

      def api_shows_stats?(value)
        PermissionForge.configuration.api_stats_require_admin = true
        PermissionForge.configuration.api_stats_authorization = ->(_controller) { value }
        get "#{API}/stats", as: :json
        response.successful?
      end

      def shows_audit_log?(value)
        PermissionForge.configuration.audit_log_authorization = ->(_controller) { value }
        get pf('/audit')
        response.successful?
      end

      # The security audit's finding and PermissionSetUser#deactivated? read
      # the answer alike.
      def counts_as_active?(value)
        configuration = PermissionForge.configuration
        configuration.user_active_check = ->(_user) { value }
        report = PermissionForge::Services::SecurityAudit.call(
          configuration: configuration, checks: [PermissionForge::Services::SecurityAuditChecks::AssignmentCheck], environment: 'test'
        )
        flagged = report.findings.any? { |finding| finding.code == :inactive_users }
        assert_equal flagged, @assignment.deactivated?, 'the security audit and deactivated? disagree'
        !flagged
      end

      # @ana's set reads and edits Customer, so destroy is refused unless bypassed.
      def bypasses_action_guard?(value)
        PermissionForge.configuration.action_guard_bypass = ->(_user, _controller) { value }
        PermissionForge::ControllerActions::Authorizer.call(controller_path: 'customers', action_name: 'destroy', user: @ana,
                                                            controller: Object.new).allowed?
      end

      # Nobody holds KEY.
      def bypasses_custom_permission_guard?(value)
        PermissionForge.configure { |config| config.custom_permission KEY } unless PermissionForge.custom_permissions.declared?(KEY)
        PermissionForge.configuration.custom_permission_guard_bypass = ->(*) { value }
        PermissionForge::CustomPermissions::Guard.call(key: KEY, user: @ana).allowed?
      end
    end
  end
end
