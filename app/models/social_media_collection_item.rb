class SocialMediaCollectionItem < ApplicationRecord
  belongs_to :collection, class_name: 'SocialMediaCollection', inverse_of: :items
  belongs_to :file, class_name: 'SocialMediaFile', inverse_of: :collection_items

  validates :file_id, uniqueness: { scope: :collection_id }
end
