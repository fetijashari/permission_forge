module PermissionForge
  # Asks `config.admin_change_authorization` before a change to what a
  # Permission Set or Permission Set Group contains — in the HTML admin and in
  # the API (there after `api_action_authorization` and the editable lock).
  # Who holds a set stays with `admin_assignment_authorization`
  # (AssignmentAuthorization): this hook is never asked for an assignment or a
  # membership.
  #
  #   config.admin_change_authorization = lambda { |controller, action, record|
  #     admin = PermissionForge.current_user
  #     admin&.admin? && (action != :switch_mode || admin.security_officer?)
  #   }
  #
  # One operation is asked the same way on both surfaces: first its base
  # action (:create, :update, :destroy, :clone, or :generate_fields), then
  # every specific action that applies to it (:switch_mode,
  # :change_conditions, :toggle, :add_set, :remove_set, :clone,
  # :acknowledge), each with its own record. The first answer that refuses
  # (false, nil or a PermissionForge.refusal: HookAnswer) refuses the whole
  # request. See docs/configuration.md#admin_change_authorization for the
  # record each action receives.
  #
  # A refused request changes nothing, writes no change event and is recorded
  # (admin.auth_failed / api.auth_failed, with a refusal's code); it shows
  # the refusal's message, else the generic sentence (HookRefusal). A raising
  # lambda raises (the request fails, nothing changes). Without a lambda
  # nothing is asked and nothing extra is built or queried.
  #
  # A lambda that declares a fourth positional parameter is handed a
  # PermissionForge::PendingChange with each question and, for a request
  # that saves, asked inside the save: PendingChangeAuthorization.
  #
  # @api private
  module ChangeAuthorization
    extend ActiveSupport::Concern
    include PermissionForge::HookRefusal
    include PermissionForge::PendingChangeAuthorization

    ACTIONS = %i[create update destroy clone switch_mode change_conditions toggle add_set remove_set generate_fields
                 acknowledge].freeze
    # A Permission Set's activation conditions: a change of one is also a
    # :change_conditions.
    CONDITION_ATTRIBUTES = %w[requires_session_flag allowed_ips allowed_hours_start allowed_hours_end].freeze

    included do
      class_attribute :pf_change_actions, instance_writer: false, default: {}.freeze
    end

    class_methods do
      # Asks the hook before each listed controller action, after the
      # callbacks declared before this call (the record lookups and the
      # editable lock). The controller answers #pf_change_requests(action):
      # the [action, record] pairs to ask, the base action first.
      #
      # @param actions [Hash{Symbol=>Symbol}] controller action => base action
      # @return [void]
      # @raise [ArgumentError] for an entry outside ACTIONS
      def pf_authorize_changes(**actions)
        unknown = actions.values - ACTIONS
        raise ArgumentError, "unknown change actions #{unknown.inspect}" if unknown.any?

        self.pf_change_actions = pf_change_actions.merge(actions.transform_keys(&:to_s)).freeze
        before_action :pf_authorize_change!, only: actions.keys
      end
    end

    private

    def pf_change_hook
      PermissionForge.configuration.admin_change_authorization
    end

    # @param requests [Array<Array(Symbol, Object)>] [action, record] pairs
    # @return [Array(Symbol, Object), nil] the first pair the hook refuses
    def pf_change_refusal(requests)
      hook = pf_change_hook
      return unless hook

      @pf_change_save&.lock(requests)
      pf_preload_change_views(requests)
      requests.find do |action, record|
        raise ArgumentError, "unknown change action #{action.inspect}" unless ACTIONS.include?(action)

        pf_refused_by?(hook.call(self, action, *pf_change_arguments(action, record)))
      end
    end

    # What the hook is handed after the controller and the action: the
    # record as #pf_change_view reads it and, for a hook that takes one, its
    # PendingChange.
    def pf_change_arguments(action, record)
      view = pf_change_view(record)
      pf_change_pending? ? [view, pf_pending_changes.for(action, view)] : [view]
    end

    # What the hook is handed for `record`. A stored record is read again
    # from the database (once per request), read-only and frozen: the hook
    # never holds an object the request then writes through or reads from
    # (its attributes, its loaded associations), so nothing it does to what
    # it receives can reach the save. A create's record is already a frozen
    # copy (#pf_change_copy).
    def pf_change_view(record)
      model, id = pf_change_view_key(record)
      return record unless model

      pf_change_views[[model, id]] ||= model.find(id).tap(&:readonly!).freeze
    end

    # Reads the stored records of `requests` the way #pf_change_view does,
    # one query per class instead of one per record. A record that is not
    # found is left out: #pf_change_view then reads it alone and raises
    # RecordNotFound when it is reached, as without the preload.
    def pf_preload_change_views(requests)
      keys = requests.filter_map { |_, record| pf_change_view_key(record) }.uniq - pf_change_views.keys
      keys.group_by(&:first).each { |model, pairs| pf_cache_change_views(model, pairs.map(&:last)) }
    end

    def pf_cache_change_views(model, ids)
      views = model.where(id: ids).to_a.each(&:readonly!).each(&:freeze)
      pf_change_views.merge!(views.index_by { |view| [model, view.id] })
    end

    # The per-request cache of #pf_change_view, by [class, stored id].
    def pf_change_views
      @pf_change_views ||= {}
    end

    # [class, stored id] of a stored record, nil for anything else.
    def pf_change_view_key(record)
      [record.class, record.id_in_database] if record.is_a?(ActiveRecord::Base) && record.persisted?
    end

    # HTML admin: the before_action of pf_authorize_changes. A refusal goes
    # back with an alert (which halts the chain) and is recorded
    # (admin.auth_failed).
    def pf_authorize_change!
      return unless pf_change_hook
      return if pf_change_asked_in_save?

      action, record = pf_change_refusal(pf_change_requests(pf_change_actions.fetch(action_name)))
      return unless action

      pf_audit_refused('admin.auth_failed', **pf_change_refused_reference(record, action))
      pf_redirect_refused(pf_change_refused_path, 'permission_forge.flash.change_not_authorized')
      nil
    end

    # Where a refused admin request goes back to: the page the form named
    # (return_to), else the admin's home.
    def pf_change_refused_path
      pf_back_or(permission_forge.root_path)
    end

    # API: true (after rendering a 403) when the hook refuses any of the
    # requests. The refusal is recorded (api.auth_failed).
    def pf_change_refused_api?(requests)
      action, record = pf_change_refusal(requests)
      return false unless action

      pf_audit_refused('api.auth_failed', **pf_change_refused_reference(record, action))
      pf_render_refused('permission_forge.api.errors.change_not_authorized')
      true
    end

    # The refusal event of `record`. A save asked under its lock, whose
    # record already holds the request's values, is recorded under what is
    # stored (#pf_change_view, as the hook was shown it); a refusal asked
    # before the action is recorded under the request's record.
    def pf_change_refused_reference(record, action)
      record = pf_change_view(record) if @pf_change_save
      PermissionForge::Audit::Refusals.change(record, action: action, code: pf_refusal_code)
    end

    # --- what a request asks ------------------------------------------------

    # The record a create hands the hook: a copy of the record about to be
    # saved, with the request's attributes, read-only and frozen — the
    # lambda cannot change what is saved.
    def pf_change_copy(record)
      copy = record.dup.tap(&:readonly!).freeze
      pf_change_originals[copy] = record if pf_change_pending?
      copy
    end

    # A new record of `model` with `attrs`, for a create the admin builds in
    # its own code: read-only and frozen, never saved.
    def pf_change_new(model, attrs)
      pf_change_copy(model.new(attrs))
    end

    # [:toggle, record] when `attrs` switches the record's is_active.
    # `attrs` are the attributes the save writes, already read (true or
    # false); anything else is read by ParamShapes, as every admin save reads
    # a flag (an unreadable value raises InvalidFlag, as the save would),
    # never by ActiveModel's cast, which reads "False" or "off" as true.
    def pf_toggle_requests(record, attrs)
      return [] unless pf_change_hook && attrs.respond_to?(:key?) && attrs.key?('is_active')

      requested = attrs['is_active']
      requested = PermissionForge::ParamShapes.flag('is_active', requested) unless [true, false].include?(requested)
      requested == record.attribute_in_database('is_active') ? [] : [[:toggle, record]]
    end

    # A set leaving one group and entering another: [:add_set, group it
    # enters] and [:remove_set, group it leaves], each when present.
    def pf_group_move_requests(from, to)
      return [] unless pf_change_hook

      leaves, enters = [from, to].map { |id| PermissionForge::Admin::RecordId.cast(id) }
      return [] if leaves == enters

      groups = PermissionForge::PermissionSetGroup.where(id: [leaves, enters].compact).index_by(&:id)
      [[:add_set, groups[enters]], [:remove_set, groups[leaves]]].select(&:last)
    end

    # A copy of a set lands in the source's group unless that group is
    # locked (Admin::PermissionSetFactory.duplicate): [:add_set, group].
    def pf_copy_group_requests(source)
      return [] unless pf_change_hook

      group = source.permission_set_group
      group && !PermissionForge::Admin::EditableLock.locked?(group) ? [[:add_set, group]] : []
    end

    # A copy of a group copies its sets: [:clone, group], then [:clone, set]
    # for each of them.
    def pf_group_clone_requests(group)
      return [] unless pf_change_hook

      [[:clone, group], *group.permission_sets.order(:id).map { |set| [:clone, set] }]
    end

    # What an update of a Permission Set asks besides :update: a change of
    # mode :switch_mode, of a condition :change_conditions, of is_active
    # :toggle, of its group :add_set / :remove_set. Judged before anything
    # is assigned (each value cast as the set would store it).
    #
    # @param permission_set [PermissionForge::PermissionSet] the stored set
    # @param attrs [Hash] the request's attributes
    # @return [Array<Array(Symbol, Object)>]
    def pf_set_update_requests(permission_set, attrs)
      return [] unless pf_change_hook

      attrs = attrs.to_h.stringify_keys
      requests = pf_set_mode_requests(permission_set, attrs) + pf_toggle_requests(permission_set, attrs)
      return requests unless attrs.key?('permission_set_group_id')

      requests + pf_group_move_requests(permission_set.attribute_in_database('permission_set_group_id'),
                                        attrs['permission_set_group_id'])
    end

    # [:switch_mode] and/or [:change_conditions] when `attrs` changes the
    # set's mode or a condition.
    def pf_set_mode_requests(permission_set, attrs)
      probe = PermissionForge::PermissionSet.new(attrs.slice('is_muting', *CONDITION_ATTRIBUTES))
      changed = ['is_muting', *CONDITION_ATTRIBUTES].select do |name|
        attrs.key?(name) && probe[name] != permission_set.attribute_in_database(name)
      end
      requests = []
      requests << [:switch_mode, permission_set] if changed.include?('is_muting')
      requests << [:change_conditions, permission_set] if changed.intersect?(CONDITION_ATTRIBUTES)
      requests
    end

    # The specific actions of an admin change set (Review and save): :toggle
    # for every is_active it switches, :add_set / :remove_set for a group
    # move, :create for a custom permission row it adds and :destroy for one
    # it removes. `change_set` is the
    # one the action then saves (built once per request), so what the hook
    # is asked about is what is saved. Stored records reach the hook as
    # #pf_change_view reads them, a new row as a frozen copy. Row-level
    # detail (flags, levels, new rows) is in the change set and
    # controller.params.
    #
    # @param change_set [PermissionForge::Admin::ChangeSet]
    def pf_change_set_requests(change_set)
      return [] unless pf_change_hook

      change_set.changes.flat_map { |change| pf_change_requests_of(change) }
    end

    # A custom permission row the change set adds asks :create with a frozen
    # copy of the row the change set saves; one it removes (a key nobody
    # declares) :destroy with the stored row.
    def pf_change_requests_of(change)
      case change.kind
      when :new_custom_permission then return [[:create, pf_change_copy(change.record)]]
      when :remove_custom_permission then return [[:destroy, change.record]]
      end

      case change.attribute
      when 'is_active' then [[:toggle, change.record]]
      when 'permission_set_group_id' then pf_group_move_requests(change.from, change.to)
      else []
      end
    end
  end
end
