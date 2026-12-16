# frozen_string_literal: true

require 'test_helper'
require 'open3'
require_relative '../support/static_guard'
require_relative '../support/boot_test_helpers'
require_relative '../support/emit_sites'

module PermissionForge
  # Every boot and configuration warning of the gem goes through one emitter,
  # PermissionForge::Warnings.emit, which decides the channel: the log always,
  # the terminal (standard error) where the log is not read — development, and
  # a console, runner, rake task, seed or job worker in any other environment —
  # unless the logger already writes there; nothing while a generator boots the
  # app; the terminal once per process and key. Before it, 25 sites chose
  # their channel one by one and only the development cache warning reached
  # standard error: every SECURITY warning (a fail-open condition) was in the
  # log only, which `bin/rails server` and `bin/rails runner` never show.
  #
  # Three guards:
  # - static: every `logger.warn` / `.error` / `.add` / `.fatal` (also on a
  #   local `log`), `Kernel.warn`, bare `warn`, `$stderr` or `STDERR` in lib/
  #   and app/ is the emitter's or in ALLOWLIST with a reason (a request-time
  #   log, a failure reported where it happened, a rake task's answer to its
  #   invoker, a deprecation);
  # - severity: every Warnings.emit key is in SEVERITY with the severity its
  #   site passes, and a reason when that is :config (SECURITY = access wider
  #   than configured, or a change unrecorded);
  # - audience: every key is in AUDIENCE with the audience its site passes,
  #   and a reason when that is :server (a warning about the admin or the API
  #   this process serves: a runner, a rake task, a console or a job serves
  #   neither, so it gets the log only — round 7, a-onboarding #23);
  # - policy: the emitter with an injected environment, server flag, generator
  #   flag, logger and io writes where POLICY says, and once per key on the
  #   terminal. The dummy app booted as a development runner proves the
  #   defaults end to end.
  class BootWarningsChannelTest < ActiveSupport::TestCase
    include BootTestHelpers

    GLOBS = %w[lib/**/*.rb lib/**/*.rake lib/**/*.tt app/**/*.rb app/**/*.erb].freeze
    # A logger's warn, Kernel.warn, a bare `warn` (not `.warn`, `:warn`,
    # `warn:`, `warn =`, `warn ?` — a local —, `warn!` or `warn?`), $stderr,
    # STDERR — in code with strings blanked and comments stripped
    # (StaticGuard); a word in a `%w[]` / `%i[]` list (strategy names) is no
    # call (PERCENT_LITERAL).
    NEEDLE = /(?:\blog(?:ger)?&?\.(?:warn|error|add|fatal)|Kernel\.warn)\b|(?<![.\w:])warn\b(?![\w!?]|\s*[:=?])|\$stderr\b|\bSTDERR\b/
    PERCENT_LITERAL = /%[wiWI][\[({<][^\])}>]*[\])}>]/
    CANONICAL = %w[lib/permission_forge/warnings.rb].freeze

    FAILED_HERE = 'a failure reported where it happened, request- or job-time: no boot or configuration warning'
    RAKE_ANSWER = "a rake task's answer to its invoker: standard error is the task's own channel (RakeAudit)"
    REQUEST_TIME = 'a request-time log, written where the request is: no boot or configuration warning'
    ALLOWLIST = [
      ['lib/permission_forge/services/mask_value.rb', /Rails\.logger&\.warn\("\[PermissionForge\] \#\{unknown_message/,
       "#{REQUEST_TIME} (a stored mask strategy that is not registered, once per name)"],
      ['lib/permission_forge/services/resource_field_generator.rb', /Rails\.logger&\.warn\("\[PermissionForge\] \#\{@resource\.name\} names no model/,
       "#{REQUEST_TIME} (field generation for a Resource whose name is no loadable model)"],
      ['lib/tasks/permission_forge_audit_events.rake', /warn "Refused: /, RAKE_ANSWER],
      ['lib/tasks/permission_forge_custom_permissions.rake', /warn "Refused: /, RAKE_ANSWER],
      ['lib/tasks/permission_forge.rake', /warn "FAIL_ON must be one of/, RAKE_ANSWER],
      ['lib/tasks/permission_forge.rake', /warn "Failing: /, RAKE_ANSWER],
      ['lib/tasks/permission_forge_gdpr.rake', /warn message/, RAKE_ANSWER],
      ['lib/permission_forge/rake_audit.rb', /def changing\(task, env: ENV, warn_io: \$stderr/, RAKE_ANSWER],
      ['lib/permission_forge/deprecation.rb', /def warn\(message, key: message/,
       'deprecations have a channel of their own: PermissionForge.deprecator (Rails.application.deprecators)'],
      ['lib/permission_forge/rls.rb', /Rails\.logger&\.warn\(/,
       'the result of a `permission_forge:rls:sync` run, logged by the run'],
      ['lib/permission_forge/virtual_fields.rb', /Rails\.logger&\.warn\("\[PermissionForge\] \#\{@klass\}/,
       "logged where a model's extra_fields_method raised; the boot-time consequence (its readers are not " \
       'masked) is VirtualReaders\' SECURITY warning through the emitter'],
      ['lib/permission_forge/cache/withheld_notice.rb', /Rails\.logger\.warn\(/,
       'the "rebuilt inside a transaction" notice: request-time, once per process by itself'],
      ['lib/permission_forge/cache/rails_cache.rb', /Rails\.logger&\.warn\(/,
       'PermissionForge.cache.clear on a store that cannot match keys: the call that asked is told'],
      ['lib/permission_forge/admin/controller_catalog.rb', /Rails\.logger&\.warn\("\[PermissionForge\] controller catalog skipped/,
       REQUEST_TIME],
      ['lib/permission_forge/audit/settings_observer.rb', /could not record the audit settings/,
       'a write that failed (reported where it happened), not a configuration warning'],
      ['lib/permission_forge/services/filters_response_attributes.rb', /Rails\.logger\.warn\("PermissionForge: unconfigured field/,
       "#{REQUEST_TIME} (unconfigured_field_strategy = :warn)"],
      ['lib/permission_forge/services/unscoped_query_detector.rb', /Rails\.logger&\.warn\("\[PermissionForge\] \#\{message\} SQL:/,
       "#{REQUEST_TIME} (unscoped_query_detection = :log)"],
      ['lib/permission_forge/services/resource_field_generator.rb', /skipped \#\{skipped\} blank field name/,
       "#{REQUEST_TIME} (field generation)"],
      ['lib/permission_forge/services/permission_set_cloner.rb', /skipped \#\{@skipped\.size\} row\(s\) with a blank name/,
       "#{REQUEST_TIME} (a copy that leaves blank-named rows out)"],
      ['lib/permission_forge/concerns/permission_scoped_findable.rb', /current_user is nil — permission_scoped returns unscoped/,
       "#{REQUEST_TIME} (nil_user_strategy)"],
      ['lib/permission_forge/concerns/permission_scoped_findable.rb', /current_user is nil — bypassing row-level rules/,
       "#{REQUEST_TIME} (nil_user_strategy)"],
      ['lib/permission_forge/open_transaction.rb', /Rails\.logger&\.error\("\[PermissionForge\] transaction end hook failed/,
       "#{FAILED_HERE} (a hook queued for the end of a transaction raised)"],
      ['lib/permission_forge/cache/failure.rb', /Rails\.logger\.error\("\[PermissionForge\] \#\{message\(payload\)\}/,
       "#{FAILED_HERE}: Cache::Failure is the one reporter of a store that did not confirm (log, notification, on_cache_failure)"],
      ['lib/permission_forge/cache/failure.rb', /Rails\.logger\.error\("\[PermissionForge\] \#\{EVENT\} \#\{source\} error/,
       "#{FAILED_HERE}: a cache_failure subscriber or on_cache_failure hook that raised"],
      ['lib/permission_forge/audit/failure.rb', /Rails\.logger\.error\("\[PermissionForge\] audit \#\{operation\} failed/,
       "#{FAILED_HERE}: Audit::Failure is the one reporter of an audit write or hook that failed"],
      ['lib/permission_forge/controller_actions/authorizer.rb', /Rails\.logger&\.error\("\[PermissionForge\] action_guard_bypass error/,
       "#{FAILED_HERE} (a raising action_guard_bypass counts as no bypass: the guard fails closed)"],
      ['lib/permission_forge/custom_permissions/guard.rb', /Rails\.logger&\.error\("\[PermissionForge\] custom_permission_guard_bypass error/,
       "#{FAILED_HERE} (a raising custom_permission_guard_bypass counts as no bypass: the guard fails closed)"],
      ['lib/permission_forge/services/data_subject_erasure.rb', /Rails\.logger&\.error\("\[PermissionForge\] on_erasure failed/,
       "#{FAILED_HERE} (an on_erasure callback that raised after the commit; also Rails.error)"],
      ['app/controllers/permission_forge/api/resources_controller.rb', /Rails\.logger\.error\("\[PermissionForge\] generate_fields failed/,
       "#{REQUEST_TIME} (an API request that failed, answered with its error)"]
    ].freeze

    # Per Warnings.emit key (the static part of an interpolated one): the
    # severity its site passes and, for :config, why the condition does not
    # widen access nor leave a change unrecorded (R2 review, P1-6). A new
    # warning takes its severity here deliberately.
    SEVERITY = {
      'audit_events_off' => [:security], 'audit_table_missing' => [:security], 'audit_table_unchecked' => [:security],
      'conditional_sets_without_context' => [:security], 'api_authorization_gap' => [:security],
      'tenantless_admin' => [:security], 'join_rules_not_auto_scoped' => [:security], 'rls_policy_drift' => [:security],
      'rls_not_postgresql' => [:security], 'virtual_readers.unmasked.' => [:security],
      'masked_models.unknown_listed.' => [:security], 'masked_models.unmaskable.' => [:security],
      'masking_sync_incomplete_at_boot' => [:security], 'masking_sync.token_not_taken.' => [:security],
      'masking_sync_store_failed' => [:security], 'masking_sync_failed' => [:security],
      'cache_process_local' => [:security], 'cache_unannounced_masking' => [:security],
      'masked_attributes.unmasked_without_user.' => [:security],
      'masked_attributes.write_refused_without_user.' => [:config, 'a write refused keeps the stored value: nothing is ' \
                                                                   'opened, a change may have been lost'],
      'web_request_middleware_above_hide' => [:security],
      'web_request_middleware_above_record' => [:config, 'under :bypass a read above the middleware returns the stored value, ' \
                                                         'as it always did: only its recording is missed'],
      'model_bindings.' => [:by_setting, 'ModelBindings::SEVERITY: tenant_model is :security (tenant isolation not as ' \
                                         'configured); another user class only points an association elsewhere'],
      'audit_actor_shared_login' => [:config, 'every change is recorded; only the actor is the shared login'],
      'unmasked_gdpr_fields' => [:config, 'access is what the rows configure; a recommendation to mask a field that looks personal'],
      'api_only_admin' => [:config, 'the admin pages fail (no cookies or session): nothing is open'],
      'api_authorization_unset' => [:config, 'the API refuses (403) what the missing lambda guards: it fails closed'],
      'boot_check_skipped.' => [:config, 'a check could not read the database; the runtime paths read it themselves'],
      'database_unreachable' => [:config, 'masking is applied by the first request or job that reaches the database'],
      'basic_auth_without_credentials' => [:config, 'the admin answers 401 to everything: it fails closed'],
      'cache_stale_permissions' => [:config, 'development only; its production twin, cache_process_local, is :security'],
      'cache_development_masking' => [:config, 'development only (the server re-reads the Resource names every 2 s); ' \
                                               'its production twin, cache_unannounced_masking, is :security'],
      'unscoped_detection_raise_in_production' => [:config, 'raising fails closed: an outage risk, not wider access'],
      'custom_permissions_unreadable' => [:config, 'the build denies every custom permission, the grants too: it fails closed'],
      'unknown_custom_permission' => [:config, 'the check of a key nobody declared answers false: it fails closed']
    }.freeze

    # Per Warnings.emit key (the static part of an interpolated one): the
    # audience its site passes. :all (the default) is every process; :server
    # needs its reason — what the warning is about that only a process
    # serving the admin or the API has. Every other warning describes data,
    # the cache or the models, which a runner, a rake task or a job uses too.
    SERVER_ONLY = 'outside a server process it goes to the log only'
    AUDIENCE = {
      'basic_auth_without_credentials' => [:server, 'the 401 is what the admin screens answer; a runner serves none, and ' \
                                                    'the credentials are often set for the server process only (PF_ADMIN_*)'],
      'audit_actor_shared_login' => [:server, 'the actor of a change made in the admin screens; a runner, a rake task ' \
                                              'or a job records its own actor (with_audit_actor)'],
      'api_only_admin' => [:server, 'the middlewares the admin screens need in the process that serves them'],
      'tenantless_admin' => [:server, 'what the admin and the API serve without a tenant'],
      'api_authorization_gap' => [:server, 'what the JSON API lets its callers change'],
      'api_authorization_unset' => [:server, 'what the JSON API refuses its callers'],
      'audit_events_off' => [:all], 'audit_table_missing' => [:all], 'audit_table_unchecked' => [:all],
      'conditional_sets_without_context' => [:all], 'join_rules_not_auto_scoped' => [:all], 'rls_policy_drift' => [:all],
      'rls_not_postgresql' => [:all], 'virtual_readers.unmasked.' => [:all], 'masked_models.unknown_listed.' => [:all],
      'masked_models.unmaskable.' => [:all], 'masking_sync_incomplete_at_boot' => [:all], 'masking_sync.token_not_taken.' => [:all],
      'masking_sync_store_failed' => [:all], 'masking_sync_failed' => [:all], 'cache_process_local' => [:all],
      'cache_unannounced_masking' => [:all], 'model_bindings.' => [:all], 'unmasked_gdpr_fields' => [:all],
      'boot_check_skipped.' => [:all], 'database_unreachable' => [:all], 'cache_stale_permissions' => [:all],
      'cache_development_masking' => [:all], 'unscoped_detection_raise_in_production' => [:all],
      'masked_attributes.unmasked_without_user.' => [:all],
      'masked_attributes.write_refused_without_user.' => [:all],
      'web_request_middleware_above_hide' => [:server, 'about the requests a server process serves'],
      'web_request_middleware_above_record' => [:server, 'about the requests a server process serves'],
      'custom_permissions_unreadable' => [:all], 'unknown_custom_permission' => [:all]
    }.freeze

    DEVELOPMENT = ActiveSupport::EnvironmentInquirer.new('development')
    TEST = ActiveSupport::EnvironmentInquirer.new('test')
    PRODUCTION = ActiveSupport::EnvironmentInquirer.new('production')

    # The channel policy: [environment, a server process?, a generator
    # running?, the logger already on the terminal?] => the channels.
    POLICY = {
      [DEVELOPMENT, false, false, false] => %i[log terminal], # console, runner, rake, db:seed
      [DEVELOPMENT, true, false, false] => %i[log terminal], # bin/rails server: it boots before its console logger attaches
      [DEVELOPMENT, false, false, true] => %i[log], # the log is already on the terminal
      [DEVELOPMENT, true, false, true] => %i[log],
      [DEVELOPMENT, false, true, false] => [], # bin/rails generate / destroy
      [TEST, false, false, false] => %i[log], # a test run reads its log and asserts
      [TEST, true, false, false] => %i[log],
      [PRODUCTION, true, false, false] => %i[log], # a server: its log is the record
      [PRODUCTION, false, false, false] => %i[log terminal], # console, runner, rake, seed, a job worker
      [PRODUCTION, false, false, true] => %i[log],
      [PRODUCTION, true, true, false] => [],
      [PRODUCTION, false, true, false] => []
    }.freeze

    # A :server warning: the policy above in a server process, the log alone
    # in any other (a console, a runner, a rake task, a seed, a job worker).
    SERVER_POLICY = {
      [DEVELOPMENT, false, false, false] => %i[log],
      [DEVELOPMENT, true, false, false] => %i[log terminal],
      [DEVELOPMENT, true, false, true] => %i[log],
      [DEVELOPMENT, false, true, false] => [],
      [DEVELOPMENT, true, true, false] => [],
      [TEST, true, false, false] => %i[log],
      [PRODUCTION, true, false, false] => %i[log],
      [PRODUCTION, false, false, false] => %i[log],
      [PRODUCTION, false, true, false] => []
    }.freeze

    DUMMY_APPLICATION = File.expand_path('../dummy/config/application', __dir__)

    setup { PermissionForge::Warnings.reset! }
    teardown { PermissionForge::Warnings.reset! }

    # ---- static guard ---------------------------------------------------------

    test 'every warning site in lib/ and app/ is the emitter or allow-listed with a reason' do
      hits = StaticGuard.scan(globs: GLOBS, needle: NEEDLE, canonical: CANONICAL, allowlist: ALLOWLIST)
                        .select { |hit| warning?(hit.line, erb: hit.file.end_with?('.erb')) }

      assert_empty hits.map(&:to_s),
                   'write boot/configuration warnings through PermissionForge::Warnings.emit(key, message, severity:); ' \
                   'a request-time log goes in ALLOWLIST with its reason'
    end

    # ---- severities -----------------------------------------------------------

    test 'every warning has its severity in SEVERITY, the one its site passes, and a reason when it is config' do
      sites = emit_sites
      problems = sites.filter_map do |key, severity, where|
        entry = SEVERITY.find { |name, _| key == name || (name.end_with?('.') && key.start_with?(name)) }&.last
        next "#{where} #{key}: not in SEVERITY" unless entry

        expected, reason = entry
        written = expected == :by_setting ? 'SEVERITY.fetch(setting, :config)' : expected.to_s
        next "#{where} #{key}: SEVERITY says #{written}, the site passes #{severity}" unless severity == written

        "#{where} #{key}: a :config warning needs its reason" if expected == :config && reason.to_s.strip.empty?
      end

      assert_empty problems
      assert_empty SEVERITY.keys.reject { |name| sites.any? { |key, _, _| key == name || key.start_with?(name) } },
                   'stale SEVERITY entries'
      assert_equal :security, PermissionForge::ModelBindings::SEVERITY[:tenant_model]
    end

    # ---- audiences ------------------------------------------------------------

    test 'every warning has its audience in AUDIENCE, the one its site passes, and a reason when it is server' do
      sites = emit_sites
      problems = sites.filter_map do |key, _severity, where, audience|
        entry = AUDIENCE.find { |name, _| key == name || (name.end_with?('.') && key.start_with?(name)) }&.last
        next "#{where} #{key}: not in AUDIENCE" unless entry

        expected, reason = entry
        next "#{where} #{key}: AUDIENCE says #{expected}, the site passes #{audience}" unless audience == expected.to_s

        "#{where} #{key}: a :server warning needs its reason" if expected == :server && reason.to_s.strip.empty?
      end

      assert_empty problems
      assert_equal SEVERITY.keys.sort, AUDIENCE.keys.sort, 'every warning has a severity and an audience'
      assert_equal %w[api_authorization_gap api_authorization_unset api_only_admin audit_actor_shared_login
                      basic_auth_without_credentials tenantless_admin web_request_middleware_above_hide
                      web_request_middleware_above_record],
                   AUDIENCE.select { |_, (audience)| audience == :server }.keys.sort
    end

    test 'a server warning is written where the server policy table says' do
      SERVER_POLICY.each do |(env, server, generator, on_terminal), expected|
        logger = ActiveSupport::Logger.new(on_terminal ? $stdout : StringIO.new)
        context = PermissionForge::Warnings::Context.new(env: env, server: server, generator: generator, logger: logger)

        assert_equal expected, PermissionForge::Warnings.channels(context, audience: :server),
                     "env=#{env} server=#{server} generator=#{generator} logger on terminal=#{on_terminal}"
        policy = POLICY[[env, server, generator, on_terminal]]
        assert_equal policy, PermissionForge::Warnings.channels(context), 'every other warning keeps the policy' if policy
      end
    end

    test 'a development runner logs a server warning and keeps it off standard error; a server prints it' do
      io = StringIO.new
      log = capture_rails_log do
        emitter(io, env: DEVELOPMENT, server: false).emit(:test_admin, 'the admin answers 401.', audience: :server)
      end
      assert_includes log, '[PermissionForge] the admin answers 401.'
      assert_empty io.string

      capture_rails_log { emitter(io, env: DEVELOPMENT, server: true).emit(:test_admin_served, 'served.', audience: :server) }
      assert_equal "[PermissionForge] served.\n", io.string
    end

    test 'the audience is one of the table' do
      assert_raises(ArgumentError) { emitter(StringIO.new, env: DEVELOPMENT).emit(:test_bad, 'x', audience: :nobody) }
      assert_equal %i[all server], PermissionForge::Warnings::AUDIENCES
    end

    test 'the allow-list and the canonical file are current' do
      StaticGuard.assert_allowlist_current(self, globs: GLOBS, needle: NEEDLE, canonical: CANONICAL, allowlist: ALLOWLIST)
    end

    # The negative fixture: what the needle must catch, and what it must leave alone.
    test 'the needle catches every way of writing a warning past the emitter and nothing else' do
      caught = ['Rails.logger.warn("x")', 'Rails.logger&.warn "x"', 'logger.warn(x)', 'Kernel.warn(message)',
                'warn "x"', '  warn message', '$stderr.puts(x)', 'STDERR.puts x', 'io = $stderr',
                'Rails.logger&.error("an error")', 'logger.add(Logger::WARN, x)', 'log.error(x)', 'Rails.logger.fatal(x)']
      left = ['PermissionForge::Deprecation.warn("x")', 'DEPRECATOR.warn(msg)', 'warn_io.puts(x)', 'warn_unmaskable(klass)',
              'logger.level = :warn', 'warn: lambda { }', 'config.log_level = :warn', '# Rails.logger.warn("in a comment")',
              'Rails.logger.info("x")', 'catalog.error(x)', 'puts "logger.warn inside a string"', 'def warn? = risk == :warn',
              'def warn!(config)', 'options: %i[block pass_through warn mask_all]', '%w[pass_through warn].include?(x)',
              "<%= warn ? 'x' : 'y' %>"]

      caught.each { |line| assert warning?(line), "not caught: #{line}" }
      left.each { |line| assert_not warning?(line), "caught: #{line}" }
    end

    # ---- the channel policy -----------------------------------------------------

    test 'the emitter writes where the policy table says' do
      POLICY.each do |(env, server, generator, on_terminal), expected|
        logger = ActiveSupport::Logger.new(on_terminal ? $stdout : StringIO.new)
        context = PermissionForge::Warnings::Context.new(env: env, server: server, generator: generator, logger: logger)

        assert_equal expected, PermissionForge::Warnings.channels(context),
                     "env=#{env} server=#{server} generator=#{generator} logger on terminal=#{on_terminal}"
      end
    end

    test 'the default context is this process' do
      context = PermissionForge::Warnings.context

      assert_equal Rails.env, context.env
      assert_equal false, context.server
      assert_equal false, context.generator
      assert_same Rails.logger, context.logger
      assert_equal true, PermissionForge::Warnings.context(generator: true).generator, 'an override'
      assert_equal %i[log], PermissionForge::Warnings.channels, 'the test environment: the log only'
    end

    test 'a SECURITY warning is logged and written to the terminal with its prefix' do
      io = StringIO.new
      log = capture_rails_log do
        emitter(io, env: DEVELOPMENT).emit(:test_fail_open, 'this setup fails open.', severity: :security)
      end

      assert_includes log, '[PermissionForge] SECURITY warning: this setup fails open.'
      assert_equal "[PermissionForge] SECURITY warning: this setup fails open.\n", io.string
    end

    test 'a configuration warning carries the gem prefix only' do
      io = StringIO.new
      log = capture_rails_log { emitter(io, env: PRODUCTION, server: false).emit(:test_config, 'WARNING: a setting.') }

      assert_includes log, '[PermissionForge] WARNING: a setting.'
      assert_equal "[PermissionForge] WARNING: a setting.\n", io.string
    end

    test 'the terminal gets a key once per process; the log gets every emission the site makes' do
      io = StringIO.new
      log = capture_rails_log do
        3.times { emitter(io, env: DEVELOPMENT).emit(:test_repeat, 'again') }
        emitter(io, env: DEVELOPMENT).emit(:test_other, 'another key')
      end

      assert_equal 1, io.string.scan('again').size
      assert_equal 1, io.string.scan('another key').size
      assert_equal 3, log.scan('again').size

      PermissionForge::Warnings.reset!
      capture_rails_log { emitter(io, env: DEVELOPMENT).emit(:test_repeat, 'again') }
      assert_equal 2, io.string.scan('again').size, 'reset! forgets the keys written'
    end

    test 'nothing is written while a generator boots the app' do
      io = StringIO.new
      log = capture_rails_log do
        emitter(io, env: DEVELOPMENT, generator: true).emit(:test_generator, 'the defaults', severity: :security)
      end

      assert_empty io.string
      assert_empty log
    end

    test 'a terminal that cannot be written never raises, and the log still gets the warning' do
      io = StringIO.new
      io.close_write
      log = capture_rails_log do
        assert_nothing_raised { emitter(io, env: DEVELOPMENT).emit(:test_closed, 'closed terminal') }
      end

      assert_includes log, 'closed terminal'
    end

    test 'the severity is one of the table' do
      assert_raises(ArgumentError) { emitter(StringIO.new, env: DEVELOPMENT).emit(:test_bad, 'x', severity: :loud) }
      assert_equal %i[security config], PermissionForge::Warnings::SEVERITIES.keys
    end

    test 'Warnings.emit is an Emitter for this process' do
      log = capture_rails_log { PermissionForge::Warnings.emit(:test_process, 'through the module', severity: :security) }

      assert_includes log, '[PermissionForge] SECURITY warning: through the module'
    end

    test 'a logger that writes to standard output or error is on the terminal' do
      assert PermissionForge::Warnings.logger_on_terminal?(ActiveSupport::Logger.new($stdout))
      assert PermissionForge::Warnings.logger_on_terminal?(ActiveSupport::Logger.new($stderr))
      assert_not PermissionForge::Warnings.logger_on_terminal?(ActiveSupport::Logger.new(StringIO.new))
      assert_not PermissionForge::Warnings.logger_on_terminal?(nil)
    end

    # ---- which process this is -------------------------------------------------

    # Each constant is what the server's own command loads before it boots
    # the app, never what `require "<gem>"` (Bundler.require in a runner)
    # loads: Puma::CLI (not puma), Unicorn::Launcher (bin/unicorn and
    # bin/unicorn_rails, not unicorn), PhusionPassenger::App (Passenger's
    # rack loaders, not phusion_passenger), Falcon::Command (bin/falcon and
    # bin/falcon-host, not falcon). Pitchfork has no such constant
    # (SERVER_PROGRAMS, below).
    test 'a server process is one bin/rails server or a web server command started' do
      assert_not_predicate PermissionForge::Warnings, :server_process?, 'the test runner'
      assert_equal %w[Rails::Server Puma::CLI Unicorn::Launcher PhusionPassenger::App Falcon::Command],
                   PermissionForge::Warnings::SERVER_COMMANDS

      PermissionForge::Warnings::SERVER_COMMANDS.each do |name|
        with_constant(name) { assert_predicate PermissionForge::Warnings, :server_process?, name }
      end
      assert_not_predicate PermissionForge::Warnings, :server_process?
    end

    # Pitchfork's and rackup's commands define no constant of their own
    # (bin/pitchfork requires what `require "pitchfork"` does; `bundle exec
    # rackup` boots Rack's handler, never Puma::CLI): the program name says
    # it. Review of round 7 (P2-8): pitchfork rewrites $0 (its process
    # title), so the original program name (Process.argv0) is read as well
    # — and $0 still, as `bundle exec` loads a Ruby binstub in its own
    # process and sets $0 to it, leaving Process.argv0 `bundle`.
    test 'a process the pitchfork or rackup command started is a server, by its original program name' do
      assert_equal %w[pitchfork rackup], PermissionForge::Warnings::SERVER_PROGRAMS
      server = ->(argv0, program_name) { PermissionForge::Warnings.server_process?(started_as: argv0, program_name: program_name) }

      assert server.call('/srv/app/bin/pitchfork', 'pitchfork (gen:0) worker[1]'), 'pitchfork, its $0 rewritten'
      assert server.call('/usr/local/bin/rackup', '/usr/local/bin/rackup'), 'rackup'
      assert server.call('/usr/local/bin/bundle', '/srv/app/vendor/bin/rackup'), 'bundle exec rackup, loaded in process'
      assert_not server.call('/usr/local/bin/pitchfork-not', 'pitchfork-not'), 'another program'
      assert_not server.call('/usr/local/bin/bundle', 'pitchfork (gen:0) worker[1]'), 'a title is no program name'
      assert_not_predicate PermissionForge::Warnings, :server_process?, 'the test runner'
    end

    test 'generator_running? has one definition, which BootChecks and Audit::BootWarnings delegate to' do
      assert_equal PermissionForge::Warnings::GENERATOR_COMMANDS, PermissionForge::BootChecks::GENERATOR_COMMANDS
      assert_not_predicate PermissionForge::Warnings, :generator_running?

      with_constant('Rails::Command::GenerateCommand') do
        assert_predicate PermissionForge::Warnings, :generator_running?
        assert_predicate PermissionForge::BootChecks, :generator_running?
        assert_predicate PermissionForge::Audit::BootWarnings, :generator_running?
      end
    end

    # ---- the defaults, end to end -------------------------------------------------

    # Field test: `bin/rails runner` and `db:seed` in development showed none
    # of the boot warnings (log/development.log only). The dummy boots as a
    # development runner would (no server command, a file logger, Rails'
    # development :memory_store, an empty in-memory database): every
    # applicable warning is on standard error once, and in the log.
    test 'a development runner prints each applicable warning once on standard error' do
      out, err, status = boot_dummy(logger_to_stdout: false)

      assert status.success?, "boot aborted (exit #{status.exitstatus}):\n#{out}\n#{err}"
      warnings = err.lines.grep(/\A\[PermissionForge\]/)
      assert_match(/Development: the permission cache is in memory \(cache_backend = :memory\), one per process/, err)
      assert_match(/auto-applied masking \(auto_apply_masked_attributes = :auto\) takes its models from the Resource rows/, err)
      assert_match(/Auto-applied masking is not complete at boot/, err, 'no Resource table in an empty database')
      assert_equal warnings.uniq, warnings, "a warning written twice:\n#{err}"
      assert_includes out, 'BOOTED', out
    end

    test 'a development runner whose logger is on standard output gets no second copy' do
      out, err, status = boot_dummy(logger_to_stdout: true)

      assert status.success?, "boot aborted (exit #{status.exitstatus}):\n#{out}\n#{err}"
      assert_match(/Development: the permission cache is/, out, 'logged')
      assert_empty err.lines.grep(/\A\[PermissionForge\]/), err
    end

    private

    # An emitter on `io` under this process's context with `overrides` (the
    # logger is Rails.logger: capture_rails_log sets it).
    def emitter(io, **overrides)
      PermissionForge::Warnings::Emitter.new(io: io, context: PermissionForge::Warnings.context(**overrides))
    end

    # Whether the line (its comment stripped, strings blanked) writes a
    # warning past the emitter.
    def emit_sites = EmitSites.all(StaticGuard.files(%w[lib/**/*.rb app/**/*.rb]))

    def warning?(line, erb: false)
      StaticGuard.code_of(line, erb: erb).gsub(PERCENT_LITERAL, '').match?(NEEDLE)
    end

    # Boots test/dummy in a child process as `bin/rails runner` would in
    # development: no server command loaded, an in-memory database with no
    # tables (nothing is written to disk).
    def boot_dummy(logger_to_stdout:)
      logger = logger_to_stdout ? 'Rails.application.config.logger = ActiveSupport::Logger.new($stdout)' : ''
      script = <<~RUBY
        require #{DUMMY_APPLICATION.dump}
        #{logger}
        Rails.application.initialize!
        puts 'BOOTED'
      RUBY
      env = { 'RAILS_ENV' => 'development', 'DATABASE_URL' => 'sqlite3::memory:', 'DB' => nil }
      Open3.capture3(env, RbConfig.ruby, '-e', script)
    end

    # Defines the constant `path` (a class) for the block, under the modules
    # it creates when missing, and removes what it added.
    def with_constant(path)
      skip "#{path} is loaded in this process" if Object.const_defined?(path, false)
      added = define_constant(path)
      yield
    ensure
      added&.reverse_each { |scope, name| scope.send(:remove_const, name) }
    end

    # @return [Array<Array(Module, String)>] what was defined, outermost first
    def define_constant(path)
      *namespaces, name = path.split('::')
      added = []
      parent = namespaces.inject(Object) do |scope, namespace|
        added << [scope, namespace] unless scope.const_defined?(namespace, false)
        scope.const_defined?(namespace, false) ? scope.const_get(namespace, false) : scope.const_set(namespace, Module.new)
      end
      parent.const_set(name, Class.new)
      added << [parent, name]
    end
  end
end
