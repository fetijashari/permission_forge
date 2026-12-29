# frozen_string_literal: true

require 'test_helper'

module PermissionForge
  # PermissionForge.refusal: what an authorization hook returns in place of
  # false to say why it refuses. A frozen value: its code is a short
  # lower-case identifier or nil, its message one line of plain text or nil,
  # and building one never raises, whatever it is handed.
  class AuthorizationRefusalTest < ActiveSupport::TestCase
    def refusal(...) = PermissionForge.refusal(...)
    def message_of(message) = refusal(message: message).message

    test 'the value is frozen and holds a code and a message' do
      made = refusal(:outside_office_hours, message: 'Changes are made in office hours.')

      assert_instance_of PermissionForge::AuthorizationRefusal, made
      assert_predicate made, :frozen?
      assert_equal ['outside_office_hours', 'Changes are made in office hours.'], [made.code, made.message]
      assert([made.code, made.message].all? { |text| text.frozen? && text.instance_of?(String) })
      assert_raises(FrozenError) { made.instance_variable_set(:@message, 'Changed.') }
      assert_equal [nil, nil], [refusal.code, refusal.message]
      assert_equal 'two_people', refusal('two_people').code
      assert_equal 'two_people', PermissionForge::AuthorizationRefusal.new(:two_people).code
    end

    test 'a code that is no short lower-case identifier is dropped' do
      ['a', 'needs_approval', 'rule2', 'x' * 64, :needs_approval, 'needs_approval'.html_safe].each do |code|
        assert_equal code.to_s, refusal(code).code, code.inspect
        assert_instance_of String, refusal(code).code
      end

      ['', ' ', 'Needs_Approval', '2fa', '_private', 'needs-approval', 'needs approval', 'needs.approval',
       "needs_approval\n", "\nneeds_approval", 'x' * 65, 'çode', 'needs_approval'.encode('UTF-16LE'), "\xFF".b,
       "needs\xFF".dup.force_encoding('UTF-8'), :'Needs approval', 42, 4.2, true, [:a], { a: 1 }, Object.new].each do |code|
        assert_nil refusal(code).code, code.inspect
      end
    end

    test 'a message is one plain line: markup stays text, an html_safe String loses its mark, line breaks and control ' \
         'characters become spaces, the length is capped' do
      assert_equal '<b>Ask</b> & "wait"', message_of('<b>Ask</b> & "wait"')

      marked = message_of('<script>alert(1)</script> Ask an administrator'.html_safe)
      assert_instance_of String, marked
      assert_not_predicate marked, :html_safe?
      assert_equal '<span>&lt;script&gt;alert(1)&lt;/script&gt; Ask an administrator</span>',
                   ApplicationController.helpers.content_tag(:span, marked)

      assert_equal 'Line one line two and three four five six seven', message_of(
        "Line one\r\nline two\tand\u0000three\u2028four\u2029five\u0085six\u0007seven\u001B"
      )
      assert_equal 'abc ok', message_of("\u202Eabc\u202C ok\u2066\u2069\u200F")
      bidirectional = [0x061C, 0x200E, 0x200F, *0x202A..0x202E, *0x2066..0x2069]
      assert_equal(['a b'] * 12, bidirectional.map { |point| message_of("a#{point.chr(Encoding::UTF_8)}b") })
      assert_equal 'Ask Ana first.', message_of("  Ask \u00A0  Ana\n\n first.  ")

      assert_equal 'a' * 300, message_of('a' * 300)
      long = message_of('a' * 1000)
      assert_equal 300, long.length
      assert_equal "#{'a' * 299}…", long
      assert_equal 300, message_of('ë' * 400).length
      assert_equal "#{'a' * 298}…", message_of("#{'a' * 298} #{'b' * 10}"), 'no space is left before the ellipsis'
    end

    test 'a message that is no String, or blank, is dropped; one in another encoding is read as UTF-8' do
      [nil, '', " \n\t\u00A0 ", "\u202E\u2066", :wait, 42, ['Wait.'], { text: 'Wait.' }, Object.new].each do |message|
        assert_nil message_of(message), message.inspect
      end

      assert_equal 'café', message_of('café'.b)
      assert_equal 'café', message_of('café'.encode('ISO-8859-1'))
      assert_equal 'Wait.', message_of('Wait.'.encode('UTF-16LE'))
      assert_equal "caf\uFFFD", message_of("caf\xC3".dup.force_encoding('UTF-8'))
      assert(%w[café Wait.].all? { |text| message_of(text.encode('UTF-16LE')).encoding == Encoding::UTF_8 })
    end

    test 'building one never raises' do
      raising = String.new('Wait.')
      raising.define_singleton_method(:encoding) { raise ArgumentError, 'boom' }
      odd = [nil, BasicObject.new, Object.new, raising, 'x'.dup.force_encoding('UTF-7'), "\xFF\xFE".b,
             'x'.encode('UTF-32BE'), "\u0000" * 10, 'a' * 100_000, "#{'é' * 50_000}\n" * 3, :'', 1r, -> { 'Wait.' }]

      odd.product(odd).each do |code, message|
        made = PermissionForge.refusal(code, message: message)

        assert_predicate made, :frozen?
        assert(made.code.nil? || made.code.match?(/\A[a-z][a-z0-9_]{0,63}\z/))
        assert(made.message.nil? || (made.message.length <= 300 && made.message.valid_encoding?))
      end
    end
  end
end
