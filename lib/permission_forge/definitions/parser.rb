# frozen_string_literal: true

require 'json'

module PermissionForge
  module Definitions
    # Reads a definitions file strictly (`Definitions.parse`). Plain JSON:
    # no object is created from the document and no Symbol from its keys
    # (JSON.parse, never JSON.load; no `symbolize_names`), and nothing in it is
    # looked up as a constant or run. The file's size, encoding and depth
    # are checked before it is parsed; then its format and version, every
    # key against the format's list, every value's type and length, the
    # uuids, the names under each parent, the references, and last the
    # checksum. The first problem found is raised as InvalidDocument.
    #
    # @api private
    class Parser
      # A JSON object that refuses a key it already holds, on JSON versions
      # that do not refuse a duplicate key themselves (`allow_duplicate_key`
      # came with json 2.13).
      class StrictObject < Hash
        # @param key [String]
        # @param value [Object]
        def []=(key, value)
          raise InvalidDocument.new(:duplicate_key, "Duplicate key #{key.inspect}") if key?(key)

          super
        end
      end

      # What a JSON parser says about a key it found twice.
      DUPLICATE_KEY = /duplicate key/i

      # The parser's own refusal of a duplicate key, where the json version
      # has the option (2.13 and later; an older one would not know it).
      # JSON.parse never creates objects from `json_class` keys (that is
      # JSON.load with `create_additions`).
      DUPLICATE_KEYS = (Gem::Version.new(JSON::VERSION) >= Gem::Version.new('2.13') ? { allow_duplicate_key: false } : {}).freeze

      # @param json [String]
      def initialize(json)
        @json = json
        @uuids = Hash.new { |hash, kind| hash[kind] = {} }
        @limits = {}
      end

      # @return [Document]
      # @raise [InvalidDocument]
      def call
        root = decode(checked_text)
        check_object(root, Format::ROOT_KEYS, '')
        check_format(root)
        definitions = root['definitions']
        check_object(definitions, Format::DEFINITIONS_KEYS, 'definitions')
        document = Document.new(
          'groups' => list(Format.kind(:group), definitions['groups'], 'definitions.groups'),
          'sets' => list(Format.kind(:set), definitions['sets'], 'definitions.sets')
        )
        check_references(document)
        check_checksum(root['checksum'], document)
        document
      end

      private

      def refuse(code, message, path = nil)
        raise InvalidDocument.new(code, message, path: path.presence)
      end

      def checked_text
        refuse(:wrong_type, "A definitions file is a String, not #{@json.class}") unless @json.is_a?(String)
        size = @json.bytesize
        refuse(:too_large, "The file is #{size} bytes; at most #{Format::MAX_BYTES} are read") if size > Format::MAX_BYTES
        text = @json.dup.force_encoding(Encoding::UTF_8)
        refuse(:invalid_encoding, 'The file is not valid UTF-8') unless text.valid_encoding?
        text
      end

      def decode(text)
        JSON.parse(text, max_nesting: Format::MAX_DEPTH, allow_nan: false, object_class: StrictObject, **DUPLICATE_KEYS)
      rescue JSON::NestingError
        refuse(:too_deep, "The file nests deeper than the format's #{Format::MAX_DEPTH} levels")
      rescue JSON::ParserError => e
        refuse(:duplicate_key, 'The file holds a key twice in one object') if e.message.match?(DUPLICATE_KEY)
        refuse(:malformed, 'The file is not JSON')
      end

      def check_format(root)
        format = root['format']
        refuse(:unknown_format, "Not a definitions file: format #{shown(format)}", 'format') unless format == Format::NAME
        version = root['format_version']
        return if version.instance_of?(Integer) && version == Format::VERSION

        refuse(:unknown_format_version, "Format version #{shown(version)} is not read by this release " \
                                        "(it reads #{Format::VERSION})", 'format_version')
      end

      # A Hash with exactly `keys`.
      def check_object(value, keys, path)
        refuse(:wrong_type, 'Expected an object', path.presence || '(document)') unless value.is_a?(Hash)
        unknown = (value.keys - keys).first
        refuse(:unknown_key, "Unknown key #{shown(unknown)}", join(path, shown(unknown, quoted: false))) if unknown
        missing = (keys - value.keys).first
        refuse(:missing_key, "Missing key #{missing.inspect}", join(path, missing)) if missing
      end

      def join(path, key) = path.empty? ? key : "#{path}.#{key}"

      # A value of the file as a message quotes it: at most 80 characters.
      def shown(value, quoted: true)
        text = quoted ? value.inspect : value.to_s
        text.length > 80 ? "#{text[0, 77]}..." : text
      end

      # The records of one list of `kind`, checked, under the parent with
      # `parent_uuid` (nil at the top).
      def list(kind, value, path)
        refuse(:wrong_type, 'Expected a list', path) unless value.is_a?(Array)
        names = {}
        value.each_with_index.map do |item, index|
          record_path = "#{path}[#{index}]"
          record = record(kind, item, record_path)
          check_unique_name(kind, record, names, record_path)
          record
        end
      end

      def record(kind, item, path)
        check_object(item, kind.keys, path)
        record = columns(kind, item, path)
        check_uuid(kind, record['uuid'], path)
        kind.references.each_key { |key| record[key] = reference(item[key], join(path, key)) }
        record.merge!(children(kind, item, path))
      end

      def children(kind, item, path)
        Format.children_of(kind).to_h do |child|
          key = child.key
          [key, list(child, item[key], join(path, key))]
        end
      end

      def columns(kind, item, path)
        kind.columns.to_h do |column|
          name = column.name
          [name, value(kind, column, item[name], join(path, name))]
        end
      end

      def value(kind, column, value, path)
        return nil if value.nil? && column.null

        case column.type
        when :string then string(kind, column, value, path)
        when :boolean
          refuse(:wrong_type, 'Expected true or false', path) unless [true, false].include?(value)
          value
        else integer(value, path)
        end
      end

      def string(kind, column, value, path)
        refuse(:wrong_type, 'Expected a string', path) unless value.is_a?(String)
        limit, measure = limit_of(kind, column.name)
        size = value.public_send(measure)
        refuse(:too_long, "Longer than its column holds (#{size} > #{limit})", path) if size > limit
        value
      end

      def integer(value, path)
        refuse(:wrong_type, 'Expected an integer', path) unless value.instance_of?(Integer)
        refuse(:too_long, 'Outside what an integer column holds', path) unless Format::INTEGER_RANGE.cover?(value)
        value
      end

      def reference(value, path)
        return nil if value.nil?

        refuse(:wrong_type, 'Expected a uuid or null', path) unless value.is_a?(String)
        value
      end

      # The most a string column holds, and how it is measured (as
      # ValidatesColumnLengths measures it): the column's own limit, else
      # the format's.
      def limit_of(kind, name)
        @limits[[kind.name, name]] ||= begin
          column = SchemaRead.column(kind.model.call, name) if table?(kind)
          limit = column&.limit
          measure = column&.type == :text ? :bytesize : :length
          limit ? [limit, measure] : [Format::MAX_STRING, :length]
        end
      end

      # The custom permissions table may not be there yet (an install before
      # its migration): its strings are held to the format's limit.
      def table?(kind) = kind.name != :custom_permission || PermissionSetCustomPermission.table?

      def check_uuid(kind, uuid, path)
        refuse(:wrong_type, 'A uuid is not blank', join(path, 'uuid')) if uuid.strip.empty?
        seen = @uuids[kind.name]
        refuse(:duplicate_uuid, "The uuid #{shown(uuid)} is also at #{seen[uuid]}", join(path, 'uuid')) if seen.key?(uuid)
        seen[uuid] = path
      end

      def check_unique_name(kind, record, names, path)
        return unless kind.unique

        name = record[kind.unique]
        refuse(:duplicate_name, "#{kind.unique} #{shown(name)} is also at #{names[name]}", join(path, kind.unique)) if names.key?(name)
        names[name] = path
      end

      def check_references(document)
        groups = @uuids[:group]
        document.sets.each_with_index do |set, index|
          uuid = set['group_uuid']
          next if uuid.nil? || groups.key?(uuid)

          refuse(:missing_parent, "The group #{shown(uuid)} is not in the file", "definitions.sets[#{index}].group_uuid")
        end
      end

      def check_checksum(given, document)
        refuse(:wrong_type, 'Expected a string', 'checksum') unless given.is_a?(String)
        return if given == document.checksum

        refuse(:checksum_mismatch, 'The checksum does not match the definitions: the file was changed or cut short',
               'checksum')
      end
    end
  end
end
