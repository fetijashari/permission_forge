# frozen_string_literal: true

require 'test_helper'

module PermissionForge
  module Services
    # The custom permission check: what a user's permission hash carries
    # (PermissionHashBuilder), what `custom_permission?` answers from it,
    # what the admin's effective access says about it, and what a rebuild
    # costs.
    class CustomPermissionChecksTest < ActiveSupport::TestCase
      KEY = 'reports.sales_dashboard.view'
      EXPORT = 'reports.monthly.export'
      TABLE = PermissionForge::PermissionSetCustomPermission

      setup do
        PermissionForge.configure do |config|
          config.custom_permission KEY
          config.custom_permission EXPORT
        end
        @user = create_user
        @granting = holder_set('Reporting')
      end

      teardown do
        PermissionForge.configuration.request_context_resolver = -> { {} }
        PermissionForge.configuration.conditional_sets_strict_mode = false
      end

      # --- granting and muting --------------------------------------------------------

      test 'a granting set holding an active row grants the key; nothing else is granted' do
        @granting.custom_permissions.create!(key: KEY)

        assert fresh.custom_permission?(KEY)
        assert fresh.custom_permission?(KEY.to_sym), 'a Symbol asks the same key'
        assert_not fresh.custom_permission?(EXPORT)
        assert PermissionForge.custom_permission?(fresh, KEY)
        assert_equal({ KEY.to_sym => true }, fresh.permissions_hash.dig(:permissions, :custom_permissions))
      end

      test 'PermissionForge.custom_permission? answers true or false only, whatever a host user object returns' do
        truthy = Object.new
        truthy.define_singleton_method(:custom_permission?) { |_key| 'yes' }
        assert_equal false, PermissionForge.custom_permission?(truthy, KEY)
        truthy.define_singleton_method(:custom_permission?) { |_key| true }
        assert_equal true, PermissionForge.custom_permission?(truthy, KEY)
      end

      test 'the hash always has the section, empty when the sets hold no custom permission' do
        assert_equal({}, fresh.permissions_hash.dig(:permissions, :custom_permissions))
        assert_equal({}, PermissionHashBuilder.call(user: @user, permission_sets: [@granting])[:custom_permissions])
      end

      test 'a muting set holding the key takes it away, whichever set is older' do
        muting = holder_set('Lockdown', is_muting: true)
        muting.custom_permissions.create!(key: KEY)
        @granting.custom_permissions.create!(key: KEY)
        @granting.custom_permissions.create!(key: EXPORT)

        assert_not fresh.custom_permission?(KEY)
        assert fresh.custom_permission?(EXPORT), 'the mute reaches its own key only'
        assert_equal({ KEY.to_sym => false, EXPORT.to_sym => true }, fresh.permissions_hash.dig(:permissions, :custom_permissions))
      end

      test 'a key only a muting set holds is false in the hash and denied' do
        holder_set('Lockdown', is_muting: true).custom_permissions.create!(key: KEY)

        assert_equal({ KEY.to_sym => false }, fresh.permissions_hash.dig(:permissions, :custom_permissions))
        assert_not fresh.custom_permission?(KEY)
      end

      test 'two granting sets holding the key grant it once' do
        @granting.custom_permissions.create!(key: KEY)
        holder_set('Second').custom_permissions.create!(key: KEY)

        assert fresh.custom_permission?(KEY)
      end

      test 'an inactive row, an inactive muting row and an inactive set grant or mute nothing' do
        @granting.custom_permissions.create!(key: KEY, is_active: false)
        assert_not fresh.custom_permission?(KEY), 'an inactive row'

        @granting.custom_permissions.create!(key: EXPORT)
        holder_set('Lockdown', is_muting: true).custom_permissions.create!(key: EXPORT, is_active: false)
        assert fresh.custom_permission?(EXPORT), 'an inactive muting row mutes nothing'

        off = holder_set('Off')
        off.custom_permissions.create!(key: KEY)
        off.update!(is_active: false)
        assert_not fresh.custom_permission?(KEY), 'an inactive set'
      end

      test 'an expired assignment grants nothing' do
        set = create_permission_set(name: 'Ended')
        create_permission_set_user(user: @user, permission_set: set, expires_at: 1.hour.ago)
        set.custom_permissions.create!(key: KEY)

        assert_not fresh.custom_permission?(KEY)
      end

      test 'an orphan (its key no longer declared) never enters the hash' do
        @granting.custom_permissions.create!(key: KEY)
        @granting.custom_permissions.create!(key: EXPORT)
        PermissionForge.reset_custom_permissions!
        PermissionForge.configure { |config| config.custom_permission EXPORT }

        assert_equal({ EXPORT.to_sym => true }, fresh.permissions_hash.dig(:permissions, :custom_permissions))
        assert_raises(PermissionForge::UnknownCustomPermissionError) { fresh.custom_permission?(KEY) }
      end

      test 'an orphan on a muting set mutes nothing, a declared key on it still does' do
        muting = holder_set('Lockdown', is_muting: true)
        muting.custom_permissions.create!(key: KEY)
        @granting.custom_permissions.create!(key: EXPORT)
        muting.custom_permissions.create!(key: EXPORT)
        PermissionForge.reset_custom_permissions!
        PermissionForge.configure { |config| config.custom_permission EXPORT }

        assert_equal({ EXPORT.to_sym => false }, fresh.permissions_hash.dig(:permissions, :custom_permissions))
      end

      test 'with nothing declared the build reads no custom permission row' do
        @granting.custom_permissions.create!(key: KEY)
        PermissionForge.reset_custom_permissions!

        assert_empty rebuild_queries.grep(/#{TABLE.table_name}/o)
        assert_equal({}, fresh.permissions_hash.dig(:permissions, :custom_permissions))
      end

      # --- activation conditions --------------------------------------------------------

      test 'a conditional granting set grants only in a context that passes its condition' do
        mfa = holder_set('MFA reports', requires_session_flag: 'mfa_verified')
        mfa.custom_permissions.create!(key: KEY)

        in_context(session_flags: []) { assert_not fresh.custom_permission?(KEY) }
        in_context(session_flags: ['mfa_verified']) { assert fresh.custom_permission?(KEY) }
      end

      test 'a conditional muting set mutes only where its condition passes' do
        @granting.custom_permissions.create!(key: KEY)
        office = holder_set('Office lockdown', is_muting: true, allowed_ips: '10.0.0.0/8')
        office.custom_permissions.create!(key: KEY)

        in_context(ip: '203.0.113.9', session_flags: []) { assert fresh.custom_permission?(KEY) }
        in_context(ip: '10.1.2.3', session_flags: []) { assert_not fresh.custom_permission?(KEY) }
      end

      test 'strict mode: no request context grants nothing conditional and applies every conditional mute' do
        PermissionForge.configuration.conditional_sets_strict_mode = true
        holder_set('MFA reports', requires_session_flag: 'mfa_verified').custom_permissions.create!(key: KEY)
        @granting.custom_permissions.create!(key: EXPORT)
        holder_set('Office lockdown', is_muting: true, allowed_ips: '10.0.0.0/8').custom_permissions.create!(key: EXPORT)

        in_context(nil) do
          assert_not fresh.custom_permission?(KEY), 'a conditional grant without a context'
          assert_not fresh.custom_permission?(EXPORT), 'a conditional mute without a context'
        end
        in_context(session_flags: ['mfa_verified'], ip: '203.0.113.9') do
          assert fresh.custom_permission?(KEY)
          assert fresh.custom_permission?(EXPORT)
        end
      end

      # --- failures close -----------------------------------------------------------------

      test 'without the table every custom permission is denied, with a warning, and the rest of the hash is built' do
        skip 'needs DDL that rolls back with the test (MySQL commits it)' unless TABLE.connection.supports_ddl_transactions?

        create_resource(permission_set: @granting, name: 'Customer', read_access: true)
        @granting.custom_permissions.create!(key: KEY)

        log = without_table { capture_log { @hash = fresh.permissions_hash } }

        assert_equal({}, @hash.dig(:permissions, :custom_permissions))
        assert @hash.dig(:permissions, :resources, :Customer, :permissions, :read_access), 'the resources are granted as before'
        assert_match(/custom permissions could not be read \(their table is missing/, log)
      end

      test 'a query that raises denies every custom permission, the grants too, and never raises out of the build' do
        create_resource(permission_set: @granting, name: 'Customer', read_access: true)
        @granting.custom_permissions.create!(key: KEY)
        failing = ->(*) { raise ActiveRecord::StatementInvalid, 'disk I/O error' }

        log = capture_log do
          with_failing_custom_read(failing) { @user_after = fresh.tap(&:permissions_hash) }
        end

        assert_not @user_after.custom_permission?(KEY)
        assert @user_after.can_read?(:Customer)
        assert_match(%r{custom permissions could not be read \(ActiveRecord::StatementInvalid: disk I/O error\)}, log)
        assert_not fresh.custom_permission?(KEY), 'the denied hash is cached'
        travel(PermissionHashBuilder::CUSTOM_PERMISSIONS_RETRY + 1) do
          assert fresh.custom_permission?(KEY), 'for a minute at most: the next rebuild reads them again'
        end
      end

      # A real server error, not a stub: on PostgreSQL a failed statement aborts the open
      # transaction, so the read runs in a savepoint and the caller's transaction goes on.
      test 'on PostgreSQL a server error in the read leaves the open transaction usable' do
        skip 'PostgreSQL only: other adapters keep the transaction usable' unless TABLE.connection.adapter_name.match?(/postgresql/i)

        create_resource(permission_set: @granting, name: 'Customer', read_access: true)
        @granting.custom_permissions.create!(key: KEY)
        assert TABLE.connection.transaction_open?
        # DDL rolls back with the test; the schema cache still names `key`, so the server answers UndefinedColumn.
        TABLE.connection.execute(%(ALTER TABLE #{TABLE.table_name} RENAME COLUMN "key" TO "key_gone"))

        user = fresh
        PermissionForge.cache.clear
        capture_log { @hash = user.permissions_hash }

        assert_equal({}, @hash.dig(:permissions, :custom_permissions))
        assert user.can_read?(:Customer)
        assert_equal 1, TABLE.connection.select_value('SELECT 1').to_i
        create_permission_set(name: 'After the failure')
        assert PermissionForge::PermissionSet.exists?(name: 'After the failure')
      end

      test 'a cached hash without the custom permission section denies' do
        @granting.custom_permissions.create!(key: KEY)
        user = fresh
        PermissionForge.cache.write(user.permission_cache_key, { profile: {}, preferences: {}, permissions: { resources: {} } })

        assert_not user.custom_permission?(KEY)
      end

      test 'an entry of the previous namespace (v2, 0.15) is never read: the hash is built again' do
        @granting.custom_permissions.create!(key: KEY)
        user = fresh
        v2_key = user.permission_cache_key.sub(/\A#{PermissionForge::Cache::UserKeys::ENTRY_NAMESPACE}:/o, 'v2:')
        assert_not_equal v2_key, user.permission_cache_key
        PermissionForge.cache.write(v2_key, { profile: {}, preferences: {}, permissions: { resources: {} } })

        assert user.custom_permission?(KEY)
        assert_equal true, PermissionForge.cache.read(user.permission_cache_key).dig(:permissions, :custom_permissions, KEY.to_sym)
      end

      # --- the check itself ---------------------------------------------------------------

      test 'nobody holds nothing, whatever nil_user_strategy says' do
        @granting.custom_permissions.create!(key: KEY)
        %i[bypass deny raise].each do |strategy|
          PermissionForge.configuration.nil_user_strategy = strategy
          assert_equal false, PermissionForge.custom_permission?(nil, KEY), strategy
        end
      ensure
        PermissionForge.configuration.nil_user_strategy = :bypass
      end

      test 'only an exact true grants' do
        user = fresh
        [1, 'true', :true, {}].each do |value| # rubocop:disable Lint/BooleanSymbol -- a stored value that is not true
          hash = { profile: {}, preferences: {}, permissions: { resources: {}, custom_permissions: { KEY.to_sym => value } } }
          PermissionForge.cache.write(user.permission_cache_key, hash)
          assert_not fresh.custom_permission?(KEY), value.inspect
        end
      end

      test 'an administrator holds a key like anyone else' do
        admin = create_user(name: 'Ada Admin')
        admin.define_singleton_method(:admin?) { true }

        assert_not admin.custom_permission?(KEY)
      end

      test ':raise (the default) raises for a key nobody declared, for nobody too' do
        error = assert_raises(PermissionForge::UnknownCustomPermissionError) { fresh.custom_permission?('reports.typo.view') }
        assert_equal 'reports.typo.view', error.key
        assert_raises(PermissionForge::UnknownCustomPermissionError) { PermissionForge.custom_permission?(nil, 'reports.typo.view') }
        assert_raises(PermissionForge::UnknownCustomPermissionError) { fresh.custom_permission?(42) }
      end

      test ':deny answers false for a key nobody declared, with a warning, and runs no query' do
        PermissionForge.configuration.unknown_custom_permission_strategy = :deny
        user = fresh

        queries = []
        log = capture_log do
          ActiveSupport::Notifications.subscribed(->(*, payload) { queries << payload[:sql] }, 'sql.active_record') do
            assert_equal false, user.custom_permission?('reports.typo.view')
            assert_equal false, PermissionForge.custom_permission?(nil, 'reports.typo.view')
          end
        end

        assert_empty queries
        assert_match(/custom permission "reports.typo.view", which no config.custom_permission declares: denied/, log)
      ensure
        PermissionForge.configuration.unknown_custom_permission_strategy = :raise
      end

      test 'checks on a loaded user run no query and ask no store' do
        @granting.custom_permissions.create!(key: KEY)
        user = fresh
        assert user.custom_permission?(KEY)

        queries = []
        store_calls = counting_store_calls do
          ActiveSupport::Notifications.subscribed(->(*, payload) { queries << payload[:sql] }, 'sql.active_record') do
            50.times { user.custom_permission?(KEY) && user.custom_permission?(EXPORT) }
          end
        end

        assert_empty queries
        assert_equal 0, store_calls
      end

      # --- invalidation ------------------------------------------------------------------------

      test 'creating, switching off and destroying a row reach every holder' do
        other = create_user
        create_permission_set_user(user: other, permission_set: @granting)
        [@user, other].each { |person| assert_not User.find(person.id).custom_permission?(KEY) }

        row = @granting.custom_permissions.create!(key: KEY)
        [@user, other].each { |person| assert User.find(person.id).custom_permission?(KEY), 'created' }

        row.update!(is_active: false)
        [@user, other].each { |person| assert_not User.find(person.id).custom_permission?(KEY), 'switched off' }

        row.update!(is_active: true)
        assert fresh.custom_permission?(KEY)
        row.destroy!
        [@user, other].each { |person| assert_not User.find(person.id).custom_permission?(KEY), 'destroyed' }
      end

      # --- the admin's effective access ---------------------------------------------------------

      test 'effective access says what the hash holds, with the sets that grant and block' do
        muting = holder_set('Lockdown', is_muting: true)
        @granting.custom_permissions.create!(key: KEY)
        @granting.custom_permissions.create!(key: EXPORT)
        muting.custom_permissions.create!(key: EXPORT)
        holder_set('Second').custom_permissions.create!(key: KEY)
        holder_set('Third').custom_permissions.create!(key: EXPORT, is_active: false)

        access = Admin::EffectiveAccess.new(user: @user)
        access.call
        held = fresh.permissions_hash.dig(:permissions, :custom_permissions)

        outcomes = access.custom_permissions.to_h { |custom| [custom.key, custom.outcome] }
        assert_equal [KEY, EXPORT], outcomes.keys
        PermissionForge.custom_permissions.map(&:key).each do |key|
          assert_equal held[key.to_sym] == true, outcomes[key]&.granted? == true, key
        end
        assert_equal %w[Reporting Second], outcomes[KEY].granted_by.map(&:name)
        assert_equal ['Lockdown'], outcomes[EXPORT].blocked_by.map(&:name)
        assert_equal({ muting => EXPORT }, outcomes[EXPORT].muted_on)
      end

      test 'effective access lists nothing when nothing is declared or the rows cannot be read' do
        @granting.custom_permissions.create!(key: KEY)

        with_failing_custom_read(->(*) { raise ActiveRecord::StatementInvalid, 'down' }) do
          access = Admin::EffectiveAccess.new(user: @user)
          access.call
          assert_empty access.custom_permissions
        end
        PermissionForge.reset_custom_permissions!
        access = Admin::EffectiveAccess.new(user: @user)
        access.call
        assert_empty access.custom_permissions
      end

      # --- what a rebuild costs ---------------------------------------------------------------------

      # Inside a transaction on PostgreSQL the read runs in a savepoint, so a failed read does not
      # abort the caller's transaction: the SAVEPOINT and RELEASE pair is allowed and not counted.
      SAVEPOINT_STATEMENT = /\A\s*(?:RELEASE\s+)?SAVEPOINT\b/i

      test 'a declared key costs one query per rebuild, whatever the number of rows' do
        PermissionForge.reset_custom_permissions!
        none_declared = rebuild_queries.size
        PermissionForge.configure do |config|
          config.custom_permission KEY
          config.custom_permission EXPORT
        end
        empty = rebuild_queries
        5.times do |index|
          set = holder_set("Set #{index}")
          set.custom_permissions.create!(key: KEY)
          set.custom_permissions.create!(key: EXPORT)
        end
        holder_set('Lockdown', is_muting: true).custom_permissions.create!(key: EXPORT)
        all_full = rebuild_queries(savepoints: true)
        full = all_full.grep_v(SAVEPOINT_STATEMENT)

        assert_equal none_declared + 1, empty.size, empty.join("\n")
        assert_equal empty.size, full.size, full.join("\n")
        assert_equal 1, full.grep(/#{TABLE.table_name}/o).size
        assert_includes [0, 2], all_full.grep(SAVEPOINT_STATEMENT).size, all_full.join("\n")
      end

      private

      def holder_set(name, **attrs)
        set = create_permission_set(name: name, **attrs)
        create_permission_set_user(user: @user, permission_set: set)
        set
      end

      def fresh = User.find(@user.id)

      def in_context(context)
        PermissionForge.configuration.request_context_resolver = -> { context }
        PermissionForge.cache.clear
        yield
      end

      def capture_log
        output = StringIO.new
        previous = Rails.logger
        Rails.logger = ActiveSupport::Logger.new(output)
        yield
        output.string
      ensure
        Rails.logger = previous
      end

      # The custom permission query raises; the other preloads run.
      def with_failing_custom_read(failing)
        relation = ActiveRecord::Relation
        original = relation.instance_method(:pluck)
        replace_method(relation, :pluck) do |*columns|
          klass == PermissionForge::PermissionSetCustomPermission ? failing.call : original.bind_call(self, *columns)
        end
        yield
      ensure
        replace_method(relation, :pluck, original)
      end

      def counting_store_calls
        cache = PermissionForge.cache
        calls = 0
        methods = %i[read read_fresh write delete read_many write_many expunge expunge_many delete_many]
        methods.each do |name|
          original = cache.method(name)
          replace_singleton_method(cache, name) do |*args, **options, &block|
            calls += 1
            original.call(*args, **options, &block)
          end
        end
        yield
        calls
      ensure
        methods.each { |name| cache.singleton_class.send(:remove_method, name) if cache.singleton_class.method_defined?(name, false) }
      end

      def rebuild_queries(savepoints: false)
        user = fresh
        PermissionForge.cache.clear
        queries = []
        callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' || payload[:cached] }
        ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { user.regenerate_permissions }
        savepoints ? queries : queries.grep_v(SAVEPOINT_STATEMENT)
      end

      def without_table
        TABLE.connection.drop_table(TABLE.table_name)
        TABLE.reset_column_information
        yield
      ensure
        TABLE.reset_column_information
      end
    end
  end
end
