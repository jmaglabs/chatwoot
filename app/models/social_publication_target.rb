# A post on its way to one network (Social::Publishing::Runner). Nobody knows whether an `unconfirmed` one went out: the network
# did not answer, and the person has to look, so it is never sent twice.
class SocialPublicationTarget < ApplicationRecord
  WAITING = 'waiting'.freeze
  PUBLISHING = 'publishing'.freeze
  PUBLISHED = 'published'.freeze
  FAILED = 'failed'.freeze
  UNCONFIRMED = 'unconfirmed'.freeze
  STATUSES = [WAITING, PUBLISHING, PUBLISHED, FAILED, UNCONFIRMED].freeze

  # Before the first one nothing left here; after SENDING, it may be out.
  PROCESSING = 'processing'.freeze
  SENDING = 'sending'.freeze
  CONFIRMING = 'confirming'.freeze

  FROM_THE_START = { step: nil, step_at: nil, container_id: nil, child_ids: [], attempts: 0, next_attempt_at: nil, lock_token: nil,
                     locked_until: nil }.freeze

  belongs_to :publication, class_name: 'SocialPublication', inverse_of: :targets
  belongs_to :inbox

  enum :status, STATUSES.index_by(&:itself)

  # The ones whose job was lost: each step also schedules its own.
  scope :overdue, ->(time) { publishing.where(next_attempt_at: ..time).and(where(locked_until: nil).or(where(locked_until: ..Time.current))) }

  def maybe_sent?
    published? || unconfirmed? || publishing?
  end

  def instagram?
    inbox.channel_type == 'Channel::Instagram'
  end

  def finish!(status, attributes = {})
    update!(status: status, next_attempt_at: nil, lock_token: nil, locked_until: nil, **attributes)
  end
end
