# frozen_string_literal: true

module PermissionForge
  module Admin
    # Whether a granting Permission Set keeps something from the people who
    # hold it: something they would get once they leave it, from another
    # set of theirs, a declared extra field's implicit grant (ExtraFieldDefaults)
    # or unconfigured_field_strategy. Admin::EditableLock.restricts_holders?
    # asks it: a locked set that restricts its holders keeps them both ways.
    #
    # Judged on the set, not on any one holder (what leaving gives depends
    # on the holder's other sets). A set restricts its holders when one of
    # its active Resources
    #
    # - has an active record rule: the rules of every granting set a person
    #   holds apply together. The row's View All / Modify All are not read:
    #   whether a rule is skipped is read from the person's merged entry,
    #   and a Muting Permission Set can take View All away;
    # - has an active field row that hides its field (read off) or masks it
    #   (any style): read is OR-ed across the sets, and the mask is AND-ed
    #   over the rows that grant read, in the first masking row's style
    #   (FieldPermissionMerger.merge_row), so such a row can keep the field
    #   hidden, or masked or in a stricter style, where the rest would not;
    # - has an active read-only row (read on, edit off, unmasked) on a name
    #   that is no column of its model (a declared extra field), on a column
    #   the model also declares as an extra field, or on a column whose
    #   variant (FieldVariants) is a declared extra field: a row takes the
    #   place of that field's implicit read and edit;
    # - names a class that shares its table with other classes (a
    #   single-table-inheritance subclass, or a class whose own table has its
    #   inheritance column, read from the model, never from the subclasses
    #   loaded so far) and grants no Read or no Edit, or has an active
    #   read-only row on any column, Rails' timestamps included:
    #   ResourceChain reads a class of such a table only when every entry
    #   along its chain grants Read, a declared extra field there is
    #   editable only when every entry grants Edit, and any other field
    #   only when every entry that configures it grants edit;
    # - grants less than every action (read, create, edit and delete) and
    #   names a single-table-inheritance subclass: ResourceChain reads a
    #   subclass's flags from its nearest entry, so the row narrows what an
    #   entry of its base in another set gives;
    # - names a single-table-inheritance subclass while an active Resource
    #   of a Muting Permission Set names that class or a class between it
    #   and its base: a mute subtracts only from an entry the person has,
    #   so the set's row can be the one the mute acts on;
    # - under an unconfigured_field_strategy other than :block (a field no
    #   row configures is read), shares its name, or for a subclass the name
    #   of any class along its chain, with an active Resource of a Muting
    #   Permission Set: a mute of a field acts only on an entry a row gave.
    #
    # Any other read-only row on a column does not count. So a locked set
    # that Resource.grant_full_access! makes for a plain model lets its
    # holders go, and one made for a class that shares its table and has
    # Rails' timestamps keeps them (it writes the timestamps read-only).
    #
    # A Resource whose name is no model (ModelLookup) counts when it grants
    # less than every action or has a read-only row: what its name stands
    # for cannot be read. Inactive Resources and rows count for nothing (the
    # engine skips them), and so do the set's own active flag and activation
    # conditions, and the Muting sets' flags, rows, conditions and holders.
    #
    # .restricting_rules names the record rules of the first case: the ones
    # leaving the set lifts (Admin::LiftedRules lists them on the Remove and
    # bulk revoke confirmations), read with the same scopes as the lock.
    #
    # Three statements at most, all tied to the set's Resources: an EXISTS
    # for the rules, the hiding or masking rows and (strategy not :block)
    # the Muting sets' names; then, only when it finds none, the set's
    # active Resources with their read-only rows, which the models decide;
    # then, only for a set with a Resource on a single-table subclass that
    # nothing else restricts, an EXISTS for a Muting set naming its chain.
    #
    # @api private
    module HolderRestriction
      # The flags of a Resource row that grants every action.
      ACTIONS = %i[read_access create_access edit_access delete_access].freeze
      BOOLEAN = ActiveModel::Type::Boolean.new
      private_constant :BOOLEAN

      module_function

      # @param permission_set [PermissionForge::PermissionSet] a granting set
      # @return [Boolean]
      def restricts?(permission_set)
        return true if restricting_resources(permission_set).exists?

        resources = resources_with_read_only_rows(permission_set)
        resources.any? { |name, (flags, read_only)| restricted_by_model?(name, flags, read_only) } || muted_through?(resources.keys)
      end

      # The active Resources of the set with an active rule, or an active
      # field row in .restricting_fields, or, under a strategy that reads a
      # field with no row, a name an active Resource of a Muting set has:
      # one relation, each subselect tied to its Resource.
      #
      # @param permission_set [PermissionForge::PermissionSet]
      # @return [ActiveRecord::Relation<PermissionForge::Resource>]
      def restricting_resources(permission_set)
        resources = active_resources(permission_set)
        restricting = resources.where(rules_exist).or(resources.where(of_the_resource(restricting_fields).arel.exists))
        reads_unconfigured_fields? ? restricting.or(resources.where(name: muting_resources.select(:name))) : restricting
      end

      # The record rules the set applies to its holders: the active rules of
      # its active Resources, whatever a Resource's View All (the rule case
      # of .restricts?; the lock asks whether one exists through .rules_exist,
      # over the same two scopes). Leaving the set lifts them.
      #
      # @param permission_set [PermissionForge::PermissionSet] a granting set
      # @return [ActiveRecord::Relation<PermissionForge::PermissionSetRule>]
      def restricting_rules(permission_set)
        active_rules.where(resource_id: active_resources(permission_set).select(:id))
      end

      # The set's Resources the engine reads: the active ones.
      def active_resources(permission_set)
        permission_set.resources.active
      end

      # The rules the engine applies: the active ones.
      def active_rules
        PermissionForge::PermissionSetRule.active
      end

      # An active rule of the Resource of the query it is a subselect of.
      def rules_exist
        of_the_resource(active_rules).arel.exists
      end

      # The active Resources of the Muting Permission Sets (their flags,
      # rows, conditions and holders are not read).
      #
      # @return [ActiveRecord::Relation<PermissionForge::Resource>]
      def muting_resources
        PermissionForge::Resource.active.where(permission_set_id: PermissionForge::PermissionSet.muting.select(:id))
      end

      # Whether unconfigured_field_strategy reads a field no row configures
      # (anything but :block): a mute of such a field acts only on an entry
      # a row gave.
      def reads_unconfigured_fields?
        PermissionForge.configuration.unconfigured_field_strategy.to_s != 'block'
      end

      # Whether a Muting set names a class a mute acts on through the set's
      # rows alone: a mute subtracts only from an entry the person has, and
      # one that names a single-table subclass reaches that subclass alone,
      # so for a person whose only entry of the subclass is this set's the
      # set is what the mute acts on. The third statement, asked only for a
      # set with a Resource on a subclass.
      #
      # @param names [Array<String>] the names of the set's active Resources
      # @return [Boolean]
      def muted_through?(names)
        reached = names.flat_map { |name| names_a_mute_acts_through(name) }.uniq
        reached.any? && muting_resources.exists?(name: reached)
      end

      # The names whose mute acts through a row of `name` alone: for a
      # single-table subclass, the classes of its chain below the base (a
      # mute of the base reaches every class of the table whichever set gave
      # the entry), the base too when a field with no row is read. None for
      # a plain model, a base or a name that is no model (the first
      # statement asks for their own names); the name itself when its
      # chain cannot be read.
      def names_a_mute_acts_through(name)
        model = PermissionForge::ModelLookup.model_for(name)
        chain = model ? PermissionForge::ResourceChain.names(model).map(&:to_s) : []
        return [] if chain.size < 2

        reads_unconfigured_fields? ? chain : chain[0...-1]
      rescue StandardError
        [name]
      end

      # The active field rows that restrict whatever the model: Hidden (read
      # off) and masked, in any style. The flags are NOT NULL columns (the
      # install migration), so every other active row is read-only or a full
      # grant.
      #
      # @return [ActiveRecord::Relation<PermissionForge::ResourceField>]
      def restricting_fields
        rows = PermissionForge::ResourceField.active
        rows.where(read_access: false).or(rows.where(mask_access: true))
      end

      # The rows of `relation` (a table with a resource_id) that belong to
      # the Resource of the query it is a subselect of.
      def of_the_resource(relation)
        relation.where(relation.klass.arel_table[:resource_id].eq(PermissionForge::Resource.arel_table[:id]))
      end

      # The set's active Resources, each with its ACTIONS flags and the names
      # of its active read-only rows: one statement.
      #
      # @return [Hash{String => Array(Hash{Symbol => Boolean}, Array<String>)}]
      def resources_with_read_only_rows(permission_set)
        rows = active_resources(permission_set).joins(read_only_join).pluck(*plucked_columns)
        rows.group_by(&:first).transform_values { |of_resource| [flags_of(of_resource.first), of_resource.filter_map(&:last)] }
      end

      # A Resource's name and ACTIONS flags, then the name of one of its
      # read-only rows (nil when it has none).
      def plucked_columns
        resources = PermissionForge::Resource.arel_table
        [resources[:name], *ACTIONS.map { |flag| resources[flag] }, PermissionForge::ResourceField.arel_table[:name]]
      end

      # The active read-only rows (read on, edit off, unmasked) of each Resource, if any.
      def read_only_join
        resources = PermissionForge::Resource.arel_table
        fields = PermissionForge::ResourceField.arel_table
        read_only = { is_active: true, read_access: true, edit_access: false, mask_access: false }
                    .reduce(fields[:resource_id].eq(resources[:id])) { |on, (column, value)| on.and(fields[column].eq(value)) }
        resources.join(fields, Arel::Nodes::OuterJoin).on(read_only).join_sources
      end

      # @param row [Array] a plucked row: the name, then the ACTIONS flags
      # @return [Hash{Symbol => Boolean}]
      def flags_of(row)
        ACTIONS.zip(row[1, ACTIONS.size]).to_h { |flag, value| [flag, BOOLEAN.cast(value) == true] }
      end

      # A model the answer cannot be read from (no model, a schema that
      # cannot be read, an extra_fields_method that raises) restricts.
      def restricted_by_model?(name, flags, read_only)
        return false if flags.values.all? && read_only.empty?

        model = PermissionForge::ModelLookup.model_for(name)
        model.nil? || narrows_through_table?(model, flags, read_only) || read_only_opens?(model, name, read_only)
      rescue StandardError
        true
      end

      # What the Resource's flags and read-only rows narrow along the classes
      # of a shared table: a subclass that grants less than every action
      # (it answers with its own entry's flags), and on any class of such a
      # table no Read or a read-only row (.narrows_chain?).
      def narrows_through_table?(model, flags, read_only)
        (!flags.values.all? && subclass?(model)) || (shares_table?(model) && narrows_chain?(flags, read_only))
      end

      # A single-table-inheritance subclass: its chain names a base too (ResourceChain).
      def subclass?(model)
        PermissionForge::ResourceChain.names(model).size > 1
      end

      # A class that shares its table with other classes: a subclass, or a
      # class whose own table has its inheritance column. Read from the model
      # alone, never from the subclasses loaded so far.
      def shares_table?(model)
        return true if subclass?(model)

        column = model.inheritance_column
        !model.abstract_class? && column.present? && PermissionForge::SchemaRead.column?(model, column, ignored: false)
      end

      # On a class that shares its table: no Read (every entry along a chain
      # must grant it), no Edit (a declared extra field is editable only when
      # every entry grants Edit), or a read-only row on any field, Rails'
      # timestamps included (the strictest row that configures a field wins
      # along the chain), narrows what an entry on another class of the table
      # gives. Create and Delete of a base are read for the base alone.
      def narrows_chain?(flags, read_only)
        !flags[:read_access] || !flags[:edit_access] || read_only.any?
      end

      # Whether one of the read-only rows leaves its field open once it is gone.
      def read_only_opens?(model, resource_name, read_only)
        read_only.any? { |field| open_without_row?(model, resource_name, field) }
      end

      # Whether the field could be readable or editable without the row: a
      # name that is no column of the model, a column the model also declares
      # as an extra field (ExtraFieldDefaults gives every declared name its
      # implicit entry), or a column with a variant the model declares as an
      # extra field (the row writes the variant too).
      def open_without_row?(model, resource_name, field)
        return true unless PermissionForge::SchemaRead.column?(model, field, ignored: false)
        return true if PermissionForge::VirtualFields.extra_names(model).include?(field)

        variants = PermissionForge::FieldVariants.new(resource_name).call(field)
        variants.any? && variants.intersect?(PermissionForge::VirtualFields.extra_names(model))
      end
      private_class_method :active_resources, :active_rules, :rules_exist, :muting_resources, :reads_unconfigured_fields?, :muted_through?,
                           :names_a_mute_acts_through,
                           :of_the_resource, :resources_with_read_only_rows, :plucked_columns, :read_only_join, :flags_of,
                           :restricted_by_model?, :narrows_through_table?, :subclass?, :shares_table?, :narrows_chain?,
                           :read_only_opens?, :open_without_row?
    end
  end
end
