# frozen_string_literal: true

require 'strscan'

module PermissionForge
  module Definitions
    # One pass over a definitions file before JSON.parse reads it, the same
    # on every json version: the text must be JSON and nothing else (no
    # comment, no NaN, no byte order mark), nest no deeper than the format,
    # hold no key twice in one object (a key written with escapes is
    # compared as it reads, so `"\u006eame"` is `"name"`), no surrogate
    # escape without its partner in any string, a key or a value (json
    # versions read one differently), and no number longer than MAX_NUMBER
    # characters (a number is never converted before it is counted).
    #
    # Linear in the size of the text, in time and in memory. Every pattern
    # is a constant, and every repetition in one has a bound: the regex
    # engine of some Ruby versions keeps an entry per repetition, even a
    # possessive one, so an unbounded pattern over a long run of the text
    # would hold memory in proportion to the run. A long run is read a
    # bounded stretch at a time.
    #
    # @api private
    class Scanner
      # The most characters a number of a file may have: every number the
      # format holds is an integer of a 32-bit column.
      MAX_NUMBER = 20

      # A stretch of a string: one character or one escape a repetition, at
      # most 1,024 of them a match. A \u escape of a UTF-16 surrogate is no
      # part of one: it is read as a pair (SURROGATE_PAIR) or not at all.
      STRING_PART = %r{(?:[^"\\\x00-\x1f]|\\["\\/bfnrt]|\\u(?![dD][89a-fA-F])\h{4}){1,1024}}

      # A high surrogate escape and the low one it needs right after it: one
      # character above U+FFFF. A lone one, high or low, is no text.
      SURROGATE_PAIR = /\\u[dD][89abAB]\h{2}\\u[dD][c-fC-F]\h{2}/

      # A JSON number, read to at most MAX_NUMBER + 1 characters: a number
      # longer than MAX_NUMBER matches more than MAX_NUMBER of them, and the
      # rest of it is never read.
      NUMBER = /-?(?:0|[1-9]\d{0,#{MAX_NUMBER}})(?:\.\d{1,#{MAX_NUMBER}})?(?:[eE][+-]?\d{1,#{MAX_NUMBER}})?/

      # true, false or null.
      LITERAL = /true|false|null/

      # JSON's white space, at most 1,024 characters a match.
      SPACE = /[ \t\n\r]{1,1024}/

      # What a one-character escape stands for.
      ESCAPES = { '"' => '"', '\\' => '\\', '/' => '/', 'b' => "\b", 'f' => "\f", 'n' => "\n", 'r' => "\r", 't' => "\t" }.freeze

      # The bytes a value starts with: a string, an object, a list, a literal.
      QUOTE = '"'.ord
      OPEN_OBJECT = '{'.ord
      OPEN_LIST = '['.ord
      LITERAL_START = 'tfn'.bytes.freeze

      # A key written with escapes, as it reads: decoded here, not by JSON,
      # the same on every json version.
      #
      # @api private
      class EscapedKey
        # A \u escape: one UTF-16 code unit.
        UNICODE_ESCAPE = /\\u(\h{4})/

        # A one-character escape.
        ESCAPE = /\\(.)/m

        # Characters that are no escape, at most 1,024 of them a match.
        PLAIN = /[^\\]{1,1024}/

        # @param written [String] the key between its quotes, as written
        def initialize(written)
          @text = StringScanner.new(written)
          @key = +''
          @units = []
        end

        # @return [String] the key (the scanner has refused a lone surrogate escape)
        def call
          step until @text.eos?
          flush
          @key
        end

        private

        def step
          return @units << @text[1].hex if @text.skip(UNICODE_ESCAPE)

          flush
          @key << (@text.skip(ESCAPE) ? ESCAPES.fetch(@text[1]) : @text.scan(PLAIN))
        end

        # The \u escapes read so far, as UTF-16 code units (a pair for a
        # character above U+FFFF).
        def flush
          return if @units.empty?

          @key << @units.pack('v*').force_encoding(Encoding::UTF_16LE).encode(Encoding::UTF_8)
          @units.clear
        end
      end

      # @param text [String] valid UTF-8
      def initialize(text)
        @text = text
        @scanner = StringScanner.new(text)
        @path = []
        @depth = 0
      end

      # @return [void]
      # @raise [InvalidDocument]
      def call
        value
        space
        malformed unless @scanner.eos?
      end

      private

      # Past white space, however long.
      def space
        nil while @scanner.skip(SPACE)
      end

      def value
        space
        case @text.getbyte(@scanner.pos)
        when QUOTE then string
        when OPEN_OBJECT then object
        when OPEN_LIST then array
        when *LITERAL_START then @scanner.skip(LITERAL) || malformed
        else number
        end
      end

      # A string, from its opening quote past its closing one. A surrogate
      # escape without its partner stops it short of its quote: malformed.
      def string
        @scanner.pos += 1
        nil while @scanner.skip(STRING_PART) || @scanner.skip(SURROGATE_PAIR)
        @scanner.skip('"') || malformed
      end

      def object
        entered
        @path.push(nil)
        members({}) unless closed?('}')
        @path.pop
        @depth -= 1
      end

      def members(keys)
        loop do
          key(keys)
          space
          malformed unless @scanner.skip(':')
          value
          break unless more?('}')
        end
      end

      def key(keys)
        key = written_key
        key = EscapedKey.new(key).call if key.include?('\\')
        @path[-1] = key
        raise InvalidDocument.new(:duplicate_key, 'A key is written twice in one object', path: located) if keys.key?(key)

        keys[key] = true
      end

      # The next string, between its quotes, as written.
      def written_key
        space
        malformed unless @text.getbyte(@scanner.pos) == QUOTE
        start = @scanner.pos
        string
        @text.byteslice(start + 1, @scanner.pos - start - 2)
      end

      def array
        entered
        @path.push(0)
        elements unless closed?(']')
        @path.pop
        @depth -= 1
      end

      def elements
        loop do
          value
          break unless more?(']')

          @path[-1] += 1
        end
      end

      # Past an opening bracket: one more level, at most the format's.
      def entered
        @scanner.pos += 1
        @depth += 1
        too_deep if @depth > Format::MAX_DEPTH
      end

      # Right after an opening bracket: whether the list or object is empty
      # (and then past its closing bracket).
      def closed?(closing)
        space
        @scanner.skip(closing) ? true : false
      end

      # After a value of a list or object: true past a comma, false past
      # the closing bracket.
      def more?(closing)
        space
        return true if @scanner.skip(',')
        return false if @scanner.skip(closing)

        malformed
      end

      def number
        size = @scanner.skip(NUMBER) || malformed
        return if size <= MAX_NUMBER

        raise InvalidDocument.new(:too_long, "A number of more than #{MAX_NUMBER} characters: the format's numbers are " \
                                             'integers of a 32-bit column', path: located)
      end

      # Where the scanner is, as InvalidDocument#path says it.
      def located
        return if @path.empty?

        @path.map { |part| part.is_a?(Integer) ? "[#{part}]" : ".#{Format.shown(part, quoted: false)}" }.join.delete_prefix('.')
      end

      def malformed = raise(InvalidDocument.new(:malformed, 'The file is not JSON'))

      def too_deep = raise(InvalidDocument.new(:too_deep, "The file nests deeper than the format's #{Format::MAX_DEPTH} levels"))
    end
  end
end
