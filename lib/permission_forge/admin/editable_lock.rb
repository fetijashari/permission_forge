# frozen_string_literal: true

module PermissionForge
  module Admin
    # The is_editable lock, walked up what a record belongs to: a record is
    # locked when it, its Resource, its Permission Set, or (for a membership)
    # its Permission Set Group has is_editable: false. The admin screens and
    # the JSON API ask this one walk before every change, so a locked
    # Permission Set gains and loses no resources, fields, rules, actions or
    # holders through either surface, and a locked Resource keeps its fields,
    # rules and actions.
    #
    # A set's group is not part of its chain: a locked group freezes its own
    # name, its members and its list of sets (see .locked_group_for_move),
    # not the content of the sets in it — as on the group page.
    #
    # The lock never blocks narrowing access, and always blocks widening it
    # (.widening_lock). Which way a change to the holders goes depends on
    # the set: a granting set gives its holders access, so adding a holder,
    # restoring a removal, clearing or extending an end date widens. A
    # Muting Permission Set takes access away from its holders, so each of
    # those changes goes the other way: adding a holder or keeping them
    # longer narrows, removing one or ending their assignment sooner widens.
    #
    # Removing a holder of a granting set, or ending their assignment
    # sooner, narrows only when the set restricts nothing. The record rules
    # of every granting set a person holds apply together, and a field row
    # in any of them can leave the field hidden, read-only or masked, so a
    # set that restricts its holders (.restricts_holders?: on an active
    # Resource of the set, an active rule, whatever that row's View All,
    # which a Muting Permission Set can take away, or an active field row
    # less than a plain full grant) keeps from them what another set would
    # give once they leave it.
    # Holding such a set less widens access: a locked one keeps its holders
    # both ways. The set's own active flag and activation conditions are not
    # read (adding a holder is judged without them too). Not gated, as
    # before: an end date that passes, consent withdrawal, erasure, and
    # "Remove all access" (.kept_by_revoke_all?), which removes every
    # granting assignment together, so no rule is lifted while a grant stays.
    #
    # "Locked" has one definition, here, for the controllers, the API, the
    # read models and the views alike: .locked?(record) walks the chain, and
    # .permits?(record, action) says whether the admin may offer an action
    # on a record — the one table the controllers' refusals and the views'
    # "show, disable or leave out" both read (html/locked_pages_test.rb
    # checks every control of every page rendered for a locked record
    # against it).
    #
    # @example
    #   EditableLock.locked_record(field)          # => the locked Resource or Permission Set, or nil
    #   EditableLock.locked?(field)                # => true when the field, its Resource or its set is locked
    #   EditableLock.chain(rule)                   # => [rule, resource, permission_set]
    #   EditableLock.widening_lock(set, :revoke)   # => the set when it is locked and muting, or locked and
    #                                              #    restricts its holders (.restricts_holders?), else nil
    #   EditableLock.permits?(assignment, :revoke) # => false on such a set
    module EditableLock
      # What each record belongs to, for the lock: the first that is present.
      PARENTS = {
        'PermissionForge::Resource' => %i[permission_set],
        'PermissionForge::ResourceField' => %i[resource],
        'PermissionForge::ResourceAction' => %i[resource],
        'PermissionForge::PermissionSetRule' => %i[resource permission_set],
        'PermissionForge::PermissionSetCustomPermission' => %i[permission_set],
        'PermissionForge::PermissionSetUser' => %i[permission_set],
        'PermissionForge::PermissionSetGroupUser' => %i[permission_set_group]
      }.freeze

      # What a record is listed in: deleting it changes that list, so a
      # locked container refuses the deletion (a set in a locked group).
      CONTAINERS = { 'PermissionForge::PermissionSet' => :permission_set_group }.freeze

      # The changes to who holds a set (.widens_access?): judged by direction,
      # on the set the record is or belongs to.
      HOLDER_CHANGES = %i[grant revoke change_expiry].freeze
      # Actions a lock never refuses: a copy is editable, a review changes no
      # access, offboarding and a cache refresh narrow or change nothing.
      ALWAYS_PERMITTED = %i[duplicate review revoke_all refresh consent erasure].freeze

      module_function

      # @param record [ActiveRecord::Base, nil]
      # @return [Array<ActiveRecord::Base>] the record, then what it belongs to
      def chain(record)
        records = []
        while record && records.none? { |seen| seen.equal?(record) }
          records << record
          record = parent_of(record)
        end
        records
      end

      # @param records [Array<ActiveRecord::Base, nil>]
      # @return [ActiveRecord::Base, nil] the first locked record in their chains
      def locked_record(*records)
        records.flatten.compact.each do |record|
          locked = chain(record).find { |link| flagged?(link) }
          return locked if locked
        end
        nil
      end

      # Whether the record is locked: itself, or what it belongs to (its
      # chain) flagged is_editable: false. The one answer for a view's
      # "locked" and a controller's refusal.
      #
      # @param record [ActiveRecord::Base, nil]
      # @return [Boolean]
      def locked?(record)
        !locked_record(record).nil?
      end

      # @return [Boolean] whether the record itself carries the flag (is_editable: false)
      def flagged?(record)
        record.respond_to?(:is_editable) && record.is_editable == false
      end

      # Whether the admin may offer `action` on `record`: a change to the
      # holders of a set (:grant, :revoke, :change_expiry with from:/to:)
      # goes by direction (.widening_lock); ALWAYS_PERMITTED actions always
      # may; :delete also asks the record's container (.container_of); any
      # other action (:edit, :add, :toggle, :sync, :acknowledge, ...) changes
      # what the record holds and is refused while the record is locked.
      #
      # @param record [ActiveRecord::Base] the record the action is on (an
      #   assignment or its set for a holder change)
      # @param action [Symbol]
      # @param expiry [Hash] from:, to: for :change_expiry
      # @return [Boolean]
      def permits?(record, action, **expiry)
        return true if ALWAYS_PERMITTED.include?(action)
        return holder_change_permitted?(record, action, **expiry) if HOLDER_CHANGES.include?(action)
        return false if locked?(record)

        action != :delete || !flagged?(container_of(record))
      end

      # Moving a set from one Permission Set Group to another changes both
      # groups' lists of sets: refused when either is locked (the group
      # page's add/remove set refuses the same).
      #
      # @param from [Integer, nil] the group id the set has
      # @param to [Integer, String, nil] the group id it would get
      # @return [PermissionForge::PermissionSetGroup, nil] the locked group, if any
      def locked_group_for_move(from:, to:)
        to = RecordId.cast(to)
        return nil if to == from

        PermissionForge::PermissionSetGroup.where(id: [from, to].compact).detect { |group| flagged?(group) }
      end

      # The container whose list deleting `record` would change, or nil.
      #
      # @return [ActiveRecord::Base, nil] e.g. a set's Permission Set Group
      def container_of(record)
        association = CONTAINERS[record.class.name]
        association && record.public_send(association)
      end

      # The set a holder change is on: the record when it is one, else the
      # set an assignment belongs to; nil for a group or its membership.
      def permission_set_of(record)
        set = record.respond_to?(:permission_set) ? record.permission_set : record
        set if set.is_a?(PermissionForge::PermissionSet)
      end

      # A holder change on a set goes by direction (.widening_lock); one on a
      # Permission Set Group (a membership, or the group) has none — a
      # locked group freezes its members both ways.
      def holder_change_permitted?(record, action, **expiry)
        set = permission_set_of(record)
        set ? widening_lock(set, action, **expiry).nil? : !locked?(record)
      end

      # How a change moves a person's holding of a set: +1 they hold it more
      # (added, or kept longer), -1 less (removed, or ended sooner), 0 not at
      # all (the same end date again).
      HOLDING = {
        grant: ->(**) { 1 },
        revoke: ->(**) { -1 },
        change_expiry: ->(from:, to:) { expiry_direction(from: from, to: to) }
      }.freeze

      # Whether a change to the holders of `permission_set` gives anybody
      # more access: holding a granting set more, or holding less one that
      # restricts its holders (.restricts_holders?); holding a Muting
      # Permission Set less. Asks about the set's rules and fields only for a granting
      # set held less.
      #
      # @param permission_set [PermissionForge::PermissionSet]
      # @param change [Symbol] :grant, :revoke, or :change_expiry (with from:/to:)
      # @param from [Time, nil] the end date the assignment has (:change_expiry)
      # @param to [Time, nil] the one it would get (:change_expiry)
      # @return [Boolean]
      def widens_access?(permission_set, change, **expiry)
        widens_by?(permission_set, HOLDING.fetch(change).call(**expiry))
      end

      # The locked record that refuses a change to the holders of
      # `permission_set`: the set itself when the set is locked and the
      # change widens access (.widens_access?); nil when the change may go
      # ahead — a narrowing one always may. An unlocked set is never asked
      # about its rules or fields.
      #
      # @return [PermissionForge::PermissionSet, nil]
      def widening_lock(permission_set, change, **expiry)
        # The direction first: an unknown change, or :change_expiry without
        # from:/to:, raises whether the set is locked or not (no query).
        direction = HOLDING.fetch(change).call(**expiry)
        locked = locked_record(permission_set)
        return nil unless locked && widens_by?(permission_set, direction)

        locked
      end

      # Whether holding `permission_set` keeps access from its holders: a
      # granting set with, on an active Resource of its own, an active record
      # rule or an active field row less than a plain full grant of its field
      # (.restricting_resources). Judged on the set, not on any one holder:
      # what a holder would gain by leaving it depends on their other sets.
      # The row's View All / Modify All are not read: whether a rule is
      # skipped is read from the person's merged entry, and a Muting
      # Permission Set can take View All away, so the rule then applies. The
      # set's own active flag and conditions are not read either. One query,
      # kept for the record instance (`reload` and a copy forget it),
      # so a page that lists many holders of one set asks once; a Muting
      # Permission Set asks nothing (its rules and fields are never read).
      #
      # @param permission_set [PermissionForge::PermissionSet]
      # @return [Boolean]
      def restricts_holders?(permission_set)
        return false if permission_set.is_muting

        permission_set.pf_holder_restriction { restricting_resources(permission_set).exists? }
      end

      # The active Resources of `permission_set` that make it restrict its
      # holders (.restricts_holders?), as one relation (one EXISTS). A
      # Resource counts when it has an active record rule (the rules of every
      # granting set apply together), or an active field row that
      # .restricting_fields counts.
      #
      # @return [ActiveRecord::Relation<PermissionForge::Resource>]
      def restricting_resources(permission_set)
        resources = permission_set.resources.active
        rules = PermissionForge::PermissionSetRule.active.select(:resource_id)
        resources.where(id: rules).or(resources.where(id: restricting_fields.select(:resource_id)))
      end

      # The active field rows less than a plain full grant of their field
      # (read, edit, unmasked). The merged answer of a field ORs read and
      # edit across sets and ANDs the mask, with the first masking row's
      # strategy; and a row in any set replaces a declared extra field's
      # implicit grant (ExtraFieldDefaults), as it replaces what
      # unconfigured_field_strategy gives a column with no row. So each of
      # these can leave the field stricter while the set is held: read off
      # (Hidden), edit off (read-only), a mask of any strategy. A column left
      # unset (nil) counts as off for read and edit; mask_strategy is read
      # only with mask_access, which decides it.
      #
      # @return [ActiveRecord::Relation<PermissionForge::ResourceField>]
      def restricting_fields
        rows = PermissionForge::ResourceField.active
        rows.where(read_access: [false, nil]).or(rows.where(edit_access: [false, nil])).or(rows.where(mask_access: true))
      end

      # Whether "Remove all access" (:revoke_all) keeps `permission_set`'s
      # assignment: only a locked Muting Permission Set's, where removing the
      # person gives access back. Every granting assignment goes, a locked
      # one that restricts its holders included: all of them go together, so
      # no rule is lifted while a grant stays.
      #
      # @param permission_set [PermissionForge::PermissionSet]
      # @return [Boolean]
      def kept_by_revoke_all?(permission_set)
        permission_set.is_muting == true && !locked_record(permission_set).nil?
      end

      # The end-date changes a "Change end date" menu (or Home's "Extend 30
      # days", ExpiryPresets::EXTEND_KEY) offers for `assignment`: those the
      # lock lets through (.widening_lock), so a locked set never offers a
      # choice that would be refused.
      #
      # @param assignment [PermissionForge::PermissionSetUser]
      # @param keys [Array<String>] the changes to choose from (ExpiryPresets.change_to keys)
      # @return [Array<String>]
      def expiry_choices(assignment, keys: ExpiryPresets::CHANGE_KEYS, today: Time.zone.today)
        set = assignment.permission_set
        return keys unless locked_record(set)
        return [] if restricts_holders?(set) # frozen both ways: not even the end date it has

        keys.reject do |key|
          to = ExpiryPresets.change_to(key, from: assignment.expires_at, today: today)
          widening_lock(set, :change_expiry, from: assignment.expires_at, to: to)
        end
      end

      # +1 when the end date moves later or is cleared, -1 when it moves
      # earlier or is set where there was none, 0 when it stays. Compared at
      # the column's precision (microseconds): a preset computes its end with
      # nanoseconds (end_of_day), the stored value has none, and choosing the
      # same preset again is no change.
      #
      # @param from [Time, nil] the end date the assignment has
      # @param to [Time, nil] the one it would get
      # @return [Integer]
      def expiry_direction(from:, to:)
        return 0 if from.nil? && to.nil?
        return 1 if to.nil?
        return -1 if from.nil?

        to.floor(6) <=> from.floor(6)
      end

      def widens_by?(permission_set, direction)
        return direction.negative? if permission_set.is_muting

        direction.positive? || (direction.negative? && restricts_holders?(permission_set))
      end
      private_class_method :widens_by?

      def parent_of(record)
        PARENTS.fetch(record.class.name, []).each do |association|
          parent = record.public_send(association)
          return parent if parent
        end
        nil
      end
      private_class_method :parent_of
    end
  end
end
