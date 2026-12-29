# frozen_string_literal: true

module PermissionForge
  module Services
    class RuleMatchCount
      # What the viewer of a count reads, and reads whole: a model (Read
      # along its Resource chain, without rules of their own), a column
      # (the attribute guard's own decision: handed over as stored), and
      # every link of a join rule's path, as ActiveRecord joins it.
      #
      # @api private
      class ViewerAccess
        # Relation clauses only some Rails versions have, each choosing other
        # rows than the conditions do (`with`, `distinct_on`).
        VERSIONED_CLAUSES = %i[with_values distinct_on_values].freeze

        # Whether the relation selects only columns of the model, by name
        # (`select(:id, :status)`), or nothing of its own. A select written
        # in SQL (`DISTINCT ON (...)`, `DISTINCT ...`, an aggregate) can fold
        # rows the conditions let through, and cannot be judged.
        #
        # @param klass [Class]
        # @param relation [ActiveRecord::Relation]
        # @return [Boolean]
        def self.plain_select?(klass, relation)
          relation.select_values.all? do |value|
            (value.is_a?(Symbol) || value.is_a?(String)) && PermissionForge::SchemaRead.column?(klass, value, ignored: false)
          end
        end

        # @param viewer [#permissions_hash]
        def initialize(viewer)
          @viewer = viewer
        end

        # @param klass [Class]
        # @return [Boolean] whether the viewer's entries along the chain grant
        #   Read, on the class and every loaded single-table subclass of it
        def readable?(klass)
          family(klass).all? { |member| member_readable?(member) }
        end

        # Every column read as stored, on the class and every loaded
        # single-table subclass of it.
        #
        # @param klass [Class]
        # @param columns [Array<String>]
        # @return [Boolean]
        def columns_clear?(klass, columns)
          family(klass).all? { |member| columns.all? { |column| clear?(member, column) } }
        end

        # Every link of a join rule's path, as ActiveRecord joins it (the
        # reflection chain: a :through and its source both), is one the
        # viewer reads whole. A path that cannot be followed is left to the
        # field check: it has no column to compare.
        #
        # @param model [Class] the rule's model
        # @param rule [PermissionSetRule]
        # @return [Boolean]
        def path_open?(model, rule)
          return true unless rule.join_rule?

          segments = PermissionForge::Operators::RuleColumn.path_segments(rule.field_accessor_path)
          return true if PermissionForge::Operators::RulePath.follow(model, segments).broken?

          owner = model
          segments.all? do |name|
            reflection = owner._reflect_on_association(name.to_s)
            open = reflection_open?(reflection, owner)
            owner = reflection.klass
            open
          end
        end

        private

        # The class and its loaded single-table subclasses: a row of the
        # class's table may be read as any of them, with its own entries.
        def family(klass)
          [klass, *klass.descendants.select { |descendant| descendant.table_name == klass.table_name }]
        end

        def member_readable?(klass)
          PermissionForge::ResourceChain.readable?(@viewer, PermissionForge::ResourceChain.names(klass))
        end

        # Readable, and read without rules of the viewer's own: a join
        # compares rows of every model on the path, which the viewer then
        # reads whole.
        def unrestricted?(klass)
          member_readable?(klass) && PermissionForge::ResourceChain.rules(@viewer, PermissionForge::ResourceChain.names(klass)).first.empty?
        end

        # Each link of the chain joins its model to the next one's, and the
        # last to the model the segment is followed from, as ActiveRecord
        # builds the join (never the class that declared the association, an
        # abstract parent or a parent with a table of its own, whose entries
        # are not that model's). A chain that cannot be
        # walked (a through or source that cannot be found, a default scope
        # that raises when it is built) is refused.
        def reflection_open?(reflection, owner)
          chain = reflection.chain
          chain.each_with_index.all? do |link, index|
            link_open?(link, chain[index + 1]&.klass || owner)
          end
        rescue StandardError
          false
        end

        # The joined model is read whole, the columns the join compares on
        # both sides are read as stored, and nothing else is compared. A key
        # or type name that is an attribute alias is refused: the join
        # compares the column it resolves to, not the name the guard is
        # asked about.
        def link_open?(link, foreign)
          keys = link_keys(link, foreign)
          return false unless keys

          klass = link.klass
          family(klass).all? { |member| unrestricted?(member) } &&
            named_clear?(klass, [keys.first, link.type, *fixed_columns(link, foreign)].compact.uniq) &&
            named_clear?(foreign, [keys.last]) && default_scope_clear?(klass)
        end

        # The single column on each side a link joins on ([its model's, the
        # other side's]), or nil for a link that cannot be judged. A
        # polymorphic link has no one model on its other side (RulePath
        # already refuses a polymorphic belongs_to, and has_scope? a
        # source_type; this is the backstop). A composite key is a list of
        # columns, not one the guard can be asked about. A link that limits
        # per record joins the one row the joined model's default scope
        # orders first, so it compares that order's columns too.
        def link_keys(link, foreign)
          return if link.polymorphic? || own_scope?(link) || per_record?(link)

          keys = join_columns(link, foreign)
          keys if keys&.length == 2 && keys.all?(String)
        end

        # The columns the join compares, [its model's, the other side's].
        # Rails 8.1 and earlier name them join_primary_key and
        # join_foreign_key. Later versions resolve the join from the class it
        # starts at, as pairs of columns (a key of several columns, or a
        # query constraint, adds a pair): only a single pair is judged.
        def join_columns(link, foreign)
          return [link.join_primary_key, link.join_foreign_key] if link.respond_to?(:join_primary_key)
          return unless link.respond_to?(:association_route_for_join)

          pairs = link.association_route_for_join(foreign).each_match.to_a
          pairs.first.reverse if pairs.one?
        end

        # The columns the join matches to fixed values on the joined model
        # (a polymorphic type), where the join is resolved as a route.
        def fixed_columns(link, foreign)
          return [] unless !link.respond_to?(:join_primary_key) && link.respond_to?(:association_route_for_join)

          link.association_route_for_join(foreign).destination_fixed_values.keys.map(&:to_s)
        end

        # Where associations can limit per record: the link does, or, for a
        # :through, its source (followed through nested ones) does; its
        # through link is a link of the chain of its own.
        def per_record?(link)
          links = [link]
          links << links.last.source_reflection while links.last.through_reflection?
          links.any? { |each| each.respond_to?(:limits_per_record?) && each.limits_per_record? }
        end

        # The columns are named as they are stored (none is an attribute
        # alias) and each is read as stored.
        def named_clear?(klass, columns)
          columns.none? { |column| klass.attribute_aliases.key?(column.to_s) } && columns_clear?(klass, columns)
        end

        # A scope on the association, or, for a :through, on its source or
        # through association, or a source_type (has_scope?).
        def own_scope?(link)
          !link.scope.nil? || (link.through_reflection? && link.has_scope?)
        end

        # A joined model's default scope is part of the join: it may only
        # match its own columns to values (`where(column: value)`, or a
        # list), each column read as stored, and join nothing (an
        # association join drops a default scope's join unless the scope
        # also has a condition on the joined table: the rows joined would
        # not be those the model reads). Anything else (a condition in SQL,
        # `or`, `not`, a condition on another table) cannot be judged, nor a
        # limit, an offset, a group, a having, a FROM, a WITH or a DISTINCT ON
        # of its own (a join refuses DISTINCT ON), or
        # a select written in SQL: an association join leaves those out, so
        # it would compare rows the model does not read. A single-table subclass's type condition
        # (unscoped has it) is compared with the type column, which is read
        # as stored too.
        def default_scope_clear?(klass)
          scoped = klass.default_scoped
          return false unless scoped.joins_values.empty? && scoped.left_outer_joins_values.empty?
          return false if reshaped?(scoped) || !self.class.plain_select?(klass, scoped)

          equalities = default_equalities(klass, scoped)
          !equalities.nil? && columns_clear?(klass, compared_columns(klass, equalities))
        end

        # A limit, an offset, a group, a having, a FROM, a WITH or a DISTINCT
        # ON: clauses that choose other rows than the conditions do.
        def reshaped?(scoped)
          scoped.limit_value || scoped.offset_value || scoped.group_values.any? || !scoped.having_clause.empty? ||
            !scoped.from_clause.empty? || VERSIONED_CLAUSES.any? { |name| scoped.try(name).present? }
        end

        # The conditions the default scope adds, as column => value, or nil
        # when they are anything else (they would not build again from it).
        def default_equalities(klass, scoped)
          own = klass.unscoped.where_clause
          added = scoped.where_clause - own
          equalities = added.to_h(klass.table_name)
          equalities if (klass.unscoped.where(equalities).where_clause - own) == added
        end

        # The columns the equalities compare, and the type column of a
        # single-table subclass.
        def compared_columns(klass, equalities)
          columns = equalities.keys.map(&:to_s)
          columns << klass.inheritance_column if klass.finder_needs_type_condition?
          columns
        end

        # Whether the gem's own read hands the viewer the stored value, by
        # the attribute guard's own decision: :passed is; an unconfigured
        # field is when the unconfigured strategy gives back the very object
        # it was handed; :masked, :hidden and :bypassed never are, whatever
        # value a mask strategy gives back. A column the model does not read
        # (ignored_columns, or one left out of only_columns on Rails 8.1) is
        # not among its column names and is no attribute: no read hands it
        # over. The guard is asked quietly: a probe is no read, so :warn
        # logs nothing.
        def clear?(klass, attribute)
          return false unless PermissionForge::SchemaRead.column?(klass, attribute, ignored: false)

          probe = +'probe'
          decision = Decision.new
          included, value = PermissionForge::Services::AttributeAccessGuard.call(
            resource_name: PermissionForge::ResourceChain.names(klass), attribute: attribute, raw_value: probe,
            user: @viewer, observer: decision, model: klass, quiet: true
          )
          decision.clear?(included, value, probe)
        end
      end

      # Takes the attribute guard's decision for one read (its observer:
      # AttributeAccessGuard#notify calls add), for ViewerAccess#clear?.
      #
      # @api private
      class Decision
        # @return [Symbol, nil] one of AttributeAccessGuard::ACTIONS
        attr_reader :action

        # @return [void]
        def add(_resource_name, _attribute, action, _user)
          @action = action
        end

        # @param included [Boolean] the guard's include?
        # @param value [Object] the value the guard gave back
        # @param probe [Object] the value it was handed
        # @return [Boolean] whether the read hands over the stored value
        def clear?(included, value, probe)
          case @action
          when :passed then true
          when :unconfigured then included && value.equal?(probe)
          else false
          end
        end
      end
    end
  end
end
