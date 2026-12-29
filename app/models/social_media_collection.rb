# A group of files of the "Biblioteca". A file may be in many, and stays when one is deleted.
class SocialMediaCollection < ApplicationRecord
  logs_activity name: :name

  NAME_MAX = 80

  belongs_to :account
  has_many :items, class_name: 'SocialMediaCollectionItem', foreign_key: :collection_id, inverse_of: :collection, dependent: :delete_all
  has_many :files, through: :items

  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: { message: ->(*) { I18n.t('social.library.errors.collection_name_blank') } },
                   length: { maximum: NAME_MAX, message: ->(*) { I18n.t('social.library.errors.name_too_long', max: NAME_MAX) } },
                   uniqueness: { scope: :account_id, case_sensitive: false, message: ->(*) { I18n.t('social.library.errors.collection_taken') } }

  before_destroy :keep_for_story_rules, prepend: true, unless: :destroyed_by_association

  scope :by_name, -> { order(arel_table[:name].lower, :id) }

  private

  def keep_for_story_rules
    count = SocialStoryRule.active.where(collection_id: id).count
    return if count.zero?

    errors.add(:base, I18n.t('social.library.errors.collection_in_rule', count: count))
    throw :abort
  end
end
