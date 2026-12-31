# "Aprender com as conversas" in CrmAiSetting (self_learning_*), owned by the
# Curador de conhecimento of the Equipe de IA: its switch, its schedule, the
# one limit of conversations of a reading and the estimate above which a request asks for
# a confirmation (see Crm::Ai::SelfLearning and Crm::Ai::SelfLearningEstimate).
# A reading takes every conversation ("Todas as conversas", self_learning_daily_limit
# nil) unless the administrator chose "No máximo N por leitura". The limit is one
# for everything: learning, the daily audit (Crm::Ai::DailyLimit) and a period a
# person asks for (Crm::Ai::SelfLearningTargets).
module CrmAiSettingLearning
  extend ActiveSupport::Concern

  # The Curador de conhecimento: 'resolve' reads each conversation when it is resolved
  # (Crm::Ai::ResolveLearning), 'daily' once a day; 'on_demand' only when asked.
  LEARNING_SCHEDULES = %w[resolve daily on_demand].freeze
  # Only a guard against a typo: the administrator decides the limit, or none.
  MAX_LEARNING_DAILY_LIMIT = 100_000
  MAX_LEARNING_CONFIRM_CENTS = 100_000

  included do
    # While each conversation was read as it was resolved, the daily reading stood still:
    # back to it, it starts from the last day, not from where it stopped.
    before_save -> { self.self_learning_checked_until = nil }, if: :left_resolve_learning?

    validates :self_learning_schedule, inclusion: { in: LEARNING_SCHEDULES, message: ->(*) { error_text(:learning_schedule_invalid) } },
                                       if: :learning_columns?
    validates :self_learning_daily_limit,
              numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: MAX_LEARNING_DAILY_LIMIT,
                              message: ->(*) { error_text(:learning_daily_limit_invalid, max: MAX_LEARNING_DAILY_LIMIT) } },
              allow_nil: true, if: :learning_columns?
    validates :self_learning_confirm_cents,
              numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MAX_LEARNING_CONFIRM_CENTS,
                              message: ->(*) { error_text(:learning_confirm_invalid) } },
              if: :learning_columns?
  end

  # The daily run of "Aprender com as conversas" (the Curador de conhecimento on and on "Uma vez por dia").
  def daily_learning?
    self_learning_enabled? && !learning_on_demand? && !learning_on_resolve?
  end

  # Learning from each conversation the moment it is resolved.
  def resolve_learning?
    self_learning_enabled? && learning_on_resolve?
  end

  def learning_on_resolve?
    learning_columns? && self_learning_schedule == 'resolve'
  end

  # The Curador reads only when an administrator asks.
  def learning_on_demand?
    learning_columns? && self_learning_schedule == 'on_demand'
  end

  # The most conversations one reading takes: nil reads them all (10 before the column existed).
  def learning_daily_limit
    learning_columns? ? self_learning_daily_limit : 10
  end

  def left_resolve_learning?
    learning_columns? && self_learning_schedule_changed? && self_learning_schedule_was == 'resolve'
  end

  # Older data migrations save this model before these columns exist.
  def learning_columns?
    has_attribute?(:self_learning_schedule)
  end
end
