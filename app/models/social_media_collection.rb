# A group of files of the "Biblioteca". A file may be in many, and stays when one is deleted.
class SocialMediaCollection < ApplicationRecord
  belongs_to :account
  has_many :items, class_name: 'SocialMediaCollectionItem', foreign_key: :collection_id, inverse_of: :collection, dependent: :delete_all
  has_many :files, through: :items

  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, length: { maximum: 80 }, uniqueness: { scope: :account_id, case_sensitive: false }

  scope :by_name, -> { order(arel_table[:name].lower, :id) }
end
