# Something to remember about a contact in that contact's conversations ("prefers a call after 6 pm", "client since
# 2022"). Two groups, each with its own limit:
# - of the team (manual, ai_suggestion): people of the account add, change and remove them in the contact panel;
# - of the AI (ai): it keeps them alone, from each new message (Crm::Ai::ContactMemoryReading), and never touches the
#   ones of the team. A person may remove one, or change it, and then it is of the team (taken_over_by).
# Deleted with the contact; a person who joins two contacts keeps the notes of both (merge!).
class CrmContactMemory < ApplicationRecord
  logs_activity only: %i[content], refs: -> { { contact_id: contact_id } }

  AI_SOURCE = 'ai'.freeze
  SOURCES = ['manual', 'ai_suggestion', AI_SOURCE].freeze
  # What a note of the AI is about.
  KINDS = %w[fact preference request agreement].freeze
  MAX_CONTENT = 500
  MAX_PER_CONTACT = 30
  MAX_AI_CONTENT = 200
  MAX_AI_PER_CONTACT = 20

  belongs_to :account
  belongs_to :contact
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :source_conversation, class_name: 'Conversation', optional: true

  before_validation { self.content = content.to_s.strip }

  validates :content, presence: { message: ->(*) { error_text(:content_blank) } },
                      length: { maximum: MAX_CONTENT, message: ->(*) { error_text(:content_long) } }
  validates :source, inclusion: { in: SOURCES }
  validates :kind, inclusion: { in: KINDS }, allow_nil: true
  validate :contact_in_account
  validate :contact_limit, on: :create

  scope :oldest_first, -> { order(:created_at, :id) }
  scope :written_by_ai, -> { where(source: AI_SOURCE) }
  scope :written_by_team, -> { where.not(source: AI_SOURCE) }

  def self.error_text(key)
    I18n.t("crm_contact_memories.errors.#{key}", max: MAX_PER_CONTACT)
  end

  # Moves the notes of `mergee` to `base`, for a contact merge: not the ones base already has (same text, case and
  # spaces ignored). Up to the limit of each group, the newest first; what does not fit goes away with `mergee`, and
  # so do the ones of the AI when with_ai is false. Between two equal notes, the one of the team stays.
  def self.merge!(base:, mergee:, with_ai: true)
    move!(written_by_team, base, mergee, limit: MAX_PER_CONTACT)
    team = written_by_team.where(contact_id: base.id).to_set { |memory| comparable(memory.content) }
    written_by_ai.where(contact_id: base.id).select { |memory| team.include?(comparable(memory.content)) }.each(&:destroy!)
    move!(written_by_ai, base, mergee, limit: MAX_AI_PER_CONTACT, except: team) if with_ai
  end

  # Without touch: the date of a note says how recent it is.
  def self.move!(group, base, mergee, limit:, except: [])
    kept = group.where(contact_id: base.id).to_set { |memory| comparable(memory.content) }
    room = limit - group.where(contact_id: base.id).count
    group.where(contact_id: mergee.id).oldest_first.reverse_order.each do |memory|
      break unless room.positive?

      text = comparable(memory.content)
      next if except.include?(text) || !kept.add?(text)

      memory.contact_id = base.id
      memory.save!(touch: false)
      room -= 1
    end
  end
  private_class_method :move!

  # The same note, whatever its case and spaces.
  def self.comparable(content)
    content.squish.downcase
  end

  def written_by_ai?
    source == AI_SOURCE
  end

  # A person changed it: from now on it is of the team and the AI leaves it alone.
  def taken_over_by(user)
    assign_attributes(source: 'manual', created_by: user) if written_by_ai?
    self
  end

  private

  def contact_in_account
    return if contact.nil? || contact.account_id == account_id

    errors.add(:contact_id, self.class.error_text(:contact_invalid))
  end

  def contact_limit
    return if contact_id.nil?

    group, limit = written_by_ai? ? [self.class.written_by_ai, MAX_AI_PER_CONTACT] : [self.class.written_by_team, MAX_PER_CONTACT]
    return if group.where(contact_id: contact_id).count < limit

    errors.add(:base, self.class.error_text(:too_many))
  end
end
