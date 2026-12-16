# frozen_string_literal: true

module PermissionForge
  module Admin
    # The one registry of the words and glyphs of every state the admin shows:
    # a field's configured level, an effective outcome, a CRUD cell, an action
    # state, a lock and an actor kind. A state is a [kind, state] pair; its
    # word is the locale key `ui.states.<kind>.<state>` and its glyph is
    # here, so a page never pairs a glyph with a word of its own (R4 #52:
    # "⊘ Hidden by muting" in one place, "∅ Hidden" for the same field in the
    # next). The helpers that draw a state (pf_state_badge, pf_state_word,
    # pf_level_badge, pf_state_cell, pf_lock_badge, ...) read it; no template
    # looks a state key up itself (release_readiness/state_key_guard_test.rb),
    # and two keys with the same English word in the label namespaces fail
    # i18n_test.rb.
    #
    # A state worded by another kind's key says so in SHARED (one word, one
    # key): the CRUD cell's Allowed / No / Unchanged and the action states'
    # Blocked / Unchanged are the effective outcome's and the field level's
    # words.
    #
    #   StateLabel.for(:field_level, 'masked').to_s  # => "•• Masked"
    #   StateLabel.word(:actor, :unknown)            # => "Unknown"
    #
    # @api private
    module StateLabel
      # kind => { state => glyph }. A kind whose states have no glyph of their
      # own (a lock draws an icon, an actor is a name) maps them to nil.
      GLYPHS = {
        field_level: { 'hidden' => '∅', 'masked' => '••', 'read' => '◉', 'edit' => '✎',
                       'leave' => '–', 'mask' => '••', 'hide' => '⊘', 'none' => '–' },
        effective: { 'granted' => '✓', 'blocked' => '⊘', 'none' => '–', 'hidden_by_muting' => '⊘' },
        crud: { 'allowed' => '✓', 'no' => '–', 'muted' => '⊘', 'unchanged' => '–', 'needs_read' => '–' },
        action: { 'permitted' => '✓', 'not_permitted' => '–', 'blocked' => '⊘', 'unchanged' => '–', 'none' => '–' },
        lock: { 'locked' => nil },
        access_profile: { 'full' => '●', 'read_only' => '◉', 'mixed' => '◐', 'none' => '–', 'takes_away' => '⊘' },
        actor: { 'api' => nil, 'basic_auth' => nil, 'system' => nil, 'unknown' => nil, 'user' => nil }
      }.freeze

      # A state worded by another kind's key: an action no set configures is
      # "Not configured", the field level's word; a set that allows only Read
      # is "Read-only", the field level's word; a CRUD cell that allows is
      # "Allowed" and one that does not "No", the effective outcome's words;
      # a muting set's untouched cell or action is "Unchanged", the field
      # level's word for a field it leaves; a blocked action is "Blocked",
      # the effective outcome's word.
      SHARED = {
        [:action, 'none'] => [:field_level, 'none'], [:access_profile, 'read_only'] => [:field_level, 'read'],
        [:crud, 'allowed'] => [:effective, 'granted'], [:crud, 'no'] => [:effective, 'none'],
        [:crud, 'unchanged'] => [:field_level, 'leave'], [:action, 'blocked'] => [:effective, 'blocked'],
        [:action, 'unchanged'] => [:field_level, 'leave']
      }.freeze

      # One state: its glyph (nil when the kind has none) and its word.
      Label = Data.define(:kind, :state, :glyph, :word) do
        # "glyph word", or the word alone.
        def to_s = glyph ? "#{glyph} #{word}" : word
      end

      module_function

      # @param kind [Symbol] one of GLYPHS' kinds
      # @param state [String, Symbol]
      # @param default [String, nil] the word for a state the registry does
      #   not have (an actor type outside the catalogue is shown as stored);
      #   without it such a state raises
      # @return [Label]
      # @raise [ArgumentError] an unknown kind, or an unknown state without `default`
      def for(kind, state, default: nil)
        kind = kind.to_sym
        state = state.to_s
        glyphs = GLYPHS.fetch(kind) { raise ArgumentError, "Unknown state kind: #{kind.inspect}" }
        unless glyphs.key?(state)
          raise ArgumentError, "Unknown #{kind} state: #{state.inspect}" if default.nil?

          return Label.new(kind: kind, state: state, glyph: nil, word: default.to_s)
        end

        Label.new(kind: kind, state: state, glyph: glyphs[state], word: I18n.t(key(kind, state)))
      end

      # @return [String] the state's word, in the current locale
      def word(kind, state, default: nil) = self.for(kind, state, default: default).word

      # @return [String, nil] the state's glyph
      def glyph(kind, state) = GLYPHS.fetch(kind.to_sym).fetch(state.to_s)

      # @return [String] the locale key of the state's word
      def key(kind, state)
        kind = kind.to_sym
        state = state.to_s
        shared = SHARED[[kind, state]]
        return key(*shared) if shared

        "permission_forge.ui.states.#{kind}.#{state}"
      end

      # @return [Array<Array(Symbol, String)>] every [kind, state] of the registry
      def states = GLYPHS.flat_map { |kind, glyphs| glyphs.keys.map { |state| [kind, state] } }
    end
  end
end
