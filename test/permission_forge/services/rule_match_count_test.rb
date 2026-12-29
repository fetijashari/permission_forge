require 'test_helper'
require_relative '../sti_models'
require_relative '../rule_count_join_models'

module PermissionForge
  module Services
    # Services::RuleMatchCount: how many of the records the viewer can read
    # a rule lets through ("N of M records you can read").
    class RuleMatchCountTest < ActiveSupport::TestCase
      setup do
        @viewer = create_user
        @other = create_user
        @set = create_permission_set
        create_permission_set_user(user: @viewer, permission_set: @set)
        @resource = create_resource(permission_set: @set, name: 'PfStiTicket', read_access: true)
        create_resource_field(resource: @resource, name: 'title', label: 'Title', read_access: true)
        create_resource_field(resource: @resource, name: 'status', label: 'Status', read_access: true)
        create_resource_field(resource: @resource, name: 'owner_id', label: 'Owner', read_access: true)
        %w[open open closed].each_with_index do |status, index|
          PfStiTicket.create!(title: "T#{index}", status: status, owner_id: index.zero? ? @viewer.id : @other.id)
        end
        @viewer.regenerate_permissions
      end

      def rule(**attrs)
        PermissionForge::PermissionSetRule.new({ resource: @resource, permission_set: @set, name: 'Probe', field_name: 'status',
                                                 operator: 'equal', field_value: 'open', include_nulls: false }.merge(attrs))
      end

      def count(rule, **)
        RuleMatchCount.call(rule: rule, viewer: @viewer, scope: PfStiTicket.all, **)
      end

      def numbers(result)
        [result.status, result.matching, result.total]
      end

      def answer(result) = [result.status, result.matching, result.total, result.reason]

      # A Resource of the viewer's set for the model, with these fields read as stored.
      def grant(model, *fields)
        resource = create_resource(permission_set: @set, name: model, read_access: true)
        fields.each { |name| create_resource_field(resource: resource, name: name, label: name, read_access: true) }
        @viewer.regenerate_permissions
        resource
      end

      def rule_on(resource, **attrs)
        PermissionForge::PermissionSetRule.new({ resource: resource, permission_set: @set, name: 'Probe', operator: 'equal',
                                                 include_nulls: false }.merge(attrs))
      end

      # The statements a block runs, but the schema reads.
      def statements(&)
        sql = []
        callback = ->(*, payload) { sql << payload[:sql] unless payload[:name] == 'SCHEMA' }
        ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &)
        sql
      end

      test 'a rule with matches, with none, with every readable record, and a refused rule' do
        some = count(rule)
        assert_equal [:counted, 2, 3], numbers(some)
        assert_not some.none?
        assert_not some.all?

        none = count(rule(field_value: 'archived'))
        assert_equal [:counted, 0, 3], numbers(none)
        assert none.none?

        every = count(rule(operator: 'is_not_null', field_value: ''))
        assert_equal [:counted, 3, 3], numbers(every)
        assert every.all?

        refused = count(rule(field_name: 'secret', field_value: 's1'))
        assert_equal [:unavailable, nil, nil], numbers(refused)
        assert_equal :secret_column, refused.reason
      end

      test 'the count stops at the limit and says more than' do
        result = count(rule, limit: 1)
        assert_equal :over_limit, result.status
        assert_equal [2, 2], [result.matching, result.total], 'each count stops at limit + 1'
        assert result.over_limit?(result.matching)
        assert result.over_limit?(result.total)

        exact_matching = count(rule(field_value: 'closed'), limit: 2)
        assert_equal [:over_limit, 1, 3], numbers(exact_matching)
        assert_not exact_matching.over_limit?(exact_matching.matching)
        assert exact_matching.over_limit?(exact_matching.total)
        assert_not exact_matching.all?, 'a number above the limit is never "every record"'
      end

      test 'a rule that compares the current user is counted only for a named person' do
        mine = rule(field_name: 'owner_id', field_value: 'current_user')
        per_person = count(mine)
        assert_equal [:per_person, nil, nil], numbers(per_person)

        assert_equal [:counted, 1, 3], numbers(count(mine, as: @viewer))
        assert_equal [:counted, 2, 3], numbers(count(mine, as: @other))
      end

      test 'a rule the applier cannot read counts nothing and runs no error' do
        unusable_value = rule(field_name: 'owner_id', field_value: 'not a number')
        assert_equal [:counted, 0, 3], numbers(count(unusable_value))

        PermissionForge.configuration.tenant_model = nil # a join rule is counted without a scope only
        unknown_join = rule(join_type: 'cross_join')
        assert_equal [:counted, 0, 3], numbers(RuleMatchCount.call(rule: unknown_join, viewer: @viewer))

        broken_path = rule(join_type: 'joins', field_accessor_path: 'no_such_association', field_name: 'name')
        assert_equal [:unavailable, nil, nil, :field_not_readable], answer(RuleMatchCount.call(rule: broken_path, viewer: @viewer)),
                     'a path that cannot be told gives no number'
      end

      test 'two count queries at most' do
        count(rule) # schema and permissions read once
        queries = []
        callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }
        ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { count(rule) }

        counts = queries.grep(/\bCOUNT\(/i)
        assert_equal 2, counts.size, queries.join("\n")
        assert(counts.all? { |sql| sql.include?('LIMIT') }, 'both counts are bounded')
      end

      # Database-specific: PostgreSQL sets statement_timeout in a savepoint it
      # rolls back, MySQL puts MAX_EXECUTION_TIME on the statement.
      test 'the statement timeout stops a slow count, leaves the connection usable and restores the previous timeout' do
        adapter = PfStiTicket.connection_pool.with_connection(&:adapter_name)
        kind = RuleMatchCount::TIMEOUT_ADAPTERS[adapter]
        mariadb = PfStiTicket.connection_pool.with_connection { |c| c.respond_to?(:mariadb?) && c.mariadb? }
        skip "#{adapter} has no statement timeout: the row limit bounds a count there" unless kind && !mariadb

        slow = PfStiTicket.where(Arel.sql(kind == :mysql ? 'SLEEP(0.2) = 0' : 'pg_sleep(0.2) IS NOT NULL'))
        setting = kind == :mysql ? 'max_execution_time' : 'statement_timeout'
        PfStiTicket.connection_pool.with_connection do |c|
          c.execute(kind == :mysql ? 'SET SESSION max_execution_time = 7000' : "SET statement_timeout = '7s'")
        end
        read_setting = lambda do
          PfStiTicket.connection_pool.with_connection do |c|
            c.select_value(kind == :mysql ? 'SELECT @@SESSION.max_execution_time' : 'SHOW statement_timeout').to_s
          end
        end
        previous = read_setting.call

        assert_equal :timeout, RuleMatchCount.call(rule: rule, viewer: @viewer, scope: slow, timeout: 0.05).status
        assert_equal previous, read_setting.call, "the previous #{setting} is back"
        assert_equal 3, PfStiTicket.count, 'the connection is usable after'
        assert_equal [:counted, 2, 3], numbers(count(rule)), 'and counts again'
      ensure
        if kind
          PfStiTicket.connection_pool.with_connection do |c|
            c.execute(kind == :mysql ? 'SET SESSION max_execution_time = 0' : 'SET statement_timeout = 0')
          end
        end
      end

      test "a timeout inside the caller's transaction keeps that transaction, its rows and its own timeout" do
        adapter = PfStiTicket.connection_pool.with_connection(&:adapter_name)
        skip 'PostgreSQL sets the timeout in a savepoint' unless RuleMatchCount::TIMEOUT_ADAPTERS[adapter] == :postgresql

        setting = -> { PfStiTicket.uncached { PfStiTicket.connection_pool.with_connection { |c| c.select_value('SHOW statement_timeout').to_s } } }
        depth = -> { PfStiTicket.connection_pool.with_connection(&:open_transactions) }
        slow = PfStiTicket.where(Arel.sql('pg_sleep(0.3) IS NOT NULL'))
        PfStiTicket.transaction(requires_new: true) do
          mine = PfStiTicket.create!(title: 'mine', status: 'open')
          PfStiTicket.connection_pool.with_connection { |c| c.execute("SET LOCAL statement_timeout = '9s'") }
          before = depth.call

          assert_equal :timeout, RuleMatchCount.call(rule: rule, viewer: @viewer, scope: slow, timeout: 0.05).status
          assert_equal '9s', setting.call
          assert_equal before, depth.call
          assert PfStiTicket.exists?(mine.id), 'the row written before the count is still there'
          assert_equal [:counted, 3, 4], numbers(count(rule))
          assert_equal ['9s', before], [setting.call, depth.call], 'a count that succeeds leaves no timeout of its own behind'
        end
      end

      test 'a scope with a limit, an offset, a group, a having or a distinct gives no number' do
        assert_equal [:counted, 2, 3], numbers(count(rule))
        { 'limit' => PfStiTicket.limit(2), 'offset' => PfStiTicket.offset(1), 'group' => PfStiTicket.group(:status),
          'group and having' => PfStiTicket.group(:status).having('COUNT(*) > 0'), 'having' => PfStiTicket.having('COUNT(*) > 0'),
          'distinct' => PfStiTicket.distinct }.each do |shape, scope|
          result = RuleMatchCount.call(rule: rule, viewer: @viewer, scope: scope)
          assert_equal %i[unavailable scope_not_plain], [result.status, result.reason], shape
        end
      end

      # A count locks no rows, and a FROM or a WITH of the caller's own is no
      # set of the model's rows both numbers can share.
      test 'a scope with a lock, a FROM or a WITH of its own gives no number, nor a model whose default scope locks' do
        shapes = { 'lock' => PfStiTicket.lock, 'from' => PfStiTicket.from('pf_sti_tickets'),
                   'from with an alias' => PfStiTicket.from('pf_sti_tickets t'),
                   'from a subquery' => PfStiTicket.from(PfStiTicket.where(status: 'closed'), :pf_sti_tickets) }
        shapes['with'] = PfStiTicket.with(open_ones: PfStiTicket.where(status: 'open')) if PfStiTicket.respond_to?(:with)
        answers = shapes.transform_values { |scope| answer(RuleMatchCount.call(rule: rule, viewer: @viewer, scope: scope)) }
        assert_equal(shapes.keys.index_with { [:unavailable, nil, nil, :scope_not_plain] }, answers)

        PermissionForge.configuration.tenant_model = nil
        locked = grant('PfCountLockedNote', 'pf_count_doc_id')
        PfCountLockedNote.unscoped.create!(status: 'open', pf_count_doc_id: 1)
        probe = rule_on(locked, field_name: 'pf_count_doc_id', field_value: '1')
        assert_equal [:unavailable, nil, nil, :scope_not_plain], answer(RuleMatchCount.call(rule: probe, viewer: @viewer))
      end

      test "without a scope, the model's default scopes are kept" do
        PermissionForge.configuration.tenant_model = nil
        note = create_resource(permission_set: @set, name: 'PfCountOpenNote', read_access: true)
        create_resource_field(resource: note, name: 'pf_count_doc_id', label: 'Doc', read_access: true)
        %w[open open closed].each { |status| PfCountOpenNote.unscoped.create!(status: status, pf_count_doc_id: 1) }
        @viewer.regenerate_permissions
        probe = PermissionForge::PermissionSetRule.new(resource: note, permission_set: @set, name: 'Probe', field_name: 'pf_count_doc_id',
                                                       operator: 'equal', field_value: '1', include_nulls: false)

        assert_equal [:counted, 2, 2], numbers(RuleMatchCount.call(rule: probe, viewer: @viewer))
        assert_equal 2, PfCountOpenNote.count
      end

      # Before anything is read or counted: an ArgumentError, never another
      # error from the database or a count for another person.
      test 'the arguments are checked' do
        [0, -1, 1.0, nil, '5', (2**63) - 1, 2**64].each do |limit|
          assert_raises(ArgumentError, "limit #{limit.inspect}") { count(rule, limit: limit) }
        end
        [0, -1, Float::INFINITY, Float::NAN, '2', Complex(1, 1), 1e12].each do |timeout|
          assert_raises(ArgumentError, "timeout #{timeout.inspect}") { count(rule, timeout: timeout) }
        end
        [false, 5, 'someone', @viewer.class.new].each do |person|
          assert_raises(ArgumentError, "as #{person.inspect}") { count(rule(field_name: 'owner_id', field_value: 'current_user'), as: person) }
        end
        assert_raises(ArgumentError) { RuleMatchCount.call(rule: rule, viewer: @viewer, scope: [1]) }
        assert_raises(ArgumentError) { RuleMatchCount.call(rule: rule, viewer: @viewer, scope: Customer.all) }

        assert_equal [:counted, 2, 3], numbers(count(rule, limit: 2**62))
        assert_equal [:counted, 2, 3], numbers(count(rule, timeout: Rational(1, 3)))
        assert_equal [:counted, 2, 3], numbers(count(rule, timeout: nil))
      end

      test 'a viewer that is nobody, or whose permissions are no Hash, gives no number and raises nothing' do
        holder = Struct.new(:permissions_hash, :id)
        viewers = { 'nil' => nil, 'an object' => Object.new, 'false' => false, 'a symbol' => :admin,
                    'permissions nil' => holder.new(nil, 1), 'permissions an Array' => holder.new([], 1),
                    'permissions empty' => holder.new({}, 1), 'no resources' => holder.new({ permissions: {} }, 1),
                    'resources nil' => holder.new({ permissions: { resources: nil } }, 1),
                    'deactivated' => create_user(deactivated: true), 'no set' => create_user }
        answers = viewers.transform_values { |viewer| answer(RuleMatchCount.call(rule: rule, viewer: viewer, scope: PfStiTicket.all)) }

        nobody = ['nil', 'an object', 'false', 'a symbol', 'permissions nil', 'permissions an Array']
        assert_equal(nobody.index_with { [:unavailable, nil, nil, :no_viewer] }, answers.slice(*nobody))
        assert_equal(answers.except(*nobody).transform_values { [:unavailable, nil, nil, :not_readable] }, answers.except(*nobody))
      end

      # Every shape of a relation the caller may pass: the numbers of the rows
      # it holds (a count made in Ruby over them), or no number when they are
      # not one set of the model's rows; never an error.
      test 'a scope of any other shape is counted as the rows it holds, or gives no number' do
        doc = grant('PfCountDoc', 'id', 'title')
        docs = ['Doc 0', 'Doc 0', 'Doc 1'].map { |title| PfCountDoc.create!(title: title) }
        [docs[0], docs[0], docs[2]].each_with_index { |owner, index| PfCountLink.create!(pf_count_doc_id: owner.id, pinned: index.zero?) }
        counted = {
          'all' => PfCountDoc.all, 'unscoped' => PfCountDoc.unscoped, 'none' => PfCountDoc.none, 'where' => PfCountDoc.where(title: 'Doc 0'),
          'or' => PfCountDoc.where(title: 'Doc 1').or(PfCountDoc.where(id: docs[0].id)), 'order' => PfCountDoc.order(:title),
          'order in SQL' => PfCountDoc.order(Arel.sql('title DESC')), 'select' => PfCountDoc.select(:title),
          'select in SQL' => PfCountDoc.select('title AS id'), 'a join that multiplies rows' => PfCountDoc.joins(:pf_count_links),
          'left_joins' => PfCountDoc.left_joins(:pf_count_links), 'includes' => PfCountDoc.includes(:pf_count_links),
          'preload' => PfCountDoc.preload(:pf_count_links), 'eager_load' => PfCountDoc.eager_load(:pf_count_links),
          'includes with a condition on the other table' => PfCountDoc.includes(:pf_count_links).where(pf_count_links: { pinned: false }),
          'readonly' => PfCountDoc.readonly, 'annotate' => PfCountDoc.annotate('a count'), 'strict_loading' => PfCountDoc.strict_loading,
          'extending' => PfCountDoc.extending(Module.new), 'create_with' => PfCountDoc.create_with(title: 'x'),
          'unscope where' => PfCountDoc.where(title: 'Doc 1').unscope(:where), 'limit nil' => PfCountDoc.limit(nil)
        }
        shaped = { 'limit' => PfCountDoc.limit(5), 'offset' => PfCountDoc.offset(1), 'group' => PfCountDoc.group(:id),
                   'distinct' => PfCountDoc.distinct, 'lock' => PfCountDoc.lock, 'from' => PfCountDoc.from('pf_count_docs') }
        probe = rule_on(doc, field_name: 'title', field_value: 'Doc 0')
        answers = counted.merge(shaped).transform_values { |scope| answer(RuleMatchCount.call(rule: probe, viewer: @viewer, scope: scope)) }

        expected = counted.transform_values do |scope|
          ids = scope.unscope(:select).to_a.map(&:id).uniq
          [:counted, PfCountDoc.where(id: ids, title: 'Doc 0').count, ids.size, nil]
        end
        assert_equal expected.merge(shaped.transform_values { [:unavailable, nil, nil, :scope_not_plain] }), answers
      end

      test 'a scope whose join multiplies rows counts each record once' do
        doc = grant('PfCountDoc', 'id', 'title')
        docs = Array.new(2) { |index| PfCountDoc.create!(title: "Doc #{index}") }
        3.times { PfCountLink.create!(pf_count_doc_id: docs[0].id) }

        result = RuleMatchCount.call(rule: rule_on(doc, field_name: 'title', field_value: 'Doc 0'), viewer: @viewer,
                                     scope: PfCountDoc.joins(:pf_count_links))
        assert_equal [:counted, 1, 1, nil], answer(result)
      end

      # Operators::Registry holds the strategies: a host that put another
      # under a built-in name compares what the gem cannot tell.
      test 'a built-in operator the host gave another strategy, and an operator the host added, give no number' do
        registry = PermissionForge::Operators::Registry
        shipped = registry.strategies
        called = []
        replaced = shipped.merge('equal' => ->(query, *) { (called << :equal) && query })
        added = shipped.merge('sounds_like' => ->(query, *) { (called << :sounds_like) && query })

        replace_singleton_method(registry, :strategies) { replaced }
        assert_equal [:unavailable, nil, nil, :custom_operator], answer(count(rule))
        replace_singleton_method(registry, :strategies) { added }
        assert_equal [:unavailable, nil, nil, :custom_operator], answer(count(rule(operator: 'sounds_like')))
        assert_empty called, 'no host strategy is asked'
        replace_singleton_method(registry, :strategies) { shipped }
        assert_equal [:counted, 2, 3, nil], answer(count(rule))
      end

      # The count asks what a read would hand over: a question, not a read.
      test 'a count logs nothing and writes nothing, under the warn strategy too' do
        PermissionForge.configuration.unconfigured_field_strategy = :warn
        log = StringIO.new
        Rails.logger = ActiveSupport::Logger.new(log)
        events = PermissionForge::AuditEvent.unscoped.count

        sql = statements do
          assert_equal :counted, count(rule(field_name: 'email', field_value: 'a@example.com')).status # no field row: unconfigured
          assert_equal :counted, count(rule).status
        end
        assert_empty sql.grep(/\A\s*(INSERT|UPDATE|DELETE)/i)
        assert_equal events, PermissionForge::AuditEvent.unscoped.count
        assert_no_match(/unconfigured field/, log.string)
      end

      test 'a name qualified with a schema its table is not named with gives no number, and runs nothing' do
        stored = create_permission_set_rule(permission_set: @set, resource: @resource, name: 'Stored', field_name: 'nope.pf_sti_tickets.title',
                                            operator: 'equal', field_value: 'T0', include_nulls: false, is_active: false)
        @viewer.regenerate_permissions
        names = %w[nope.pf_sti_tickets.status nope.main.pf_sti_tickets.status main.pf_sti_tickets.status public.pf_sti_tickets.status]
        answers = nil
        sql = statements do
          answers = names.index_with { |name| answer(count(rule(field_name: name))) }
          answers['stored'] = answer(count(stored))
        end

        assert_equal(answers.keys.index_with { [:unavailable, nil, nil, :field_not_readable] }, answers)
        assert_empty sql.grep(/pf_sti_tickets/), 'decided before any statement on the table'
        assert_equal [:counted, 2, 3, nil], answer(count(rule(field_name: 'pf_sti_tickets.status'))), 'a table-qualified name is counted'
      end

      test 'a name qualified with the schema its table is named with is counted' do
        skip 'a table named with its schema: PostgreSQL' unless defined?(PfCountPublicNote)

        PermissionForge.configuration.tenant_model = nil
        note = grant('PfCountPublicNote', 'status')
        %w[open open closed].each { |status| PfCountPublicNote.create!(status: status) }
        result = RuleMatchCount.call(rule: rule_on(note, field_name: 'public.pf_count_notes.status', field_value: 'open'), viewer: @viewer)
        assert_equal [:counted, 2, 3, nil], answer(result)
      end

      # A column the model ignores is no attribute: no read hands it to anyone.
      test 'a column the model ignores gives no number, under every unconfigured-field strategy' do
        PermissionForge.configuration.tenant_model = nil
        PermissionForge.configuration.rule_secret_column_patterns = []
        legacy = grant('PfCountLegacyNote', 'pf_count_doc_id')
        %w[open open closed].each { |status| PfCountListNote.unscoped.create!(status: status, pf_count_doc_id: 1) }
        probe = rule_on(legacy, field_name: 'status', field_value: 'open')
        assert_not_includes PfCountLegacyNote.column_names, 'status'

        answers = %i[block warn pass_through mask_all].index_with do |strategy|
          PermissionForge.configuration.unconfigured_field_strategy = strategy
          answer(RuleMatchCount.call(rule: probe, viewer: @viewer))
        end
        create_resource_field(resource: legacy, name: 'status', label: 'status', read_access: true)
        @viewer.regenerate_permissions
        answers[:read] = answer(RuleMatchCount.call(rule: probe, viewer: @viewer))
        assert_equal(answers.keys.index_with { [:unavailable, nil, nil, :field_not_readable] }, answers)
      end

      # A column left out of only_columns is no attribute either.
      test 'a column outside only_columns gives no number, under every unconfigured-field strategy' do
        skip 'only_columns: Rails 8.1 and later' unless PfCountOnlyNote.respond_to?(:only_columns=)

        PermissionForge.configuration.tenant_model = nil
        PermissionForge.configuration.rule_secret_column_patterns = []
        only = grant('PfCountOnlyNote', 'pf_count_doc_id')
        %w[open open closed].each { |status| PfCountListNote.unscoped.create!(status: status, pf_count_doc_id: 1) }
        probe = rule_on(only, field_name: 'status', field_value: 'open')
        assert_not_includes PfCountOnlyNote.column_names, 'status'

        answers = %i[block warn pass_through mask_all].index_with do |strategy|
          PermissionForge.configuration.unconfigured_field_strategy = strategy
          answer(RuleMatchCount.call(rule: probe, viewer: @viewer))
        end
        create_resource_field(resource: only, name: 'status', label: 'status', read_access: true)
        @viewer.regenerate_permissions
        answers[:read] = answer(RuleMatchCount.call(rule: probe, viewer: @viewer))
        assert_equal(answers.keys.index_with { [:unavailable, nil, nil, :field_not_readable] }, answers)
      end

      # A default scope that selects some columns still has one key to count:
      # the count selects the key alone, in the rule's rows and the viewer's.
      test 'a model whose default scope selects some of its columns is counted' do
        PermissionForge.configuration.tenant_model = nil
        lean = grant('PfCountLeanNote', 'status', 'pf_count_doc_id')
        [%w[open 1], %w[closed 1], %w[open 2]].each { |status, doc| PfCountListNote.unscoped.create!(status: status, pf_count_doc_id: doc) }
        probe = rule_on(lean, field_name: 'status', field_value: 'open')
        assert_equal [:counted, 2, 3, nil], answer(RuleMatchCount.call(rule: probe, viewer: @viewer))

        create_permission_set_rule(permission_set: @set, resource: lean, name: 'Doc one', field_name: 'pf_count_doc_id',
                                   operator: 'equal', field_value: '1', include_nulls: false)
        @viewer.regenerate_permissions
        assert_equal [:counted, 1, 2, nil], answer(RuleMatchCount.call(rule: probe, viewer: @viewer)), 'under rules of the viewer'
      end

      # A select written in SQL can fold the rows the conditions let through:
      # the rows counted would not be the rows the model reads.
      test 'a default scope with a select written in SQL gives no number; a select of column names is counted' do
        PermissionForge.configuration.tenant_model = nil
        [%w[open 1], %w[closed 1], %w[open 2], %w[open 3]].each do |status, doc|
          PfCountListNote.unscoped.create!(status: status, pf_count_doc_id: doc)
        end
        answers = PF_COUNT_SQL_SELECT_NOTES.keys.to_h do |shape|
          note = grant("PfCount#{shape.camelize}Note", 'id', 'status', 'pf_count_doc_id')
          [shape, answer(RuleMatchCount.call(rule: rule_on(note, field_name: 'status', field_value: 'open'), viewer: @viewer))]
        end
        assert_equal(PF_COUNT_SQL_SELECT_NOTES.keys.index_with { [:unavailable, nil, nil, :scope_not_plain] }, answers)

        named = RuleMatchCount.call(rule: rule, viewer: @viewer, scope: PfStiTicket.select(:id, :status))
        assert_equal [:counted, 2, 3, nil], answer(named), 'a scope that selects column names'
        lean = grant('PfCountLeanNote', 'status', 'pf_count_doc_id')
        lean_rule = rule_on(lean, field_name: 'status', field_value: 'open')
        assert_equal [:counted, 3, 4, nil], answer(RuleMatchCount.call(rule: lean_rule, viewer: @viewer)), 'a default scope that selects column names'
      end

      # The scope bounds the rule's model; the join reads the joined models'
      # rows wherever they are (another tenant's, for one).
      test 'a join rule gives no number in a scope, whatever the joined rows; a filter rule is counted in it' do
        here = Account.create!(name: 'Here')
        there = Account.create!(name: 'There')
        supplier = grant('Supplier', 'id', 'name', 'account_id')
        grant('Customer', 'id', 'supplier_id', 'domain', 'account_id')
        shared = create_supplier(name: 'Shared', account_id: here.id)
        create_customer(supplier: shared, domain: 'ours.example.com', account_id: here.id)
        rows = Supplier.where(account_id: here.id)
        guess = rule_on(supplier, join_type: 'joins', field_accessor_path: 'customers', field_name: 'domain', field_value: 'rival.example.com')
        answers = lambda do
          [answer(RuleMatchCount.call(rule: guess, viewer: @viewer, scope: rows)),
           answer(RuleMatchCount.call(rule: guess, viewer: @viewer, scope: -> { rows }))]
        end

        before = answers.call
        create_customer(supplier: shared, domain: 'rival.example.com', account_id: there.id) # a row of the other tenant
        assert_equal [[:unavailable, nil, nil, :path_outside_scope]] * 2, before
        assert_equal before, answers.call
        named = rule_on(supplier, field_name: 'name', field_value: 'Shared')
        assert_equal [:counted, 1, 1, nil], answer(RuleMatchCount.call(rule: named, viewer: @viewer, scope: rows))

        PermissionForge.configuration.tenant_model = nil
        assert_equal [:counted, 1, 1, nil], answer(RuleMatchCount.call(rule: guess, viewer: @viewer)), 'without a scope it is counted'
      end

      test 'a callable scope is called once, only when a count follows; nil from it is no count' do
        calls = 0
        rows = lambda do
          calls += 1
          PfStiTicket.all
        end
        assert_equal [:counted, 2, 3, nil], answer(RuleMatchCount.call(rule: rule, viewer: @viewer, scope: rows))
        assert_equal 1, calls

        refused = [rule(field_name: 'secret', field_value: 's1'), rule(field_name: 'owner_id', field_value: 'current_user'),
                   rule(join_type: 'joins', field_accessor_path: 'owner', field_name: 'id', operator: 'is_not_null')]
        results = refused.map { |probe| RuleMatchCount.call(rule: probe, viewer: @viewer, scope: rows) }
        reasons = results.map { |result| result.reason || result.status }
        assert_equal %i[secret_column per_person path_outside_scope], reasons
        assert_equal :no_viewer, RuleMatchCount.call(rule: rule, viewer: nil, scope: rows).reason
        assert_equal 1, calls, 'never called for a count that cannot follow'

        assert_equal [:unavailable, nil, nil, :not_counted_here], answer(RuleMatchCount.call(rule: rule, viewer: @viewer, scope: -> {}))
        assert_raises(ArgumentError) { RuleMatchCount.call(rule: rule, viewer: @viewer, scope: -> { Customer.all }) }
        assert_raises(ArgumentError) { RuleMatchCount.call(rule: rule, viewer: @viewer, scope: -> { [1] }) }
      end

      # MariaDB answers to the MySQL adapters and ignores the
      # MAX_EXECUTION_TIME hint; MySQL's hint overrides the session's own
      # max_execution_time for its statement, so it is never longer.
      test 'MariaDB gets no timeout of the count; MySQL a hint never longer than its session limit' do
        connection = Struct.new(:adapter_name, :maria, :held_ms) do
          def mariadb? = maria
          def uncached = yield
          def select_value(_sql) = held_ms
        end
        pool = Struct.new(:connection) { def with_connection = yield(connection) }
        on = ->(name, maria: false, held_ms: 0, seconds: 0.25) { RuleMatchCount::StatementTimeout.new(Struct.new(:connection_pool).new(pool.new(connection.new(name, maria, held_ms))), seconds) }
        hints = ->(timeout) { timeout.hinted(PfStiTicket.all).optimizer_hints_values }

        assert_equal [:mysql, :mysql, nil, nil, :postgresql, nil],
                     [on.call('Mysql2'), on.call('Trilogy'), on.call('Mysql2', maria: true), on.call('Trilogy', maria: true),
                      on.call('PostgreSQL'), on.call('SQLite')].map(&:adapter)
        assert_equal [['MAX_EXECUTION_TIME(250)'], ['MAX_EXECUTION_TIME(250)'], ['MAX_EXECUTION_TIME(50)'], [], [], []],
                     [on.call('Mysql2'), on.call('Mysql2', held_ms: 7000), on.call('Mysql2', held_ms: 50), on.call('Mysql2', maria: true),
                      on.call('Mysql2', seconds: nil), on.call('PostgreSQL')].map(&hints)
      end

      test 'on MySQL a session max_execution_time shorter than the count timeout still stops the count' do
        mysql = PfStiTicket.connection_pool.with_connection { |c| RuleMatchCount::TIMEOUT_ADAPTERS[c.adapter_name] == :mysql && !(c.respond_to?(:mariadb?) && c.mariadb?) }
        skip 'MySQL only' unless mysql

        PfStiTicket.connection_pool.with_connection { |c| c.execute('SET SESSION max_execution_time = 50') }
        slow = PfStiTicket.where(Arel.sql('SLEEP(0.2) = 0'))
        assert_equal :timeout, RuleMatchCount.call(rule: rule, viewer: @viewer, scope: slow).status, 'the default 2 s never lifts the 50 ms'
      ensure
        PfStiTicket.connection_pool.with_connection { |c| c.execute('SET SESSION max_execution_time = 0') } if mysql
      end

      test "on PostgreSQL a stricter statement_timeout of the session or of the caller's transaction still stops the count" do
        adapter = PfStiTicket.connection_pool.with_connection(&:adapter_name)
        skip 'PostgreSQL only' unless RuleMatchCount::TIMEOUT_ADAPTERS[adapter] == :postgresql

        setting = -> { PfStiTicket.uncached { PfStiTicket.connection_pool.with_connection { |c| c.select_value('SHOW statement_timeout').to_s } } }
        slow = PfStiTicket.where(Arel.sql('pg_sleep(0.1) IS NOT NULL'))
        { 'session' => "SET statement_timeout = '50ms'", 'transaction' => "SET LOCAL statement_timeout = '50ms'" }.each do |label, sql|
          PfStiTicket.transaction(requires_new: true) do
            PfStiTicket.connection_pool.with_connection { |c| c.execute(sql) }
            assert_equal :timeout, RuleMatchCount.call(rule: rule, viewer: @viewer, scope: slow).status, label
            assert_equal '50ms', setting.call, label
            raise ActiveRecord::Rollback
          end
        end
      end

      test 'on PostgreSQL edges the database would refuse are answered before any statement, the connection usable' do
        adapter = PfStiTicket.connection_pool.with_connection(&:adapter_name)
        skip 'PostgreSQL only' unless RuleMatchCount::TIMEOUT_ADAPTERS[adapter] == :postgresql

        depth = PfStiTicket.connection_pool.with_connection(&:open_transactions)
        [Float::INFINITY, 1e12].each { |timeout| assert_raises(ArgumentError) { count(rule, timeout: timeout) } }
        assert_includes %i[counted timeout], count(rule, timeout: 0.00001).status
        assert_equal :scope_not_plain, RuleMatchCount.call(rule: rule, viewer: @viewer, scope: PfStiTicket.lock).reason
        assert_equal [:counted, 2, 3], numbers(RuleMatchCount.call(rule: rule, viewer: @viewer, scope: PfStiTicket.order(Arel.sql('RANDOM()'))))
        assert_equal [:counted, 2, 3], numbers(RuleMatchCount.call(rule: rule, viewer: @viewer, scope: PfStiTicket.select('DISTINCT ON (status) *')))
        assert_equal [depth, 3], [PfStiTicket.connection_pool.with_connection(&:open_transactions), PfStiTicket.count]
      end
    end

    # Without the suite's fixture transaction (PostgreSQL): a count outside
    # any transaction, and one inside a caller's real transaction, which
    # then commits. The viewer holds no row in the gem's tables.
    class RuleMatchCountCommittedTest < ActiveSupport::TestCase
      self.use_transactional_tests = false

      Viewer = Struct.new(:id, :permissions_hash)
      TITLES = %w[committed committed-in-a-transaction].freeze

      def postgres? = PfStiTicket.connection_pool.with_connection { |c| RuleMatchCount::TIMEOUT_ADAPTERS[c.adapter_name] == :postgresql }

      setup do
        skip 'PostgreSQL sets the timeout in a savepoint' unless postgres?
        %w[open open closed].each { |status| PfStiTicket.create!(title: TITLES.first, status: status) }
      end

      teardown do
        if postgres?
          execute('RESET statement_timeout')
          PfStiTicket.where(title: TITLES).delete_all
        end
      end

      def viewer
        Viewer.new(1, { permissions: { resources: { PfStiTicket: { permissions: { read_access: true }, permission_set_rules: [], fields: {} } } } })
      end

      def rule
        PermissionForge::PermissionSetRule.new(resource: PermissionForge::Resource.new(name: 'PfStiTicket'), name: 'Probe', field_name: 'status',
                                               operator: 'equal', field_value: 'open', include_nulls: false)
      end

      def rows = PfStiTicket.where(title: TITLES.first)

      def slow = rows.where(Arel.sql('pg_sleep(0.3) IS NOT NULL'))

      def execute(sql) = PfStiTicket.connection_pool.with_connection { |c| c.execute(sql) }

      # Past the query cache: a repeated SHOW would be answered from it.
      def setting = PfStiTicket.uncached { PfStiTicket.connection_pool.with_connection { |c| c.select_value('SHOW statement_timeout').to_s } }

      def depth = PfStiTicket.connection_pool.with_connection(&:open_transactions)

      def answer(result) = [result.status, result.matching, result.total, result.reason]

      test "outside a transaction a count, and one that times out, put the session's timeout back" do
        [nil, "SET statement_timeout = '7s'", 'SET statement_timeout = 0'].each do |sql|
          execute(sql) if sql
          before = setting
          assert_equal [[:counted, 2, 3, nil], before, 0], [answer(RuleMatchCount.call(rule: rule, viewer: viewer, scope: rows)), setting, depth]
          assert_equal [[:timeout, nil, nil, nil], before, 0],
                       [answer(RuleMatchCount.call(rule: rule, viewer: viewer, scope: slow, timeout: 0.05)), setting, depth]
          assert_equal 3, rows.count, 'the connection is usable'
        end
      end

      test "inside a caller's transaction a count keeps its timeout and its rows, and the transaction commits" do
        PfStiTicket.transaction do
          PfStiTicket.create!(title: TITLES.last, status: 'before')
          execute("SET LOCAL statement_timeout = '9s'")
          inside = depth

          assert_equal :timeout, RuleMatchCount.call(rule: rule, viewer: viewer, scope: slow, timeout: 0.05).status
          assert_equal ['9s', inside], [setting, depth]
          PfStiTicket.create!(title: TITLES.last, status: 'after')
          assert_equal [:counted, 2, 3, nil], answer(RuleMatchCount.call(rule: rule, viewer: viewer, scope: rows))
          assert_equal ['9s', inside], [setting, depth], 'a count that succeeds leaves no timeout of its own behind'
        end

        assert_equal %w[before after], PfStiTicket.where(title: TITLES.last).order(:id).pluck(:status)
        assert_equal 0, depth
      end
    end
  end
end
