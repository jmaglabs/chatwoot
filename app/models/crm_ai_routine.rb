# A request that repeats at set times ("Rotinas"), in the time zone of the
# account: to one AI agent, which hands in a delivery, or, without an agent, to
# the general agent, which splits it in tasks. Off until a person switches it on.
# Crm::AiAgents::RoutineJob runs it.
class CrmAiRoutine < ApplicationRecord
  FREQUENCIES = %w[daily weekdays weekly monthly].freeze
  MAX_PER_ACCOUNT = 20

  belongs_to :account
  belongs_to :agent, class_name: 'CrmAiAgent', optional: true
  belongs_to :user, optional: true

  validates :title, presence: true, length: { maximum: 120 }
  validates :request, presence: true, length: { maximum: CrmAiDelivery::REQUEST_LENGTH }
  validates :frequency, inclusion: { in: FREQUENCIES }
  validates :weekday, inclusion: { in: 0..6 }
  validates :month_day, inclusion: { in: 1..28 }
  validates :hour, inclusion: { in: 0..23 }
  validate :agent_of_account
  validate :not_too_many, on: :create

  before_validation do
    self.title = title.to_s.squish
    self.request = request.to_s.strip
  end

  def general?
    agent_id.nil?
  end

  # local: the time now in the account time zone.
  def due?(local)
    return false if !enabled? || local.hour != hour || last_run_on == local.to_date

    case frequency
    when 'weekdays' then local.on_weekday?
    when 'weekly' then local.wday == weekday
    when 'monthly' then local.day == month_day
    else true
    end
  end

  # Runs once a day, even with two jobs at the same time.
  def claim!(date)
    self.class.where(id: id, enabled: true).where('last_run_on IS DISTINCT FROM ?', date)
        .update_all(last_run_on: date, last_error: nil, updated_at: Time.current) == 1 # rubocop:disable Rails/SkipsModelValidations
  end

  private

  def agent_of_account
    return if agent_id.nil? || CrmAiAgent.exists?(id: agent_id, account_id: account_id)

    errors.add(:base, I18n.t('crm_ai_routines.errors.agent_not_found'))
  end

  def not_too_many
    return if self.class.where(account_id: account_id).count < MAX_PER_ACCOUNT

    errors.add(:base, I18n.t('crm_ai_routines.errors.too_many', max: MAX_PER_ACCOUNT))
  end
end
