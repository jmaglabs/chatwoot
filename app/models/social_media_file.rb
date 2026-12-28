# A photo or a video of the "Biblioteca", to post on Instagram and on Facebook (Social::Upload checks what comes in).
class SocialMediaFile < ApplicationRecord
  IMAGE = 'image'.freeze
  VIDEO = 'video'.freeze
  KINDS = [IMAGE, VIDEO].freeze

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  has_many :collection_items, class_name: 'SocialMediaCollectionItem', foreign_key: :file_id, inverse_of: :file, dependent: :delete_all
  has_many :collections, through: :collection_items
  has_one_attached :file

  validates :name, presence: true, length: { maximum: 255 }
  validates :kind, inclusion: { in: KINDS }

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :named, ->(text) { where(arel_table[:name].matches("%#{sanitize_sql_like(text)}%")) }
  scope :in_collection, ->(id) { where(id: SocialMediaCollectionItem.where(collection_id: id).select(:file_id)) }

  def image?
    kind == IMAGE
  end
end
