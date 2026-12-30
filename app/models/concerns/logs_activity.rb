# Tells in the activity log of the account what people create, change and delete (Análise > Registro de atividades,
# see ActivityLog::Sources::Settings).
#
#   logs_activity name: :title, ignore: %i[views]
#
#   name:   the attribute that names the record on the screen. Left out when it could be the data of a customer.
#   only:   the columns whose change is told (every column when left out)
#   ignore: the columns whose change is not told, such as counters
#   on:     create, update and destroy when left out
#   refs:   where the record is, for the ones without a name of their own: -> { { contact_id: contact_id } }
#   skip:   true when the record came with its parent, which is already told
#   pause:  the changes of one person in the same record within this time are told once (what is saved while it is typed).
#           A block when it depends on the record. Turning it on or off and publishing it (STATES) are always told.
#   gone:   the column that is filled when the record is deleted for the person, but kept: told as a deletion
#
# Only what a person did, and only the names of the columns that changed: never the old or the new values. What a job,
# a robot or the parent of the record did is not told here. Models with `audited` have their own rows.
module LogsActivity
  extend ActiveSupport::Concern

  UNTOLD = %w[id account_id created_at updated_at].freeze
  # What a person decides, not what they type.
  STATES = %w[enabled active status].freeze
  Options = Struct.new(:name, :only, :ignore, :on, :refs, :skip, :pause, :gone, keyword_init: true)

  included do
    class_attribute :activity_options, instance_accessor: false
  end

  class_methods do
    def logs_activity(on: %i[create update destroy], **)
      self.activity_options = Options.new(on: on, **)
      after_create { log_activity('create') } if on.include?(:create)
      after_update { log_activity(gone_now? ? 'destroy' : 'update') } if on.include?(:update)
      after_destroy { log_activity(@activity_action || 'destroy') } if on.include?(:destroy)
    end
  end

  # Says that the record goes away for another reason than being deleted, such as 'merge'.
  def leaves_by(action)
    @activity_action = action
    self
  end

  # Tells a change that was saved without callbacks. confirmed: false when it was made in another system, which did not answer.
  def tell_change(*fields, confirmed: true)
    author = AuditLogs::Recorder.person
    write_activity('update', author, fields.map(&:to_s), confirmed ? {} : { 'confirmed' => false }) if author
  end

  private

  def log_activity(action)
    options = self.class.activity_options
    author = AuditLogs::Recorder.person
    return if author.nil? || came_with_parent?(options)

    fields = told_fields(options) if action == 'update'
    write_activity(action, author, fields) unless fields == []
  end

  def write_activity(action, author, fields, more = {})
    options = self.class.activity_options
    pause = options.pause.respond_to?(:call) ? instance_exec(&options.pause) : options.pause
    return if fields && pause && told_just_now?(pause, author, fields)

    AuditLogs::Recorder.activity(self, author, action: action, changes: activity_changes(options, fields).merge(more))
  end

  def gone_now?
    column = self.class.activity_options.gone
    column.present? && saved_change_to_attribute?(column) && self[column].present?
  end

  # Deleted or created with its parent, which is already told.
  def came_with_parent?(options)
    destroyed_by_association.present? || (options.skip.present? && instance_exec(&options.skip))
  end

  def told_fields(options)
    fields = saved_changes.keys - UNTOLD
    fields &= options.only.map(&:to_s) if options.only
    fields - Array(options.ignore).map(&:to_s)
  end

  # A change of state never waits, nor makes what is typed after it wait.
  def told_just_now?(pause, author, fields)
    return false if STATES.intersect?(fields)

    recent = Audited::Audit.where(auditable: self, user: author, action: %w[create update], created_at: pause.ago..)
    recent.pluck(:audited_changes).any? { |changes| (Array(changes['fields']) - STATES).any? || changes['fields'].nil? }
  end

  def activity_changes(options, fields)
    name = public_send(options.name).to_s.truncate(120).presence if options.name
    refs = options.refs ? instance_exec(&options.refs).stringify_keys : {}
    { 'record_name' => name, 'fields' => fields, **refs }.compact
  end
end
