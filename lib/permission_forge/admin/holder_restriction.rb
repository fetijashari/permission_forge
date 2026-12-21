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
    #   loaded so far) and grants no Read, or has an active read-only row on
    #   a column other than Rails' timestamps: ResourceChain reads a class of
    #   such a table only when every entry along its chain grants read, and
    #   a field there is editable only when every entry that configures it
    #   grants edit;
    # - grants less than every action (read, create, edit and delete) and
    #   names a single-table-inheritance subclass: ResourceChain reads a
    #   subclass's flags from its nearest entry, so the row narrows what an
    #   entry of its base in another set gives.
    #
    # Any other read-only row on a column does not count, nor does a
    # read-only row on a Rails timestamp, so a locked set that
    # Resource.grant_full_access! makes lets its holders go.
    #
    # A Resource whose name is no model (ModelLookup) counts when it grants
    # less than every action or has a read-only row: what its name stands
    # for cannot be read. Inactive Resources and rows count for nothing (the
    # engine skips them), and so do the set's own active flag and activation
    # conditions.
    #
    # Two statements at most, both tied to the set's Resources: an EXISTS for
    # the rules and the hiding or masking rows, then, only when it finds
    # none, the set's active Resources with their read-only rows, which the
    # models decide.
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
        restricting_resources(permission_set).exists? || restricted_by_models?(permission_set)
      end

      # The active Resources of the set with an active rule, or an active
      # field row in .restricting_fields: one relation, each subselect tied
      # to its Resource.
      #
      # @param permission_set [PermissionForge::PermissionSet]
      # @return [ActiveRecord::Relation<PermissionForge::Resource>]
      def restricting_resources(permission_set)
        resources = permission_set.resources.active
        rules = of_the_resource(PermissionForge::PermissionSetRule.active)
        resources.where(rules.arel.exists).or(resources.where(of_the_resource(restricting_fields).arel.exists))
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

      # Whether a Resource of the set restricts its holders through what its
      # model is (the last two cases of the module comment).
      #
      # @param permission_set [PermissionForge::PermissionSet]
      # @return [Boolean]
      def restricted_by_models?(permission_set)
        resources_with_read_only_rows(permission_set).any? do |name, (flags, read_only)|
          restricted_by_model?(name, flags, read_only)
        end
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
        rows = permission_set.resources.active.joins(read_only_join).pluck(*plucked_columns)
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
        (!flags.values.all? && subclass?(model)) || (shares_table?(model) && narrows_chain?(model, flags, read_only))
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

      # On a class that shares its table: no Read, or a read-only row on a
      # field other than Rails' timestamps (a generated set writes those
      # read-only), narrows what an entry on another class of the table gives.
      def narrows_chain?(model, flags, read_only)
        !flags[:read_access] || (read_only - PermissionForge::TimestampFields.names(model)).any?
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
      private_class_method :of_the_resource, :resources_with_read_only_rows, :plucked_columns, :read_only_join, :flags_of,
                           :restricted_by_model?, :narrows_through_table?, :subclass?, :shares_table?, :narrows_chain?,
                           :read_only_opens?, :open_without_row?
    end
  end
end
