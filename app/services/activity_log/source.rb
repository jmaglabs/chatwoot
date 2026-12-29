# One table the activity log reads, and how its rows are told.
#
#   ActivityLog::Source.new('notes', account.notes, at: :created_at, user: :user_id, includes: [:user]) do |note|
#     { kind: 'contact_note', actor: ActivityLog::Actor.person(note.user), data: {} }
#   end
#
# at:     the column with the time of the event.
# user:   the column with the person who did it.
# agent:  the column with the AI agent who did it.
# nobody: who did the rows without a person: :ai, :automation or nil (nobody, or not known).
# select: { name: sql } worked out by the database for each row.
# who:    { people:, ai:, automation: } => lambda(scope, id) for the tables where the columns do not tell it.
class ActivityLog::Source
  attr_reader :name

  def initialize(name, scope, at: :created_at, includes: nil, **options, &describe)
    @name = name
    @scope = scope
    @at = at
    @includes = includes
    @select = options.fetch(:select, {}).map { |alias_name, sql| "#{sql} AS #{alias_name}" }
    @user = options[:user]
    @agent = options[:agent]
    @nobody = options.fetch(:nobody, :automation)
    @who = options[:who] || {}
    @describe = describe
  end

  # [time, id] of the newest rows in the period, before the position (see ActivityLog::Cursor).
  def keys(period:, limit:, who: nil, position: nil)
    scope = who ? by(who) : @scope
    scope = scope.where(@at => period)
    scope = scope.where(*position) if position
    scope.reorder(@at => :desc, :id => :desc).limit(limit).pluck(Arel.sql(column(@at)), Arel.sql(column(:id)))
  end

  def position(cursor, rank)
    cursor&.condition(column(@at), column(:id), rank)
  end

  # id => { kind:, actor:, data: }
  def rows(ids)
    model.where(id: ids).select(model.arel_table[Arel.star], *@select).includes(@includes).to_h { |record| [record.id, @describe.call(record)] }
  end

  private

  def model
    @scope.klass
  end

  def column(name)
    "#{model.quoted_table_name}.#{model.connection.quote_column_name(name)}"
  end

  def by(who)
    custom = @who[who.kind.to_sym]
    return custom.call(@scope, who.id) if custom
    return people(who.id) if who.people?
    return @scope.none unless @nobody.to_s == who.kind

    unsigned = @user ? @scope.where(@user => nil) : @scope
    return unsigned if who.id.nil?

    @agent ? unsigned.where(@agent => who.id) : @scope.none
  end

  def people(id)
    return @scope.none if @user.nil?

    id ? @scope.where(@user => id) : @scope.where.not(@user => nil)
  end
end
