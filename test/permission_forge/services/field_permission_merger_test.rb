require 'test_helper'
require_relative '../field_variant_models'

module PermissionForge
  module Services
    # The merger merges ResourceField rows, and nothing else. The implicit
    # entries of extra (virtual) fields are ExtraFieldDefaults' job
    # (extra_field_defaults_test.rb).
    class FieldPermissionMergerTest < ActiveSupport::TestCase
      setup do
        @set = create_permission_set
        @resource = create_resource(permission_set: @set, name: 'Customer', read_access: true, edit_access: true)
        create_resource_field(resource: @resource, name: 'name', read_access: true)
      end

      def merge(resource = @resource, fields: {}, **)
        FieldPermissionMerger.call(fields: fields, resource: resource, **)
      end

      # An `email` row on a Customer resource of its own set.
      def row(**attrs)
        resource = create_resource(permission_set: create_permission_set, name: 'Customer', read_access: true)
        create_resource_field(resource: resource, name: 'email', label: 'Email', **attrs)
      end

      # The `email` entry after merging the rows' resources in the given order.
      def merged(rows)
        rows.each_with_object({}) { |field, fields| merge(field.resource, fields: fields) }['email']
      end

      test 'merges the rows of the resource and adds no entry for extra fields the model declares' do
        assert_equal %w[full_address contact_count], ::Customer.extra_fields_for_permissions

        assert_equal({ 'name' => { read_access: true, edit_access: false, mask_access: false, mask_strategy: 'full' } }, merge)
      end

      test 'skips a switched-off row' do
        create_resource_field(resource: @resource, name: 'email', read_access: true, is_active: false)

        assert_equal %w[name], merge.keys
      end

      test 'merges into the hash it is given: read and edit are OR-ed, the mask is AND-ed, an unmasked entry has the full style' do
        create_resource_field(resource: @resource, name: 'email', read_access: true, mask_access: true, mask_strategy: 'email')
        other = create_resource(permission_set: create_permission_set, name: 'Customer', read_access: true, edit_access: true)
        create_resource_field(resource: other, name: 'email', read_access: true, edit_access: true, mask_strategy: 'last4')
        fields = merge

        assert_same fields, merge(other, fields: fields)
        assert_equal({ read_access: true, edit_access: true, mask_access: false, mask_strategy: 'full' }, fields['email'])
      end

      # A row that grants no read (the admin UI's Hidden: read=f, mask=f) used
      # to take part in the mask AND, so Masked in one set plus Hidden in
      # another read as plaintext — in either order.
      test 'a row that grants no read never votes on the mask or the strategy, in any order' do
        masked = row(read_access: true, mask_access: true, mask_strategy: 'email')
        hidden = row(read_access: false, mask_access: false)
        other = row(read_access: true, mask_access: true, mask_strategy: 'last4')
        open = row(read_access: true, mask_access: false)

        [masked, hidden].permutation.each do |rows|
          assert_equal({ read_access: true, edit_access: false, mask_access: true, mask_strategy: 'email' },
                       merged(rows), rows.map(&:resource_id).inspect)
        end
        [masked, other, hidden].permutation.each do |rows|
          entry = merged(rows)
          first_masked = rows.find(&:mask_access)

          assert_equal [true, true, first_masked.mask_strategy],
                       entry.values_at(:read_access, :mask_access, :mask_strategy), rows.map(&:resource_id).inspect
        end
        [open, hidden].permutation.each do |rows|
          assert_equal({ read_access: true, edit_access: false, mask_access: false, mask_strategy: 'full' },
                       merged(rows), rows.map(&:resource_id).inspect)
        end
      end

      test 'an entry only hidden rows configured keeps the hash shape and stays hidden' do
        hidden = row(read_access: false, mask_access: false, mask_strategy: 'last4')

        assert_equal({ read_access: false, edit_access: false, mask_access: false, mask_strategy: 'full' }, merged([hidden]))
      end

      test 'merge_row is the one definition of merging a row into an entry' do
        entry = {}
        masked = row(read_access: true, mask_access: true, mask_strategy: 'email')

        assert_same entry, FieldPermissionMerger.merge_row(entry, masked)
        assert_equal({ read_access: true, edit_access: false, mask_access: true, mask_strategy: 'email' }, entry)
      end

      # The entry stays masked only while every read-granting row masks, so
      # the first masking row decides the style; a row that does not mask
      # decides none, whatever style it stores.
      test 'the style is the first masking row\'s, and a row that does not mask never decides it, in any order' do
        email = row(read_access: true, mask_access: true, mask_strategy: 'email')
        last4 = row(read_access: true, mask_access: true, mask_strategy: 'last4')
        open = row(read_access: true, edit_access: true, mask_access: false, mask_strategy: 'last4')

        assert_equal({ read_access: true, edit_access: true, mask_access: false, mask_strategy: 'full' }, merged([open]),
                     'one row that does not mask, whatever style it stores')
        [email, last4].permutation.each do |rows|
          assert_equal [true, rows.first.mask_strategy], merged(rows).values_at(:mask_access, :mask_strategy), rows.map(&:mask_strategy).inspect
        end
        [email, last4, open].permutation.each do |rows|
          assert_equal({ read_access: true, edit_access: true, mask_access: false, mask_strategy: 'full' },
                       merged(rows), rows.map(&:mask_access).inspect)
        end
      end

      test 'mute_row takes away what the muting row mutes and forces the mask in the full style' do
        mute = ->(**flags) { PermissionForge::ResourceField.new(read_access: false, edit_access: false, mask_access: false, **flags) }
        email = -> { { read_access: true, edit_access: true, mask_access: true, mask_strategy: 'email' } }
        open = -> { { read_access: true, edit_access: true, mask_access: false, mask_strategy: 'full' } }
        entry = email.call

        assert_same entry, FieldPermissionMerger.mute_row(entry, mute.call(mask_access: true))
        assert_equal email.call.merge(mask_strategy: 'full'), entry
        assert_equal open.call.merge(mask_access: true), FieldPermissionMerger.mute_row(open.call, mute.call(mask_access: true))
        assert_equal email.call.merge(edit_access: false), FieldPermissionMerger.mute_row(email.call, mute.call(edit_access: true))
        assert_equal email.call.merge(read_access: false, edit_access: false),
                     FieldPermissionMerger.mute_row(email.call, mute.call(read_access: true))
        assert_equal email.call, FieldPermissionMerger.mute_row(email.call, mute.call)
      end

      # The rule the style followed before: the first read-granting row's,
      # masking or not, and a mask a mute forced kept it.
      def previous_entry(rows, mute)
        entry = previous_merge(rows.select(&:read_access))
        mute ? previous_mute(entry, mute) : entry
      end

      def previous_merge(reading)
        { read_access: reading.any?, edit_access: reading.any?(&:edit_access),
          mask_access: reading.any? && reading.all?(&:mask_access), mask_strategy: reading.first&.mask_strategy || 'full' }
      end

      def previous_mute(entry, mute)
        entry.merge(read_access: entry[:read_access] && !mute.read_access,
                    edit_access: entry[:edit_access] && !(mute.read_access || mute.edit_access),
                    mask_access: entry[:mask_access] || mute.mask_access)
      end

      # What a reader gets of the value through the entry.
      def read_through(entry, value)
        return :no_read unless entry[:read_access]

        entry[:mask_access] ? MaskValue.call(value, strategy: entry[:mask_strategy]) : value
      end

      # A row for each combination of the three flags (read, edit, mask), in each style.
      def rows_of(styles)
        [false, true].repeated_permutation(3).to_a.product(styles).map do |(read, edit, mask), style|
          PermissionForge::ResourceField.new(read_access: read, edit_access: edit, mask_access: mask, mask_strategy: style)
        end
      end

      # The rows of up to three granting sets, every flag combination (those
      # past the validation too) in three styles, with no Muting Permission
      # Set or a row of one with any flags: without a forced mask the reader
      # gets what the rows gave before, under one the full mask, the
      # strictest built-in (nil and an empty value stay as they are in every
      # style). The built-in strategies only: a custom one is replaced by the
      # full mask too (muted_mask_style_test.rb).
      test 'the built-in strategies read the same without a forced mask, and the full mask under one' do
        palette = rows_of(%w[full email last4])
        values = ['pat.person@example.com', 'abc', '', nil]
        failures = (1..3).flat_map { |size| palette.repeated_permutation(size).to_a }.product([nil] + rows_of([nil])).reject do |rows, mute|
          entry = rows.each_with_object({}) { |field, merged| FieldPermissionMerger.merge_row(merged, field) }
          FieldPermissionMerger.mute_row(entry, mute) if mute
          before = previous_entry(rows, mute)
          forced = mute&.mask_access && entry[:read_access]
          expected = values.map { |value| forced ? MaskValue.call(value, strategy: 'full') : read_through(before, value) }
          entry.except(:mask_strategy) == before.except(:mask_strategy) && values.map { |value| read_through(entry, value) } == expected
        end

        assert_empty failures.first(5).map(&:inspect), "#{failures.size} configurations read differently"
      end

      # P5/P5b: an owner_uuid row (Hidden) next to an owner_id row (Editable)
      # on one resource used to be OR-ed with the derived variant, so the
      # admin's Hidden read as Editable, in either row order.
      test 'an explicit row for a variant name wins over the derived variant within a resource, in either order' do
        [%w[owner_uuid owner_id], %w[owner_id owner_uuid]].each do |order|
          orders = create_resource(permission_set: create_permission_set, name: 'PfVariantOrder', read_access: true)
          rows = { 'owner_uuid' => { read_access: false, edit_access: false },
                   'owner_id' => { read_access: true, edit_access: true } }
          order.each { |name| create_resource_field(resource: orders, name: name, **rows[name]) }

          fields = merge(orders)

          assert_equal({ read_access: false, edit_access: false, mask_access: false, mask_strategy: 'full' },
                       fields['owner_uuid'], order.inspect)
          assert_equal({ read_access: true, edit_access: true, mask_access: false, mask_strategy: 'full' }, fields['owner_id'])
        end
      end

      test 'the explicit row decides the mask of a variant name too, whichever row is older' do
        orders = create_resource(permission_set: @set, name: 'PfVariantOrder', read_access: true)
        create_resource_field(resource: orders, name: 'owner_id', read_access: true, mask_access: true, mask_strategy: 'last4')
        create_resource_field(resource: orders, name: 'owner_uuid', read_access: true, mask_access: true, mask_strategy: 'email')

        assert_equal 'email', merge(orders)['owner_uuid'][:mask_strategy]
      end

      test 'a derived variant still merges across resources where no resource of its own names it' do
        first = create_resource(permission_set: create_permission_set, name: 'PfVariantOrder', read_access: true)
        create_resource_field(resource: first, name: 'owner_uuid', read_access: false)
        second = create_resource(permission_set: create_permission_set, name: 'PfVariantOrder', read_access: true)
        create_resource_field(resource: second, name: 'owner_id', read_access: true)

        fields = merge(first)
        merge(second, fields: fields)

        assert_equal true, fields['owner_uuid'][:read_access], 'the second set grants owner_uuid through owner_id (granting sets add)'
      end

      test 'targets_of lists own names first, then the variants no row of the resource names' do
        orders = create_resource(permission_set: @set, name: 'PfVariantOrder', read_access: true)
        uuid_row = create_resource_field(resource: orders, name: 'owner_uuid', read_access: false)
        id_row = create_resource_field(resource: orders, name: 'owner_id', read_access: true)
        price_row = create_resource_field(resource: orders, name: 'price_cents', read_access: true)

        targets = FieldPermissionMerger.targets_of([uuid_row, id_row, price_row], FieldVariants.new('PfVariantOrder'))

        assert_equal [['owner_uuid', uuid_row, nil], ['owner_id', id_row, nil], ['price_cents', price_row, nil],
                      ['price', price_row, 'price_cents']], targets
      end

      # D.4: a row with edit but no read (written past ValidatesDependency)
      # used to grant edit, so PermitsAttributes kept a key the user may not read.
      test 'merge_row counts edit only with read' do
        entry = {}
        past_validation = row(read_access: true, edit_access: true)
        past_validation.update_columns(read_access: false)
        FieldPermissionMerger.merge_row(entry, past_validation.reload)

        assert_equal({ read_access: false, edit_access: false, mask_access: false, mask_strategy: 'full' }, entry)

        FieldPermissionMerger.merge_row(entry, row(read_access: true, edit_access: true))
        assert_equal [true, true], entry.values_at(:read_access, :edit_access)
      end

      test 'writes the variants the given configuration maps a field to, when the model has them' do
        orders = create_resource(permission_set: @set, name: 'PfVariantOrder', read_access: true)
        create_resource_field(resource: orders, name: 'owner_id', read_access: true)
        create_resource_field(resource: orders, name: 'supplier_id', read_access: true)
        plain = PermissionForge::Configuration.new
        plain.field_variant_mappings = {}

        assert_equal %w[owner_id owner_uuid supplier_id], merge(orders).keys.sort, 'PfVariantOrder has no supplier_uuid'
        assert_equal %w[owner_id supplier_id], merge(orders, configuration: plain).keys.sort
      end
    end
  end
end
