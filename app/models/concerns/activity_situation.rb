# Situation of a contact or company, the same everywhere: the lists, their quick
# filters and the bulk actions. This is the only place with the rule.
#   blocked:  a blocked contact, whatever its activity;
#   online:   a contact using the site chat right now (companies have no presence);
#   active:   sent a message in the last 30 days (for a company, any of its contacts did);
#   inactive: 30 days or more without a message, or never sent one.
module ActivitySituation
  extend ActiveSupport::Concern

  ACTIVE_WINDOW = 30.days

  class UnknownSituation < StandardError; end

  class_methods do
    # Blocked records leave the other filters. Who is online counts as active, so
    # "active" + "inactive" + "blocked" is the whole list.
    def in_situation(situation, online_ids: [])
      return (blockable? ? where(blocked: true) : none) if situation.to_s == 'blocked'

      raise UnknownSituation, "Unknown situation: #{situation}" unless %w[active inactive online].include?(situation.to_s)

      online = arel_table[:id].in(online_ids.map(&:to_i))
      rule = { 'active' => recently_active.or(online), 'inactive' => recently_active.not.and(online.not), 'online' => online }
      (blockable? ? where(blocked: false) : all).where(rule[situation.to_s])
    end

    def recently_active
      arel_table[:last_activity_at].not_eq(nil).and(arel_table[:last_activity_at].gt(ACTIVE_WINDOW.ago))
    end

    def blockable?
      column_names.include?('blocked')
    end
  end

  def situation(online: false)
    return 'blocked' if self.class.blockable? && blocked?
    return 'online' if online

    last_activity_at.present? && last_activity_at > ACTIVE_WINDOW.ago ? 'active' : 'inactive'
  end

  # Presence changes live in the browser, so it gets the situation for each case.
  def situations
    { online: situation(online: true), offline: situation }
  end
end
