# frozen_string_literal: true

require 'test_helper'

module PermissionForge
  module Security
    # The style of a masked field is the first masking row's, and a mask a
    # Muting Permission Set forces is the full mask: a row that does not
    # mask decides no style, so nobody reads a field in a weaker style than
    # their rows give. Read through the masking getter, and as the admin
    # explains the field.
    class MutedMaskStyleTest < ActiveSupport::TestCase
      EMAIL = 'pat.person@example.com'

      setup do
        @customer = create_customer(name: 'Open', email: EMAIL)
      end

      teardown do
        Current.user = nil
      end

      # A person holding one granting set per row, in order (Read on
      # Customer and the row on `email`), and, with `mute`, a Muting
      # Permission Set that forces the mask on `email`.
      def person_with(rows, mute: false)
        person = create_user(name: 'Pat Person')
        rows.each_with_index do |row, index|
          set = create_permission_set(name: PermissionForge::PermissionSet.unique_name("Email #{index}"))
          resource = create_resource(permission_set: set, name: 'Customer', read_access: true)
          create_resource_field(resource: resource, name: 'email', label: 'Email', read_access: true, **row)
          create_permission_set_user(user: person, permission_set: set)
        end
        create_permission_set_user(user: person, permission_set: mask_mute) if mute
        User.find(person.id)
      end

      def mask_mute
        set = create_permission_set(name: PermissionForge::PermissionSet.unique_name('Force the mask'), is_muting: true)
        resource = create_resource(permission_set: set, name: 'Customer', read_access: false)
        create_resource_field(resource: resource, name: 'email', label: 'Email', read_access: false, edit_access: false, mask_access: true)
        set
      end

      def email_seen(person)
        Current.user = person
        Customer.unscoped.find(@customer.id).email
      ensure
        Current.user = nil
      end

      def admin_outcome(person)
        PermissionForge::Admin::EffectiveAccess.call(user: person).find { |resource| resource.name == 'Customer' }
                                               .fields.find { |field| field.name == 'email' }
      end

      test 'masked rows of several sets, a mute on masked rows and a mute with no masking row: nobody reads a weaker style' do
        masked = ->(style) { { mask_access: true, mask_strategy: style } }
        open = ->(style) { { mask_access: false, mask_strategy: style } }
        {
          'masked in two sets: the first masking row\'s style' => [[masked['email'], masked['last4']], false, 'p***@example.com'],
          'masked in two sets, the other order' => [[masked['last4'], masked['email']], false, '******************.com'],
          'unmasked in one of two sets: plain' => [[open['last4'], masked['email']], false, EMAIL],
          'masked in two sets and a mute: the full mask' => [[masked['email'], masked['last4']], true, '********'],
          'unmasked first, then masked, and a mute: the full mask' => [[open['full'], masked['email']], true, '********'],
          'unmasked in another style first, and a mute: the full mask' => [[open['email'], masked['last4']], true, '********'],
          'no masking row and a mute: the full mask' => [[open['last4']], true, '********'],
          'no masking row and no mute: plain' => [[open['last4']], false, EMAIL]
        }.each do |label, (rows, mute, expected)|
          person = person_with(rows, mute: mute)
          entry = person.permissions_hash.dig(:permissions, :resources, :Customer, :fields, :email)

          assert_equal expected, email_seen(person), label
          assert_equal entry[:mask_strategy], admin_outcome(person).mask_strategy, "#{label}: the admin explains the same style"
        end
      end

      test 'a mask a Muting set forces replaces a custom strategy too, whatever it shows' do
        custom = PermissionForge.configuration.custom_mask_strategies
        PermissionForge.configuration.custom_mask_strategies = { 'blank' => ->(_value) { '' }, 'tag' => ->(_value) { '[hidden]' } }
        %w[blank tag].each do |style|
          masked = { mask_access: true, mask_strategy: style }
          assert_equal style == 'blank' ? '' : '[hidden]', email_seen(person_with([masked])), "#{style}: without a mute"
          person = person_with([masked], mute: true)

          assert_equal '********', email_seen(person), "#{style}: under a forced mask"
          assert_equal 'full', admin_outcome(person).mask_strategy, "#{style}: the admin explains the full mask"
        end
      ensure
        PermissionForge.configuration.custom_mask_strategies = custom
      end
    end
  end
end
