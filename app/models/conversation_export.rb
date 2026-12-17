# == Schema Information
#
# Table name: conversation_exports
#
#  id              :bigint           not null, primary key
#  completed_at    :datetime
#  content_sha256  :string(64)
#  error_message   :string
#  file_sha256     :string(64)
#  file_size       :bigint
#  messages_count  :integer
#  options         :jsonb            not null
#  started_at      :datetime
#  status          :integer          default("pending"), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#  user_id         :bigint
#
# Indexes
#
#  index_conversation_exports_on_account_id_and_created_at       (account_id,created_at)
#  index_conversation_exports_on_conversation_id_and_created_at  (conversation_id,created_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#

# Exportar conversa (PDF): cada pedido de exportação de uma conversa, para
# auditoria. O PDF é gerado em segundo plano (ConversationExports::GenerateJob)
# e fica no Active Storage. Os arquivos não expiram: servem de registro.
class ConversationExport < ApplicationRecord
  DOWNLOAD_URL_TTL = 5.minutes
  # Uma conversa maior que isso precisa de um período menor.
  MAX_MESSAGES = 20_000
  # Considera travada uma exportação que não terminou nesse tempo.
  STALLED_AFTER = 30.minutes

  belongs_to :account
  belongs_to :conversation
  belongs_to :user, optional: true
  has_one_attached :file

  enum :status, { pending: 0, processing: 1, completed: 2, failed: 3 }

  attr_readonly :account_id, :conversation_id, :user_id, :options

  validate :options_shape

  scope :active, -> { where(status: [:pending, :processing]).where('conversation_exports.created_at > ?', STALLED_AFTER.ago) }

  def include_private?
    ActiveModel::Type::Boolean.new.cast(options['include_private']) == true
  end

  def since
    parse_time(options['since'])
  end

  def until_time
    parse_time(options['until'])
  end

  def time_zone
    ActiveSupport::TimeZone[options['time_zone'].to_s] || ActiveSupport::TimeZone['UTC']
  end

  def locale
    options['locale'].presence_in(I18n.available_locales.map(&:to_s)) || I18n.default_locale.to_s
  end

  def downloadable?
    completed? && file.attached?
  end

  def filename
    "conversa-#{conversation.display_id}-exportacao-#{id}.pdf"
  end

  def download_url
    return unless downloadable?

    file.url(disposition: :attachment, filename: ActiveStorage::Filename.new(filename), expires_in: DOWNLOAD_URL_TTL)
  end

  private

  def parse_time(value)
    return if value.blank?

    Time.iso8601(value.to_s)
  rescue ArgumentError
    nil
  end

  def options_shape
    errors.add(:options, :invalid) unless options.is_a?(Hash)
    return unless since && until_time && since > until_time

    errors.add(:options, :invalid)
  end
end
