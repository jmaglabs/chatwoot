# A file of the account knowledge base (PDF, Word, text, spreadsheet), next to
# the articles (CrmKnowledgeItem). Its text is read in the background
# (Crm::Knowledge::ReadFilesJob) and kept in pieces; the AI agents and
# "Sugerir resposta" get the pieces that match the conversation
# (Crm::Knowledge::Excerpts). An agent may read only the chosen files
# (CrmAiAgent#knowledge_scope). Counts as one item of the base.
# == Schema Information
#
# Table name: crm_knowledge_files
#
#  id            :bigint           not null, primary key
#  active        :boolean          default(TRUE), not null
#  byte_size     :bigint           not null
#  chars         :integer          default(0), not null
#  failure       :string(40)
#  image_pages   :integer
#  kind          :string(10)       not null
#  name          :string(255)      not null
#  pages         :integer
#  read_attempts :integer          default(0), not null
#  status        :string(20)       default("reading"), not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  account_id    :bigint           not null
#  created_by_id :bigint
#
# Indexes
#
#  index_crm_knowledge_files_on_account_id     (account_id)
#  index_crm_knowledge_files_on_created_by_id  (created_by_id)
#  index_crm_knowledge_files_waiting           (read_attempts,id) WHERE ((status)::text = 'reading'::text)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#
class CrmKnowledgeFile < ApplicationRecord
  READING = 'reading'.freeze
  READY = 'ready'.freeze
  FAILED = 'failed'.freeze
  STATUSES = [READING, READY, FAILED].freeze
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
  after_create_commit -> { Crm::Knowledge::ReadFilesJob.perform_later }

  scope :usable, -> { where(active: true, status: READY) }
  scope :waiting, -> { where(status: READING) }
  # What can be chosen for this agent.
  scope :offered_to, ->(agent) { where(account_id: agent.account_id) }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  # What this agent may read. Without one, every file.
  def self.readable_by(agent)
    agent.nil? || agent.whole_base? ? all : where(id: agent.knowledge_file_ids)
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
