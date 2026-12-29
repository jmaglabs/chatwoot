# Where a page of the activity log ended, so the next one starts right after it: the time of the last row,
# the place of its source in the list and its id. Rows go newest first; at the same time, by source and then by id.
class ActivityLog::Cursor
  FORMAT = /\A(\d{1,12})\.(\d{6})-(\d{1,3})-(\d{1,18})\z/

  attr_reader :at, :rank, :id

  def self.parse(value)
    seconds, micros, rank, id = FORMAT.match(value.to_s)&.captures
    seconds && new(Time.zone.at(seconds.to_i, micros.to_i, :usec), rank.to_i, id.to_i)
  end

  def initialize(at, rank, id)
    @at = at
    @rank = rank
    @id = id
  end

  def to_s
    format('%<seconds>d.%<micros>06d-%<rank>d-%<id>d', seconds: at.to_i, micros: at.usec, rank: rank, id: id)
  end

  # What a source, by its place in the list, still has to show.
  def condition(at_column, id_column, source_rank)
    return ["#{at_column} < ?", at] if source_rank < rank
    return ["#{at_column} <= ?", at] if source_rank > rank

    ["(#{at_column}, #{id_column}) < (?, ?)", at, id]
  end
end
