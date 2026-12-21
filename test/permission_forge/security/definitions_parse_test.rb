# frozen_string_literal: true

require 'ripper'
require 'strscan'
require 'test_helper'
require_relative '../definitions/definitions_fixture'

module PermissionForge
  module Security
    # Definitions.parse is the boundary a file crosses: everything in it was
    # written by someone else. Each refusal has its code, and nothing raises
    # anything else.
    class DefinitionsParseTest < ActiveSupport::TestCase
      include PermissionForge::Definitions::DefinitionsFixture

      Definitions = PermissionForge::Definitions

      setup do
        build_definitions
        @document = Definitions.export
      end

      test 'a file of the format is read back as the document it was written from' do
        assert_equal @document, Definitions.parse(@document.to_json)
      end

      test 'an unknown format_version is refused' do
        assert_refused(:unknown_format_version, changed_file(@document) { |root| root['format_version'] = 2 })
        assert_refused(:unknown_format_version, changed_file(@document) { |root| root['format_version'] = '1' })
        assert_refused(:unknown_format_version, changed_file(@document) { |root| root['format_version'] = 1.0 })
        assert_refused(:unknown_format, changed_file(@document) { |root| root['format'] = 'something/else' })
      end

      test 'an unknown key is refused, at every level' do
        assert_refused(:unknown_key, changed_file(@document) { |root| root['signed_by'] = 'someone' })
        assert_refused(:unknown_key, changed_file(@document) { |root| root['definitions']['users'] = [] })
        error = assert_refused(:unknown_key, changed_file(@document) { |root| first_field(root)['id'] = 7 })
        assert_equal 'definitions.sets[0].resources[0].fields[1].id', error.path
        assert_refused(:missing_key, changed_file(@document) { |root| root['definitions']['sets'][0].delete('description') })
      end

      test 'a wrong type is refused' do
        assert_refused(:wrong_type, changed_file(@document) { |root| root['definitions']['sets'][0]['is_active'] = 'true' })
        assert_refused(:wrong_type, changed_file(@document) { |root| root['definitions']['sets'][0]['name'] = nil })
        assert_refused(:wrong_type, changed_file(@document) { |root| root['definitions']['sets'][0]['allowed_hours_start'] = 8.5 })
        assert_refused(:wrong_type, changed_file(@document) { |root| root['definitions']['sets'][0]['resources'] = {} })
        assert_refused(:wrong_type, changed_file(@document) { |root| root['definitions']['groups'] = [[]] })
        assert_refused(:wrong_type, changed_file(@document) { |root| root['definitions']['sets'][0]['name'] = { 'en' => 'Sales' } })
        assert_refused(:wrong_type, changed_file(@document) { |root| root['definitions']['sets'][0]['uuid'] = '  ' })
        assert_refused(:wrong_type, changed_file(@document) { |root| root['definitions']['sets'][0]['group_uuid'] = 1 })
        assert_refused(:wrong_type, JSON.generate([1]))
        assert_refused(:wrong_type, @document.to_json.to_sym)
        assert_refused(:wrong_type, changed_file(@document, checksum: false) { |root| root['checksum'] = nil })
      end

      test 'a duplicate uuid is refused' do
        file = changed_file(@document) do |root|
          sets = root['definitions']['sets']
          sets[1]['resources'][0]['uuid'] = sets[0]['resources'][0]['uuid']
        end
        assert_refused(:duplicate_uuid, file)
      end

      test 'two Resources of one set, two fields of one Resource or two keys of one set with one name are refused' do
        assert_refused(:duplicate_name, changed_file(@document) { |root| first_resources(root)[1]['name'] = first_resources(root)[0]['name'] })
        assert_refused(:duplicate_name, changed_file(@document) do |root|
          fields = first_resources(root)[0]['fields']
          fields[1]['name'] = fields[0]['name']
        end)
        assert_refused(:duplicate_name, changed_file(@document) do |root|
          keys = root['definitions']['sets'][0]['custom_permissions']
          keys << keys[0].merge('uuid' => '90000000-0000-4000-8000-0000000000ff')
        end)
      end

      test 'a child naming a parent the file does not hold is refused' do
        file = changed_file(@document) { |root| root['definitions']['groups'] = [] }
        error = assert_refused(:missing_parent, file)
        assert_match(/group_uuid\z/, error.path)
      end

      test 'a string over its column length is refused' do
        assert_refused(:too_long, changed_file(@document) do |root|
          root['definitions']['sets'][0]['custom_permissions'][0]['key'] = "reports.#{'a' * 100}"
        end)
        assert_refused(:too_long, changed_file(@document) { |root| first_field(root)['description'] = 'x' * (Definitions::Format::MAX_STRING + 1) })
        assert_refused(:too_long, changed_file(@document) { |root| root['definitions']['sets'][0]['allowed_hours_end'] = 2**40 })
      end

      test 'a document over the size cap is refused before it is parsed' do
        parse = JSON.method(:parse)
        replace_singleton_method(JSON, :parse) { |*| flunk 'parsed a file over the cap' }
        file = ' ' * (Definitions::Format::MAX_BYTES + 1)

        assert_refused(:too_large, file)
      ensure
        replace_singleton_method(JSON, :parse, parse)
      end

      test "nesting past the format's depth is refused" do
        assert_refused(:too_deep, changed_file(@document) { |root| first_field(root)['label'] = [[['x']]] })
        assert_refused(:too_deep, "#{'[' * 10_000}#{']' * 10_000}")
      end

      test 'invalid UTF-8 is refused' do
        file = @document.to_json.b.sub('Sales reps'.b, "Sales \xFF reps".b)

        assert_refused(:invalid_encoding, file)
      end

      test 'a checksum that does not match is refused' do
        assert_refused(:checksum_mismatch, changed_file(@document, checksum: false) { |root| root['definitions']['sets'][0]['is_active'] = false })
        assert_refused(:checksum_mismatch, changed_file(@document, checksum: false) { |root| root['checksum'] = "sha256:#{'0' * 64}" })
      end

      test 'a file that is not JSON, or holds a key twice, is refused' do
        assert_refused(:malformed, '')
        assert_refused(:malformed, '{"format":')
        assert_refused(:malformed, "\uFEFF#{@document.to_json}")
        assert_refused(:malformed, @document.to_json.sub('"format_version":1', '"format_version":NaN'))
        assert_refused(:duplicate_key, @document.to_json.sub('"format_version":1', '"format_version":1,"format_version":1'))
      end

      test 'a key twice is refused at every depth, and a key written with escapes as it reads' do
        file = @document.to_json
        cases = {
          'format_version' => file.sub('"format_version":1', '"format_version":1,"format_version":1'),
          'definitions.groups' => file.sub('"definitions":{', '"definitions":{"groups":[],'),
          'definitions.sets[0].resources[0].fields[0].read_access' =>
            file.sub('"read_access":true', '"read_access":false,"read_access":true'),
          'definitions.groups[0].name' => file.sub(/("groups":\[\{)/, '\\1"\\u006eame":"Twin",'),
          'definitions.sets[0].name' => file.sub(/("sets":\[\{)/, '\\1"\\u006E\\u0061me":"Twin",')
        }

        cases.each do |path, text|
          error = assert_refused(:duplicate_key, text)
          assert_equal path, error.path, text[0, 200]
        end
      end

      # The refusal is the scanner's, made before JSON.parse sees the file:
      # the same on every json version (a json version that keeps the last
      # value of a key, or one that refuses it, never decides).
      test 'a key twice is refused before JSON reads the file, whatever the json version does with it' do
        parse = JSON.method(:parse)
        replace_singleton_method(JSON, :parse) { |*| flunk 'JSON.parse read a file with a key twice' }
        text = @document.to_json.sub('"read_access":true', '"read_access":false,"read_access":true')

        assert_refused(:duplicate_key, text)
        assert_raises(Definitions::InvalidDocument) { Definitions::Scanner.new('{"a":{"b":[{"c":1,"\\u0063":2}]}}').call }
        assert_nil Definitions::Scanner.new('{"a":{"b":[{"c":1},{"c":2}]},"c":3}').call
      ensure
        replace_singleton_method(JSON, :parse, parse)
      end

      # A json version may read a lone surrogate escape as a character, as
      # U+FFFD or refuse it: the scanner decides first, for every string.
      test 'a surrogate escape with no partner is refused in a value as in a key, before JSON reads it' do
        escape = ->(*units) { units.map { |unit| "\\u#{unit}" }.join }
        lone = [escape.call('d83d', '0041'), "#{escape.call('d800')}a", escape.call('d800'), escape.call('DFFF'),
                escape.call('d800', 'd800', 'dc00'), escape.call('dc00', 'd800'), "#{escape.call('dbff')}\\n"]
        file = @document.to_json
        parse = JSON.method(:parse)
        test = self
        replace_singleton_method(JSON, :parse) { |*| test.flunk 'JSON.parse read a file with a lone surrogate escape' }

        lone.each do |written|
          [file.sub('"name":"Sales"') { %("name":"#{written}") }, file.sub('"description":null') { %("description":"x#{written}") },
           file.sub('"format_version":1') { %("format_version":1,"#{written}":1) }].each do |text|
            assert_includes text, written
            assert_refused(:malformed, text)
          end
        end
        pair = escape.call('d83d', 'DE00')
        assert_nil Definitions::Scanner.new(%({"a":"#{pair}","#{pair}":["x#{pair}y"]})).call
      ensure
        replace_singleton_method(JSON, :parse, parse)
      end

      test 'a run of millions of digits is refused before it is converted, in linear time' do
        parse = JSON.method(:parse)
        replace_singleton_method(JSON, :parse) { |*| flunk 'JSON.parse read a number of millions of digits' }
        digits = '9' * 3_000_000
        files = {
          'format_version' => @document.to_json.sub('"format_version":1', %("format_version":#{digits})),
          'definitions.sets[0].allowed_hours_start' => @document.to_json.sub('"allowed_hours_start":null', %("allowed_hours_start":-#{digits}))
        }

        files.each do |path, file|
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          error = assert_refused(:too_long, file)
          seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          assert_equal path, error.path
          assert_operator error.message.length, :<, 200, 'the message never holds the number'
          assert_operator seconds, :<, 5, "refused in #{seconds.round(2)}s"
        end
        assert_nil Definitions::Scanner.new("[#{'9' * Definitions::Scanner::MAX_NUMBER}]").call
      ensure
        replace_singleton_method(JSON, :parse, parse)
      end

      # The regex engine of some Ruby versions keeps an entry per repetition,
      # even a possessive one: an unbounded pattern over a long run of a file
      # (a string, white space, digits) holds memory in proportion to the run.
      test "the scanner's patterns are constants that repeat nothing without a bound, so a long run costs no memory" do
        owners = [Definitions::Scanner, Definitions::Scanner::EscapedKey]
        patterns = owners.flat_map { |owner| owner.constants(false).map { |name| owner.const_get(name) } }.grep(Regexp)
        assert_operator patterns.size, :>=, 7

        patterns.each do |pattern|
          assert_nil unbounded_repetition(pattern.source), "#{pattern.inspect} repeats without a bound"
        end
        source = File.read(File.expand_path('../../../lib/permission_forge/definitions/scanner.rb', __dir__))
        lines = source.lines
        Ripper.lex(source).each do |(line, _), type, token|
          next unless type == :on_regexp_beg

          assert_match(/\A\s*[A-Z][A-Z_]* = /, lines[line - 1], "the pattern #{token} on line #{line} is no constant")
        end
      end

      test 'a string, white space or a key of millions of characters is read whole, in linear time' do
        run = 4_000_000
        texts = [%({"a":"#{'x' * run}"}), %({"a":"#{'\\n' * (run / 2)}"}), %({"a":"#{'\\u00e9' * (run / 6)}"}),
                 %(#{' ' * run}{}#{"\n" * run}), %({"#{'x\\t' * (run / 3)}":0})]

        texts.each do |text|
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          assert_nil Definitions::Scanner.new(text).call
          seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          assert_operator seconds, :<, 5, "read in #{seconds.round(2)}s: #{text[0, 40].inspect}"
        end
      end

      test 'a hidden character of a file reaches no message or path as it is: new lines, escape sequences, overrides' do
        hidden = "x\e[2J\ny\u202Ez\u200B\u2028"
        key_twice = %("format_version":1,#{hidden.to_json}:1,#{hidden.to_json}:2)
        files = {
          unknown_key: changed_file(@document) { |root| root[hidden] = 1 },
          unknown_format: changed_file(@document) { |root| root['format'] = hidden },
          duplicate_key: @document.to_json.sub('"format_version":1', key_twice)
        }

        files.each do |code, file|
          error = assert_refused(code, file)
          assert_no_match(/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/, error.message)
        end
        assert_equal 'x\u001B[2J\u000Ay\u202Ez\u200B\u2028', assert_refused(:unknown_key, files[:unknown_key]).path
        assert_equal 'x\u001B[2J\u000Ay\u202Ez\u200B\u2028', assert_refused(:duplicate_key, files[:duplicate_key]).path
      end

      test 'a message and a path quote at most 80 characters of a value or key of the file' do
        long = "#{'v' * 77}#{'Q' * 500}"
        value = assert_refused(:unknown_format, changed_file(@document) { |root| root['format'] = long })
        key = assert_refused(:unknown_key, changed_file(@document) { |root| root[long] = 1 })
        exact = assert_refused(:unknown_format, changed_file(@document) { |root| root['format'] = 'x' * 80 })

        assert_includes value.message, "\"#{'v' * 77}...\""
        assert_equal "#{'v' * 77}...", key.path
        [value.message, key.message].each { |message| assert_not_includes message, 'Q' }
        assert_includes exact.message, "\"#{'x' * 80}\""
      end

      test 'a comment, a trailing comma or text after the document is refused on every json version' do
        file = @document.to_json
        assert_refused(:malformed, "/* a comment */#{file}")
        assert_refused(:malformed, file.sub('"format_version":1', "\"format_version\":1 // a comment\n"))
        assert_refused(:malformed, file.sub('"format_version":1}', '"format_version":1,}'))
        assert_refused(:malformed, "#{file} #{file}")
      end

      test "a table that is not there holds its strings to the format's limit: parse still raises nothing else" do
        file = @document.to_json
        model = PermissionSetGroup
        table_name = model.method(:table_name)
        replace_singleton_method(model, :table_name) { 'pf_groups_not_migrated' }
        model.reset_column_information
        SchemaRead.reset!

        assert_equal @document, Definitions.parse(file)
        long = changed_file(@document) { |root| root['definitions']['groups'][0]['name'] = 'g' * (Definitions::Format::MAX_STRING + 1) }
        assert_refused(:too_long, long)
      ensure
        replace_singleton_method(model, :table_name, table_name)
        model.reset_column_information
        SchemaRead.reset!
      end

      test 'parsed with plain JSON: no object is created from the document and no symbol from its keys' do
        file = changed_file(@document) { |root| root['json_class'] = 'Definitions::Document' }
        assert_refused(:unknown_key, file)

        key = "pf_never_a_symbol_#{SecureRandom.hex(6)}"
        assert_refused(:unknown_key, changed_file(@document) { |root| root[key] = 1 })
        assert_not_includes Symbol.all_symbols.map(&:to_s), key
      end

      test 'whatever a file holds, parse raises InvalidDocument and nothing else' do
        files = [nil, 42, '[]', '{}', 'null', '"x"', '{"format":"permission_forge/definitions"}', "\x00", '1e400',
                 '{"format":"permission_forge/definitions","format_version":1,"checksum":"x","definitions":[]}',
                 '{"format":"permission_forge/definitions","format_version":1,"checksum":"x","definitions":{"groups":[],"sets":[null]}}',
                 changed_file(@document) { |root| root['definitions']['sets'][0]['resources'][0]['fields'] = [nil] },
                 changed_file(@document) { |root| root['definitions']['sets'][0]['custom_permissions'] = 'none' }]

        files.each do |file|
          assert_raises(Definitions::InvalidDocument, "file: #{file.inspect[0, 120]}") { Definitions.parse(file) }
        end
      end

      private

      def assert_refused(code, file)
        error = assert_raises(Definitions::InvalidDocument) { Definitions.parse(file) }
        assert_equal code, error.code, error.message
        error
      end

      # Where `source` repeats without a bound (`*`, `+` or `{n,}` outside a
      # character class), or nil.
      def unbounded_repetition(source)
        scanner = StringScanner.new(source)
        until scanner.eos?
          next if scanner.skip(/\\./m) || scanner.skip(/\[\^?\]?(?:\\.|\[:\^?[a-z]+:\]|[^\]\\])*\]/m)
          return scanner.pos if scanner.match?(/[*+]|\{\d*,\}/)

          scanner.getch
        end
      end

      def first_resources(root) = root['definitions']['sets'][0]['resources']

      def first_field(root) = first_resources(root)[0]['fields'][1]
    end
  end
end
