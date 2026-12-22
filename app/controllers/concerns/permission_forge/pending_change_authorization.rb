# frozen_string_literal: true

module PermissionForge
  # The part of ChangeAuthorization for a config.admin_change_authorization
  # that declares a fourth positional parameter (PendingChange.taken_by?):
  # it is handed a PermissionForge::PendingChange with each question.
  #
  # For a request that saves it is asked inside the save (#pf_change_save,
  # #pf_change_ask!): in a transaction of the save's own, after the rows the
  # request touches are locked (Admin::ChangeSave) and read again, so what
  # it judges is what the save then stores. A page that saves nothing
  # (PAGES) asks it before the action, as any hook, with nothing locked; its
  # PendingChange holds the values the page shows (#pf_change_pages). A
  # lambda with three parameters is asked before the action, as it always
  # was, and nothing of this is built for it.
  #
  # @api private
  module PendingChangeAuthorization
    extend ActiveSupport::Concern

    # The actions that show a change without saving it.
    PAGES = %w[review confirm_destroy confirm_switch_mode].freeze

    included do
      class_attribute :pf_lock_checks, instance_writer: false, default: [].freeze
      class_attribute :pf_change_memos, instance_writer: false, default: [].freeze
      class_attribute :pf_change_page_readers, instance_writer: false, default: {}.freeze
    end

    class_methods do
      # A before_action that refuses a locked record (Admin::EditableLock).
      # A save that asks under its lock (#pf_change_save) runs it again
      # there: its answer is read again under the lock.
      #
      # @param name [Symbol] the method
      # @param only [Array<Symbol>, nil] the actions it runs for (all when nil)
      # @return [void]
      def pf_lock_check(name, only: nil)
        before_action(name, **{ only: only }.compact)
        self.pf_lock_checks = [*pf_lock_checks, [name, only && Array(only).map(&:to_s)]].freeze
      end

      # Memoized values built from stored rows (a change set, a form, a new
      # record): a save that asks under its lock forgets them, so they are
      # built again from what it reads there.
      #
      # @param names [Array<Symbol>] the memos, by instance variable name without the @
      # @return [void]
      def pf_change_rereads(*names)
        self.pf_change_memos = (pf_change_memos + names.map { |name| :"@#{name}" }).uniq.freeze
      end

      # What a page (PAGES) shows the hook as pending: action => a block,
      # run in the controller, that answers the records with the values the
      # save would write. A page not named shows the stored records.
      #
      # @param pages [Hash{Symbol=>Proc}]
      # @return [void]
      def pf_change_pages(**pages)
        self.pf_change_page_readers = pf_change_page_readers.merge(pages.transform_keys(&:to_s)).freeze
      end
    end

    private

    # Whether the hook takes a PendingChange, read once per request.
    def pf_change_pending?
      return @pf_change_pending if defined?(@pf_change_pending)

      @pf_change_pending = PermissionForge::PendingChange.taken_by?(pf_change_hook)
    end

    # The pending changes of the questions asked now: built from the records
    # the save writes or, on a page, from the records it shows
    # (#pf_change_pages), their stored rows read in one query per class.
    def pf_pending_changes
      @pf_pending_changes ||= begin
        records = @pf_change_save ? @pf_change_save.records : pf_change_page_records
        pf_preload_change_views(records.map { |record| [nil, record] })
        PermissionForge::Admin::PendingChanges.new(records, view: method(:pf_change_view), originals: pf_change_originals,
                                                            locked: !@pf_change_save.nil?)
      end
    end

    def pf_change_page_records
      reader = pf_change_page_readers[action_name]
      reader ? instance_exec(&reader) : []
    end

    # A create's frozen copy => the new record it copies
    # (#pf_change_copy), for its PendingChange.
    def pf_change_originals
      @pf_change_originals ||= {}.compare_by_identity
    end

    # The save of a request that changes what a set or group contains. The
    # block assigns the request's values, asks (#pf_change_ask!) and writes;
    # with `ask_first` (a save that shows the hook no values of its own: a
    # copy, a deletion) the hook is asked before the block. The block leaves
    # with `next`, never `return`. Without a hook, or with one that takes
    # three arguments (asked before the action), the block runs as it is.
    # For a hook taking a PendingChange the block runs in a transaction of
    # its own, after the rows the request touches are locked
    # (Admin::ChangeSave) and everything read before is read again: the
    # controller's stored records (in place), its memos (#pf_change_rereads)
    # and the editable lock (#pf_lock_check). A refusal leaves the block
    # where it asks, so nothing of the request is written; the refusal is
    # recorded once the transaction has ended. Inside the measured cache
    # block, never around an action.
    #
    # @param ask_first [Boolean]
    # @return the block's value; nil after a refusal
    def pf_change_save(ask_first: false, &)
      return pf_change_save_locked(ask_first, &) if pf_change_save_due? && !@pf_change_save

      pf_change_ask! if ask_first
      yield
    end

    def pf_change_save_locked(ask_first)
      rows = PermissionForge::Admin::ChangeSave.rows_of(pf_change_planned)
      @pf_change_save = PermissionForge::Admin::ChangeSave.new
      ActiveRecord::Base.transaction(requires_new: true) do
        @pf_change_save.lock(rows)
        pf_change_reread!
        next if pf_change_relocked?

        catch(:pf_change_refused) do
          pf_change_ask! if ask_first
          yield
        end
      end
    ensure
      @pf_change_save = nil
      @pf_pending_changes = nil
    end

    # Asks a hook taking a PendingChange, once, inside #pf_change_save:
    # `records` are what the save writes, its values assigned. A refusal
    # leaves the save's block. Anywhere else it does nothing.
    #
    # @param records [Array<ActiveRecord::Base>]
    # @return [void]
    def pf_change_ask!(*records)
      save = @pf_change_save
      return unless save&.ask?

      @pf_pending_changes = nil
      save.ask(records) { pf_change_ask_now }
      throw :pf_change_refused if performed?
    end

    # Assigns `attrs`, asks a hook taking a PendingChange about the record as
    # it will be saved, then saves it as SaveNotice#pf_save_changed does.
    def pf_save_asked(record, attrs, &)
      record.assign_attributes(attrs)
      pf_change_ask!(record)
      pf_save_changed(record, &)
    end

    # #pf_change_save of an admin change set (Review and save): the hook is
    # asked about the rows it writes, then it is applied. The block answers
    # the change set; under a save's lock it is built again from what the
    # save reads there. When nothing is asked the change set reads its rows
    # in ChangeSet#apply!, after that locks the set's row.
    #
    # @return [PermissionForge::Admin::ChangeSet, nil] applied; nil after a refusal
    def pf_apply_change_set
      pf_change_save do
        change_set = yield
        pf_change_ask!(*change_set.pending_records) if @pf_change_save&.ask?
        change_set.tap(&:apply!)
      end
    end

    # Runs the block in a savepoint of the open #pf_change_save, so that a
    # failure the caller rescues takes back what the block wrote; elsewhere
    # as it is.
    def pf_change_savepoint(&)
      @pf_change_save ? ActiveRecord::Base.transaction(requires_new: true, &) : yield
    end

    # A hook taking a PendingChange is asked about a save inside it, not in
    # the before_action.
    def pf_change_asked_in_save?
      pf_change_save_due? && !@pf_change_save&.asking?
    end

    # HTML admin: a save for which #pf_change_save asks under its lock.
    def pf_change_save_due?
      pf_change_pending? && pf_change_actions.key?(action_name) && !PAGES.include?(action_name)
    end

    # The requests as read before the lock: what to lock first.
    def pf_change_planned
      pf_change_requests(pf_change_actions.fetch(action_name))
    end

    # HTML admin: the before_action's question, asked now.
    def pf_change_ask_now
      pf_authorize_change!
    end

    # Under the lock: the controller's stored records read again in place
    # (whatever holds them sees the new read), its memos and the hook's
    # views forgotten. No save builds a view before its lock today, so the
    # views are forgotten as a second safeguard.
    def pf_change_reread!
      @pf_change_views = @pf_pending_changes = @pf_change_originals = nil
      pf_change_memos.each { |name| remove_instance_variable(name) if instance_variable_defined?(name) }
      instance_variables.each do |name|
        value = instance_variable_get(name)
        value.reload if PermissionForge::Admin::ChangeSave.lockable?(value) && !value.frozen?
      end
    end

    # The action's lock checks again, under the lock: true when one refused.
    def pf_change_relocked?
      pf_lock_checks.any? do |name, only|
        next false if only && !only.include?(action_name)

        send(name)
        performed?
      end
    end
  end
end
