# == Schema Information
#
# Table name: instagram_posts
#
#  id                 :bigint           not null, primary key
#  caption            :text
#  comments_count     :integer          default(0), not null
#  comments_synced_at :datetime
#  like_count         :integer
#  media_type         :string(40)
#  permalink          :text
#  posted_at          :datetime
#  product_type       :string(40)
#  thumbnail_url      :text
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#  external_id        :string           not null
#  inbox_id           :bigint           not null
#
# Indexes
#
#  index_instagram_posts_on_account_id                (account_id)
#  index_instagram_posts_on_inbox_id_and_external_id  (inbox_id,external_id) UNIQUE
#  index_instagram_posts_on_inbox_id_and_posted_at    (inbox_id,posted_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#

# A post (or reel, ad or live) of an Instagram inbox or of a Facebook page whose comments are followed here (InstagramComment).
class InstagramPost < ApplicationRecord
  belongs_to :account
  belongs_to :inbox
  has_many :comments, class_name: 'InstagramComment', dependent: :delete_all

  validates :external_id, presence: true, uniqueness: { scope: :inbox_id }

  scope :newest, -> { order(arel_table[:posted_at].desc.nulls_last, id: :desc) }
end
