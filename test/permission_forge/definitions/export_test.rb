# frozen_string_literal: true

require 'open3'
require 'test_helper'
require_relative 'definitions_fixture'
require_relative '../tenancy/tenancy_test_helper'

module PermissionForge
  module Definitions
    class ExportTest < ActiveSupport::TestCase
      include DefinitionsFixture
      include PermissionForge::Tenancy::TenancyTestHelper

      setup do
        build_definitions
      end

      test 'export, parse, export again gives the same bytes' do
        file = Definitions.export.to_json
        parsed = Definitions.parse(file)

        assert_equal file, parsed.to_json
        assert_equal parsed, Definitions.export
        assert_equal file, Definitions.export.to_json
      end

      test 'the bytes do not depend on row order' do
        PermissionSet.where(uuid: UUIDS.values_at(:sales, :lockdown)).find_each(&:destroy!)
        PermissionSetGroup.where(uuid: UUIDS[:group]).find_each(&:destroy!)
        forward = in_savepoint { build_definitions && Definitions.export.to_json }
        backward = in_savepoint { build_definitions(reverse: true) && Definitions.export.to_json }

        assert_equal forward, backward
        assert_includes forward, '"description":"Café «contact» ✓"', 'characters are written as they are'
      end

      test 'a file is canonical JSON: sorted keys, null for an empty value, rows by uuid, one line' do
        document = Definitions.export
        file = document.to_json

        assert_equal Document.canonical(JSON.parse(file)), file
        assert_equal %w[checksum definitions format format_version], JSON.parse(file).keys
        assert_not_includes file, "\n"
        lockdown = document.sets.find { |set| set['uuid'] == UUIDS[:lockdown] }
        assert lockdown.key?('description') && lockdown['description'].nil?, 'an empty value is null, never a missing key'
        assert_nil lockdown['group_uuid']
        assert_equal(document.sets.map { |set| set['uuid'] }.sort, document.sets.map { |set| set['uuid'] })
        assert_equal 8, lockdown['allowed_hours_start']
        assert_sorted_keys JSON.parse(file)
      end

      test 'the bytes and the checksum do not depend on the JSON generator: with Oj standing in for JSON they are the same' do
        separators = "one#{0x2028.chr(Encoding::UTF_8)}two#{0x2029.chr(Encoding::UTF_8)}three"
        definitions = { 'groups' => [{ 'description' => separators, 'uuid' => UUIDS[:group] }], 'sets' => [] }
        script = <<~RUBY
          require 'json'
          require 'permission_forge/definitions/document'
          definitions = JSON.parse($stdin.read)
          json = [PermissionForge::Definitions::Document.canonical(definitions), PermissionForge::Definitions::Document.new(definitions).checksum]
          require 'oj'
          Oj.mimic_JSON
          oj = [PermissionForge::Definitions::Document.canonical(definitions), PermissionForge::Definitions::Document.new(definitions).checksum]
          $stdout.write(Marshal.dump([json, oj]))
        RUBY
        stdout, stderr, status = Open3.capture3(RbConfig.ruby, '-I', File.expand_path('../../../lib', __dir__), '-e', script,
                                                stdin_data: JSON.generate(definitions), binmode: true)
        assert status.success?, stderr
        json, oj = Marshal.load(stdout) # rubocop:disable Security/MarshalLoad -- the test's own child process

        assert_equal json, oj
        assert_equal [Document.canonical(definitions), Document.new(definitions).checksum], json
        assert_equal '"one\\u2028two\\u2029three"', Document.canonical(separators)
      end

      test 'a file whose keys come in another order is read back to the same bytes' do
        file = Definitions.export.to_json
        reordered = JSON.generate(reverse_keys(JSON.parse(file)))

        assert_not_equal file, reordered
        assert_equal file, Definitions.parse(reordered).to_json
        assert_equal '{"a":{"c":2,"d":[{"e":null,"f":true}]},"b":1}',
                     Document.canonical({ 'b' => 1, 'a' => { 'd' => [{ 'f' => true, 'e' => nil }], 'c' => 2 } })
      end

      test 'the checksum is a SHA-256 over the canonical definitions' do
        document = Definitions.export

        assert_equal "sha256:#{Digest::SHA256.hexdigest(Document.canonical(document.definitions))}", document.checksum
        assert_equal Format::NAME, document.format
        assert_equal 1, document.format_version
      end

      test 'every column of the seven tables is placed: exported or named as left out' do
        Format::KINDS.each do |kind|
          columns = kind.model.call.column_names

          assert_empty unplaced(kind, columns), "#{kind.name}: columns nobody placed"
          assert_empty kind.column_names - columns, "#{kind.name}: exported columns the table does not have"
          assert_equal ['pf_added_later'], unplaced(kind, columns + ['pf_added_later']), 'a new column is caught'
        end
        assert_equal 7, Format::KINDS.size
      end

      test 'a document holds only keys of the format' do
        file = JSON.parse(Definitions.export.to_json)

        assert_equal Format::ROOT_KEYS, file.keys.sort
        assert_equal Format::DEFINITIONS_KEYS, file['definitions'].keys.sort
        seen = []
        Format::DEFINITIONS_KEYS.each { |key| assert_keys(Format::BY_KEY.fetch(key), file['definitions'][key], seen) }
        assert_equal Format::KINDS.map(&:name).sort, seen.uniq.sort, 'the fixture has a record of every kind'
      end

      test 'no id, tenant, author, timestamp, acknowledgement, assignment or membership is in a file' do
        set = PermissionSet.find_by!(uuid: UUIDS[:sales])
        person = create_user(email: 'holder@example.com')
        create_permission_set_user(user: person, permission_set: set)
        PermissionSetGroupUser.create!(uuid: SecureRandom.uuid, permission_set_group: set.permission_set_group, user: person)
        field = ResourceField.find_by!(uuid: UUIDS[:email_field])
        field.update!(sensitive_acknowledged_at: Time.current, sensitive_acknowledged_by_id: person.id)
        file = Definitions.export.to_json

        %w[id account_id created_by_id updated_by_id created_at updated_at sensitive_acknowledged_at
           sensitive_acknowledged_by_id permission_set_id resource_id permission_set_group_id user_id expires_at].each do |key|
          assert_not_includes file, %("#{key}"), "#{key} is never in a file"
        end
        assert_not_includes file, 'holder@example.com'
        assert_not_includes(file, person.id.to_s.then { |id| %("#{id}") })
      end

      test 'an export of chosen sets holds those sets and only their groups' do
        document = Definitions.export(sets: [UUIDS[:lockdown]])

        assert_equal([UUIDS[:lockdown]], document.sets.map { |set| set['uuid'] })
        assert_empty document.groups

        document = Definitions.export(sets: [UUIDS[:sales]])
        assert_equal([UUIDS[:group]], document.groups.map { |group| group['uuid'] })
        assert_equal UUIDS[:group], document.sets.first['group_uuid']
      end

      test 'an export names a set uuid the tenant does not have: refused, as for one that exists nowhere' do
        other = Account.create!(name: 'Other tenant')
        within(other) { create_permission_set(uuid: 'b9999999-0000-4000-8000-000000000009', name: 'Theirs') }

        nowhere = assert_raises(ArgumentError) { Definitions.export(sets: ['b9999999-0000-4000-8000-00000000000a']) }
        theirs = assert_raises(ArgumentError) { Definitions.export(sets: ['b9999999-0000-4000-8000-000000000009']) }
        assert_equal nowhere.message.sub(/"\h+-\h+-\h+-\h+-\h+"\z/, ''), theirs.message.sub(/"\h+-\h+-\h+-\h+-\h+"\z/, '')
      end

      test 'an unknown set uuid is named as parse names a value: quoted, cut, its hidden characters as escapes, five at most' do
        hidden = assert_raises(ArgumentError) { Definitions.export(sets: ["x\n[FATAL] forged line\e[2J#{'y' * 100}"]) }
        many = assert_raises(ArgumentError) { Definitions.export(sets: Array.new(2_000) { |index| "#{'u' * 500}#{index}" }) }

        assert_includes hidden.message, '"x\\n[FATAL] forged line\\e[2J'
        assert_no_match(/[\p{Cc}\p{Cf}]/, hidden.message)
        assert_includes hidden.message, "#{'y' * 10}..."
        assert_equal 5, many.message.scan(/"u+\d*\.*"/).size
        assert_operator many.message.length, :<, 1_000
        assert_match(/and 1995 more\z/, many.message)
      end

      test 'sets: takes :all or uuids, nothing else' do
        assert_raises(ArgumentError) { Definitions.export(sets: 'all') }
        assert_raises(ArgumentError) { Definitions.export(sets: [1]) }
        assert_empty Definitions.export(sets: []).sets
      end

      test "an export holds only the current tenant's rows" do
        other = Account.create!(name: 'Other tenant')
        within(other) do
          group = create_permission_set_group(name: 'Their team')
          set = create_permission_set(name: 'Their set', permission_set_group: group)
          create_resource_field(resource: create_resource(permission_set: set, name: 'Customer'), name: 'domain')
        end
        file = Definitions.export.to_json

        assert_not_includes file, 'Their team'
        assert_not_includes file, 'Their set'
        assert_not_includes file, '"domain"'
        within(other) { assert_equal(['Their set'], Definitions.export.sets.map { |set| set['name'] }) }
      end

      test 'with a tenant model and no current tenant, export and plan are refused' do
        document = Definitions.export
        no_tenant!

        assert_raises(TenantRequired) { Definitions.export }
        assert_raises(TenantRequired) { Definitions.export(sets: [UUIDS[:sales]]) }
        assert_raises(TenantRequired) { Definitions.plan(document) }
      end

      test 'without tenancy every row is read and nothing is refused' do
        PermissionForge.configuration.tenant_model = nil
        no_tenant!

        assert_includes Definitions.export.sets.map { |set| set['uuid'] }, UUIDS[:sales]
      end

      test 'on a database without the custom permissions table: an empty list out, the section ignored in a plan' do
        document = Definitions.export
        without_custom_permissions_table do
          exported = Definitions.export

          assert(exported.sets.all? { |set| set['custom_permissions'] == [] })
          assert_equal exported, Definitions.parse(exported.to_json)
          plan = Definitions.plan(document)
          assert_equal [:custom_permission], plan.skipped
          assert_not(plan.entries.any? { |entry| entry.kind == :custom_permission })
          assert_not plan.changes?
        end
      end

      test 'export reads one query per kind, whatever the number of rows' do
        one = queries { Definitions.export(sets: [UUIDS[:lockdown]]) }
        all = queries { Definitions.export }

        assert_equal Format::KINDS.size, all.size, all.join("\n")
        assert_equal one.size, all.size
      end

      test 'a file whose rows come in another order is read as the export: the same bytes, checksum and document' do
        document = Definitions.export
        file = changed_file(document) do |root|
          root['definitions']['sets'].reverse!
          root['definitions']['sets'].each do |set|
            set['resources'].reverse!
            set['custom_permissions'].reverse!
            set['resources'].each { |resource| %w[fields actions rules].each { |key| resource[key].reverse! } }
          end
        end
        parsed = Definitions.parse(file)

        assert_not_equal document.to_json, file
        assert_equal document.to_json, parsed.to_json
        assert_equal document.checksum, parsed.checksum
        assert_equal document, parsed
      end

      test 'a stored value longer than the format allows is refused by export, never written' do
        set = PermissionSet.find_by!(uuid: UUIDS[:sales])
        skip 'this database limits the column itself' if SchemaRead.column(PermissionSet, 'description').limit
        set.update_column(:description, 'd' * (Format::MAX_STRING + 1))

        error = assert_raises(InvalidDocument) { Definitions.export }
        assert_equal :too_long, error.code
        assert_includes error.message, UUIDS[:sales]
        assert_match(/\Adefinitions\.sets\[\d\]\.description\z/, error.path)
      end

      test 'an export larger than parse reads is refused, never written, and the message points to export(sets:)' do
        store_groups_past_the_cap

        error = assert_raises(InvalidDocument) { Definitions.export }
        assert_equal :too_large, error.code
        assert_nil error.path
        assert_includes error.message, Format::MAX_BYTES.to_s
        assert_includes error.message, 'export(sets:)'
        assert_equal([UUIDS[:lockdown]], Definitions.export(sets: [UUIDS[:lockdown]]).sets.map { |set| set['uuid'] })
      end

      # A host may set Regexp.timeout (Rails apps do). No regexp runs over a
      # whole file, so the size cap answers, not a Regexp::TimeoutError.
      test 'with a tiny Regexp.timeout, an export past the cap is still refused for its size' do
        store_groups_past_the_cap
        separators = "#{'d' * Format::MAX_BYTES}#{0x2028.chr(Encoding::UTF_8)}#{0x2029.chr(Encoding::UTF_8)}"
        timeout = Regexp.timeout
        Regexp.timeout = 0.000001

        error = assert_raises(InvalidDocument) { Definitions.export }
        canonical = Document.canonical([separators])
        Regexp.timeout = timeout

        assert_equal :too_large, error.code
        assert canonical.end_with?('\\u2028\\u2029"]'), canonical[-20..]
      ensure
        Regexp.timeout = timeout
      end

      test 'a stored value that is not UTF-8, or NULL where a file never is, is refused by export, never written' do
        stored_value = Definitions.method(:stored_value)
        { "Sales \xFF reps".b.force_encoding(Encoding::UTF_8) => :invalid_encoding,
          "\x00\xD8".b.force_encoding(Encoding::UTF_16LE) => :invalid_encoding,
          nil => :wrong_type }.each do |stored, code|
          replace_singleton_method(Definitions, :stored_value) do |value, type|
            stored_value.call(value == 'Sales' ? stored : value, type)
          end

          error = assert_raises(InvalidDocument) { Definitions.export }
          assert_equal code, error.code, stored.inspect
          assert_includes error.message, UUIDS[:sales]
        end
      ensure
        replace_singleton_method(Definitions, :stored_value, stored_value)
      end

      test 'a value the database stored as invalid UTF-8 is refused by export' do
        connection = ActiveRecord::Base.connection
        skip 'only SQLite stores bytes that are not UTF-8 in a text column' unless connection.adapter_name.match?(/sqlite/i)
        connection.execute("UPDATE #{PermissionSet.quoted_table_name} SET description = CAST(X'C328FF' AS TEXT) " \
                           "WHERE uuid = #{connection.quote(UUIDS[:sales])}")

        error = assert_raises(InvalidDocument) { Definitions.export }
        assert_equal :invalid_encoding, error.code
      end

      private

      # Groups whose file is past the size cap parse reads (skipped where
      # the database limits the description column itself).
      def store_groups_past_the_cap
        skip 'this database limits the column itself' if SchemaRead.column(PermissionSetGroup, 'description').limit
        tenant = PermissionSetGroup.find_by!(uuid: UUIDS[:group]).account_id
        now = Time.current
        rows = Array.new((Format::MAX_BYTES / Format::MAX_STRING) + 1) do |index|
          { uuid: format('a1000000-0000-4000-8000-%012d', index), name: "Group #{index}", description: 'd' * Format::MAX_STRING,
            is_active: true, is_editable: true, account_id: tenant, created_at: now, updated_at: now }
        end
        rows.each_slice(100) { |slice| PermissionSetGroup.unscoped.insert_all(slice) }
      end

      def unplaced(kind, columns) = columns - kind.column_names - Format.left_out(kind)

      def assert_sorted_keys(value)
        case value
        when Hash
          assert_equal value.keys.sort, value.keys
          value.each_value { |item| assert_sorted_keys(item) }
        when Array then value.each { |item| assert_sorted_keys(item) }
        end
      end

      def reverse_keys(value)
        case value
        when Hash then value.keys.reverse.to_h { |key| [key, reverse_keys(value[key])] }
        when Array then value.map { |item| reverse_keys(item) }
        else value
        end
      end

      def assert_keys(kind, records, seen)
        records.each do |record|
          seen << kind.name
          assert_equal kind.keys.sort, record.keys.sort, "keys of a #{kind.name}"
          Format.children_of(kind).each { |child| assert_keys(child, record[child.key], seen) }
        end
      end

      def in_savepoint
        result = nil
        ActiveRecord::Base.transaction(requires_new: true) do
          result = yield
          raise ActiveRecord::Rollback
        end
        result
      end

      def queries(&)
        statements = []
        subscriber = lambda do |*, payload|
          statements << payload[:sql] unless payload[:name] == 'SCHEMA'
        end
        ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record', &)
        statements
      end

      # The custom permissions table as an install before its migration has
      # it: the model points at a table that is not there (nothing is
      # dropped: DDL commits the test's transaction on MySQL).
      def without_custom_permissions_table
        model = PermissionSetCustomPermission
        original = model.method(:table_name)
        replace_singleton_method(model, :table_name) { 'custom_permissions_not_migrated' }
        model.reset_column_information
        yield
      ensure
        replace_singleton_method(model, :table_name) { original.call }
        model.reset_column_information
      end
    end
  end
end
