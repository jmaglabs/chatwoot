# A photo or a video of the "Biblioteca", to post on Instagram and on Facebook (Social::Upload checks what comes in).
class SocialMediaFile < ApplicationRecord
  IMAGE = 'image'.freeze
  VIDEO = 'video'.freeze
  KINDS = [IMAGE, VIDEO].freeze
  NAME_MAX = 255

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  has_many :collection_items, class_name: 'SocialMediaCollectionItem', foreign_key: :file_id, inverse_of: :file, dependent: :delete_all
  has_many :collections, through: :collection_items
  has_one_attached :file

  validates :name, presence: { message: ->(*) { I18n.t('social.library.errors.file_name_blank') } },
                   length: { maximum: NAME_MAX, message: ->(*) { I18n.t('social.library.errors.name_too_long', max: NAME_MAX) } }
  validates :kind, inclusion: { in: KINDS }

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :named, ->(text) { where(arel_table[:name].matches("%#{sanitize_sql_like(text)}%")) }
  scope :in_collection, ->(id) { where(id: SocialMediaCollectionItem.where(collection_id: id).select(:file_id)) }

  def image?
    kind == IMAGE
  end
end
