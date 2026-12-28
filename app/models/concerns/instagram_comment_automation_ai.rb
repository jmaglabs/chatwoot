# The public reply written by the AI of the account (Instagram::Comments::AiReply) instead of the ready texts, which stay
# saved for when it is turned off.
module InstagramCommentAutomationAi
  extend ActiveSupport::Concern

  # suggest: someone of the team approves each reply. auto: it goes by itself.
  AI_MODES = %w[off suggest auto].freeze
  AI_TOPICS = %w[complaint price offense].freeze
  MAX_AI_INSTRUCTIONS = 2000
  AI_DAILY_LIMITS = (1..500)

  included do
    before_validation -> { self.ai_instructions = ai_instructions.to_s.strip.presence }
    before_validation -> { self.ai_human_topics = AI_TOPICS & Array(ai_human_topics) }

    validates :ai_mode, inclusion: { in: AI_MODES }
    validate :ai_valid
  end

  def ai?
    ai_mode != 'off'
  end

  private

  def ai_valid
    refuse(:ai_instructions_too_long, count: MAX_AI_INSTRUCTIONS) if ai_instructions.to_s.length > MAX_AI_INSTRUCTIONS
    refuse(:ai_daily_limit, min: AI_DAILY_LIMITS.min, max: AI_DAILY_LIMITS.max) unless AI_DAILY_LIMITS.cover?(ai_daily_limit)
  end
end
