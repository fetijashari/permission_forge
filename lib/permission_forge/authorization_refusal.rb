# frozen_string_literal: true

module PermissionForge
  # Why an authorization hook says no: what {PermissionForge.refusal} returns,
  # for a hook to return in place of `false`.
  #
  #   config.admin_change_authorization = lambda { |_controller, action, _record|
  #     admin = PermissionForge.current_user
  #     next false unless admin&.admin?
  #     next true unless action == :switch_mode
  #
  #     admin.security_officer? ||
  #       PermissionForge.refusal(:security_officer_only, message: 'Only the security officer switches a set between granting and muting.')
  #   }
  #
  # `admin_change_authorization` and `admin_assignment_authorization` show the
  # message (the screen's alert, the API's 403) and record the code in the
  # refusal's audit event; the message is never written to the audit log.
  # Every other option that answers yes or no reads a refusal as no and refuses with its own
  # text. A refusal is truthy in Ruby, yet no option reads it as yes; any
  # other truthy value still allows, so return the refusal, never a bare
  # Symbol or String.
  #
  # The code is kept when it is a short lower-case identifier (CODE_FORMAT,
  # at most CODE_LIMIT characters), else it is nil. The message is plain text
  # on one line: line breaks, control characters, the line and paragraph
  # separators and the bidirectional formatting characters become spaces,
  # each run of white space one space, and a message longer than
  # MESSAGE_LIMIT characters is cut, ending in "…". A String marked
  # html_safe loses the mark, so it is escaped like any other text; one in
  # another encoding is read as UTF-8. A message that is no String, or has
  # nothing to read, is nil. Building one never raises: what cannot be read
  # is dropped.
  #
  # @api public
  class AuthorizationRefusal
    # What a code may look like: a lower-case letter, then lower-case
    # letters, digits and underscores.
    CODE_FORMAT = /\A[a-z][a-z0-9_]*\z/

    # The longest code kept, in characters.
    CODE_LIMIT = 64

    # The longest message kept, in characters, the closing "…" included.
    MESSAGE_LIMIT = 300

    # Characters a message shows as a space: line breaks and the other
    # control characters, the line and paragraph separators, and the
    # bidirectional formatting characters (which could reorder the text
    # shown around the message).
    UNPRINTED = /[\p{Cc}\p{Zl}\p{Zp}\p{Bidi_Control}]/

    # A message has something to read: a letter, a digit, a punctuation mark
    # or a symbol.
    READABLE = /[\p{L}\p{N}\p{P}\p{S}]/

    # @return [String, nil] the code recorded in the refusal's audit event
    attr_reader :code

    # @return [String, nil] the sentence shown in place of the generic one, plain text
    attr_reader :message

    # Prefer {PermissionForge.refusal}, which takes the same arguments.
    #
    # @param code [String, Symbol, nil] a short lower-case identifier, for the audit log
    # @param message [String, nil] the sentence the person refused reads
    def initialize(code = nil, message: nil)
      @code = code_of(code)
      @message = message_of(message)
      freeze
    end

    private

    # @return [String, nil] a frozen copy of `code` when it is one
    def code_of(code)
      text = code_text(code)
      String.new(text, encoding: Encoding::UTF_8).freeze if code_like?(text)
    rescue StandardError
      nil
    end

    # The text of a code handed as a Symbol or a String, else nil.
    def code_text(code)
      case code
      when Symbol then code.name
      when String then code
      end
    end

    # Whether `text` is a short lower-case identifier: ASCII, at most
    # CODE_LIMIT characters, in CODE_FORMAT.
    def code_like?(text)
      text&.ascii_only? && text.length <= CODE_LIMIT && text.match?(CODE_FORMAT)
    end

    # @return [String, nil] `message` as one frozen line of plain text
    def message_of(message)
      case message
      when String
        line = utf8(message).gsub(UNPRINTED, ' ').gsub(/[[:space:]]+/, ' ').strip
        capped(line).freeze if line.match?(READABLE)
      end
    rescue StandardError
      nil
    end

    # A plain String in UTF-8 (a SafeBuffer's html_safe mark is not
    # copied); bytes that are no UTF-8 become U+FFFD.
    def utf8(text)
      copy = String.new(text)
      same = [Encoding::UTF_8, Encoding::BINARY, Encoding::US_ASCII].include?(copy.encoding)
      copy = same ? copy.force_encoding(Encoding::UTF_8) : copy.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
      copy.scrub
    end

    # At most MESSAGE_LIMIT characters, cut between two graphemes.
    def capped(line)
      return line if line.length <= MESSAGE_LIMIT

      kept = line.each_grapheme_cluster.with_object(+'') do |grapheme, text|
        break text if text.length + grapheme.length >= MESSAGE_LIMIT

        text << grapheme
      end
      "#{kept.rstrip}…"
    end
  end
end
