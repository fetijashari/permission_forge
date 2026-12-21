# frozen_string_literal: true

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
        assert_refused(:malformed, "﻿#{@document.to_json}")
        assert_refused(:malformed, @document.to_json.sub('"format_version":1', '"format_version":NaN'))
        assert_refused(:duplicate_key, @document.to_json.sub('"format_version":1', '"format_version":1,"format_version":1'))
      end

      test 'an object a json version hands over with a key twice is refused too' do
        object = Definitions::Parser::StrictObject.new
        object['name'] = 'one'

        error = assert_raises(Definitions::InvalidDocument) { object['name'] = 'two' }
        assert_equal :duplicate_key, error.code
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

      def first_resources(root) = root['definitions']['sets'][0]['resources']

      def first_field(root) = first_resources(root)[0]['fields'][1]
    end
  end
end
