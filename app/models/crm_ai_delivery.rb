# A piece of work an AI agent of the account was asked for and what it handed
# in ("Entregas"). The agent only writes: nothing is published or sent.
# Crm::AiAgents::DeliveryJob writes it.
#   status: queued, running, done, failed (error_code says why).
class CrmAiDelivery < ApplicationRecord
  STATUSES = %w[queued running done failed].freeze
  TITLE_LENGTH = 160
  REQUEST_LENGTH = 2_000
  # Deliveries handed out in a day without a person approving each one.
  MAX_AUTOMATIC_PER_DAY = 20
  # A job that has not ended after this long was lost (a restart of the server).
  STUCK_AFTER = 30.minutes

  belongs_to :account
  belongs_to :agent, class_name: 'CrmAiAgent', optional: true
  belongs_to :user, optional: true
  belongs_to :routine, class_name: 'CrmAiRoutine', optional: true

  validates :title, :request, presence: true
  validates :title, length: { maximum: TITLE_LENGTH }
  validates :request, length: { maximum: REQUEST_LENGTH }
  validates :status, inclusion: { in: STATUSES }

  after_create_commit :enqueue

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :stuck, ->(now = Time.current) { where(status: %w[queued running], updated_at: ..(now - STUCK_AFTER)) }

  # source: user, routine and automatic (no person approved this one).
  def self.hand_out!(agent, title:, request:, **source)
    create!(source.merge(account_id: agent.account_id, agent: agent, agent_name: agent.name,
                         title: title.to_s.squish.truncate(TITLE_LENGTH), request: request.to_s.strip.truncate(REQUEST_LENGTH)))
  end

  def self.automatic_left(account, now: Time.current)
    today = now.in_time_zone(Crm::AiTeam.timezone(account)).beginning_of_day
    [MAX_AUTOMATIC_PER_DAY - where(account_id: account.id, automatic: true, created_at: today..).count, 0].max
  end

  # Yields what is left of the day. One at a time per account, so that requests
  # at the same moment never pass the limit together.
  def self.with_automatic_left(account, now: Time.current)
    transaction do
      connection.execute(sanitize_sql(['SELECT pg_advisory_xact_lock(hashtext(?), ?)', table_name, account.id]))
      yield automatic_left(account, now: now)
    end
  end

  # Only one job writes it: queued -> running.
  def claim!
    claimed = self.class.where(id: id, status: 'queued').update_all(status: 'running', updated_at: Time.current) == 1 # rubocop:disable Rails/SkipsModelValidations
    reload if claimed
    claimed
  end

  def deliver!(content, cost_cents)
    update!(status: 'done', content: content, cost_cents: cost_cents || 0, error_code: nil, finished_at: Time.current)
  end

  def fail!(code)
    update!(status: 'failed', error_code: code.to_s.first(60), finished_at: Time.current)
  end

  # A person asks again for one that failed; false when it is not failed
  # anymore. It keeps counting as automatic in the day it was handed out.
  def retry!
    again = self.class.where(id: id, status: 'failed')
                .update_all(status: 'queued', error_code: nil, finished_at: nil, updated_at: Time.current) == 1 # rubocop:disable Rails/SkipsModelValidations
    return false unless again

    reload
    enqueue
    true
  end

  def enqueue
    Crm::AiAgents::DeliveryJob.perform_later(id)
  end
end
