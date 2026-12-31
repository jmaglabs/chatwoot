# A file of the account knowledge base (PDF, Word, text, spreadsheet), next to
# the articles (CrmKnowledgeItem). Its text is read in the background
# (Crm::Knowledge::ReadFilesJob) and kept in pieces; the AI agents and
# "Sugerir resposta" get the pieces that match the conversation
# (Crm::Knowledge::Excerpts). An agent may read only the chosen files
# (CrmAiAgent#knowledge_scope). Counts as one item of the base.
#
# A new file is not read by the agents: once its text is out, the AI separates it
# into topics (Crm::Knowledge::TopicsStep), a person confirms them and each one
# becomes an article, and the file is erased (Crm::Knowledge::TopicsConfirm).
# Files kept from before stay in use until that is done for each of them.
class CrmKnowledgeFile < ApplicationRecord
  include CrmKnowledgeSubject

  logs_activity name: :name, only: %i[name active subject]

  READING = 'reading'.freeze
  READY = 'ready'.freeze
  FAILED = 'failed'.freeze
  # Read, waiting for its topics to be confirmed. No agent reads it.
  REVIEW = 'review'.freeze
  STATUSES = [READING, REVIEW, READY, FAILED].freeze
  KINDS = %w[pdf docx txt md csv xlsx].freeze
  TABLE_KINDS = %w[csv xlsx].freeze
  MAX_SIZE = 10.megabytes
  # The reader says why it could not read; `internal` is our own failure.
  FAILURES = %w[empty scanned garbled password wrong_type damaged too_heavy too_many_pages too_long too_slow internal].freeze

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  has_many :chunks, class_name: 'CrmKnowledgeChunk', dependent: :delete_all
  has_one_attached :file

  validates :name, presence: true, length: { maximum: 255 }
  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :failure, inclusion: { in: FAILURES }, allow_nil: true
  validates :active, inclusion: { in: [true, false] }
  validate :account_limit, on: :create

  after_destroy -> { CrmAiAgent.forget_knowledge(account_id, :knowledge_file_ids, id) }
  after_destroy -> { InstagramCommentAgent.forget_knowledge(account_id, :knowledge_file_ids, id) }
  after_create_commit -> { Crm::Knowledge::ReadFilesJob.perform_later }

  scope :usable, -> { where(active: true, status: READY) }
  scope :waiting, -> { where(status: READING) }
  # What can be chosen for this agent.
  scope :offered_to, ->(agent) { where(account_id: agent.account_id).where.not(status: REVIEW) }
  scope :organizing, -> { where("topics_draft ->> 'status' = 'working'") }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  # What this agent may read. Without one, every file.
  def self.readable_by(agent)
    agent.nil? || agent.whole_base? ? all : where(id: agent.knowledge_file_ids)
  end

  # Its text can be separated into topics.
  def organizable?
    [REVIEW, READY].include?(status)
  end

  def table?
    TABLE_KINDS.include?(kind)
  end

  def text
    chunks.order(:position).pluck(:content).join
  end

  def fail_with(code)
    update!(status: FAILED, failure: FAILURES.include?(code) ? code : 'internal')
  end

  private

  def account_limit
    errors.add(:base, CrmKnowledgeItem.error_text(:too_many)) if CrmKnowledgeItem.base_full?(account_id)
  end
end
