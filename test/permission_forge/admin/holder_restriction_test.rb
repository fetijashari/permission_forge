# frozen_string_literal: true

require 'test_helper'
require_relative '../virtual_field_models'
require_relative '../field_variant_models'
require_relative '../sti_models'
require_relative '../sti_base_models'

module PermissionForge
  module Admin
    # Which locked granting sets keep their holders (EditableLock.restricts_holders?,
    # HolderRestriction): those that leaving can give something, judged on the set.
    class HolderRestrictionTest < ActiveSupport::TestCase
      include VirtualFieldTestSupport

      FULL = { read_access: true, edit_access: true, mask_access: false }.freeze
      READ_ONLY = { read_access: true, edit_access: false, mask_access: false }.freeze
      HIDDEN = { read_access: false, edit_access: false, mask_access: false }.freeze
      EVERY_ACTION = { read_access: true, create_access: true, edit_access: true, delete_access: true }.freeze

      # A locked granting set with one Resource row (every action unless
      # `flags` says otherwise) and its field rows ({name => flags}).
      def locked_set(resource_name, rows = {}, **flags)
        set = create_permission_set(name: PermissionForge::PermissionSet.unique_name(resource_name))
        resource = create_resource(permission_set: set, name: resource_name, **EVERY_ACTION.merge(flags))
        rows.each { |name, row| create_resource_field(resource: resource, name: name.to_s, label: name.to_s, **row) }
        set.update!(is_editable: false)
        PermissionForge::PermissionSet.find(set.id)
      end

      # The statements the block runs (the schema's own and cached ones aside).
      def statements(&)
        count = 0
        counter = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
        count
      end

      # A Muting set with an active Resource on `resource_name` that mutes Read.
      def mute(resource_name, active: true)
        set = create_permission_set(name: PermissionForge::PermissionSet.unique_name("Mute #{resource_name}"), is_muting: true)
        create_resource(permission_set: set, name: resource_name, read_access: true, is_active: active)
      end

      def with_strategy(strategy)
        before = PermissionForge.configuration.unconfigured_field_strategy
        PermissionForge.configuration.unconfigured_field_strategy = strategy
        yield
      ensure
        PermissionForge.configuration.unconfigured_field_strategy = before
      end

      # The answer, and the lock it gives a removal.
      def assert_restricts(expected, set, label)
        assert_equal expected, EditableLock.restricts_holders?(set), label
        lock = EditableLock.widening_lock(PermissionForge::PermissionSet.find(set.id), :revoke)
        expected ? assert_equal(set, lock, label) : assert_nil(lock, label)
      end

      # Read is OR-ed across the sets and the mask AND-ed, so a Hidden or
      # masked row can keep a field closed that the rest would open. A
      # read-only row takes the place of a declared extra field's implicit
      # read and edit (ExtraFieldDefaults); on a column of a model that shares
      # no table with other classes it does not count.
      test 'a field row restricts its holders when it hides or masks the field, or makes a field the model has no column for read-only' do
        {
          'Hidden, on a column' => ['Customer', { email: HIDDEN }, true],
          'masked, in any style' => ['Customer', { email: FULL.merge(mask_access: true, mask_strategy: 'last4') }, true],
          'a full grant, whatever its stored style' => ['Customer', { email: FULL.merge(mask_strategy: 'email') }, false],
          'read-only on a column' => ['Customer', { email: READ_ONLY }, false],
          'read-only on the timestamps the generator writes' => ['Customer', { created_at: READ_ONLY, updated_at: READ_ONLY }, false],
          'read-only on a column whose variant is a column' => ['PfVariantOrder', { owner_id: READ_ONLY }, false],
          'read-only on a column whose variant is a reader, not a declared field' => ['PfVariantOrder', { price_cents: READ_ONLY }, false],
          'read-only on a declared extra field' => ['PfVirtualAccount', { full_address: READ_ONLY }, true],
          'read-only on a column the model also declares as an extra field' => ['PfVirtualProfile', { name: READ_ONLY }, true],
          'read-only on a column the same model does not declare' => ['PfVirtualProfile', { email: READ_ONLY }, false],
          'read-only on a column whose variant is a declared extra field' => ['PfVariantOrder', { region_id: READ_ONLY }, true],
          'read-only on a name the model has no column for' => ['Customer', { no_such_field: READ_ONLY }, true],
          'read-only on a Resource whose name is no model' => ['PfNoSuchModel', { email: READ_ONLY }, true]
        }.each do |label, (resource_name, rows, restricts)|
          assert_restricts restricts, locked_set(resource_name, rows), label
        end
        with_extra_fields(PfVariantOrder, -> { raise ArgumentError, 'extra fields are broken' }) do
          assert_restricts true, locked_set('PfVariantOrder', { owner_id: READ_ONLY }), 'a model whose extra fields cannot be read'
        end
      end

      # ResourceChain reads a subclass's flags from its nearest entry, and
      # reads the subclass only when every entry along its chain grants read.
      test 'a Resource row on a single-table subclass restricts its holders when it grants less than every action' do
        {
          'a subclass, Read only' => ['PfStiBugTicket', { create_access: false, edit_access: false, delete_access: false }, true],
          'a subclass, Create only' => ['PfStiBugTicket', { read_access: false, edit_access: false, delete_access: false }, true],
          'a grandchild without Delete' => ['PfStiUrgentBugTicket', { delete_access: false }, true],
          'a subclass that grants every action' => ['PfStiBugTicket', {}, false],
          'a subclass with a table of its own' => ['PfStiArchivedTicket', { edit_access: false, delete_access: false }, false],
          'a plain model, Read only' => ['Customer', { create_access: false, edit_access: false, delete_access: false }, false],
          'a name that is no model, without Edit' => ['PfNoSuchModel', { edit_access: false }, true],
          'a name that is no model, every action' => ['PfNoSuchModel', {}, false]
        }.each do |label, (resource_name, flags, restricts)|
          assert_restricts restricts, locked_set(resource_name, **flags), label
        end
      end

      # The classes of a single table read through one chain: a class is
      # read only when every entry along it grants Read, a declared extra
      # field is editable only when every entry grants Edit, and a field is
      # editable only when every entry that configures it grants edit. So on
      # such a class a Resource without Read or Edit, or with a read-only row
      # on any column (Rails' timestamps included), narrows what another
      # set's entry on another class of the table gives. Create and Delete
      # of the root are read for the root alone.
      test 'a Resource on a class that shares its table restricts its holders without Read or Edit or with a read-only row on a column' do
        no_read = { read_access: false, create_access: false, edit_access: false, delete_access: false }
        read_only = { create_access: false, edit_access: false, delete_access: false }
        {
          'a base without Read' => ['PfStiTicket', {}, no_read, true],
          'a base, Create only' => ['PfStiTicket', {}, { read_access: false, edit_access: false, delete_access: false }, true],
          'a base, Read only' => ['PfStiTicket', {}, read_only, true],
          'a base, Read and Edit only' => ['PfStiTicket', {}, { create_access: false, delete_access: false }, false],
          'a base without Delete' => ['PfStiTicket', {}, { delete_access: false }, false],
          'a base, read-only on a column' => ['PfStiTicket', { title: READ_ONLY }, {}, true],
          'a subclass with every action, read-only on a column' => ['PfStiBugTicket', { title: READ_ONLY }, {}, true],
          'a base, read-only on its timestamps' => ['PfStiFolder', { created_at: READ_ONLY, updated_at: READ_ONLY }, {}, true],
          'a base, a full grant on a column' => ['PfStiFolder', { title: FULL }, {}, false],
          'a base with no subclass defined, read-only on a column' => ['PfStiFolder', { title: READ_ONLY }, {}, true],
          'a base with no subclass defined, without Read' => ['PfStiFolder', {}, no_read, true],
          'a subclass with a table of its own, read-only on a column' => ['PfStiArchivedTicket', { title: READ_ONLY }, {}, false],
          'a plain model without Read' => ['Customer', {}, no_read, false],
          'a plain model, Read only' => ['Customer', {}, read_only, false],
          'a plain model, read-only on a column' => ['Customer', { name: READ_ONLY }, {}, false],
          'a plain model, read-only on its timestamps' => ['Customer', { created_at: READ_ONLY, updated_at: READ_ONLY }, {}, false]
        }.each do |label, (resource_name, rows, flags, restricts)|
          assert_restricts restricts, locked_set(resource_name, rows, **flags), label
        end
      end

      # Judged from the model: its chain, or its own table's inheritance
      # column, whether or not a subclass is loaded. Resource.grant_full_access!
      # writes Rails' timestamps read-only, so its set on such a class keeps
      # its holders, and its set on a plain model does not.
      test 'a class whose table has its inheritance column counts with no subclass loaded, a set grant_full_access! makes for it included' do
        assert_empty PfStiFolder.descendants
        assert_restricts true, locked_set('PfStiFolder', { title: READ_ONLY }), 'a read-only column row'
        { 'PfStiFolder' => true, 'Customer' => false, 'PfStiArchivedTicket' => false }.each do |model, restricts|
          generated = create_permission_set(name: PermissionForge::PermissionSet.unique_name("#{model} admin"))
          PermissionForge::Resource.grant_full_access!(permission_set: generated, resource_name: model)
          generated.update!(is_editable: false)
          assert_restricts restricts, PermissionForge::PermissionSet.find(generated.id), "grant_full_access! #{model}"
        end
      end

      # A Muting Permission Set subtracts only from an entry the person has,
      # and one that names a subclass reaches that subclass alone: beside it,
      # a row on the subclass that grants every action is what the mute acts
      # on (without it the subclass is its base, unmuted). A mute of the base
      # reaches every class of the table, whichever set gave the entry.
      test 'a Resource on a single-table subclass that grants every action restricts its holders while a Muting set names the subclass' do
        with_strategy(:block) do
          {
            'no Muting set' => ['PfStiBugTicket', nil, true, false],
            'a mute of the subclass' => ['PfStiBugTicket', 'PfStiBugTicket', true, true],
            'an inactive mute of the subclass' => ['PfStiBugTicket', 'PfStiBugTicket', false, false],
            'a mute of the base' => ['PfStiBugTicket', 'PfStiTicket', true, false],
            'a mute of a class between the subclass and the base' => ['PfStiUrgentBugTicket', 'PfStiBugTicket', true, true],
            'a mute of a subclass of the subclass' => ['PfStiBugTicket', 'PfStiUrgentBugTicket', true, false],
            'a base beside a mute of its subclass' => ['PfStiTicket', 'PfStiBugTicket', true, false],
            'a plain model beside a mute of it' => ['Customer', 'Customer', true, false]
          }.each do |label, (resource_name, muted, active, restricts)|
            mute(muted, active: active) if muted
            assert_restricts restricts, locked_set(resource_name), label
            PermissionForge::Resource.where(permission_set_id: PermissionForge::PermissionSet.muting.select(:id)).delete_all
          end
        end
      end

      # Under a strategy that reads a field with no row (anything but
      # :block), a mute of a field needs the person's entry of it: beside a
      # Muting set that names a class of the set's Resources, the set's rows
      # can be what the mute acts on.
      test 'under a strategy that reads a field with no row, a Resource restricts its holders while a Muting set names its class' do
        %i[block warn pass_through mask_all].each do |strategy|
          with_strategy(strategy) do
            open = strategy != :block
            %w[Customer PfStiTicket].each { |name| mute(name) }
            assert_restricts open, locked_set('Customer', { email: FULL }), "#{strategy}: a mute of the model"
            assert_restricts open, locked_set('PfStiBugTicket'), "#{strategy}: a subclass, a mute of its base"
            assert_restricts false, locked_set('Supplier', { email: FULL }), "#{strategy}: a mute of another model"
            mute('PfNoSuchModel')
            assert_restricts open, locked_set('PfNoSuchModel'), "#{strategy}: a name that is no model, every action"
            PermissionForge::Resource.where(permission_set_id: PermissionForge::PermissionSet.muting.select(:id)).delete_all
          end
        end
      end

      # The first statement also asks, under a strategy other than :block,
      # for a Muting set that names one of the set's Resources; the third
      # asks for a mute below the base of a single-table family, only for a
      # set with an every-action row on a subclass that nothing else restricts.
      test 'three statements at most: the models are asked only when the first finds nothing, a mute below a base only for a subclass' do
        rule_set = locked_set('Customer')
        create_permission_set_rule(permission_set: rule_set, resource: rule_set.resources.first)
        {
          'an active rule' => [PermissionForge::PermissionSet.find(rule_set.id), 1],
          'a Hidden row' => [locked_set('Customer', { email: HIDDEN }), 1],
          'a read-only row on a column' => [locked_set('Customer', { email: READ_ONLY }), 2],
          'a read-only declared extra field' => [locked_set('PfVirtualAccount', { full_address: READ_ONLY }), 2],
          'a subclass, without Edit' => [locked_set('PfStiBugTicket', edit_access: false), 2],
          'full grants only' => [locked_set('Customer', { email: FULL }), 2],
          'a subclass that grants every action' => [locked_set('PfStiBugTicket'), 3]
        }.each do |label, (set, expected)|
          assert_equal expected, statements { EditableLock.restricts_holders?(set) }, label
          assert_equal 0, statements { EditableLock.restricts_holders?(set) }, "#{label}: kept for the instance"
        end
      end

      # Each subselect is tied to the Resource it asks about, so the question
      # reads the set's own rows, not every rule and field row there is.
      test 'the rules and field rows are read for the set\'s own Resources only' do
        other = locked_set('Customer', { email: HIDDEN })
        create_permission_set_rule(permission_set: other, resource: other.resources.first)
        set = locked_set('Customer', { email: FULL })
        sql = []
        recorder = ->(*, payload) { sql << payload[:sql] unless payload[:name] == 'SCHEMA' }
        ActiveSupport::Notifications.subscribed(recorder, 'sql.active_record') { assert_not EditableLock.restricts_holders?(set) }

        statement = sql.find { |text| text.include?(PermissionForge::PermissionSetRule.table_name) }
        assert statement, sql.inspect
        resources = Regexp.escape(PermissionForge::Resource.table_name)
        [PermissionForge::PermissionSetRule, PermissionForge::ResourceField].each do |model|
          tied = /#{Regexp.escape(model.table_name)}\W+resource_id\W+=\W+#{resources}\W+id\b/i
          assert_match tied, statement, "#{model.table_name} is tied to the Resource"
        end
      end
    end
  end
end
