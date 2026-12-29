# frozen_string_literal: true

require 'digest'
require 'json'

module PermissionForge
  module Definitions
    # A definitions file, read or about to be written: groups, Permission
    # Sets, Resources, fields, actions, rules and custom permissions, each
    # row by uuid, children under their parent. `Definitions.export` and
    # `Definitions.parse` return one; `#to_json` is the file.
    #
    # The JSON is canonical: keys sorted, every key of the format present
    # (null for a value that is not there), rows sorted by uuid, no
    # whitespace. A Document sorts the rows of every list itself, so the
    # same definitions give the same bytes and the same checksum whatever
    # order the rows were stored in, written in, or read from. A file whose
    # rows come in another order is read as the same Document, equal to the
    # export it was made from.
    # `checksum` is a SHA-256 over the canonical `definitions`: it shows the
    # file was not changed or cut short since it was written. It is not a
    # signature, and says nothing about who wrote the file.
    #
    # `#to_json` is the file. Another encoder (`ActiveSupport::JSON.encode`,
    # a Hash holding the document) writes `as_json` with its own key order:
    # that text still parses, but it is not the canonical file.
    #
    # Not to be confused with `Admin::Exports::Document`, the admin screens'
    # CSV and JSON exports (the audit log, who holds which set).
    #
    # @example
    #   document = PermissionForge::Definitions.export
    #   File.write('definitions.json', document.to_json)
    #
    # @api public
    class Document
      # The two characters JSON generators write differently, and the escape
      # a file always holds for each. Replaced as Strings, never through a
      # regexp: no regexp runs over a whole file, so a host's Regexp.timeout
      # never answers before the size cap.
      SEPARATORS = { "\u2028" => '\u2028', "\u2029" => '\u2029' }.freeze

      # @return [Hash{String => Array<Hash>}] the definitions, frozen: `groups` and `sets`
      attr_reader :definitions

      # @return [String] `sha256:` and the hex digest of the canonical definitions
      attr_reader :checksum

      # @param definitions [Hash{String => Array<Hash>}] the `definitions` of a file, already in the
      #   format's shape (Definitions::Exporter or Definitions::Parser builds it)
      # @api private
      def initialize(definitions)
        @definitions = Document.deep_freeze(Document.rows_by_uuid(definitions))
        @checksum = "sha256:#{Digest::SHA256.hexdigest(Document.canonical(@definitions))}"
        freeze
      end

      # @return [String] the format's name, `permission_forge/definitions`
      def format = Format::NAME

      # @return [Integer] the format version, 1
      def format_version = Format::VERSION

      # @return [Array<Hash>] the groups, by uuid
      def groups = definitions.fetch('groups')

      # @return [Array<Hash>] the Permission Sets, by uuid, each with its Resources (and their fields, actions and
      #   rules) and its custom permissions
      def sets = definitions.fetch('sets')

      # @return [Hash{String => Object}] the whole file as a Hash
      def to_h
        { 'checksum' => checksum, 'definitions' => definitions, 'format' => format, 'format_version' => format_version }
      end

      # The file: canonical JSON, one line, no trailing newline.
      #
      # @return [String]
      def to_json(*) = Document.canonical(to_h)

      # @return [Hash{String => Object}] the same as #to_h
      def as_json(*) = to_h

      # @param other [Object]
      # @return [Boolean] whether `other` is a Document with the same definitions
      def ==(other) = other.is_a?(Document) && other.checksum == checksum && other.definitions == definitions
      alias eql? ==

      # @return [Integer]
      def hash = checksum.hash

      class << self
        # The canonical JSON of a value made of Hashes with String keys,
        # Arrays, Strings, Integers, true, false and nil: keys sorted at every
        # level, no whitespace, characters other than the ones JSON must
        # escape written as they are, except U+2028 and U+2029, always written
        # as escapes. JSON generators differ on those two only (the json gem
        # writes them as they are, Oj standing in for it escapes them), so the
        # bytes and the checksum do not depend on the generator loaded.
        #
        # @api private
        # @param value [Object]
        # @return [String]
        def canonical(value)
          json = JSON.generate(sorted(value), ascii_only: false, script_safe: false, allow_nan: false)
          SEPARATORS.reduce(json) { |text, (char, escape)| text.include?(char) ? text.gsub(char, escape) : text }
        end

        # The value with the records of every list (Hashes with a `uuid`)
        # sorted by uuid, compared byte for byte; a list keeps its order
        # where two records have one uuid.
        #
        # @api private
        # @param value [Object]
        # @return [Object]
        def rows_by_uuid(value)
          case value
          when Hash then value.transform_values { |item| rows_by_uuid(item) }
          when Array then by_uuid(value.map { |item| rows_by_uuid(item) })
          else value
          end
        end

        # A frozen copy of a value made of Hashes, Arrays and scalars.
        #
        # @api private
        # @param value [Object]
        # @return [Object]
        def deep_freeze(value)
          case value
          when Hash then value.to_h { |key, item| [key.to_s.dup.freeze, deep_freeze(item)] }.freeze
          when Array then value.map { |item| deep_freeze(item) }.freeze
          when String then value.frozen? ? value : value.dup.freeze
          else value
          end
        end

        private

        def by_uuid(rows)
          return rows unless rows.all?(Hash)

          rows.each_with_index.sort_by { |row, index| [row['uuid'].to_s.b, index] }.map(&:first)
        end

        def sorted(value)
          case value
          when Hash then value.keys.sort.to_h { |key| [key, sorted(value[key])] }
          when Array then value.map { |item| sorted(item) }
          else value
          end
        end
      end
    end
  end
end
