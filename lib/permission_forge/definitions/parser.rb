# frozen_string_literal: true

require 'json'

module PermissionForge
  module Definitions
    # Reads a definitions file strictly (`Definitions.parse`). Plain JSON:
    # no object is created from the document and no Symbol from its keys
    # (JSON.parse, never JSON.load; no `symbolize_names`), and nothing in it is
    # looked up as a constant or run. The text's size and encoding are
    # checked first; then Scanner reads it once (JSON only, the depth, a key
    # twice, the length of a number), the same on every json version; then
    # JSON.parse builds it. Last come its format and version, every key
    # against the format's list, every value's type and length, the uuids,
    # the names under each parent, the references, and the checksum. The
    # first problem found is raised as InvalidDocument.
    #
    # `check_definitions` holds an export to the same checks, so `export`
    # never writes a file `parse` refuses.
    #
    # @api private
    class Parser
      # @param json [String, nil] the file; nil to check definitions only (`check_definitions`)
      # @param export [Boolean] the definitions are the stored ones (messages say so and name the record)
      def initialize(json, export: false)
        @json = json
        @export = export
        @uuids = Hash.new { |hash, kind| hash[kind] = {} }
        @limits = {}
        @record = nil
      end

      # @return [Document]
      # @raise [InvalidDocument]
      def call
        text = checked_text
        Scanner.new(text).call
        root = decode(text)
        check_object(root, Format::ROOT_KEYS, '')
        check_format(root)
        document = Document.new(check_definitions(root['definitions']))
        check_checksum(root['checksum'], document)
        document
      end

      # The `definitions` of a file or an export, checked: every key, type,
      # length, uuid, name and reference.
      #
      # @param definitions [Object]
      # @return [Hash{String => Array<Hash>}] the checked records
      # @raise [InvalidDocument]
      def check_definitions(definitions)
        check_object(definitions, Format::DEFINITIONS_KEYS, 'definitions')
        checked = {
          'groups' => list(Format.kind(:group), definitions['groups'], 'definitions.groups'),
          'sets' => list(Format.kind(:set), definitions['sets'], 'definitions.sets')
        }
        check_references(checked['sets'])
        checked
      end

      private

      def refuse(code, message, path = nil)
        message = "A stored value cannot be written to a file: #{message}#{stored_record}" if @export
        raise InvalidDocument.new(code, message, path: path.presence)
      end

      # The record an export refusal is about: its kind and uuid.
      def stored_record
        kind, item = @record
        uuid = item['uuid'] if item.is_a?(Hash)
        uuid.is_a?(String) ? ", in the #{kind.name} #{shown(uuid)}" : ''
      end

      def checked_text
        refuse(:wrong_type, "A definitions file is a String, not #{@json.class}") unless @json.is_a?(String)
        size = @json.bytesize
        refuse(:too_large, "The file is #{size} bytes; at most #{Format::MAX_BYTES} are read") if size > Format::MAX_BYTES
        text = @json.dup.force_encoding(Encoding::UTF_8)
        refuse(:invalid_encoding, 'The file is not valid UTF-8') unless text.valid_encoding?
        text
      end

      # Scanner has read the text: what JSON.parse still refuses is not JSON.
      def decode(text)
        JSON.parse(text, max_nesting: Format::MAX_DEPTH, allow_nan: false)
      rescue JSON::ParserError, EncodingError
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

      def shown(value, quoted: true) = Format.shown(value, quoted: quoted)

      # The records of one list of `kind`, checked.
      def list(kind, value, path)
        refuse(:wrong_type, 'Expected a list', path) unless value.is_a?(Array)
        names = {}
        value.each_with_index.map do |item, index|
          record_path = "#{path}[#{index}]"
          @record = [kind, item]
          record = record(kind, item, record_path)
          @record = [kind, item]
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
        refuse(:invalid_encoding, 'Not valid UTF-8', path) unless value.encoding == Encoding::UTF_8 && value.valid_encoding?
        limit, measure = limit_of(kind, column.name)
        size = measure == :bytesize ? value.bytesize : value.length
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
          model = kind.model.call
          column = SchemaRead.column(model, name) if table?(model)
          limit = column&.limit
          measure = column&.type == :text ? :bytesize : :length
          limit ? [limit, measure] : [Format::MAX_STRING, :length]
        end
      end

      # A table that is not there (an install before its migration) holds
      # its strings to the format's limit.
      def table?(model) = DatabaseReach.table_exists?(model)

      def check_uuid(kind, uuid, path)
        refuse(:wrong_type, 'A uuid is not blank', join(path, 'uuid')) if uuid.strip.empty?
        seen = @uuids[kind.name]
        refuse(:duplicate_uuid, "The uuid #{shown(uuid)} is also at #{seen[uuid]}", join(path, 'uuid')) if seen.key?(uuid)
        seen[uuid] = path
      end

      def check_unique_name(kind, record, names, path)
        unique = kind.unique
        return unless unique

        name = record[unique]
        refuse(:duplicate_name, "#{unique} #{shown(name)} is also at #{names[name]}", join(path, unique)) if names.key?(name)
        names[name] = path
      end

      def check_references(sets)
        groups = @uuids[:group]
        sets.each_with_index do |set, index|
          uuid = set['group_uuid']
          next if uuid.nil? || groups.key?(uuid)

          @record = [Format.kind(:set), set]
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
