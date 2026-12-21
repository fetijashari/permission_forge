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
    # whitespace. The same definitions give the same bytes, whatever order
    # the rows were stored in and whichever database they were read from.
    # `checksum` is a SHA-256 over the canonical `definitions`: it shows the
    # file was not changed or cut short since it was written. It is not a
    # signature, and says nothing about who wrote the file.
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
      # @return [Hash{String => Array<Hash>}] the definitions, frozen: `groups` and `sets`
      attr_reader :definitions

      # @return [String] `sha256:` and the hex digest of the canonical definitions
      attr_reader :checksum

      # @param definitions [Hash{String => Array<Hash>}] the `definitions` of a file, already in the
      #   format's shape (Definitions::Exporter or Definitions::Parser builds it)
      # @api private
      def initialize(definitions)
        @definitions = Document.deep_freeze(definitions)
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
        # escape written as they are.
        #
        # @api private
        # @param value [Object]
        # @return [String]
        def canonical(value)
          JSON.generate(sorted(value), ascii_only: false, script_safe: false, allow_nan: false)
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
